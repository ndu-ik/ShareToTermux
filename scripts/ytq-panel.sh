#!/data/data/com.termux/files/usr/bin/bash
# =============================================================================
# ytq-panel.sh — a notification that shows the queue status and opens a popup
# to change the resolution and the queue limit.
#
#   ytq-panel.sh show   create or update the notification (safe to repeat)
#   ytq-panel.sh pick   open the popups (run when the notification is tapped)
#
# Needs the Termux:API app and the termux-api package.
# Per-queue edits (audio-only or video-only limits) stay in the terminal:
#   ~/Download/ytq-ctl.sh set q a N / set q v N
# =============================================================================
source "$(dirname "${BASH_SOURCE[0]}")/ytq-lib.sh"

NOTE_ID="ytq-panel"
RES_LIST="144,240,360,480,720,1080,2k,4k"

# termux-dialog prints JSON; pull out the "text" field. Empty means cancelled.
dialog_text() { sed -n 's/.*"text": *"\([^"]*\)".*/\1/p' | head -n 1; }

show() {
    # No Termux:API app means no notification, so the settings file is the way to change things.
    if ! timeout 5 termux-notification-list >/dev/null 2>&1; then
        ytq_ensure_config_file
    fi
    command -v termux-notification >/dev/null 2>&1 || { echo "termux-notification not found (install termux-api)." >&2; return 1; }
    ytq_load_config
    ytq_lock; ytq_load; ytq_unlock

    local key mode state va=0 vr=0 aa=0 ar=0
    for key in "${Q_ORDER[@]}"; do
        mode="$(ytq_base_mode "${Q_MODE[$key]:-}")"; state="${Q_STATE[$key]:-}"
        case "$state" in
            queued|running|paused|failed)
                if [[ "$mode" == video ]]; then va=$((va + 1)); else aa=$((aa + 1)); fi ;;
        esac
        if [[ "$state" == running ]]; then
            if [[ "$mode" == video ]]; then vr=$((vr + 1)); else ar=$((ar + 1)); fi
        fi
    done

    local mkv_label="off"
    [[ "$MKV" == 1 ]] && mkv_label="on"
    timeout 5 termux-notification --id "$NOTE_ID" --ongoing \
        --title "Video ${RESOLUTION}p · queue ${QUEUE_VIDEO}  |  Audio · queue ${QUEUE_AUDIO}  |  MKV ${mkv_label}" \
        --content "Video: ${vr} downloading, ${va} waiting  ·  Audio: ${ar} downloading, ${aa} waiting" \
        --action "bash '$YTQ_BIN/ytq-panel.sh' pick" \
        --button1 "MKV: ${mkv_label}" \
        --button1-action "bash '$YTQ_BIN/ytq-panel.sh' toggle-mkv"
}

pick() {
    command -v termux-dialog >/dev/null 2>&1 || { echo "termux-dialog not found (install termux-api)." >&2; return 1; }
    # Without the Termux:API app the popups never open, so check it first.
    timeout 5 termux-notification-list >/dev/null 2>&1 \
        || { ytq_ensure_config_file; echo "The Termux:API app is not responding. Install it, or change settings in Download/ShareToTermux/config.txt." >&2; return 1; }
    ytq_load_config

    local res q
    res="$(termux-dialog radio -t "Default video resolution" -v "$RES_LIST" | dialog_text)"
    [[ -z "$res" ]] && return 0

    q="$(termux-dialog text -t "Queue limit for audio and video" -i "$QUEUE_VIDEO" -n | dialog_text)"
    [[ -z "$q" ]] && q="$QUEUE_VIDEO"
    if ! [[ "$q" =~ ^[1-9][0-9]*$ ]]; then
        timeout 5 termux-toast "Queue limit must be a whole number above 0." 2>/dev/null
        return 1
    fi

    ytq_set_config RESOLUTION "$res"
    ytq_set_config QUEUE_AUDIO "$q"
    ytq_set_config QUEUE_VIDEO "$q"
    timeout 5 termux-toast "Resolution ${res}p, queue ${q} for audio and video." 2>/dev/null
    show
}

toggle_mkv() {
    ytq_load_config
    if [[ "$MKV" == 1 ]]; then
        ytq_set_config MKV 0
        timeout 5 termux-toast "MKV conversion off (MP4 kept)" 2>/dev/null
    else
        ytq_set_config MKV 1
        timeout 5 termux-toast "MKV conversion on" 2>/dev/null
    fi
    show
}

# Keep the notification alive: if it is missing (swiped away, or cleared by
# Android), post it again. Only one watcher runs at a time.
watch() {
    exec 7>"$YTQ_HOME/panel-watch.lock"
    flock -n 7 || return 0
    command -v termux-notification-list >/dev/null 2>&1 || { echo "termux-notification-list not found (install termux-api)." >&2; return 1; }
    while true; do
        if ! timeout 5 termux-notification-list 2>/dev/null | grep -q "\"id\": *\"$NOTE_ID\""; then
            show >/dev/null 2>&1
        fi
        sleep "${PANEL_CHECK_EVERY:-30}"
    done
}

case "${1:-show}" in
    show) show ;;
    pick) pick ;;
    toggle-mkv) toggle_mkv ;;
    watch) watch ;;
    *)    echo "Usage: ytq-panel.sh show|pick|toggle-mkv|watch" >&2; exit 1 ;;
esac
