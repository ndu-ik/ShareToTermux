#!/data/data/com.termux/files/usr/bin/bash
# =============================================================================
# ytq-add.sh — add one YouTube link to the audio or video queue.
#
#   ytq-add.sh video "https://youtu.be/..."
#   ytq-add.sh audio "https://youtu.be/..."
#
# Called by the "Share to Termux" apps. Returns straight away; the background
# worker does the download.
# =============================================================================
source "$(dirname "${BASH_SOURCE[0]}")/ytq-lib.sh"

mode="${1:-}"
url="$(printf '%s' "${2:-}" | xargs)"

case "$mode" in
    audio|video) ;;
    *) echo "Usage: ytq-add.sh audio|video URL" >&2; exit 1 ;;
esac

if ! [[ "$url" =~ ^https?://.*(youtube\.com|youtu\.be) ]]; then
    echo "Not a YouTube URL: $url" >&2
    ytq_notify "bad-$(date +%s)" "Not a YouTube link" "$url"
    exit 1
fi

vid="$(ytq_video_id "$url")"
key="${mode}-${vid}"

ytq_lock
ytq_load
if [[ -n "${Q_STATE[$key]+x}" ]]; then
    ytq_unlock
    echo "Already in the $mode queue: $vid"
    ytq_notify "$key" "$(ytq_label "$mode") already queued" "$url"
    exit 0
fi
Q_ORDER+=("$key")
Q_MODE[$key]=$mode; Q_STATE[$key]=queued; Q_VID[$key]=$vid; Q_URL[$key]=$url
Q_PID[$key]=0; Q_TS[$key]=$(date +%s); Q_AUTO[$key]=0
ytq_save
ytq_unlock

echo "Queued $mode: $url"
ytq_ensure_worker
