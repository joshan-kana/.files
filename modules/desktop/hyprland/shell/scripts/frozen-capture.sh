#!/usr/bin/env bash
set -o pipefail
mode="${1:-}"
private_dir="${XDG_RUNTIME_DIR:?}"
ensure_snapshot() {
  [[ $1 == "$private_dir"/desktop-shell-capture-*.png ]] && [ -f "$1" ] && [ ! -L "$1" ]
}
case "$mode" in
snapshot)
  { [ "$#" -eq 2 ] || [ "$#" -eq 3 ]; } && [ -n "$2" ] || exit 2
  args=()
  cursor="${3:-}"
  if [ -z "$cursor" ]; then
    case "$(capture_default cursor)" in true) cursor=cursor ;; false) cursor=no-cursor ;; *) exit 2 ;; esac
  fi
  case "$cursor" in cursor) args+=(-c) ;; no-cursor) ;; *) exit 2 ;; esac
  umask 077
  snapshot="$(mktemp "$private_dir/desktop-shell-capture-XXXXXXXX.png")"
  if grim "${args[@]}" -o "$2" "$snapshot"; then printf '%s\n' "$snapshot"; else
    rm -f -- "$snapshot"
    exit 1
  fi
  ;;
clear)
  [ "$#" -eq 2 ] && ensure_snapshot "$2" || exit 2
  rm -f -- "$2"
  ;;
copy | save | annotate | ocr)
  { [ "$#" -eq 6 ] || [ "$#" -eq 8 ]; } && ensure_snapshot "$2" || exit 2
  if [ "$#" -eq 8 ]; then
    format="$7"
    quality="$8"
  else
    format="$(capture_default imageFormat)" || exit 2
    quality="$(capture_default jpegQuality)" || exit 2
  fi
  capture_validate imageFormat "$format" jpegQuality "$quality" || exit 2
  # The markup pipeline and clipboard require lossless source pixels.
  if [ "$mode" != save ]; then format=png; fi
  for number in "$3" "$4" "$5" "$6"; do [[ $number =~ ^[0-9]+$ ]] || exit 2; done
  x="$3"
  y="$4"
  w="$5"
  h="$6"
  [ "$w" -gt 0 ] && [ "$h" -gt 0 ] || exit 2
  read -r full_width full_height < <(magick identify -format '%w %h\n' "$2")
  [ "$((x + w))" -le "$full_width" ] && [ "$((y + h))" -le "$full_height" ] || exit 2
  # Preserve the frozen frame on export failure so Enter can retry.
  geometry="${w}x${h}+${x}+${y}"
  if [ "$mode" = ocr ]; then
    text="$(magick "$2" -crop "$geometry" +repage png:- | tesseract stdin stdout -l eng 2>/dev/null)" || exit 1
    [ -n "$(printf '%s' "$text" | tr -d '[:space:]')" ] || exit 1
    printf '%s' "$text" | wl-copy --type text/plain || exit 1
    notify-send --app-name='Desktop Captures' 'Text copied' 'Recognised text is on your clipboard' || true
    rm -f -- "$2"
    exit 0
  fi
  umask 077
  if [ "$mode" = copy ]; then
    magick "$2" -crop "$geometry" +repage -strip png:- | wl-copy --type image/png || exit 1
    notify-send --app-name='Desktop Captures' 'Screenshot copied' 'Image is on your clipboard' || true
    rm -f -- "$2"
    exit 0
  fi
  dest="$(desktop-shell-capture-locations get screenshots)" || exit 1
  mkdir -p -- "$dest"
  output="$dest/Screenshot-$(date +%Y%m%d-%H%M%S)-$$.$format"
  options=()
  if [ "$format" = jpg ]; then options+=(-quality "$quality"); fi
  magick "$2" -crop "$geometry" +repage -strip "${options[@]}" "$output"
  systemd-run --user --quiet --collect -- desktop-shell-capture-notify screenshot "$output" || true
  if [ "$mode" = annotate ]; then
    desktop-shell-markup "$output"
  fi
  printf '%s\n' "$output"
  # Keep the source available for retry if either export fails.
  rm -f -- "$2"
  ;;
*) exit 2 ;;
esac
