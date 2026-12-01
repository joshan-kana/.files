#!/usr/bin/env bash
set -euo pipefail

update=${1:-$(git rev-parse --show-toplevel)/scripts/system-update.sh}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/repo"
cd "$work/repo"
git init -q
export PATH="$work/bin:$PATH"
export CALLS="$work/calls"

printf '#!%s\n' "$(command -v bash)" >"$work/bin/nix"
cat >>"$work/bin/nix" <<'STUB'
set -euo pipefail
case "$*" in
'flake update') echo inputs >>"$CALLS" ;;
'eval --json .#lib.updateablePackages')
  [[ $MODE != package-discovery ]] || exit 23
  printf '%s' '{"test-system":["package"]}'
  ;;
'flake metadata --json --no-update-lock-file')
  [[ $MODE != input-discovery ]] || exit 24
  printf '%s' '{"locks":{"root":"root","nodes":{"root":{"inputs":{"example":"example"}}}}}'
  ;;
'eval --raw --impure --expr builtins.currentSystem') printf '%s' test-system ;;
'eval --raw --impure --expr '*) printf '%s' /nix/store/nixpkgs ;;
'eval --impure --json --expr '*) printf '%s' '{"test-system":{"package":{"group":null,"flakeSource":false}}}' ;;
'eval --raw --apply package: if builtins.isAttrs package.src then package.src.outPath else package.src .#packages.test-system.package') printf '%s' /nix/store/test-source ;;
'eval --raw --apply package: package.passthru.updateFilename .#packages.test-system.package')
  [[ $MODE == package-script || $MODE == package-null-script || $MODE == package-no-src ]] || exit 1
  printf '%s' 'overlays/example/default.nix' ;;
'eval --json --apply package: package.passthru.updateSource or true .#packages.test-system.package')
  [[ $MODE == package-no-src ]] && printf '%s' false || printf '%s' true ;;
'eval --json --apply package: package.passthru.updateScript .#packages.test-system.package')
  [[ $MODE == package-script || $MODE == package-null-script || $MODE == package-no-src ]] || exit 94
  if [[ $MODE == package-null-script || $MODE == package-no-src ]]; then
    printf '%s' null
  else
    printf '%s' '["/nix/store/something/bin/custom-updater","example"]'
  fi ;;
'eval --raw --apply package: package.passthru.updateMode .#packages.test-system.package' | \
'eval --raw --apply package: package.passthru.updateUrl .#packages.test-system.package' | \
'eval --json --apply package: package.passthru.updateGithubReleases .#packages.test-system.package' | \
'eval --raw --apply package: package.passthru.updateRegex .#packages.test-system.package') exit 1 ;;
'eval --json .#lib.routinePackageUpdates')
  case "$MODE" in
  failure) exit 23 ;;
  malformed) printf '%s' '{' ;;
  empty) printf '%s' '{}' ;;
  esac
  ;;
*) echo "Unexpected nix invocation: $*" >&2; exit 99 ;;
esac
STUB
for command in update-container-lock update-schemas fzf; do
  printf '#!%s\n' "$(command -v bash)" >"$work/bin/$command"
done
cat >>"$work/bin/update-container-lock" <<'STUB'
if [[ ${1:-} == --list ]]; then
  [[ $MODE != container-discovery ]] || exit 25
  echo host/container
else
  echo update-container-lock >>"$CALLS"
fi
STUB
cat >>"$work/bin/update-schemas" <<'STUB'
if [[ ${1:-} == --list ]]; then
  [[ $MODE != schema-discovery ]] || exit 26
  echo schema
else
  echo update-schemas >>"$CALLS"
fi
STUB
cat >>"$work/bin/fzf" <<'STUB'
echo picker >>"$CALLS"
cat >"$CALLS.choices"
case "$MODE" in
cancel) exit 130 ;;
no-selection) exit 1 ;;
picker-error) exit 2 ;;
*) exit 99 ;;
esac
STUB
printf '#!%s\n' "$(command -v bash)" >"$work/bin/nix-update"
cat >>"$work/bin/nix-update" <<'STUB'
printf 'nix-update %s\n' "$*" >>"$CALLS"
STUB
chmod +x "$work/bin/"*

for MODE in failure malformed empty; do
  export MODE
  : >"$CALLS"
  status=0
  bash "$update" --all || status=$?
  case "$MODE" in
  failure) [[ $status == 23 ]] ;;
  malformed) [[ $status != 0 ]] ;;
  empty) [[ $status == 0 ]] ;;
  esac
  expected=$'inputs\nupdate-container-lock'
  if [[ $MODE == empty ]]; then
    expected+=$'\nupdate-schemas'
  fi
  [[ $(cat "$CALLS") == "$expected" ]]
done
printf '%s\n' 'Routine update discovery tests passed.'

for MODE in package-discovery input-discovery container-discovery schema-discovery cancel no-selection picker-error; do
  export MODE
  : >"$CALLS"
  status=0
  bash "$update" || status=$?
  case "$MODE" in
  package-discovery) [[ $status == 23 ]] ;;
  input-discovery) [[ $status == 24 ]] ;;
  container-discovery) [[ $status == 25 ]] ;;
  schema-discovery) [[ $status == 26 ]] ;;
  cancel | no-selection) [[ $status == 0 ]] ;;
  picker-error) [[ $status == 2 ]] ;;
  esac
  case "$MODE" in
  *-discovery) [[ ! -s $CALLS ]] ;;
  *)
    [[ $(cat "$CALLS") == picker ]]
    grep -Fxq $'package\ttest-system/package' "$CALLS.choices"
    grep -Fxq $'input\texample' "$CALLS.choices"
    grep -Fxq $'container\thost/container' "$CALLS.choices"
    grep -Fxq $'schema\tschema' "$CALLS.choices"
    ;;
  esac
done
printf '%s\n' 'Interactive update discovery tests passed.'

for MODE in package-direct package-script package-null-script package-no-src; do
  export MODE
  : >"$CALLS"
  bash "$update" --package package --system test-system
  case "$MODE" in
  package-direct)
    grep -Fxq 'nix-update --flake --system test-system --version stable package' "$CALLS"
    ;;
  package-script)
    grep -Fxq 'nix-update --flake --system test-system --use-update-script package' "$CALLS"
    ;;
  package-null-script)
    grep -Fxq 'nix-update --flake --system test-system --override-filename overlays/example/default.nix --version stable package' "$CALLS"
    ;;
  package-no-src)
    grep -Fxq 'nix-update --flake --system test-system --override-filename overlays/example/default.nix --no-src --version stable package' "$CALLS"
    ;;
  esac
done
printf '%s\n' 'Manual package update dispatch tests passed.'
