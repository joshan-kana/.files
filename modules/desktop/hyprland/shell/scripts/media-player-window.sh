#!/usr/bin/env bash
set -euo pipefail

# Identify the existing compositor window belonging to the MPRIS process.
# A terminal-hosted player may advertise CanRaise without activating Kitty.
player_name="${1:-}"
[[ "$player_name" =~ ^org\.mpris\.MediaPlayer2\.[[:alnum:]_.-]+$ ]] || exit 2

read -r pid_type pid <<<"$(busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus GetConnectionUnixProcessID s "$player_name")"
[[ "$pid_type" == u && "$pid" =~ ^[0-9]+$ ]] || exit 2
clients="$(hyprctl -j clients)"

# Match the owning process first, then its parents (for embedded terminal apps).
for ((depth = 0; depth < 32 && pid > 1; depth++)); do
  address="$(jq -r --argjson pid "$pid" '[.[] | select(.pid == $pid and .mapped != false) | .address][0] // empty' <<<"$clients")"
  if [[ "$address" =~ ^0x[[:xdigit:]]+$ ]]; then
    printf '%s\n' "$address"
    exit 0
  fi
  [[ -r "/proc/$pid/status" ]] || break
  pid="$(sed -n 's/^PPid:[[:space:]]*//p' "/proc/$pid/status")"
  [[ "$pid" =~ ^[0-9]+$ ]] || break
done
exit 1
