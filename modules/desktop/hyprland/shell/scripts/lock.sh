#!/usr/bin/env bash
# Hide notification content before the asynchronous lock compositor
# handshake begins. The lock shell releases this marker only after
# successfully authenticated unlock.
marker="${XDG_RUNTIME_DIR:?}/desktop-shell-session-lock.state"
temp="$(mktemp "${marker}.XXXXXX")"
trap 'rm -f -- "$temp"' EXIT
printf 'requested\n' >"$temp"
chmod 600 "$temp"
mv -f -- "$temp" "$marker"
if ! systemctl --user start desktop-shell-lock.service; then
  # A failed launch must not leave the session marked locked. If the service
  # acquired the lock despite the start error, preserve its authoritative state.
  if ! systemctl --user is-active --quiet desktop-shell-lock.service &&
    [ "$(cat "$marker" 2>/dev/null || :)" = requested ]; then
    printf 'unlocked\n' >"$temp"
    chmod 600 "$temp"
    mv -f -- "$temp" "$marker"
  fi
  exit 1
fi
