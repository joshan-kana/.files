#!/usr/bin/env python3
"""Discover vendor releases using evaluated overlay update metadata."""

import json
import re
import subprocess
import sys
from pathlib import Path
from urllib.request import Request, urlopen

VALUE = re.compile(r"[0-9][A-Za-z0-9.+_-]*")
IDENTIFIER = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")


def release_values(contents, regex, fields, *, latest=False):
    """Extract the version and explicitly declared supplementary fields."""
    if latest:
        matches = list(re.finditer(regex, contents))
        if not matches:
            raise ValueError("No matching vendor release found")
        if any(not re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", m.groupdict().get("version") or m.group(1)) for m in matches):
            raise ValueError("Version comparison requires dotted numeric releases")
        match = max(
            matches,
            key=lambda m: tuple(map(int, (m.groupdict().get("version") or m.group(1)).split("."))),
        )
    else:
        match = re.search(regex, contents)
        if match is None:
            raise ValueError("No matching vendor release found")
    version = match.groupdict().get("version") or match.group(1)
    if version is None or VALUE.fullmatch(version) is None:
        raise ValueError("No valid vendor release version found")
    if isinstance(fields, list):
        if len(fields) != len(set(fields)):
            raise ValueError("Duplicate named release captures")
        fields = {name: name for name in fields}
    values = {}
    for capture, attribute in fields.items():
        if IDENTIFIER.fullmatch(attribute) is None:
            raise ValueError(f"Invalid Nix release field: {attribute}")
        if capture not in match.groupdict() or not match.group(capture):
            raise ValueError(f"Missing release capture: {capture}")
        value = match.group(capture)
        if VALUE.fullmatch(value) is None:
            raise ValueError(f"Invalid release field value: {capture}")
        if attribute in values:
            raise ValueError(f"Duplicate release field: {attribute}")
        values[attribute] = value
    return version, values


def replace_release_fields(source, values):
    """Replace exactly one declaration per field before source hash refresh."""
    for attribute, value in values.items():
        pattern = rf'(?m)^([ \t]*{re.escape(attribute)}[ \t]*=[ \t]*")[^"\n]*(";)'
        source, count = re.subn(pattern, rf"\g<1>{value}\g<2>", source)
        if count != 1:
            raise ValueError(f"Expected one {attribute} release declaration; found {count}")
    return source


def package_metadata(filename, system):
    """Find the unique package whose updater owns the requested source file."""
    expression = (
        "let f = builtins.getFlake (toString ./.); "
        + "packages = builtins.getAttr "
        + json.dumps(system)
        + " f.packages; names = builtins.getAttr "
        + json.dumps(system)
        + " f.lib.updateablePackages; in "
        + "map (name: { inherit name; version = packages.${name}.version; "
        + "inherit (packages.${name}.passthru) updateUrl updateRegex; "
        + "fields = packages.${name}.passthru.updateFields or {}; "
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
    """Discover, update declared release fields, then refresh package hashes."""
    if len(sys.argv) != 3:
        sys.exit("Usage: update-version FILENAME SYSTEM")
    filename, system = sys.argv[1:]
    package = package_metadata(filename, system)
    with urlopen(Request(package["updateUrl"], headers={"User-Agent": "nix-update"}), timeout=30) as response:
        version, fields = release_values(response.read().decode(), package["updateRegex"], package["fields"], latest=package["latest"])
    path = Path(filename)
    previous = path.read_text()
    source = replace_release_fields(previous, fields)
    if source != previous:
        path.write_text(source)
    # Source archives may change without a version bump (for example a new build ID).
    mode = "skip" if source != previous and version == package["version"] else version
    subprocess.run(
        [
            "nix-update",
            "--flake",
            "--system",
            system,
            "--override-filename",
            filename,
            "--version",
            mode,
            package["name"],
        ],
        check=True,
    )


if __name__ == "__main__":
    main()
