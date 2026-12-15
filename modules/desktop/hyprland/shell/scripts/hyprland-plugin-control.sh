#!/usr/bin/env bash
set -euo pipefail

commands="${1:-}"
[[ -n "$commands" ]] || exit 2
session="${HYPRLAND_INSTANCE_SIGNATURE:?The desktop plugin requires Hyprland}"
socket="${XDG_RUNTIME_DIR:?}/desktop-hyprland-${session}.sock"
response="$(printf '%s\n' "$commands" | socat -T 2 - "UNIX-CONNECT:$socket")" || exit 1
[[ "$response" == ok ]] || {
  printf '%s\n' "$response" >&2
  exit 1
}
printf 'ok\n'
