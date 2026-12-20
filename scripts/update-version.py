#!/usr/bin/env python3
"""Discover a vendor release or branch-pinned source using evaluated package update metadata."""

import json
import os
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import quote
from urllib.request import Request, urlopen

VALUE = re.compile(r"[0-9][A-Za-z0-9.+_-]*")
GITHUB_REPOSITORY = re.compile(r"^https?://github\.com/(?P<owner>[A-Za-z0-9_.-]+)/(?P<repo>[A-Za-z0-9_.-]+?)(?:\.git)?/?$")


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


def github_repository(url):
    """Return the owner and repository names of a GitHub repository URL."""
    match = GITHUB_REPOSITORY.fullmatch(url)
    if match is None:
        raise ValueError(f"Not a GitHub repository URL: {url}")
    return match.group("owner"), match.group("repo")


def github_api_request(url):
    """Build a GitHub API request, authenticated when a token is available."""
    headers = {"User-Agent": "nix-update", "Accept": "application/vnd.github+json"}
    token = os.environ.get("GITHUB_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return Request(url, headers=headers)


def version_file_fields(package):
    """Discover the branch commit and any release fields declared in its version file."""
    if not package.get("updateRegex"):
        raise ValueError("updateRegex is required to read the version file")
    branch = package.get("updateBranch")
    if not branch:
        raise ValueError("updateBranch is required to read the version file")
    owner, repo = github_repository(package["updateUrl"])
    url = f"https://api.github.com/repos/{owner}/{repo}/commits/{quote(branch, safe='/')}"
    with urlopen(github_api_request(url), timeout=30) as response:
        rev = json.loads(response.read().decode())["sha"]
    path = package["updateVersionFile"].lstrip("/")
    url = f"https://raw.githubusercontent.com/{owner}/{repo}/{rev}/{quote(path)}"
    with urlopen(Request(url, headers={"User-Agent": "nix-update"}), timeout=30) as response:
        contents = response.read().decode()
    version, fields = release_values(contents, package["updateRegex"], latest=package.get("latest", False))
    fields["rev"] = rev
    return version, fields


def discover(package):
    """Return the discovered version and fields to write to the package source."""
    if package.get("updateVersionFile"):
        return version_file_fields(package)
    with urlopen(Request(package["updateUrl"], headers={"User-Agent": "nix-update"}), timeout=30) as response:
        return release_values(response.read().decode(), package["updateRegex"], latest=package["latest"])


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
        + "updateBranch = packages.${name}.passthru.updateBranch or null; "
        + "updateVersionFile = packages.${name}.passthru.updateVersionFile or null; "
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
    version, fields = discover(package)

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
