#!/usr/bin/env python3
"""Discover a vendor release using evaluated package update metadata."""

import json
import re
import subprocess
import sys
from pathlib import Path
from urllib.request import Request, urlopen

VALUE = re.compile(r"[0-9][A-Za-z0-9.+_-]*")


def release_values(contents, regex, *, latest=False):
    """Extract the version and any extra named release fields."""
    if isinstance(regex, list):
        if not regex:
            raise ValueError("At least one release pattern is required")
        results = [release_values(contents, pattern, latest=latest) for pattern in regex]
        version = results[0][0]
        fields = {}
        for found, extra in results:
            if found != version:
                raise ValueError("Release patterns matched different versions")
            if fields.keys() & extra.keys():
                raise ValueError("Duplicate release field across patterns")
            fields.update(extra)
        return version, fields

    matches = list(re.finditer(regex, contents))
    if not matches:
        raise ValueError("No matching vendor release found")

    def version(match):
        return match.groupdict().get("version") or match.group(1)

    if latest:

        def numeric_version(match):
            value = version(match)
            if not value or re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", value) is None:
                raise ValueError("Version comparison requires dotted numeric releases")
            return tuple(map(int, value.split(".")))

        match = max(matches, key=numeric_version)
    else:
        match = matches[0]

    found = version(match)
    if not found or VALUE.fullmatch(found) is None:
        raise ValueError("No valid vendor release version found")
    fields = {name: value for name, value in match.groupdict().items() if name != "version"}
    for name, value in fields.items():
        if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name) is None or value is None or VALUE.fullmatch(value) is None:
            raise ValueError(f"Invalid release field: {name}")
    return found, fields


def replace_release_fields(source, fields):
    """Change each named field exactly once; reject ambiguous declarations."""
    for name, value in fields.items():
        pattern = rf'(?m)^([ \t]*{name}[ \t]*=[ \t]*")[^"\n]*(";)'
        source, count = re.subn(pattern, rf"\g<1>{value}\g<2>", source)
        if count != 1:
            raise ValueError(f"Expected one {name} release declaration; found {count}")
    return source


def package_metadata(filename, system):
    """Identify the package that owns the declared updater file."""
    expression = (
        "let f = builtins.getFlake (toString ./.); "
        + "packages = builtins.getAttr "
        + json.dumps(system)
        + " f.packages; names = builtins.getAttr "
        + json.dumps(system)
        + " f.lib.updateablePackages; in "
        + "map (name: { inherit name; version = packages.${name}.version; "
        + "inherit (packages.${name}.passthru) updateUrl updateRegex; "
        + "latest = packages.${name}.passthru.updateSelectLatest or false; }) "
        + "(builtins.filter (name: (packages.${name}.passthru.updateFilename or null) == "
        + json.dumps(filename)
        + ") names)"
    )
    matches = json.loads(subprocess.check_output(["nix", "eval", "--impure", "--json", "--expr", expression]))
    if len(matches) != 1:
        raise ValueError(f"Expected one package for {filename} on {system}; found {len(matches)}")
    return matches[0]


def main():
    """Discover the release, then delegate version and hash updates."""
    if len(sys.argv) != 3:
        sys.exit("Usage: update-version FILENAME SYSTEM")
    filename, system = sys.argv[1:]
    package = package_metadata(filename, system)
    with urlopen(Request(package["updateUrl"], headers={"User-Agent": "nix-update"}), timeout=30) as response:
        version, fields = release_values(response.read().decode(), package["updateRegex"], latest=package["latest"])

    path = Path(filename)
    previous = path.read_text()
    source = replace_release_fields(previous, fields)
    if source != previous:
        path.write_text(source)
    # A build can change even when the version stays the same.
    mode = "skip" if source != previous and version == package["version"] else version
    subprocess.run(
        ["nix-update", "--flake", "--system", system, "--override-filename", filename, "--version", mode, package["name"]],
        check=True,
    )


if __name__ == "__main__":
    main()
