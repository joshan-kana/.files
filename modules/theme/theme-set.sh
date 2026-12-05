#!/usr/bin/env bash
# shellcheck disable=SC2154 # Runtime configuration is injected by the package.
usage() {
  cat <<'HELP'
Usage: theme-set [COMMAND]

Without arguments, open the interactive theme picker in a terminal.

Commands:
  list [--json]         List available themes
  current               Print the configured theme
  switch NAME [--detach]  Build and activate a theme (wait for completion by default)
  status [--json]        Show the operation state
  logs [--all]           Show recent or complete operation output
  cancel                Cancel an operation before activation
  -h, --help            Show this help

Theme variants are generated from the repository theme registry.
The selector requires a terminal; explicit commands work in scripts.
HELP
}

fail() {
  printf 'theme-set: %s\n' "$*" >&2
  exit 2
}

set_phase() {
  mkdir -p "$operationDir"
  chmod 700 "$operationDir"
  printf '%s\n' "$1" >"$operationDir/phase"
}

finish_operation() {
  result=$?
  flock -x 9
  # A cancelled, completed, or superseded operation must retain its outcome.
  phase="$(cat "$operationDir/phase" 2>/dev/null || :)"
  if [[ "$phase" = building || "$phase" = authorizing || "$phase" = activating ]] &&
    [ "$(cat "$operationDir/target" 2>/dev/null || :)" = "$selected" ]; then
    if [ "$result" -eq 0 ]; then
      set_phase completed
    else
      set_phase failed
    fi
  fi
  flock -u 9
}

validate_theme() {
  jq -e --arg selected "$1" '.themes | any(.name == $selected)' "$manifest" >/dev/null ||
    fail "unknown theme: $1"
}

validate_host() {
  if [ -z "$configurationName" ]; then
    configurationName="$(hostname -s)"
  fi
  if (("${#allowedHosts[@]}" > 0)); then
    local host supported=false
    for host in "${allowedHosts[@]}"; do
      if [ "$configurationName" = "$host" ]; then
        supported=true
        break
      fi
    done
    [ "$supported" = true ] || fail "no theme configuration for host $configurationName"
  fi
}

worker_active() {
  if [ "$os" = darwin ]; then
    launchctl list 2>/dev/null |
      awk -v label="$operationLabel" '$3 == label && $1 ~ /^[0-9]+$/ { found = 1 } END { exit !found }'
  else
    systemctl --user --quiet is-active "$operationUnit"
  fi
}

# A scheduled worker can briefly be invisible to launchd/systemd.
# Keep that startup window bounded so dead requests can still be retried.
pending_launch() {
  [[ "$phase" = preparing ]] || return 1
  local started
  started="$(cat "$operationDir/launched-at" 2>/dev/null || :)"
  [[ "$started" =~ ^[0-9]+$ ]] && (($(date +%s) - started < 6))
}

worker_active_or_pending() {
  # Service-manager visibility may lapse during activation on either platform.
  # The worker holds its lock until its final state has been recorded.
  worker_active ||
    { [ -f "$operationDir/worker.lock" ] && ! flock -n "$operationDir/worker.lock" true; } ||
    pending_launch
}

stop_worker() {
  if [ "$os" = darwin ]; then
    launchctl remove "$operationLabel"
  else
    systemctl --user stop "$operationUnit"
  fi
}

wait_for_operation() {
  local phase missing=0 shown=0 size
  while :; do
    phase="$(cat "$operationDir/phase" 2>/dev/null || printf failed)"
    size="$(wc -c <"$operationDir/output.log")"
    if ((size > shown)); then
      dd if="$operationDir/output.log" bs=64K iflag=skip_bytes,count_bytes skip="$shown" count="$((size - shown))" 2>/dev/null
      shown="$size"
    fi
    case "$phase" in
    completed)
      return 0
      ;;
    cancelled)
      printf 'Theme switch cancelled.\n' >&2
      return 130
      ;;
    failed)
      printf 'Theme switch failed. Use theme-set logs for details.\n' >&2
      return 1
      ;;
    esac
    if worker_active_or_pending; then missing=0; else missing=$((missing + 1)); fi
    if ((missing >= 20)) || [[ "$phase" = preparing && "$missing" -gt 0 ]]; then
      flock -x 9
      phase="$(cat "$operationDir/phase" 2>/dev/null || :)"
      if ! worker_active_or_pending && [[ "$phase" = preparing || "$phase" = building || "$phase" = authorizing || "$phase" = activating ]]; then
        set_phase failed
      fi
      flock -u 9
      printf 'Theme worker stopped before reporting completion.\n' >&2
      return 1
    fi
    sleep 0.25
  done
}

# The flake app may come from a different revision than the active generation.
# Prefer the installed command's configured theme when one is available.
if [ -z "$expectedUser" ]; then
  installed="$(command -v theme-set || :)"
  if [ -n "$installed" ] && [ "$(readlink -f "$installed")" != "$(readlink -f "$0")" ]; then
    activeTheme="$("$installed" current 2>/dev/null || :)"
    if [ -n "$activeTheme" ]; then configuredTheme="$activeTheme"; fi
  fi
fi

if (($# == 0)); then
  [ -t 0 ] && [ -t 1 ] || fail 'specify a command when not running in a terminal'
  validate_host
  export THEME_SET_EXEC="$0"
  # shellcheck disable=SC2016 # fzf runs the quoted preview in its own shell.
  choice="$(
    jq -r '
      (.themes | map(.label | length) | max) as $width |
      .themes[] |
      [.name, (.label + (" " * ($width - (.label | length) + 2)) + .polarity)] | @tsv
    ' "$manifest" |
      fzf --layout=reverse --border --height=85% \
        --delimiter=$'\t' --with-nth=2 \
        --header='Enter: activate  ·  Esc: cancel' \
        --preview='"$THEME_SET_EXEC" preview {1}' \
        --preview-window=right:50%:wrap,border-left
  )" || {
    status=$?
    case "$status" in
    1 | 130) exit 0 ;;
    *) exit "$status" ;;
    esac
  }
  [ -n "$choice" ] || exit 0
  selected="${choice%%$'\t'*}"
  exec "$0" switch "$selected"
fi

case "$1" in
-h | --help)
  (($# == 1)) || fail 'unexpected arguments after --help'
  usage
  ;;
list)
  if (($# == 1)); then
    jq -r '.themes[].name' "$manifest"
  elif (($# == 2)) && [ "$2" = --json ]; then
    cat "$manifest"
  else
    fail 'expected: list [--json]'
  fi
  ;;
preview)
  (($# == 2)) || fail 'expected: preview NAME'
  validate_theme "$2"
  jq -r --arg name "$2" '
    .themes[] | select(.name == $name) |
    "Theme: \(.label)\nMode: \(.polarity)\n\n" +
    (if .preview then
      "Background: \(.preview.background)\nSurface: \(.preview.surface)\nText: \(.preview.text)\n\nPalette: \(.preview.swatches | join("  "))"
    else "Uses theme-provided palette" end)
  ' "$manifest"
  ;;
current)
  (($# == 1)) || fail 'expected: current'
  [ -n "$configuredTheme" ] || fail 'current theme unavailable: no installed configuration found'
  printf '%s\n' "$configuredTheme"
  ;;
status)
  [[ $# -eq 1 || ($# -eq 2 && ${2:-} == --json) ]] || fail 'expected: status [--json]'
  phase="$(cat "$operationDir/phase" 2>/dev/null || printf idle)"
  target="$(cat "$operationDir/target" 2>/dev/null || :)"
  active=false
  if [[ "$phase" = preparing || "$phase" = building || "$phase" = authorizing || "$phase" = activating ]]; then
    if worker_active_or_pending; then
      active=true
    else
      # A launch may be between writing its phase and starting the worker.
      # A dead worker cannot hold this lock, so reconcile abandoned state.
      lockDir="${XDG_RUNTIME_DIR:-$operationDir}"
      exec 8>"$lockDir/theme-set-launch.lock"
      if flock -n 8; then
        exec 9>"$operationDir/operation.lock"
        flock -x 9
        phase="$(cat "$operationDir/phase" 2>/dev/null || :)"
        if worker_active_or_pending; then
          active=true
        elif [[ "$phase" = preparing || "$phase" = building || "$phase" = authorizing || "$phase" = activating ]]; then
          set_phase failed
          phase=failed
        fi
        flock -u 9
        flock -u 8
      else
        active=true
      fi
    fi
  fi
  previous="$(cat "$operationDir/previous" 2>/dev/null || :)"
  if [ "${2:-}" = --json ]; then
    jq -n --arg phase "$phase" --arg target "$target" --arg previous "$previous" --argjson running "$active" '{phase:$phase,target:$target,previous:$previous,running:$running}'
  else
    if [ "$active" = true ]; then
      printf '%s: %s (running)\n' "$phase" "$target"
    elif [ -n "$target" ]; then
      printf '%s: %s\n' "$phase" "$target"
    else
      printf '%s\n' "$phase"
    fi
  fi
  ;;
logs)
  [[ $# -eq 1 || ($# -eq 2 && ${2:-} == --all) ]] || fail 'expected: logs [--all]'
  if [ -f "$operationDir/output.log" ]; then
    if [ "${2:-}" = --all ]; then
      cat "$operationDir/output.log"
    else
      tail -n 96 "$operationDir/output.log" | cut -c1-320
    fi
  fi
  ;;
cancel)
  (($# == 1)) || fail 'expected: cancel'
  mkdir -p "$operationDir"
  lockDir="${XDG_RUNTIME_DIR:-$operationDir}"
  exec 8>"$lockDir/theme-set-launch.lock"
  flock -x 8
  exec 9>"$operationDir/operation.lock"
  flock -x 9
  phase="$(cat "$operationDir/phase" 2>/dev/null || :)"
  if [ "$phase" != building ] && [ "$phase" != preparing ]; then
    flock -u 9
    printf 'Cancellation is only safe before authorization/activation.\n' >&2
    exit 1
  fi
  set_phase cancelled
  flock -u 9
  stop_worker || true
  flock -u 8
  ;;
switch)
  (($# >= 2 && $# <= 3)) || fail 'expected: switch NAME [--detach]'
  selected="$2"
  case "${3:-}" in
  '' | --detach | --worker) ;;
  *) fail 'expected: switch NAME [--detach]' ;;
  esac
  validate_host
  validate_theme "$selected"
  if [ -n "$expectedUser" ] && [ "$(id -un)" != "$expectedUser" ]; then
    fail "theme chooser is configured for user $expectedUser"
  fi
  if [ "${3:-}" != --worker ]; then
    # Serialize launches before their background services become visible.
    mkdir -p "$operationDir"
    chmod 700 "$operationDir"
    lockDir="${XDG_RUNTIME_DIR:-$operationDir}"
    exec 8>"$lockDir/theme-set-launch.lock"
    if ! flock -n 8; then
      printf 'A theme activation is already running.\n' >&2
      exit 1
    fi
    exec 9>"$operationDir/operation.lock"
    flock -x 9
    phase="$(cat "$operationDir/phase" 2>/dev/null || :)"
    if worker_active_or_pending; then
      flock -u 9
      printf 'A theme activation is already running.\n' >&2
      exit 1
    fi
    printf '%s\n' "$selected" >"$operationDir/target"
    : >"$operationDir/output.log"
    date +%s >"$operationDir/launched-at"
    chmod 600 "$operationDir/output.log" "$operationDir/target" "$operationDir/launched-at"
    set_phase preparing
    flock -u 9
    if [ "$os" = darwin ]; then
      # launchd retains completed labels; discard only an inactive old job.
      launchctl remove "$operationLabel" >/dev/null 2>&1 || true
      if ! launchctl submit -l "$operationLabel" -o "$operationDir/output.log" -e "$operationDir/output.log" -- "$(command -v env)" "PATH=$PATH" "$0" switch "$selected" --worker; then
        set_phase failed
        exit 1
      fi
    elif ! systemd-run --user --quiet --collect --service-type=exec --unit="$operationLabel" --description="Activate theme $selected" -- "$0" switch "$selected" --worker; then
      flock -x 9
      if [ "$(cat "$operationDir/phase" 2>/dev/null || :)" != cancelled ]; then set_phase failed; fi
      flock -u 9
      exit 1
    fi
    flock -u 8
    if [ "${3:-}" != --detach ]; then wait_for_operation; fi
    exit 0
  fi
  exec >>"$operationDir/output.log" 2>&1
  exec 7>"$operationDir/worker.lock"
  flock -x 7
  trap finish_operation EXIT
  exec 9>"$operationDir/operation.lock"
  flock -x 9
  if [ "$(cat "$operationDir/phase" 2>/dev/null || :)" != preparing ] ||
    [ "$(cat "$operationDir/target" 2>/dev/null || :)" != "$selected" ]; then
    flock -u 9
    exit 130
  fi
  set_phase building
  flock -u 9
  printf 'Building %s...\n' "$selected"
  nh "$os" build "$themeFlakeRef" --hostname "$configurationName-$selected" --diff never 7>&-
  flock -x 9
  if [ "$(cat "$operationDir/phase" 2>/dev/null || :)" = cancelled ]; then
    flock -u 9
    exit 130
  fi
  set_phase authorizing
  flock -u 9
  printf 'Requesting permission to activate %s...\n' "$selected"
  set_phase activating
  nh "$os" switch "$themeFlakeRef" --hostname "$configurationName-$selected" --diff never 7>&-
  if [ "$configuredTheme" != "$selected" ]; then
    printf '%s\n' "$configuredTheme" >"$operationDir/previous"
  fi
  printf 'Activated %s.\n' "$selected"
  ;;
*)
  usage >&2
  exit 2
  ;;
esac
