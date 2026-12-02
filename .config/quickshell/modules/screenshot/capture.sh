#!/usr/bin/env bash
# Screenshot / screen-recording backend for the screenshot toolbar
# (ScreenshotService runs it; it's also usable by hand).
#
#   capture.sh shot   <region|window|active|screen|all> [opts]
#   capture.sh shot   geom --geom "X,Y WxH" [--frozen IMG --crop WxH+X+Y] [opts]
#   capture.sh record <region|window|active|screen> [opts]
#   capture.sh stop                    stop the running recording
#   capture.sh status                  "<pid> <start-epoch>" if recording
#   capture.sh pick | qr | ocr         colour picker / QR scan / text grab
#   capture.sh tools                   which optional tools are installed
#
# opts: --delay N  --no-clip  --no-save  --cursor  --no-freeze  --annotate
#       --audio none|desktop|mic  --format mp4|gif
set -uo pipefail

APP="Screenshot"
SHOT_DIR="${SHOT_DIR:-$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Pictures")/Screenshots}"
REC_DIR="${REC_DIR:-$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")/Recordings}"
RUN_DIR="${XDG_RUNTIME_DIR:-/tmp}"
PIDFILE="$RUN_DIR/qs-screenrec.pid"
STAMP="$(date +%Y-%m-%d_%H-%M-%S)"

have() { command -v "$1" >/dev/null 2>&1; }
# "<dir>/<name>_<stamp>.<ext>", with _2, _3… if taken (same-second captures).
unique() {
    local f="$1/$2_$STAMP.$3" n=2
    while [ -e "$f" ]; do f="$1/$2_${STAMP}_$n.$3"; n=$((n + 1)); done
    echo "$f"
}
notify() { notify-send -a "$APP" "$@" 2>/dev/null || true; }
shell() { qs ipc call screenshot "$@" >/dev/null 2>&1 || true; }

recorder() {
    for r in wf-recorder wl-screenrec gpu-screen-recorder; do
        have "$r" && { echo "$r"; return; }
    done
}
annotator() {
    for a in satty swappy; do have "$a" && { echo "$a"; return; }; done
}

# ── options ─────────────────────────────────────────────────────────────
DELAY=0 CLIP=1 SAVE=1 CURSOR=0 FREEZE=1 ANNOTATE=0 AUDIO=none FORMAT=mp4
GEOM="" FROZEN="" CROP=""
parse_opts() {
    while [ $# -gt 0 ]; do
        case "$1" in
            --delay)     DELAY="${2:-0}"; shift ;;
            --no-clip)   CLIP=0 ;;
            --no-save)   SAVE=0 ;;
            --cursor)    CURSOR=1 ;;
            --no-freeze) FREEZE=0 ;;
            --annotate)  ANNOTATE=1 ;;
            --audio)     AUDIO="${2:-none}"; shift ;;
            --format)    FORMAT="${2:-mp4}"; shift ;;
            --geom)      GEOM="${2:-}"; shift ;;
            --frozen)    FROZEN="${2:-}"; shift ;;
            --crop)      CROP="${2:-}"; shift ;;
        esac
        shift
    done
}

# ── geometry selection ─────────────────────────────────────────────────
FREEZE_PID=""
freeze_on()  { [ "$FREEZE" = 1 ] && have hyprpicker && { hyprpicker -r -z >/dev/null 2>&1 & FREEZE_PID=$!; sleep 0.15; }; }
freeze_off() { [ -n "$FREEZE_PID" ] && kill "$FREEZE_PID" 2>/dev/null; FREEZE_PID=""; }
trap 'freeze_off; [ -n "$FROZEN" ] && rm -f "$FROZEN"' EXIT

slurp_style=(-b '#00000066' -c '#7AA2F7ff' -s '#7AA2F722' -w 2)

# Windows on every monitor's visible workspace, as slurp boxes.
window_boxes() {
    local ws
    ws=$(hyprctl monitors -j | jq -c '[.[].activeWorkspace.id] + [.[].specialWorkspace.id]')
    hyprctl clients -j | jq -r --argjson ws "$ws" '
        .[] | select(.mapped and (.hidden | not))
            | select(.workspace.id as $w | $ws | index($w))
            | "\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1]) \(.title)"'
}
focused_output() { hyprctl monitors -j | jq -r '.[] | select(.focused) | .name'; }
output_geom() {
    hyprctl monitors -j | jq -r '.[] | select(.focused)
        | "\(.x),\(.y) \((.width / .scale) | floor)x\((.height / .scale) | floor)"'
}

# Echoes a grim/slurp geometry ("" = whole layout); fails if cancelled.
select_geom() {
    case "$1" in
        region) slurp "${slurp_style[@]}" -d ;;
        window) window_boxes | slurp "${slurp_style[@]}" -r ;;
        screen) output_geom ;;
        active) hyprctl activewindow -j | jq -r 'select(.at) | "\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"' ;;
        all)    echo "" ;;
        geom)   [ -n "$GEOM" ] && echo "$GEOM" ;;
        *)      return 1 ;;
    esac
}

# ── screenshot ─────────────────────────────────────────────────────────
do_shot() {
    local mode="$1"; shift; parse_opts "$@"
    local geom tmp file
    # Area already chosen on the toolbar overlay (it did its own freezing).
    [ "$mode" = geom ] && FREEZE=0
    freeze_on
    geom=$(select_geom "$mode") || { freeze_off; exit 0; }
    [ "$mode" != all ] && [ -z "$geom" ] && { freeze_off; exit 0; }
    [ "$DELAY" -gt 0 ] 2>/dev/null && { freeze_off; sleep "$DELAY"; }

    tmp=$(mktemp --suffix=.png)
    local args=()
    [ "$CURSOR" = 1 ] && args+=(-c)
    [ -n "$geom" ] && args+=(-g "$geom")
    # Frozen frame from the overlay: crop it instead of grabbing again.
    if [ -n "$FROZEN" ] && [ -f "$FROZEN" ] && [ -n "$CROP" ] && have magick \
         && magick "$FROZEN" -crop "$CROP" +repage "$tmp" 2>/dev/null; then
        :
    elif ! grim "${args[@]}" "$tmp"; then
        freeze_off; rm -f "$tmp"; notify -u critical "Screenshot failed"; exit 1
    fi
    freeze_off

    if [ "$ANNOTATE" = 1 ] && a=$(annotator) && [ -n "$a" ]; then
        if [ "$a" = satty ]; then
            satty --filename "$tmp" --output-filename "$tmp" --early-exit --copy-command wl-copy
        else
            swappy -f "$tmp" -o "$tmp"
        fi
    fi

    file="$tmp"
    if [ "$SAVE" = 1 ]; then
        mkdir -p "$SHOT_DIR"
        file=$(unique "$SHOT_DIR" Screenshot png)
        mv "$tmp" "$file"
    fi
    [ "$CLIP" = 1 ] && wl-copy --type image/png < "$file"

    local body="Copied to clipboard"
    [ "$SAVE" = 1 ] && body="Saved to ${file/#$HOME/\~}"
    [ "$SAVE" = 1 ] && [ "$CLIP" = 1 ] && body="$body · copied"
    shell lastShot "$file"
    if [ "$SAVE" = 1 ]; then
        ( act=$(notify -i "$file" --action=open=Open --action=folder="Show in folder" \
                    "Screenshot taken" "$body")
          case "$act" in
              open)   xdg-open "$file" ;;
              folder) xdg-open "$SHOT_DIR" ;;
          esac ) >/dev/null 2>&1 &
    else
        notify -i "$file" "Screenshot taken" "$body"
        ( sleep 30; rm -f "$tmp" ) >/dev/null 2>&1 &
    fi
}

# ── recording ──────────────────────────────────────────────────────────
rec_status() {
    [ -f "$PIDFILE" ] || return 1
    read -r pid start < "$PIDFILE"
    if kill -0 "$pid" 2>/dev/null; then echo "$pid $start"; return 0; fi
    rm -f "$PIDFILE"; return 1
}

do_record() {
    local mode="$1"; shift; parse_opts "$@"
    if rec_status >/dev/null; then do_stop; exit 0; fi

    local rec; rec=$(recorder)
    if [ -z "$rec" ]; then
        notify -u critical "No screen recorder installed" "Install one with: sudo pacman -S wf-recorder"
        shell recStopped; exit 1
    fi

    FREEZE=0
    local geom
    geom=$(select_geom "$mode") || { shell recStopped; exit 0; }
    [ -z "$geom" ] && { shell recStopped; exit 0; }
    [ "$DELAY" -gt 0 ] 2>/dev/null && sleep "$DELAY"

    mkdir -p "$REC_DIR"
    local out; out=$(unique "$REC_DIR" Recording mp4)
    [ "$FORMAT" = gif ] && out=$(mktemp --suffix=.mp4)

    local src=""
    case "$AUDIO" in
        desktop) src="$(pactl get-default-sink 2>/dev/null).monitor" ;;
        mic)     src="$(pactl get-default-source 2>/dev/null)" ;;
    esac
    [ "$FORMAT" = gif ] && src=""

    local args=()
    case "$rec" in
        wf-recorder)
            args=(-y -g "$geom" -f "$out")
            [ -n "$src" ] && args+=("--audio=$src")
            ;;
        wl-screenrec)
            args=(-g "$geom" -f "$out")
            [ -n "$src" ] && args+=(--audio --audio-device "$src")
            ;;
        gpu-screen-recorder)
            local w h x y
            read -r xy wh <<< "$geom"; IFS=, read -r x y <<< "$xy"; IFS=x read -r w h <<< "$wh"
            args=(-w region -region "${w}x${h}+${x}+${y}" -f 60 -o "$out")
            [ "$CURSOR" = 0 ] && args+=(-cursor no)
            [ "$AUDIO" = desktop ] && args+=(-a default_output)
            [ "$AUDIO" = mic ]     && args+=(-a default_input)
            ;;
    esac

    "$rec" "${args[@]}" >/dev/null 2>&1 &
    local pid=$! start; start=$(date +%s)
    echo "$pid $start" > "$PIDFILE"
    shell recStarted "$start"

    wait "$pid"
    rm -f "$PIDFILE"
    shell recStopped

    if [ ! -s "$out" ]; then
        notify -u critical "Recording failed" "$rec produced no file"; rm -f "$out"; exit 1
    fi

    local final="$out"
    if [ "$FORMAT" = gif ]; then
        final=$(unique "$REC_DIR" Recording gif)
        notify "Converting to GIF…"
        ffmpeg -loglevel error -y -i "$out" -vf \
            "fps=15,scale='min(960,iw)':-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4" \
            "$final" && rm -f "$out"
    fi

    ( act=$(notify --action=open=Play --action=folder="Show in folder" \
                "Recording saved" "${final/#$HOME/\~}")
      case "$act" in
          open)   xdg-open "$final" ;;
          folder) xdg-open "$REC_DIR" ;;
      esac ) >/dev/null 2>&1 &
}

do_stop() {
    local s; s=$(rec_status) || exit 0
    kill -INT "${s%% *}" 2>/dev/null
}

# ── extra tools ────────────────────────────────────────────────────────
do_pick() {
    local c; c=$(hyprpicker -a -f hex 2>/dev/null) || exit 0
    [ -n "$c" ] && notify "Colour copied" "$c"
}

grab_region() {  # region → png path on stdout
    local geom tmp
    FREEZE=1; freeze_on
    geom=$(slurp "${slurp_style[@]}") || { freeze_off; return 1; }
    tmp=$(mktemp --suffix=.png)
    grim -g "$geom" "$tmp"; freeze_off
    echo "$tmp"
}

do_qr() {
    have zbarimg || { notify -u critical "zbarimg not installed" "sudo pacman -S zbar"; exit 1; }
    local img txt; img=$(grab_region) || exit 0
    txt=$(zbarimg -q --raw "$img" 2>/dev/null); rm -f "$img"
    if [ -n "$txt" ]; then
        printf '%s' "$txt" | wl-copy
        notify "QR code copied" "$txt"
    else
        notify "No QR code found"
    fi
}

do_ocr() {
    have tesseract || { notify -u critical "tesseract not installed" "sudo pacman -S tesseract tesseract-data-eng"; exit 1; }
    local img txt; img=$(grab_region) || exit 0
    txt=$(tesseract "$img" - 2>/dev/null | sed -e 's/[[:space:]]*$//' -e '/^$/N;/^\n$/D'); rm -f "$img"
    if [ -n "$txt" ]; then
        printf '%s' "$txt" | wl-copy
        notify "Text copied" "$(printf '%s' "$txt" | head -c 200)"
    else
        notify "No text found"
    fi
}

do_tools() {
    printf 'recorder=%s\n' "$(recorder)"
    printf 'annotator=%s\n' "$(annotator)"
    printf 'ocr=%s\n' "$(have tesseract && echo 1)"
    printf 'qr=%s\n' "$(have zbarimg && echo 1)"
    printf 'picker=%s\n' "$(have hyprpicker && echo 1)"
    printf 'shotdir=%s\n' "$SHOT_DIR"
    printf 'recdir=%s\n' "$REC_DIR"
}

cmd="${1:-}"; shift || true
case "$cmd" in
    shot)   do_shot "${1:-region}" "${@:2}" ;;
    record) do_record "${1:-region}" "${@:2}" ;;
    stop)   do_stop ;;
    status) rec_status ;;
    pick)   do_pick ;;
    qr)     do_qr ;;
    ocr)    do_ocr ;;
    tools)  do_tools ;;
    *)      sed -n '2,13p' "$0"; exit 1 ;;
esac
