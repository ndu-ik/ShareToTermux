#!/data/data/com.termux/files/usr/bin/bash
# =============================================================================
# ytq-add.sh — add one YouTube link to a queue.
#
#   ytq-add.sh audio|video URL
#   ytq-add.sh cut-audio|cut-video URL START [END]     END empty = to the end
#
# Called by the share apps. Returns straight away; the worker does the download.
# A cut is a separate job per time range, so the same video can be cut twice.
# =============================================================================
source "$(dirname "${BASH_SOURCE[0]}")/ytq-lib.sh"

TIME_RE='^[0-9]+(:[0-9]{1,2}){0,2}$'
mode="${1:-}"
url="$(printf '%s' "${2:-}" | xargs)"
start="$(printf '%s' "${3:-}" | xargs)"
end="$(printf '%s' "${4:-}" | xargs)"

case "$mode" in
    audio|video|cut-audio|cut-video) ;;
    *) echo "Usage: ytq-add.sh audio|video|cut-audio|cut-video URL [START END]" >&2; exit 1 ;;
esac

if ! [[ "$url" =~ ^https?://.*(youtube\.com|youtu\.be) ]]; then
    echo "Not a YouTube URL: $url" >&2
    ytq_notify "bad-$(date +%s)" "Not a YouTube link" "$url"
    exit 1
fi

vid="$(ytq_video_id "$url")"
range=""
if [[ "$mode" == cut-* ]]; then
    if ! [[ "$start" =~ $TIME_RE ]]; then
        echo "Bad start time: '$start' (use 90, 1:30 or 1:02:30)" >&2; exit 1
    fi
    if [[ -n "$end" ]] && ! [[ "$end" =~ $TIME_RE ]]; then
        echo "Bad end time: '$end' (use 90, 2:45 or 1:02:30)" >&2; exit 1
    fi
    range="${start}|${end}"
    key="${mode}-${vid}-${start//:/.}-${end//:/.}"
    [[ -z "$end" ]] && key="${mode}-${vid}-${start//:/.}-end"
else
    key="${mode}-${vid}"
fi

ytq_lock
ytq_load
if [[ -n "${Q_STATE[$key]+x}" ]]; then
    ytq_unlock
    # The watcher sets this when it sees a job the command already added.
    if [[ "${YTQ_QUIET_DUPLICATE:-}" == 1 ]]; then exit 0; fi
    echo "Already in the queue: $key"
    ytq_notify "$key" "$(ytq_label "$mode") already queued" "$url"
    exit 0
fi
Q_ORDER+=("$key")
Q_MODE[$key]=$mode; Q_STATE[$key]=queued; Q_VID[$key]=$vid; Q_URL[$key]=$url
Q_PID[$key]=0; Q_TS[$key]=$(date +%s); Q_AUTO[$key]=0; Q_RANGE[$key]=$range
ytq_save
ytq_unlock

echo "Queued $mode: $url ${range:+(${start} to ${end:-end})}"
ytq_ensure_worker
