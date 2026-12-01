#!/usr/bin/env bash
set -euo pipefail

repo="$(git rev-parse --show-toplevel)"
work="$(mktemp -d "${TMPDIR:-/tmp}/configuration-docs.XXXXXX")"
book="$work/book"
watch_pid=""

cleanup() {
  if [[ -n $watch_pid ]]; then
    kill "$watch_pid" 2>/dev/null || true
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT INT TERM

cat >"$work/refresh" <<'REFRESH'
#!/usr/bin/env bash
set -euo pipefail
repo="$1"
book="$2"
source_path="$(nix build "path:$repo#docs-source" --no-link --print-out-paths)"
mkdir -p "$book"
rsync -a --delete "$source_path/" "$book/"
chmod -R u+w "$book"
REFRESH
chmod +x "$work/refresh"

"$work/refresh" "$repo" "$book"

watchexec \
  --poll 1s \
  --watch "$repo/docs/manual" \
  --watch "$repo/docs/default.nix" \
  --watch "$repo/modules" \
  --watch "$repo/hosts" \
  --watch "$repo/profiles" \
  --watch "$repo/lib" \
  --watch "$repo/overlays" \
  --watch "$repo/patches" \
  --watch "$repo/flake.nix" \
  --watch "$repo/flake.lock" \
  --postpone \
  --restart \
  -- "$work/refresh" "$repo" "$book" &
watch_pid=$!

host="${DOCS_HOST:-0.0.0.0}"
port="${DOCS_PORT:-38080}"
printf 'Serving generated docs on %s:%s\n' "$host" "$port"
mdbook serve "$book" --hostname "$host" --port "$port"
