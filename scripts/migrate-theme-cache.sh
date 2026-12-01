#!/usr/bin/env bash
set -euo pipefail

legacy="$1"
current="$2"
[ -d "$legacy" ] || exit 0

mkdir -p "$current"
for root in "$legacy"/batch-*; do
  [ -L "$root" ] || continue
  target="$(readlink "$root")"
  [ -e "$target" ] || continue
  new_root="$current/${root##*/}"
  if [ -L "$new_root" ] && [ -e "$new_root" ]; then
    continue
  fi
  [ ! -L "$new_root" ] || rm -- "$new_root"
  nix-store --realise --add-root "$new_root" "$target" >/dev/null
done

for file in .revision warm.log warm.err; do
  if [ -f "$legacy/$file" ] && [ ! -e "$current/$file" ]; then
    mv "$legacy/$file" "$current/$file"
  fi
done

for root in "$legacy"/batch-*; do
  [ -L "$root" ] || continue
  if [ -e "$(readlink "$root")" ] && [ ! -L "$current/${root##*/}" ]; then
    echo "Theme cache migration did not preserve $root" >&2
    exit 1
  fi
  rm -- "$root"
done
rmdir "$legacy" 2>/dev/null || true
rmdir "${legacy%/*}" 2>/dev/null || true
