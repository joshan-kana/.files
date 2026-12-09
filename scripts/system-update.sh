#!/usr/bin/env bash
set -euo pipefail

native=
package_metadata=
package_systems=
nixpkgs_path=

update_package() {
  if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo 'Usage: system-update --package PACKAGE [--system SYSTEM]' >&2
    exit 2
  fi

  # These do not change between package updates in the same invocation.
  if [[ -z $native ]]; then
    native="$(nix eval --raw --impure --expr builtins.currentSystem)"
  fi
  if [[ -z $package_metadata ]]; then
    # Read update-group metadata alongside the existing package inventory.
    # shellcheck disable=SC2016 # Expressions are evaluated by Nix, not Bash.
    package_metadata="$(nix eval --impure --json --expr '
      let
        flake = builtins.getFlake (toString ./.);
      in
      builtins.mapAttrs (system: names:
        builtins.listToAttrs (map (name: {
          inherit name;
          value = {
            group = flake.packages.${system}.${name}.passthru.updateGroup or null;
            flakeSource = (flake.packages.${system}.${name}.src._type or null) == "flake";
          };
        }) names)
      ) flake.lib.updateablePackages
    ')"
    package_systems="$(jq -c 'map_values(keys)' <<<"$package_metadata")"
  fi
  system="${2:-$(jq -r --arg name "$1" --arg native "$native" '
    [. | to_entries[] | select(.value | index($name)) | .key]
    | if index($native) != null then $native else .[0] // empty end
  ' <<<"$package_systems")}"
  if [[ -z $system ]]; then
    printf 'Unknown manually updated package: %s\n' "$1" >&2
    exit 2
  fi
  packages="$(jq -c --arg system "$system" '.[$system] // []' <<<"$package_systems")"
  if ! jq -e --arg name "$1" 'index($name) != null' <<<"$packages" >/dev/null; then
    printf 'Unknown manually updated package: %s\n' "$1" >&2
    exit 2
  fi

  if [[ -z $nixpkgs_path ]]; then
    nixpkgs_path="$(nix eval --raw --impure --expr '(builtins.getFlake (toString ./.)).inputs.nixpkgs.outPath')"
    export NIX_PATH="nixpkgs=$nixpkgs_path${NIX_PATH:+:$NIX_PATH}"
  fi

  source_before="$(nix eval --raw --apply 'package: if builtins.isAttrs package.src then package.src.outPath else package.src' ".#packages.$system.$1")"
  diff_before="$(git diff --binary -- overlays)"
  mode="$(nix eval --raw --apply 'package: package.passthru.updateMode' ".#packages.$system.$1" 2>/dev/null || echo stable)"
  source_args=()
  if [[ "$(jq -r --arg system "$system" --arg name "$1" '.[$system][$name].flakeSource' <<<"$package_metadata")" == true ]]; then
    mode=skip
    source_args=(--no-src)
  elif [[ "$(nix eval --json --apply 'package: package.passthru.updateSource or true' ".#packages.$system.$1")" == false ]]; then
    source_args=(--no-src)
  fi
  url="$(nix eval --raw --apply 'package: package.passthru.updateUrl' ".#packages.$system.$1" 2>/dev/null || true)"
  url_args=()
  [[ -z $url ]] || url_args=(--url "$url")
  release_args=()
  if [[ "$(nix eval --json --apply 'package: package.passthru.updateGithubReleases' ".#packages.$system.$1" 2>/dev/null || true)" == true ]]; then
    release_args=(--use-github-releases)
  fi
  filename="$(nix eval --raw --apply 'package: package.passthru.updateFilename' ".#packages.$system.$1" 2>/dev/null || true)"
  recipe=
  if [[ -n $filename ]] && recipe="$(nix eval --json --apply 'package: package.passthru.updateScript' ".#packages.$system.$1" 2>/dev/null)" && [[ $recipe != null ]]; then
    if [[ $system == "$native" ]]; then
      nix-update --flake --system "$system" --use-update-script "$1"
    else
      mapfile -t command < <(jq -r '.[]' <<<"$recipe")
      if ((${#command[@]} == 0)); then
        echo "Missing declared updater for $1 on $system" >&2
        exit 1
      fi
      # Run the declared updater with its native executable on the current host.
      # A foreign-platform store executable cannot be launched directly.
      executable="${command[0]##*/}"
      if ! command -v "$executable" >/dev/null; then
        echo "No native $executable available for updating $1 on $system" >&2
        exit 1
      fi
      "$executable" "${command[@]:1}"
    fi
  else
    regex="$(nix eval --raw --apply 'package: package.passthru.updateRegex' ".#packages.$system.$1" 2>/dev/null || true)"
    [[ -z $regex ]] || release_args+=(--version-regex "$regex")
    filename_args=()
    [[ -z $filename ]] || filename_args=(--override-filename "$filename")
    nix-update --flake --system "$system" "${filename_args[@]}" "${url_args[@]}" "${release_args[@]}" "${source_args[@]}" --version "$mode" "$1"
  fi
  source_after="$(nix eval --raw --apply 'package: if builtins.isAttrs package.src then package.src.outPath else package.src' ".#packages.$system.$1")"
  group="$(jq -r --arg system "$system" --arg name "$1" '.[$system][$name].group // empty' <<<"$package_metadata")"
  if [[ -n $group && $source_before != "$source_after" ]]; then
    # One upstream release can publish different archives and hashes per platform.
    while IFS=$'\t' read -r sibling_system sibling; do
      # Update scripts may change a shared version without rehashing this platform.
      [[ "$sibling_system/$sibling" == "$system/$1" && -z ${recipe:-} ]] && continue
      sibling_filename="$(nix eval --raw --apply 'package: package.passthru.updateFilename' ".#packages.$sibling_system.$sibling" 2>/dev/null || true)"
      sibling_args=()
      [[ -z $sibling_filename ]] || sibling_args=(--override-filename "$sibling_filename")
      nix-update --flake --system "$sibling_system" "${sibling_args[@]}" --version skip "$sibling"
    done < <(
      jq -r --arg group "$group" '
        to_entries[] | .key as $system | .value | to_entries[]
        | select(.value.group == $group) | [$system, .key] | @tsv
      ' <<<"$package_metadata"
    )
  fi
  diff_after="$(git diff --binary -- overlays)"
  if [[ $source_before == "$source_after" && $mode != skip && $diff_before != "$diff_after" ]]; then
    echo "$1 changed without updating its pinned source; check the diff before accepting the update" >&2
    exit 1
  fi
  if [[ $source_before != "$source_after" || $diff_before != "$diff_after" ]]; then
    if [[ $system == "$native" ]]; then
      nix build --no-link ".#packages.$system.$1"
    else
      echo "Updated $1 for $system; native build validation remains required on that platform"
    fi
  fi

}

cd "$(git rev-parse --show-toplevel)"

case "$#:${1-}" in
1:--help)
  echo 'Usage: system-update [--all|--package PACKAGE [--system SYSTEM]]'
  echo 'Without options: interactively choose flake inputs, packages, OCI images or schemas.'
  echo '--all: update routine packages, inputs, OCI images and schemas (manual pins excluded).'
  exit 0
  ;;
2:--package)
  update_package "$2"
  selections=""
  ;;
4:--package)
  [[ $3 == "--system" ]] || exit 2
  update_package "$2" "$4"
  selections=""
  ;;
0:)
  choices=$(
    set -e
    printf 'all\tUpdate inputs, packages, containers and schemas\n'
    printf 'all-inputs\tUpdate all inputs\n'
    printf 'all-containers\tUpdate all containers\n'
    printf 'all-packages\tUpdate auto-updating overlay packages\n'
    printf 'all-schemas\tRefresh generated schemas\n'
    nix eval --json .#lib.updateablePackages |
      jq -r 'to_entries[] | .key as $system | .value[] | ["package", ($system + "/" + .)] | @tsv'
    nix flake metadata --json --no-update-lock-file |
      jq -r '.locks.nodes[.locks.root].inputs | keys[] | ["input", .] | @tsv'
    update-container-lock --list | jq -Rr '["container", .] | @tsv'
    update-schemas --list | jq -Rr '["schema", .] | @tsv'
  )
  selections=$(fzf --multi --no-sort --layout=reverse --border --height=85% --delimiter=$'\t' --with-nth=2 \
    --header='Tab: select multiple • Enter: update' <<<"$choices") || {
      status=$?
      case "$status" in
      1 | 130) exit 0 ;;
      *) exit "$status" ;;
      esac
    }
  ;;
1:--all) selections=$'all\t*' ;;
*)
  echo 'Usage: system-update [--all|--package PACKAGE [--system SYSTEM]]' >&2
  exit 1
  ;;
esac

inputs=()
containers=()
schemas=()
packages=()
while IFS=$'\t' read -r kind name; do
  case "$kind" in
  all)
    inputs=("*")
    containers=("*")
    schemas=("*")
    packages=("*")
    break
    ;;
  all-inputs)
    inputs=("*")
    schemas=("*")
    ;;
  all-containers) containers=("*") ;;
  all-schemas) schemas=("*") ;;
  all-packages) packages=("*") ;;
  package) packages+=("$name") ;;
  input) [[ ${inputs[0]-} == "*" ]] || inputs+=("$name") ;;
  container) [[ ${containers[0]-} == "*" ]] || containers+=("$name") ;;
  schema) [[ ${schemas[0]-} == "*" ]] || schemas+=("$name") ;;
  esac
done <<<"$selections"

if ((${#inputs[@]})); then
  [[ ${inputs[0]} == "*" ]] && inputs=()
  nix flake update "${inputs[@]}"
fi

if ((${#containers[@]})); then
  [[ ${containers[0]} == "*" ]] && containers=()
  update-container-lock "${containers[@]}"
fi

if ((${#packages[@]})); then
  if [[ ${packages[0]} == "*" ]]; then
    declare -A updated=()
    native="$(nix eval --raw --impure --expr builtins.currentSystem)"
    routine_updates="$(
      nix eval --json .#lib.routinePackageUpdates |
        jq -r --arg native "$native" '
          to_entries | sort_by(.key != $native)
          | .[] | .key as $system | .value[]
          | [$system, .] | @tsv
        '
    )"
    while IFS=$'\t' read -r packageSystem packageName; do
      [[ -n $packageName ]] || continue
      if [[ -z ${updated[$packageName]-} ]]; then
        update_package "$packageName" "$packageSystem"
        updated[$packageName]=1
      fi
    done <<<"$routine_updates"
  else
    for choice in "${packages[@]}"; do
      update_package "${choice#*/}" "${choice%%/*}"
    done
  fi
fi

if ((${#inputs[@]} || ${#schemas[@]})); then
  [[ ${schemas[0]-} == "*" ]] && schemas=()
  update-schemas "${schemas[@]}"
fi
