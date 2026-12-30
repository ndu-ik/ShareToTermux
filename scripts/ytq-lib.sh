#!/data/data/com.termux/files/usr/bin/bash
# =============================================================================
# ytq-lib.sh — shared helpers for the queue scripts. Sourced, not run directly.
# =============================================================================

YTQ_BIN="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
YTQ_HOME="$HOME/.yt-dlp-helper"
YTQ_CONF="$YTQ_HOME/ytq.conf"
YTQ_QDIR="$YTQ_HOME/queue"
YTQ_QFILE="$YTQ_QDIR/queue.tsv"
YTQ_LOGDIR="$YTQ_QDIR/logs"
YTQ_LOCK="$YTQ_QDIR/queue.lock"
YTQ_WLOCK="$YTQ_QDIR/worker.lock"
YTQ_HISTORY="$YTQ_HOME/ytq_history.log"
YTQ_RETRY_RE='HTTP Error 429|Too Many Requests|Retrying|timed out|Connection reset|Network is unreachable|Temporary failure in name resolution'

mkdir -p "$YTQ_LOGDIR"
touch "$YTQ_QFILE" "$YTQ_HISTORY"

# ---- config -----------------------------------------------------------------
# Defaults, overridden by ytq.conf. The file is created on first use.
ytq_load_config() {
    RESOLUTION=480 QUEUE_AUDIO=2 QUEUE_VIDEO=2 AUTO=1 MKV=0
    PING_URL="https://www.google.com" PING_EVERY=10 RETRY_DELAY=5 DONE_DELAY=10
    if [[ ! -f "$YTQ_CONF" ]]; then
        cat > "$YTQ_CONF" <<'CONF'
# ytq settings. Edit by hand, or use ytq-ctl.sh (e.g. "set q 3", "set r 720").
RESOLUTION=480
QUEUE_AUDIO=2
QUEUE_VIDEO=2
AUTO=1
MKV=0
PING_URL=https://www.google.com
PING_EVERY=10
RETRY_DELAY=5
DONE_DELAY=10
CONF
    fi
    local key val
    while IFS='=' read -r key val; do
        key="${key//[[:space:]]/}"; val="${val//[[:space:]]/}"
        case "$key" in
            RESOLUTION|QUEUE_AUDIO|QUEUE_VIDEO|AUTO|MKV|PING_EVERY|RETRY_DELAY|DONE_DELAY)
                [[ "$val" =~ ^[0-9a-zA-Z]+$ ]] && printf -v "$key" '%s' "$val" ;;
            PING_URL) [[ -n "$val" ]] && PING_URL="$val" ;;
        esac
    done < "$YTQ_CONF"
}

# Write KEY=VALUE into ytq.conf, replacing any existing line for KEY.
ytq_set_config() {
    local key="$1" val="$2" tmp
    ytq_load_config
    tmp="$(mktemp)"
    grep -v "^${key}=" "$YTQ_CONF" > "$tmp" || true
    echo "${key}=${val}" >> "$tmp"
    mv "$tmp" "$YTQ_CONF"
    ytq_write_config_file
}

# ---- user config file in the shared ShareToTermux folder ----------------------
# config.txt lets the user change resolution, MKV and the queue size without the
# Termux:API app. It is written from ytq.conf, and read back when it changes.
YTQ_SHARED_CONF="$HOME/storage/downloads/ShareToTermux/config.txt"
YTQ_CONF_SUM="$YTQ_HOME/config.sum"

# Creates config.txt if it does not exist yet, with the current settings.
ytq_ensure_config_file() {
    [[ -f "$YTQ_SHARED_CONF" ]] || ytq_write_config_file
}

ytq_file_sum() {
    cksum "$1" | awk '{print $1, $2}'
}

ytq_write_config_file() {
    [[ -d "$HOME/storage/downloads" ]] || return 0
    mkdir -p "$(dirname "$YTQ_SHARED_CONF")"
    ytq_load_config
    cat > "$YTQ_SHARED_CONF" <<CONF
# Share to Termux settings. Change a value, save, and it applies within a few seconds.
#   resolution: 144, 240, 360, 480, 720, 1080, 2k or 4k
#   mkv:        on converts videos to MKV; off keeps MP4
#   queue:      how many downloads run at once, for audio and video (a whole number above 0)
resolution=${RESOLUTION}
mkv=$([[ "$MKV" == 1 ]] && echo on || echo off)
queue=${QUEUE_VIDEO}
CONF
    ytq_file_sum "$YTQ_SHARED_CONF" > "$YTQ_CONF_SUM"
}

# Applies config.txt to ytq.conf when the file has changed since last time.
ytq_apply_config_file() {
    [[ -f "$YTQ_SHARED_CONF" ]] || return 0
    local now; now="$(ytq_file_sum "$YTQ_SHARED_CONF")"
    [[ "$now" == "$(cat "$YTQ_CONF_SUM" 2>/dev/null)" ]] && return 0

    local key val res="" mkv="" q=""
    while IFS='=' read -r key val; do
        key="${key//[[:space:]]/}"; val="${val//[[:space:]]/}"; val="${val%$'\r'}"
        case "$key" in
            resolution) res="$val" ;;
            mkv) mkv="$val" ;;
            queue) q="$val" ;;
        esac
    done < <(grep -v '^[[:space:]]*#' "$YTQ_SHARED_CONF")

    case "$res" in
        144|240|360|480|720|1080|2k|2K|4k|4K)
            ytq_set_config RESOLUTION "$(echo "$res" | tr 'K' 'k')" ;;
        *) [[ -n "$res" ]] && echo "config.txt: resolution '$res' not valid (use 144, 240, 360, 480, 720, 1080, 2k or 4k)" >&2 ;;
    esac
    case "$mkv" in
        on|ON|On) ytq_set_config MKV 1 ;;
        off|OFF|Off) ytq_set_config MKV 0 ;;
        *) [[ -n "$mkv" ]] && echo "config.txt: mkv '$mkv' not valid (use on or off)" >&2 ;;
    esac
    if [[ "$q" =~ ^[1-9][0-9]*$ ]]; then
        ytq_set_config QUEUE_AUDIO "$q"
        ytq_set_config QUEUE_VIDEO "$q"
    else
        [[ -n "$q" ]] && echo "config.txt: queue '$q' not valid (use a whole number above 0)" >&2
    fi

    # Record the file as seen, so it is not applied again until it changes.
    ytq_file_sum "$YTQ_SHARED_CONF" > "$YTQ_CONF_SUM"
}

# ---- ids and labels -----------------------------------------------------------
ytq_video_id() {
    local url="$1"
    if [[ "$url" =~ (youtube\.com/watch\?.*v=|youtu\.be/|youtube\.com/live/|youtube\.com/shorts/|youtube\.com/embed/|youtube\.com/v/)([a-zA-Z0-9_-]{11}) ]]; then
        echo "${BASH_REMATCH[2]}"
    else
        echo "URL_$(printf '%s' "$url" | sha1sum | cut -c1-8)"
    fi
}

ytq_label() {
    case "$1" in
        audio) echo Audio ;;
        cut-audio) echo "Audio cut" ;;
        cut-video) echo "Video cut" ;;
        *) echo Video ;;
    esac
}

# Queue limit a job counts against: cut-video -> video, cut-audio -> audio.
ytq_base_mode() { echo "${1#cut-}"; }

# File name reported by the script for a job, or the URL if not known yet.
ytq_name() {
    local f="$YTQ_LOGDIR/$1.name"
    if [[ -s "$f" ]]; then cat "$f"; else printf '%s' "${Q_URL[$1]:-$1}"; fi
}

# ---- locks --------------------------------------------------------------------
# The queue file is changed only while holding this lock.
ytq_lock()   { exec 9>>"$YTQ_LOCK"; flock 9; }
ytq_unlock() { exec 9>&-; }

# ---- queue file ---------------------------------------------------------------
# One line per job, TAB-separated:
#   key  mode  state  vid  url  pid  ts  auto
# key   = mode-vid            mode  = audio | video
# state = queued | running | paused | failed | done
# ts    = time of last state change (used for retry and cleanup delays)
# auto  = 1 if auto mode paused this job
ytq_load() {
    declare -gA Q_MODE=() Q_STATE=() Q_VID=() Q_URL=() Q_PID=() Q_TS=() Q_AUTO=() Q_RANGE=()
    declare -ga Q_ORDER=()
    local key mode state vid url pid ts auto range
    while IFS=$'\t' read -r key mode state vid url pid ts auto range; do
        [[ -n "$key" ]] || continue
        Q_ORDER+=("$key")
        Q_MODE[$key]=$mode; Q_STATE[$key]=$state; Q_VID[$key]=$vid
        Q_URL[$key]=$url; Q_PID[$key]=$pid; Q_TS[$key]=$ts; Q_AUTO[$key]=$auto; Q_RANGE[$key]=$range
    done < "$YTQ_QFILE"
}

ytq_save() {
    local tmp="$YTQ_QFILE.tmp" key
    declare -A seen=()
    : > "$tmp"
    for key in "${Q_ORDER[@]}"; do
        [[ -n "${Q_STATE[$key]+x}" && -z "${seen[$key]+x}" ]] || continue
        seen[$key]=1
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$key" "${Q_MODE[$key]}" "${Q_STATE[$key]}" \
            "${Q_VID[$key]}" "${Q_URL[$key]}" "${Q_PID[$key]:-0}" "${Q_TS[$key]:-0}" "${Q_AUTO[$key]:-0}" "${Q_RANGE[$key]:-}" >> "$tmp"
    done
    mv "$tmp" "$YTQ_QFILE"
}

# Forget a job completely (used after the done delay).
ytq_remove() {
    local key="$1"
    unset "Q_MODE[$key]" "Q_STATE[$key]" "Q_VID[$key]" "Q_URL[$key]" "Q_PID[$key]" "Q_TS[$key]" "Q_AUTO[$key]" "Q_RANGE[$key]"
    rm -f "${YTQ_LOGDIR:?}/${key:?}.log" "${YTQ_LOGDIR:?}/${key:?}.rc" "${YTQ_LOGDIR:?}/${key:?}.name"
}

ytq_history() {  # key state
    printf '%s | %s | %s | %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$2" "${Q_URL[$1]:-}" >> "$YTQ_HISTORY"
}

# ---- notifications ------------------------------------------------------------
# Needs the Termux:API app and the termux-api package. Silently skipped without them.
ytq_notify() {  # id-suffix  title  text
    command -v termux-notification >/dev/null 2>&1 || return 0
    timeout 5 termux-notification --id "ytq-$1" --title "$2" --content "$3" >/dev/null 2>&1 || true
}

# ---- worker ---------------------------------------------------------------------
# Start the background worker unless one is already running.
ytq_ensure_worker() {
    if ( exec 8>>"$YTQ_WLOCK"; flock -n 8 ); then
        nohup bash "$YTQ_BIN/ytq-worker.sh" >> "$YTQ_HOME/worker.log" 2>&1 < /dev/null &
    fi
}
