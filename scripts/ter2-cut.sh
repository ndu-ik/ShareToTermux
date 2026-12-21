#!/data/data/com.termux/files/usr/bin/bash
# =============================================================================
# ter2-cut.sh — download only part of a YouTube video, as video or audio.
#
#   ./ter2-cut.sh                                  interactive: asks everything
#   ./ter2-cut.sh --app audio|video URL START [END]   no prompts (queue worker)
#
# Times: 90 (seconds), 1:30, 1:02:30. Empty END = to the end.
# Video uses the resolution from ytq.conf (or YTQ_RES in app mode).
# Saved to ~/storage/shared/Videos or ~/storage/shared/Audio.
# No archive, no mapping file, no MKV conversion.
# =============================================================================
set -u

VIDEO_DIR="$HOME/storage/shared/Videos"
AUDIO_DIR="$HOME/storage/shared/Audio"
CONFIG_FILE="$HOME/.yt-dlp-helper/ytq.conf"
LOG_DIR="$HOME/.yt-dlp-helper/queue/logs"
COOKIES_FILE="${YTD_COOKIES:-$HOME/.config/yt-dlp/cookie.txt}"
FRAG_CONCURRENCY="${YTD_FRAG_CONCURRENCY:-9}"

command -v yt-dlp >/dev/null 2>&1 || { echo "yt-dlp not found. Install with: pkg install yt-dlp" >&2; exit 1; }
command -v ffmpeg >/dev/null 2>&1 || { echo "ffmpeg not found. Install with: pkg install ffmpeg" >&2; exit 1; }

JS_ARGS=()
if command -v node >/dev/null 2>&1 && yt-dlp --help 2>/dev/null | grep -q -- '--js-runtimes'; then
    JS_ARGS=(--js-runtimes node)
fi
COOKIE_ARGS=()
if [[ "${YTD_NO_COOKIES:-0}" != "1" && -f "$COOKIES_FILE" ]]; then
    COOKIE_ARGS=(--cookies "$COOKIES_FILE")
fi

DEFAULT_RES=480
if [[ -f "$CONFIG_FILE" ]]; then
    conf_res="$(grep -E '^RESOLUTION=' "$CONFIG_FILE" | tail -n 1 | cut -d= -f2 | tr -d '[:space:]')"
    [[ -n "$conf_res" ]] && DEFAULT_RES="$conf_res"
fi

MKV_ON=0
grep -qE '^MKV=1' "$CONFIG_FILE" 2>/dev/null && MKV_ON=1
MERGE_FMT=mp4
(( MKV_ON )) && MERGE_FMT=mkv

# Snap any number to the nearest standard resolution (ties go higher).
snap_resolution() {
    local input="$1" std best=144 mindiff=99999 d
    input="$(printf '%s' "$input" | tr 'A-Z' 'a-z' | sed 's/p$//')"
    case "$input" in 2k) input=1440 ;; 4k) input=2160 ;; esac
    [[ "$input" =~ ^[0-9]+$ ]] || return 1
    for std in 144 240 360 480 720 1080 1440 2160; do
        d=$((std - input)); (( d < 0 )) && d=$((-d))
        if (( d < mindiff || (d == mindiff && std > best) )); then mindiff=$d; best=$std; fi
    done
    echo "$best"
}

# "90", "1:30" or "1:02:30" -> seconds. Returns 1 if invalid.
to_seconds() {
    local t="$1" total=0 part
    [[ "$t" =~ ^[0-9]+(:[0-9]{1,2}){0,2}$ ]] || return 1
    IFS=: read -ra parts <<< "$t"
    for part in "${parts[@]}"; do total=$((total * 60 + 10#$part)); done
    echo "$total"
}

# ---- input: arguments (app) or prompts (terminal) -----------------------------
if [[ "${1:-}" == --app ]]; then
    MODE="${2:-}"; URL="${3:-}"; START="${4:-}"; END="${5:-}"
    RAW_RES="${YTQ_RES:-$DEFAULT_RES}"
    [[ "$MODE" == audio || "$MODE" == video ]] || { echo "Mode must be audio or video." >&2; exit 1; }
    [[ -n "$URL" && -n "$START" ]] || { echo "Usage: ter2-cut.sh --app audio|video URL START [END]" >&2; exit 1; }
else
    echo "Termux YouTube Cut Downloader"
    echo
    while true; do
        read -r -p "Audio or video? [audio/video] (default video): " MODE || exit 1
        MODE="$(printf '%s' "$MODE" | xargs | tr 'A-Z' 'a-z')"
        case "$MODE" in ""|video|v) MODE=video; break ;; audio|a) MODE=audio; break ;; esac
        echo "Type audio or video."
    done
    while true; do
        read -r -p "Paste YouTube URL (or 'q' to quit): " URL || exit 1
        URL="$(printf '%s' "$URL" | xargs)"
        [[ "$URL" == q || "$URL" == Q ]] && { echo "Bye."; exit 0; }
        [[ -n "$URL" && "$URL" =~ ^https?://.*(youtube\.com|youtu\.be) ]] && break
        [[ -n "$URL" ]] && echo "Not a YouTube URL."
    done
    if [[ "$MODE" == video ]]; then
        while true; do
            read -r -p "Resolution [144/240/360/480/720/1080/2k/4k] (default $DEFAULT_RES): " RAW_RES || exit 1
            RAW_RES="$(printf '%s' "${RAW_RES:-}" | xargs)"
            [[ -z "$RAW_RES" ]] && RAW_RES="$DEFAULT_RES"
            snap_resolution "$RAW_RES" >/dev/null && break
            echo "Invalid resolution: $RAW_RES"
        done
    fi
    while true; do
        read -r -p "Start time (e.g. 1:30 or 1:02:30): " START || exit 1
        START="$(printf '%s' "$START" | xargs)"
        to_seconds "$START" >/dev/null && break
        echo "Use 90, 1:30 or 1:02:30."
    done
    while true; do
        read -r -p "End time (e.g. 2:45, empty = to the end): " END || exit 1
        END="$(printf '%s' "$END" | xargs)"
        [[ -z "$END" ]] && break
        if to_seconds "$END" >/dev/null; then break; fi
        echo "Use 90, 2:45 or 1:02:30."
    done
fi

# ---- validate ----------------------------------------------------------------
RES=""
if [[ "$MODE" == video ]]; then
    RES="$(snap_resolution "$RAW_RES")" || { echo "Invalid resolution: $RAW_RES" >&2; exit 1; }
fi
START_S="$(to_seconds "$START")" || { echo "Bad start time: $START" >&2; exit 1; }
if [[ -n "$END" ]]; then
    END_S="$(to_seconds "$END")" || { echo "Bad end time: $END" >&2; exit 1; }
    (( END_S > START_S )) || { echo "End must be after the start." >&2; exit 1; }
fi

# ---- download ---------------------------------------------------------------
LABEL="$(printf '%s-%s' "$START" "${END:-end}" | tr ':' '.')"
SECTION="*${START}-${END:-inf}"
PATHFILE="$(mktemp)"

CMD=(yt-dlp)
(( ${#JS_ARGS[@]} ))     && CMD+=("${JS_ARGS[@]}")
(( ${#COOKIE_ARGS[@]} )) && CMD+=("${COOKIE_ARGS[@]}")
CMD+=(--quiet --progress -N "$FRAG_CONCURRENCY" --add-metadata --geo-bypass --no-playlist
      --no-mtime --force-keyframes-at-cuts --download-sections "$SECTION"
      --print-to-file "after_move:%(filepath)s" "$PATHFILE")

if [[ "$MODE" == audio ]]; then
    OUT_DIR="$AUDIO_DIR"
    TEMPLATE="%(title)s [%(id)s] [${LABEL}].%(ext)s"
    CMD+=(-x --audio-format mp3 --audio-quality 0 -f "ba[language^=en]/ba/best" -S "proto,+size")
else
    OUT_DIR="$VIDEO_DIR"
    TEMPLATE="%(title)s [%(id)s] [${LABEL}] ${RES}p.%(ext)s"
    CMD+=(--format "bv[height<=${RES}]+ba[language^=en]/bv[height<=${RES}]+ba/best" -S "height,proto,+size" --merge-output-format "$MERGE_FMT")
fi
mkdir -p "$OUT_DIR" 2>/dev/null || { echo "Cannot create $OUT_DIR. Run 'termux-setup-storage' once." >&2; rm -f -- "$PATHFILE"; exit 1; }
CMD+=(--path "$OUT_DIR" --output "$TEMPLATE" "$URL")

echo "Downloading ${MODE} from ${START} to ${END:-end}${RES:+ at ${RES}p}"
"${CMD[@]}"
RC=$?

FINAL="$(head -n 1 "$PATHFILE" 2>/dev/null)"
rm -f -- "$PATHFILE"

# The worker shows this file name in its notification.
if (( RC == 0 )) && [[ -n "${YTQ_KEY:-}" && -n "$FINAL" ]]; then
    basename "$FINAL" > "$LOG_DIR/$YTQ_KEY.name" 2>/dev/null
fi

echo
if (( RC == 0 )); then
    echo "Done: ${FINAL:-$OUT_DIR}"
else
    echo "Download failed (yt-dlp exit code $RC)." >&2
    echo "  'Sign in to confirm'         -> export cookie.txt to $COOKIES_FILE" >&2
    echo "  HTTP 429                     -> YouTube rate limit; the queue retries automatically" >&2
    echo "  'Requested format not avail' -> try a different resolution" >&2
fi
exit $RC
