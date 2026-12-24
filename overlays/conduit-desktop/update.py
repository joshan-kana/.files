#!/usr/bin/env python3
"""Update Conduit Desktop release, source, submodule, SQLite, notices and Cargo pins."""

import json
import os
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import quote
from urllib.request import Request, urlopen

UPSTREAM = "cogwheel0/conduit"
RELEASE = re.compile(r"desktop-v(?P<version>[0-9]+(?:\.[0-9]+)+)")
FAKE_HASH = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="


def run(command, *, input_text=None, check=True):
    """Run a command and return its completed process."""
    result = subprocess.run(command, input=input_text, capture_output=True, text=True)
    if check and result.returncode != 0:
        raise SystemExit(f"{' '.join(command)} failed:\n{result.stderr.strip()}")
    return result


def github_json(url):
    """Fetch a JSON document from the GitHub API."""
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "conduit-desktop-updater",
    }
    token = os.environ.get("GITHUB_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    with urlopen(Request(url, headers=headers), timeout=60) as response:
        return json.loads(response.read().decode())


def raw_text(path, ref):
    """Fetch a text file from the upstream repository at ref."""
    url = f"https://raw.githubusercontent.com/{UPSTREAM}/{ref}/{quote(path)}"
    request = Request(url, headers={"User-Agent": "conduit-desktop-updater"})
    with urlopen(request, timeout=60) as response:
        return response.read().decode()


def native_tool(attribute):
    """Resolve a tool from the native Nixpkgs package set."""
    expression = (
        f"let f = builtins.getFlake (toString ./.); pkgs = f.lib.pkgsFor {{ system = builtins.currentSystem; }}; in pkgs.{attribute}"
    )
    return run(["nix", "build", "--impure", "--no-link", "--print-out-paths", "--expr", expression]).stdout.strip()


def prefetch_github(owner, repo, ref):
    """Return the fetchFromGitHub hash for a GitHub revision."""
    output = run(["nix", "flake", "prefetch", "--json", f"github:{owner}/{repo}/{ref}"])
    return json.loads(output.stdout)["hash"]


def prefetch_url(url):
    """Return the fetchurl hash for a URL."""
    output = run(["nix", "store", "prefetch-file", "--json", url])
    return json.loads(output.stdout)["hash"]


def discover_version():
    """Return the newest stable desktop-v release version."""
    versions = []
    page = 1
    while True:
        releases = github_json(f"https://api.github.com/repos/{UPSTREAM}/releases?per_page=100&page={page}")
        if not releases:
            break
        for release in releases:
            if release.get("draft") or release.get("prerelease"):
                continue
            match = RELEASE.fullmatch(release.get("tag_name", ""))
            if match:
                versions.append(match.group("version"))
        if len(releases) < 100:
            break
        page += 1
    if not versions:
        raise SystemExit("No desktop-v release found")
    return max(versions, key=lambda value: tuple(int(part) for part in value.split(".")))


def github_repo(url):
    """Return the GitHub owner and repository name from a remote URL."""
    value = url.removesuffix(".git")
    if value.startswith("git@github.com:"):
        value = value.split(":", 1)[1]
    elif "github.com/" in value:
        value = value.split("github.com/", 1)[1]
    else:
        raise SystemExit(f"Unsupported submodule URL: {url}")
    owner, _, repo = value.partition("/")
    if not owner or not repo or "/" in repo:
        raise SystemExit(f"Unsupported submodule URL: {url}")
    return owner, repo


def submodule_refs(ref):
    """Return owner, repository and revision for every GitHub submodule."""
    modules = raw_text(".gitmodules", ref)
    result = {}
    sections = re.findall(r'(?ms)^\[submodule "[^"]+"\]\s*(.*?)(?=^\[|\Z)', modules)
    for body in sections:
        path = re.search(r"(?m)^\s*path\s*=\s*(\S+)\s*$", body)
        url = re.search(r"(?m)^\s*url\s*=\s*(\S+)\s*$", body)
        if path is None or url is None:
            continue
        owner, repo = github_repo(url.group(1))
        content = github_json(f"https://api.github.com/repos/{UPSTREAM}/contents/{quote(path.group(1))}?ref={ref}")
        result[path.group(1)] = (owner, repo, content["sha"])
    return result


def set_field(text, name, value, indent="      "):
    """Replace exactly one indented string declaration."""
    pattern = rf'(?m)^({re.escape(indent)}{re.escape(name)} = ")[^"]*(";)'
    updated, count = re.subn(
        pattern,
        lambda match: f"{match.group(1)}{value}{match.group(2)}",
        text,
    )
    if count != 1:
        raise SystemExit(f"Expected one {name} declaration at indent {len(indent)}, found {count}")
    return updated


def update_cargo_hash(text):
    """Resolve the Cargo vendor hash via a native-platform vendor probe."""
    expression = (
        "let f = builtins.getFlake (toString ./.); "
        "pkgs = f.lib.pkgsFor { system = builtins.currentSystem; }; "
        f'in pkgs.conduit-desktop.passthru.cargoVendorProbe "{FAKE_HASH}"'
    )
    result = run(
        ["nix", "build", "--impure", "--no-link", "--print-out-paths", "--expr", expression],
        check=False,
    )
    match = re.search(
        r"hash mismatch in fixed-output derivation '[^']*vendor-staging\.drv':\s*\n"
        r"\s*specified:[^\n]*\n\s*got:\s*(sha256-[A-Za-z0-9+/=]+)",
        result.stderr,
    )
    if result.returncode == 0 or match is None:
        raise SystemExit(f"Could not determine cargoHash:\n{result.stderr[-2000:]}")
    return set_field(text, "cargoHash", match.group(1))


def main():
    """Refresh all pinned Conduit Desktop release inputs in the overlay file."""
    if len(sys.argv) != 2:
        raise SystemExit("Usage: update.py FILENAME")
    filename = sys.argv[1]
    path = Path(filename)
    original_text = path.read_text()
    text = original_text
    version = discover_version()
    ref = f"desktop-v{version}"
    deb_revision_match = re.search(r'(?m)^  debRevision = "([^"]+)";$', text)
    if deb_revision_match is None:
        raise SystemExit("Could not read debRevision")
    deb_revision = deb_revision_match.group(1)

    release_hash = prefetch_url(f"https://github.com/{UPSTREAM}/releases/download/{ref}/Conduit-{version}.dmg")
    deb_hash = prefetch_url(f"https://github.com/{UPSTREAM}/releases/download/{ref}/conduit-desktop_{version}-{deb_revision}_amd64.deb")
    notices_hash = prefetch_url(f"https://github.com/{UPSTREAM}/releases/download/{ref}/THIRD_PARTY_NOTICES-linux.md")
    source_hash = prefetch_github("cogwheel0", "conduit", ref)
    modules = submodule_refs(ref)
    try:
        mermaid_owner, mermaid_repo, mermaid_rev = modules["third_party/mermaid"]
        katex_owner, katex_repo, katex_rev = modules["third_party/katex"]
    except KeyError as error:
        raise SystemExit(f"Missing submodule: {error}") from error
    mermaid_hash = prefetch_github(mermaid_owner, mermaid_repo, mermaid_rev)
    katex_hash = prefetch_github(katex_owner, katex_repo, katex_rev)

    yq = native_tool("yq-go") + "/bin/yq"
    lock_yaml = raw_text("pubspec.lock", ref)
    lock_result = run([yq, "-o=json", "."], input_text=lock_yaml)
    lock_text = lock_result.stdout
    if not lock_text.endswith("\n"):
        lock_text += "\n"
    lock = json.loads(lock_text)
    sqlite_version = lock["packages"]["sqlite3"]["version"]
    sqlite_hash = prefetch_url(
        f"https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-{sqlite_version}/libsqlite3.arm64.linux.so"
    )

    text = set_field(text, "version", version, indent="    ")
    text = set_field(text, "hash", release_hash, indent="    ")
    text = set_field(text, "hash", deb_hash)
    text = set_field(text, "srcHash", source_hash)
    text = set_field(text, "mermaidOwner", mermaid_owner)
    text = set_field(text, "mermaidRepo", mermaid_repo)
    text = set_field(text, "mermaidRev", mermaid_rev)
    text = set_field(text, "mermaidHash", mermaid_hash)
    text = set_field(text, "katexOwner", katex_owner)
    text = set_field(text, "katexRepo", katex_repo)
    text = set_field(text, "katexRev", katex_rev)
    text = set_field(text, "katexHash", katex_hash)
    text = set_field(text, "sqliteHash", sqlite_hash)
    text = set_field(text, "noticesHash", notices_hash)

    path.write_text(text)
    try:
        text = update_cargo_hash(text)
    except BaseException:
        path.write_text(original_text)
        raise
    path.write_text(text)
    (path.parent / "pubspec-lock.json").write_text(lock_text)


if __name__ == "__main__":
    main()
