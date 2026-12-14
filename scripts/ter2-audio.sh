#!/data/data/com.termux/files/usr/bin/bash
# =============================================================================
# ter2-audio.sh — YouTube audio downloader (MP3) for Termux (Android)
#
#   ./ter2-audio.sh                  interactive: asks for the URL
#   ./ter2-audio.sh [--app] URL      no prompts. Used by the queue worker and
#                                    the audio share app.
#   -f   force re-download (bypasses the archive)
#
# Exit codes: 0 done, 3 already downloaded (--app only), other = failure.
# =============================================================================

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/ytq-lib.sh"

OUTPUT_DIR="$HOME/storage/shared/Audio"
CONFIG_DIR="$HOME/.yt-dlp-helper"
ARCHIVE_FILE="$CONFIG_DIR/archive_audio_termux.txt"
MAPPING_FILE="$OUTPUT_DIR/audio_mapping.txt"
COOKIES_FILE="${YTD_COOKIES:-$HOME/.config/yt-dlp/cookie.txt}"
FRAG_CONCURRENCY="${YTD_FRAG_CONCURRENCY:-9}"
AUDIO_QUALITY="${YTD_AUDIO_QUALITY:-0}"
DEFAULT_TEMPLATE='%(title)s [%(id)s].%(ext)s'

APP=0; FORCE=0; URL_ARG=""
while (( $# )); do
    case "$1" in
        --app) APP=1 ;;
        -f)    FORCE=1 ;;
        -*)    echo "Unknown option: $1" >&2; exit 1 ;;
        *)     URL_ARG="$1" ;;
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

if (( APP )); then
    URL="$URL_ARG"
    [[ -n "$URL" ]] || { echo "No URL given." >&2; exit 1; }
else
    echo "Termux YouTube Audio Downloader (MP3)"
    echo "Output: $OUTPUT_DIR"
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
fi

VIDEO_ID="$(ytq_video_id "$URL")"
if (( FORCE == 0 )) && grep -qE "[[:space:]]${VIDEO_ID}\$" "$ARCHIVE_FILE" 2>/dev/null; then
    echo "Already downloaded ($VIDEO_ID)."
    (( APP )) && exit 3
    exit 0
fi

if (( FORCE )); then
    OUTPUT_TEMPLATE="${YTD_FILENAME_TEMPLATE:-%(title)s [%(id)s] - audio}.%(ext)s"
    ARCHIVE_ARGS=(); EXTRA_FLAGS=(--force-overwrites)
else
    OUTPUT_TEMPLATE="${YTD_FILENAME_TEMPLATE:-$DEFAULT_TEMPLATE}"
    ARCHIVE_ARGS=(--download-archive "$ARCHIVE_FILE"); EXTRA_FLAGS=(--no-overwrites)
fi

echo "Downloading audio (English preferred, MP3)  id: $VIDEO_ID"

PATHFILE="$(mktemp)"
CMD=("$YTDLP_BIN")
(( ${#JS_ARGS[@]} ))     && CMD+=("${JS_ARGS[@]}")
(( ${#COOKIE_ARGS[@]} )) && CMD+=("${COOKIE_ARGS[@]}")
CMD+=("${EXTRA_FLAGS[@]}" --continue --quiet -N "$FRAG_CONCURRENCY" --add-metadata --geo-bypass
      "${ARCHIVE_ARGS[@]}" --no-playlist
      -x --audio-format mp3 --audio-quality "$AUDIO_QUALITY"
      -f "ba[language^=en]/ba/best" -S "proto,+size"
      --no-mtime --path "$OUTPUT_DIR" --output "$OUTPUT_TEMPLATE"
      --print-to-file "after_move:%(title)s | %(id)s" "$MAPPING_FILE"
      --print-to-file "after_move:%(filepath)s" "$PATHFILE"
      "$URL")
"${CMD[@]}"
EXIT=$?

FINAL="$(head -n 1 "$PATHFILE" 2>/dev/null)"
rm -f -- "${PATHFILE:?}"
if (( EXIT == 0 )) && [[ -n "${YTQ_KEY:-}" && -n "$FINAL" ]]; then
    basename "$FINAL" > "$YTQ_LOGDIR/$YTQ_KEY.name"
fi

echo
if (( EXIT == 0 )); then
    echo "Audio done: ${FINAL:-$OUTPUT_DIR}"
    echo "Mapping: $MAPPING_FILE"
else
    echo "yt-dlp exited with code $EXIT" >&2
    echo "Hints:" >&2
    echo "  'Sign in to confirm'         -> export cookie.txt to $COOKIES_FILE" >&2
    echo "  JS challenge failure         -> pkg install nodejs (and update yt-dlp)" >&2
    echo "  HTTP 403                     -> retry, or YTD_FRAG_CONCURRENCY=1" >&2
    echo "  HTTP 429                     -> YouTube rate limit; the queue retries automatically" >&2
    echo "  'Requested format not avail' -> try again later or check the URL" >&2
fi
exit $EXIT
