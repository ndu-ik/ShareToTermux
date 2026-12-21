#!/data/data/com.termux/files/usr/bin/bash
# =============================================================================
# ter2.sh — YouTube video downloader for Termux (Android)
#
#   ./ter2.sh                  interactive: asks for URL and resolution
#   ./ter2.sh [--app] URL      no prompts. Resolution comes from ytq.conf, or
#                              from YTQ_RES if set. The queue worker and the
#                              video share app use this.
#   ./ter2.sh --convert-only   convert leftover MP4/WebM files to MKV
#
#   -f   force re-download (bypasses the archive)
#
# MKV=1 in ytq.conf: each download is converted to MKV (stream copy) and the
# MP4 is deleted unless YTD_CLEANUP=0. MKV=0 (default): the MP4 is kept.
#
# Exit codes: 0 done, 3 already downloaded (--app only), other = failure.
# =============================================================================

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/ytq-lib.sh"
ytq_load_config

OUTPUT_DIR="$HOME/storage/shared/Videos"
CONFIG_DIR="$HOME/.yt-dlp-helper"
ARCHIVE_FILE="$CONFIG_DIR/archive_videos_termux.txt"
MAPPING_FILE="$OUTPUT_DIR/video_mapping.txt"
COOKIES_FILE="${YTD_COOKIES:-$HOME/.config/yt-dlp/cookie.txt}"
FRAG_CONCURRENCY="${YTD_FRAG_CONCURRENCY:-9}"
DEFAULT_TEMPLATE='%(title)s [%(id)s].%(ext)s'

APP=0; FORCE=0; CONVERT_ONLY=0; URL_ARG=""
while (( $# )); do
    case "$1" in
        --app)          APP=1 ;;
        --convert-only) CONVERT_ONLY=1 ;;
        -f)             FORCE=1 ;;
        -*)             echo "Unknown option: $1" >&2; exit 1 ;;
        *)              URL_ARG="$1" ;;
    esac
    shift
done

mkdir -p "$CONFIG_DIR"
if ! mkdir -p "$OUTPUT_DIR" 2>/dev/null; then
    echo "Cannot create $OUTPUT_DIR. Run 'termux-setup-storage' once, then re-run." >&2
    exit 1
fi
touch "$ARCHIVE_FILE" "$MAPPING_FILE" 2>/dev/null || true

if command -v yt-dlp &>/dev/null; then
    YTDLP_BIN="$(command -v yt-dlp)"
else
    echo "yt-dlp not found. Install with: pkg install yt-dlp" >&2; exit 1
fi
command -v ffmpeg &>/dev/null || { echo "ffmpeg is required. Install with: pkg install ffmpeg" >&2; exit 1; }

JS_ARGS=()
if command -v node &>/dev/null && "$YTDLP_BIN" --help 2>/dev/null | grep -q -- '--js-runtimes'; then
    JS_ARGS=(--js-runtimes node)
fi
COOKIE_ARGS=()
if [[ "${YTD_NO_COOKIES:-0}" != "1" && -f "$COOKIES_FILE" ]]; then
    COOKIE_ARGS=(--cookies "$COOKIES_FILE")
fi

check_archive_for_entry() { grep -qE "[[:space:]]${1}\$" "$ARCHIVE_FILE" 2>/dev/null; }

parse_resolution() {
    local input
    input=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed 's/p$//' | xargs)
    case "$input" in
        144|240|360|480|720|1080) echo "$input"; return 0 ;;
        2k) echo "1440"; return 0 ;;
        4k) echo "2160"; return 0 ;;
    esac
    if [[ "$input" =~ ^[0-9]+$ ]]; then
        local std=(144 240 360 480 720 1080 1440 2160)
        local closest=144 min_diff=99999 res diff
        for res in "${std[@]}"; do
            diff=$((res - input)); ((diff < 0)) && diff=$((-diff))
            if ((diff < min_diff)) || { ((diff == min_diff)) && ((res > closest)); }; then
                min_diff=$diff; closest=$res
            fi
        done
        echo "$closest"; return 0
    fi
    echo "ERROR"; return 1
}

# Convert one downloaded file to MKV (stream copy, no re-encode). Deletes the
# source afterwards unless YTD_CLEANUP=0. Prints the final path on stdout;
# messages go to stderr.
convert_one() {
    local src="$1" mkv="${1%.*}.mkv"
    case "$src" in *.mp4|*.webm) ;; *) echo "$src"; return 0 ;; esac
    if [[ ! -s "$mkv" ]]; then
        echo "MKV: $(basename "$src")" >&2
        if ! ffmpeg -hide_banner -loglevel warning -nostdin -y -i "$src" \
                -map "0:v?" -map "0:a?" -c:v copy -c:a copy "$mkv" >&2; then
            echo "ffmpeg failed on $(basename "$src")" >&2
            echo "$src"; return 1
        fi
    fi
    if [[ "${YTD_CLEANUP:-1}" == "1" && -s "$mkv" ]]; then
        rm -f -- "${src:?}"
        echo "Removed: $(basename "$src")" >&2
    fi
    echo "$mkv"
}

# --- convert-only mode (used by the old ytq.sh after its queue empties) ------
if (( CONVERT_ONLY )); then
    exec {LK}>"$CONFIG_DIR/embedsub.lock"; flock "$LK"
    rc=0
    shopt -s nullglob
    for f in "$OUTPUT_DIR"/*.mp4 "$OUTPUT_DIR"/*.webm; do
        [[ "$(basename "$f")" =~ \.f[0-9]+\.(mp4|webm)$ ]] && continue   # yt-dlp's split streams
        convert_one "$f" >/dev/null || rc=1
    done
    exit $rc
fi

# --- URL and resolution -------------------------------------------------------
if (( APP )); then
    URL="$URL_ARG"
    [[ -n "$URL" ]] || { echo "No URL given." >&2; exit 1; }
    RAW_RES="${YTQ_RES:-$RESOLUTION}"
else
    echo "Termux YouTube Video Downloader"
    echo "Output: $OUTPUT_DIR"
    echo "yt-dlp: $YTDLP_BIN ($("$YTDLP_BIN" --version 2>/dev/null || echo '?'))"
    echo
    URL="$URL_ARG"
    while [[ -z "$URL" ]]; do
        read -r -p "Paste YouTube URL (or 'q' to quit): " URL || exit 1
        URL="$(printf '%s' "$URL" | xargs)"
        [[ "$URL" == q || "$URL" == Q ]] && { echo "Bye."; exit 0; }
        if [[ -n "$URL" && ! "$URL" =~ ^https?://.*(youtube\.com|youtu\.be) ]]; then
            echo "Not a YouTube URL."; URL=""
        fi
    done
    read -r -p "Resolution [144/240/360/480/720/1080/2k/4k] (default $RESOLUTION): " RAW_RES || exit 1
    RAW_RES="$(printf '%s' "${RAW_RES:-}" | xargs | tr '[:upper:]' '[:lower:]')"
    [[ -z "$RAW_RES" ]] && RAW_RES="$RESOLUTION"
fi

VIDEO_RES="$(parse_resolution "$RAW_RES")" || { echo "Invalid resolution: $RAW_RES" >&2; exit 1; }
VIDEO_ID="$(ytq_video_id "$URL")"

if (( FORCE == 0 )) && check_archive_for_entry "$VIDEO_ID"; then
    echo "Already downloaded ($VIDEO_ID)."
    (( APP )) && exit 3
    exit 0
fi

if [[ "$URL" =~ youtube\.com/shorts/ ]]; then
    FORMAT_STR="bv[width<=${VIDEO_RES}]+ba[language^=en]/bv[width<=${VIDEO_RES}]+ba/best"
    SORT_STR="width,proto,+size"; TYPE_LABEL="short"
else
    FORMAT_STR="bv[height<=${VIDEO_RES}]+ba[language^=en]/bv[height<=${VIDEO_RES}]+ba/best"
    SORT_STR="height,proto,+size"; TYPE_LABEL="video"
fi

if (( FORCE )); then
    OUTPUT_TEMPLATE="${YTD_FILENAME_TEMPLATE:-%(title)s [%(id)s] - ${VIDEO_RES}p}.%(ext)s"
    ARCHIVE_ARGS=(); EXTRA_FLAGS=(--force-overwrites)
else
    OUTPUT_TEMPLATE="${YTD_FILENAME_TEMPLATE:-$DEFAULT_TEMPLATE}"
    ARCHIVE_ARGS=(--download-archive "$ARCHIVE_FILE"); EXTRA_FLAGS=(--no-overwrites)
fi

echo "Downloading ${TYPE_LABEL} (max ${VIDEO_RES}p)  id: $VIDEO_ID"

# --- download -----------------------------------------------------------------
PATHFILE="$(mktemp)"
CMD=("$YTDLP_BIN")
(( ${#JS_ARGS[@]} ))     && CMD+=("${JS_ARGS[@]}")
(( ${#COOKIE_ARGS[@]} )) && CMD+=("${COOKIE_ARGS[@]}")
CMD+=("${EXTRA_FLAGS[@]}" --continue --quiet -N "$FRAG_CONCURRENCY" --add-metadata --geo-bypass
      "${ARCHIVE_ARGS[@]}" --no-playlist --no-mtime --path "$OUTPUT_DIR" --output "$OUTPUT_TEMPLATE"
      --print-to-file "after_move:%(title)s | %(id)s" "$MAPPING_FILE"
      --print-to-file "after_move:%(filepath)s" "$PATHFILE"
      --format "$FORMAT_STR" -S "$SORT_STR" --merge-output-format "$([[ "${MKV:-0}" == 1 ]] && echo mkv || echo mp4)" "$URL")
"${CMD[@]}"
EXIT=$?

# --- convert this download to MKV ----------------------------------------------
FINAL=""
if (( EXIT == 0 )); then
    FINAL="$(head -n 1 "$PATHFILE" 2>/dev/null)"
    if [[ "${MKV:-0}" == 1 && -n "$FINAL" && -f "$FINAL" ]]; then
        exec {LK}>"$CONFIG_DIR/embedsub.lock"; flock "$LK"
        FINAL="$(convert_one "$FINAL")"
        exec {LK}>&-
    fi
fi
rm -f -- "${PATHFILE:?}"

# The worker shows this name in the notification.
if (( EXIT == 0 )) && [[ -n "${YTQ_KEY:-}" && -n "$FINAL" ]]; then
    basename "$FINAL" > "$YTQ_LOGDIR/$YTQ_KEY.name"
fi

echo
if (( EXIT == 0 )); then
    echo "Download done: ${FINAL:-$OUTPUT_DIR}"
    echo "Mapping: $MAPPING_FILE"
else
    echo "yt-dlp exited with code $EXIT" >&2
    echo "Hints:" >&2
    echo "  'Sign in to confirm'         -> export cookie.txt to $COOKIES_FILE" >&2
    echo "  JS challenge failure         -> pkg install nodejs (and update yt-dlp)" >&2
    echo "  HTTP 403                     -> retry, or YTD_FRAG_CONCURRENCY=1" >&2
    echo "  HTTP 429                     -> YouTube rate limit; the queue retries automatically" >&2
    echo "  'Requested format not avail' -> try a different resolution" >&2
fi
exit $EXIT
