#!/usr/bin/env bash
screenshot_dir="$(desktop-shell-capture-locations get screenshots)" || exit 1
recording_dir="$(desktop-shell-capture-locations get recordings)" || exit 1
action="${1:-}"
recordings="$recording_dir"
preview_dir="${XDG_RUNTIME_DIR:?}/desktop-shell-recordings-preview"
case "$action" in
list)
  umask 077
  metadata_dir="${XDG_RUNTIME_DIR:?}/desktop-shell-recordings-metadata"
  [ ! -L "$metadata_dir" ] || exit 2
  mkdir -p -- "$metadata_dir"
  chmod 700 -- "$metadata_dir"
  {
    if [ -d "$recordings" ]; then
      while IFS=$'\t' read -r modified name size; do
        [[ $name =~ ^Recording-[0-9]{8}-[0-9]{6}-[0-9]+\.(mp4|mkv|gif)$ ]] || continue
        path="$recordings/$name"
        [ -f "$path" ] && [ ! -L "$path" ] || continue
        key="$(printf '%s|%s|%s' "$name" "$modified" "$size" | sha256sum | cut -d' ' -f1)"
        metadata="$metadata_dir/$key"
        if [ ! -s "$metadata" ]; then
          duration="$(ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$path" || true)"
          [[ $duration =~ ^[0-9]+(\.[0-9]+)?$ ]] || duration=0
          tmp="$(mktemp "$metadata_dir/.duration-XXXXXXXX")"
          printf '%s\n' "$duration" >"$tmp"
          mv -- "$tmp" "$metadata"
        fi
        read -r duration <"$metadata"
        printf '%s\t%s\t%s\t%s\n' "$modified" "$name" "$size" "$duration"
      done < <(find "$recordings" -maxdepth 1 -type f -regextype posix-extended \
        -regex '.*/Recording-[0-9]{8}-[0-9]{6}-[0-9]+\.(mp4|mkv|gif)' -printf '%T@\t%f\t%s\n')
    fi
    screenshots="$screenshot_dir"
    if [ -d "$screenshots" ]; then
      while IFS=$'\t' read -r modified name size; do
        [[ $name =~ ^Screenshot-[0-9]{8}-[0-9]{6}-[0-9]+\.(png|jpg)$ ]] || continue
        printf '%s\t%s\t%s\t0\n' "$modified" "$name" "$size"
      done < <(find "$screenshots" -maxdepth 1 -type f -regextype posix-extended \
        -regex '.*/Screenshot-[0-9]{8}-[0-9]{6}-[0-9]+\.(png|jpg)' -printf '%T@\t%f\t%s\n')
    fi
  } | sort -rn | sed -n '1,100p'
  ;;
clear-preview)
  [ ! -L "$preview_dir" ] || exit 2
  rm -rf -- "$preview_dir"
  ;;
export)
  [ "$#" -eq 8 ] || exit 2
  name="$2" format="$3" codec="$4" fps="$5" bitrate="$6" quality="$7" audio="$8"
  [[ $name =~ ^Recording-[0-9]{8}-[0-9]{6}-[0-9]+\.(mp4|mkv|gif)$ ]] || exit 2
  [[ $format == mp4 || $format == mkv || $format == gif ]] || exit 2
  [[ $codec == libx264 || $codec == libx265 ]] || exit 2
  [[ $fps =~ ^[0-9]{1,3}$ ]] && [ "$fps" -le 120 ] || exit 2
  [[ $bitrate =~ ^[0-9]{1,6}$ ]] && { [ "$bitrate" -eq 0 ] || { [ "$bitrate" -ge 250 ] && [ "$bitrate" -le 80000 ]; }; } || exit 2
  [[ $quality =~ ^[0-9]{2}$ ]] && [ "$quality" -ge 18 ] && [ "$quality" -le 40 ] || exit 2
  [[ $audio == yes || $audio == no ]] || exit 2
  [ "$format" != gif ] || { [ "$audio" = no ] && { [ "$fps" -eq 0 ] || [ "$fps" -le 30 ]; }; } || exit 2
  path="$recordings/$name"
  [ -f "$path" ] && [ ! -L "$path" ] || exit 2
  umask 077
  destination="Recording-$(date +%Y%m%d-%H%M%S)-$$.$format"
  [ ! -e "$recordings/$destination" ] && [ ! -L "$recordings/$destination" ] || exit 2
  temporary="$(mktemp --suffix=".$format" "$recordings/.recording-export-XXXXXXXX")"
  trap 'rm -f -- "$temporary"' EXIT
  args=(-nostdin -hide_banner -loglevel error -y -i "$path" -map 0:v:0)
  if [ "$format" = gif ]; then
    # The palette is generated from this recording, never an external service.
    gif_fps="$fps"
    [ "$gif_fps" -ne 0 ] || gif_fps=12
    args=(-nostdin -hide_banner -loglevel error -y -i "$path" -filter_complex "[0:v:0]fps=$gif_fps,scale=w='min(960,iw)':h='min(960,ih)':force_original_aspect_ratio=decrease:force_divisible_by=2:flags=lanczos,split[a][b];[a]palettegen=max_colors=256[p];[b][p]paletteuse=dither=bayer[out]" -map '[out]' -an -f gif)
  else
    args+=(-c:v "$codec" -pix_fmt yuv420p -preset medium)
    if [ "$bitrate" -gt 0 ]; then args+=(-b:v "${bitrate}k"); else args+=(-crf "$quality"); fi
    if [ "$fps" -gt 0 ]; then args+=(-r "$fps"); fi
    if [ "$audio" = yes ]; then args+=(-map '0:a?' -c:a aac -b:a 160k); else args+=(-an); fi
    if [ "$format" = mp4 ]; then args+=(-movflags +faststart); fi
  fi
  ffmpeg "${args[@]}" "$temporary" || exit 1
  [ -s "$temporary" ] || exit 1
  mv -n -- "$temporary" "$recordings/$destination"
  [ -f "$recordings/$destination" ] && [ ! -L "$recordings/$destination" ] || exit 1
  trap - EXIT
  printf '%s\n' "$destination"
  ;;
preview | open | reveal | edit | copy | trash | ocr | qr)
  [ "$#" -eq 2 ] || exit 2
  name="$2"
  if [[ $name =~ ^Recording-[0-9]{8}-[0-9]{6}-[0-9]+\.(mp4|mkv|gif)$ ]]; then
    path="$recordings/$name"
    kind=recording
  elif [[ $name =~ ^Screenshot-[0-9]{8}-[0-9]{6}-[0-9]+\.(png|jpg)$ ]]; then
    path="$screenshot_dir/$name"
    kind=image
  else
    exit 2
  fi
  [ -f "$path" ] && [ ! -L "$path" ] || exit 2
  if [ "$action" = open ]; then
    exec xdg-open "$path"
  elif [ "$action" = reveal ]; then
    exec xdg-open "${path%/*}"
  elif [ "$action" = edit ]; then
    if [ "$kind" = image ]; then exec desktop-shell-markup "$path"; fi
    if [[ $name == *.gif ]]; then exec xdg-open "$path"; fi
    exec losslesscut --disable-networking "$path"
  elif [ "$action" = copy ]; then
    [ "$kind" = image ] || exit 2
    mime=image/png
    if [[ $name == *.jpg ]]; then mime=image/jpeg; fi
    exec wl-copy --type "$mime" <"$path"
  elif [ "$action" = trash ]; then
    exec gio trash "$path"
  elif [ "$action" = ocr ] || [ "$action" = qr ]; then
    # Recognise text only when requested from a saved image or the video
    # preview frame. Any other video frame can be captured normally.
    if [ "$kind" = recording ]; then
      umask 077
      frame="$(mktemp "$XDG_RUNTIME_DIR/desktop-ocr-XXXXXXXX.png")"
      trap 'rm -f -- "$frame"' EXIT
      ffmpeg -hide_banner -loglevel error -ss 0.2 -i "$path" -frames:v 1 -y "$frame"
      path="$frame"
    fi
    if [ "$action" = qr ]; then
      code="$(zbarimg --quiet --raw --set disable --set qrcode.enable "$path" 2>/dev/null)" || {
        printf '%s\n' 'QR decoding failed' >&2
        exit 1
      }
      [ -n "$code" ] || {
        printf '%s\n' 'No QR code found' >&2
        exit 1
      }
      jq -n --arg text "$code" '{text:$text,width:1,height:1,tsv:""}'
      exit 0
    fi
    text="$(tesseract "$path" stdout -l eng 2>/dev/null)" || {
      printf '%s\n' "Text recognition failed" >&2
      exit 1
    }
    [ -n "$(printf '%s' "$text" | tr -d '[:space:]')" ] || {
      printf '%s\n' "No readable text in this capture" >&2
      exit 1
    }
    dimensions="$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0:s=x "$path")"
    [[ $dimensions =~ ^([0-9]+)x([0-9]+)$ ]] || exit 1
    width="${BASH_REMATCH[1]}"
    height="${BASH_REMATCH[2]}"
    # Keep word locations in the original image coordinates. The viewer
    # scales their highlight rectangles alongside the existing preview.
    tesseract "$path" stdout -l eng tsv 2>/dev/null |
      jq -Rs --arg text "$text" --argjson width "$width" --argjson height "$height" \
        '{text: $text, width: $width, height: $height, tsv: .}'
    exit 0
  fi
  if [ "$kind" = image ]; then
    printf '%s\n' "$path"
    exit 0
  fi
  [ ! -L "$preview_dir" ] || exit 2
  umask 077
  mkdir -p -- "$preview_dir"
  chmod 700 -- "$preview_dir"
  find "$preview_dir" -maxdepth 1 -type f -name 'recording-*.png' -delete
  output="$(mktemp "$preview_dir/recording-XXXXXXXX.png")"
  trap 'rm -f -- "$output"' EXIT
  ffmpeg -hide_banner -loglevel error -ss 0.2 -i "$path" \
    -vf 'scale=510:300:force_original_aspect_ratio=decrease' \
    -frames:v 1 -y "$output" >/dev/null
  printf '%s\n' "$output"
  trap - EXIT
  ;;
*) exit 2 ;;
esac
