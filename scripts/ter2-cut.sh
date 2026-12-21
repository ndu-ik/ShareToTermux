#!/data/data/com.termux/files/usr/bin/bash
# =============================================================================
# ter2-cut.sh — download only a part of a YouTube video (Termux, Android)
#
#   ./ter2-cut.sh
#
# Asks for: URL, resolution, start time, end time (empty = to the end).
# Time formats: 90 (seconds), 1:30 (m:s), 1:02:30 (h:m:s).
#
# Saved to ~/storage/shared/Videos. Simple by design: no archive, no mapping
# file, no MKV conversion.
# =============================================================================

set -u

OUTPUT_DIR="$HOME/storage/shared/Videos"
CONFIG_FILE="$HOME/.yt-dlp-helper/ytq.conf"
COOKIES_FILE="${YTD_COOKIES:-$HOME/.config/yt-dlp/cookie.txt}"
FRAG_CONCURRENCY="${YTD_FRAG_CONCURRENCY:-9}"

# ---- tools ------------------------------------------------------------------
command -v yt-dlp >/dev/null 2>&1 || { echo "yt-dlp not found. Install with: pkg install yt-dlp" >&2; exit 1; }
command -v ffmpeg >/dev/null 2>&1 || { echo "ffmpeg not found. Install with: pkg install ffmpeg" >&2; exit 1; }
mkdir -p "$OUTPUT_DIR" 2>/dev/null || {
    echo "Cannot create $OUTPUT_DIR. Run 'termux-setup-storage' once, then re-run." >&2
    exit 1
}

JS_ARGS=()
if command -v node >/dev/null 2>&1 && yt-dlp --help 2>/dev/null | grep -q -- '--js-runtimes'; then
    JS_ARGS=(--js-runtimes node)
fi
COOKIE_ARGS=()
if [[ "${YTD_NO_COOKIES:-0}" != "1" && -f "$COOKIES_FILE" ]]; then
    COOKIE_ARGS=(--cookies "$COOKIES_FILE")
fi

# ---- default resolution from ytq.conf (falls back to 480) --------------------
DEFAULT_RES=480
if [[ -f "$CONFIG_FILE" ]]; then
    conf_res="$(grep -E '^RESOLUTION=' "$CONFIG_FILE" | tail -n 1 | cut -d= -f2 | tr -d '[:space:]')"
    [[ -n "$conf_res" ]] && DEFAULT_RES="$conf_res"
fi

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

# Convert "90", "1:30" or "1:02:30" to seconds. Prints nothing if invalid.
to_seconds() {
    local t="$1" total=0 part
    [[ "$t" =~ ^[0-9]+(:[0-9]{1,2}){0,2}$ ]] || return 1
    IFS=: read -ra parts <<< "$t"
    for part in "${parts[@]}"; do total=$((total * 60 + 10#$part)); done
    echo "$total"
}

# ---- prompts ----------------------------------------------------------------
echo "Termux YouTube Cut Downloader"
echo "Output: $OUTPUT_DIR"
echo

URL=""
while [[ -z "$URL" ]]; do
    read -r -p "Paste YouTube URL (or 'q' to quit): " URL || exit 1
    URL="$(printf '%s' "$URL" | xargs)"
    [[ "$URL" == q || "$URL" == Q ]] && { echo "Bye."; exit 0; }
    if [[ -n "$URL" && ! "$URL" =~ ^https?://.*(youtube\.com|youtu\.be) ]]; then
        echo "Not a YouTube URL."; URL=""
    fi
done

while true; do
    read -r -p "Resolution [144/240/360/480/720/1080/2k/4k] (default $DEFAULT_RES): " RAW_RES || exit 1
    RAW_RES="$(printf '%s' "${RAW_RES:-}" | xargs)"
    [[ -z "$RAW_RES" ]] && RAW_RES="$DEFAULT_RES"
    RES="$(snap_resolution "$RAW_RES")" && break
    echo "Invalid resolution: $RAW_RES"
done

while true; do
    read -r -p "Start time (e.g. 1:30 or 1:02:30): " START || exit 1
    START="$(printf '%s' "$START" | xargs)"
    START_S="$(to_seconds "$START")" && break
    echo "Use 90, 1:30 or 1:02:30."
done

while true; do
    read -r -p "End time (e.g. 2:45, empty = to the end): " END || exit 1
    END="$(printf '%s' "$END" | xargs)"
    if [[ -z "$END" ]]; then END_S=""; break; fi
    END_S="$(to_seconds "$END")" && {
        (( END_S > START_S )) && break
        echo "End must be after the start."
        continue
    }
    echo "Use 90, 2:45 or 1:02:30."
done

# ---- download ---------------------------------------------------------------
END_PART="${END:-end}"
SECTION="*${START}-${END:-inf}"
# File names cannot hold ":", so the range uses "." instead.
RANGE_LABEL="$(printf '%s-%s' "$START" "$END_PART" | tr ':' '.')"
TEMPLATE="%(title)s [%(id)s] [${RANGE_LABEL}] ${RES}p.%(ext)s"

if [[ "$URL" =~ youtube\.com/shorts/ ]]; then
    FORMAT_STR="bv[width<=${RES}]+ba[language^=en]/bv[width<=${RES}]+ba/best"
    SORT_STR="width,proto,+size"
else
    FORMAT_STR="bv[height<=${RES}]+ba[language^=en]/bv[height<=${RES}]+ba/best"
    SORT_STR="height,proto,+size"
fi

echo
echo "Downloading ${START} to ${END:-end} at up to ${RES}p"
echo

CMD=(yt-dlp)
(( ${#JS_ARGS[@]} ))     && CMD+=("${JS_ARGS[@]}")
(( ${#COOKIE_ARGS[@]} )) && CMD+=("${COOKIE_ARGS[@]}")
CMD+=(--quiet --progress -N "$FRAG_CONCURRENCY" --add-metadata --geo-bypass --no-playlist
      --no-mtime --force-keyframes-at-cuts --download-sections "$SECTION"
      --path "$OUTPUT_DIR" --output "$TEMPLATE"
      --format "$FORMAT_STR" -S "$SORT_STR" "$URL")

if "${CMD[@]}"; then
    echo
    echo "Done. Saved to: $OUTPUT_DIR"
else
    echo
    echo "Download failed (yt-dlp exit code $?)." >&2
    echo "  'Sign in to confirm'         -> export cookie.txt to $COOKIES_FILE" >&2
    echo "  HTTP 429                     -> YouTube rate limit; wait and retry" >&2
    echo "  'Requested format not avail' -> try a different resolution" >&2
    exit 1
fi
