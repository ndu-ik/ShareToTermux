#!/data/data/com.termux/files/usr/bin/bash
# =============================================================================
# ytq-ctl.sh — control the queue from a Termux terminal.
#
#   ytq-ctl.sh status
#   ytq-ctl.sh set q N           queue limit for audio AND video
#   ytq-ctl.sh set q a N         queue limit for audio only
#   ytq-ctl.sh set q v N         queue limit for video only
#   ytq-ctl.sh set mkv on|off    convert videos to MKV (default off, keeps MP4)
#   ytq-ctl.sh set r N           default video resolution; any number is snapped to
#                                the nearest standard one (361 -> 360), or 2k / 4k
#   ytq-ctl.sh pause [KEY|all]   KEY is shown by "status", e.g. video-dQw4w9WgXcQ
#   ytq-ctl.sh resume [KEY|all]
#   ytq-ctl.sh retry [KEY|all]   run failed jobs now instead of waiting
#   ytq-ctl.sh history [N]
# =============================================================================
source "$(dirname "${BASH_SOURCE[0]}")/ytq-lib.sh"

cmd="${1:-status}"
shift || true

case "$cmd" in
    set)
        if [[ "${1:-}" == q && "${2:-}" =~ ^[1-9][0-9]*$ ]]; then
            ytq_set_config QUEUE_AUDIO "$2"
            ytq_set_config QUEUE_VIDEO "$2"
            echo "Queue limit: audio=$2 video=$2"
        elif [[ "${1:-}" == q && "${2:-}" =~ ^[av]$ && "${3:-}" =~ ^[1-9][0-9]*$ ]]; then
            if [[ "$2" == a ]]; then ytq_set_config QUEUE_AUDIO "$3"; echo "Queue limit: audio=$3"
            else ytq_set_config QUEUE_VIDEO "$3"; echo "Queue limit: video=$3"; fi
        elif [[ "${1:-}" == mkv && "${2:-}" =~ ^(on|off)$ ]]; then
            if [[ "$2" == on ]]; then ytq_set_config MKV 1; else ytq_set_config MKV 0; fi
            echo "MKV conversion: $2"
            bash "$YTQ_BIN/ytq-panel.sh" show >/dev/null 2>&1 || true
        elif [[ "${1:-}" == r && -n "${2:-}" ]]; then
            # Any number works; it is snapped to the nearest standard resolution.
            # Ties go to the higher one, as in ter2.sh. Examples: 361 -> 360, 900 -> 1080.
            val="$(printf '%s' "$2" | tr 'A-Z' 'a-z' | sed 's/p$//')"
            case "$val" in
                2k) val=1440 ;;
                4k) val=2160 ;;
            esac
            if [[ "$val" =~ ^[0-9]+$ ]]; then
                best=144; mindiff=99999
                for std in 144 240 360 480 720 1080 1440 2160; do
                    d=$((std - val)); (( d < 0 )) && d=$((-d))
                    if (( d < mindiff || (d == mindiff && std > best) )); then
                        mindiff=$d; best=$std
                    fi
                done
                ytq_set_config RESOLUTION "$best"
                if [[ "$best" == "$val" ]]; then echo "Default resolution: ${best}p"
                else echo "Default resolution: ${best}p (from $2)"; fi
            else
                echo "Invalid resolution: $2" >&2
                exit 1
            fi
        else
            echo "Usage: ytq-ctl.sh set q N | set q a N | set q v N | set r N | set mkv on|off" >&2
            exit 1
        fi ;;

    status)
        ytq_load_config
        ytq_lock; ytq_load; ytq_unlock
        echo "Limits: audio=$QUEUE_AUDIO video=$QUEUE_VIDEO  resolution=${RESOLUTION}p  auto=$AUTO"
        if ( exec 8>>"$YTQ_WLOCK"; flock -n 8 ); then echo "Worker: not running"; else echo "Worker: running"; fi
        if (( ${#Q_STATE[@]} == 0 )); then echo "(queue empty)"; fi
        for key in "${Q_ORDER[@]}"; do
            [[ -n "${Q_STATE[$key]+x}" ]] || continue
            printf '  %-22s %-8s %s\n' "$key" "${Q_STATE[$key]}" "${Q_URL[$key]}"
            last="$(tail -n 1 "$YTQ_LOGDIR/$key.log" 2>/dev/null | tr '\r' '\n' | tail -n 1)"
            [[ -n "$last" ]] && printf '      └ %s\n' "${last:0:90}"
        done ;;

    pause|resume)
        target="${1:-all}"
        if [[ "$cmd" == pause ]]; then from=running; to=paused; sig=STOP; msg="Paused"
        else from=paused; to=running; sig=CONT; msg="Resumed"; fi
        ytq_lock; ytq_load
        for key in "${Q_ORDER[@]}"; do
            [[ "${Q_STATE[$key]:-}" == "$from" ]] || continue
            [[ "$target" == all || "$target" == "$key" ]] || continue
            kill -$sig -- "-${Q_PID[$key]}" 2>/dev/null
            Q_STATE[$key]=$to
            Q_AUTO[$key]=0
            ytq_notify "$key" "$(ytq_label "${Q_MODE[$key]}") $(echo "$msg" | tr 'A-Z' 'a-z')" "$(ytq_name "$key")"
            echo "$msg $key"
        done
        ytq_save; ytq_unlock ;;

    retry)
        target="${1:-all}"
        ytq_lock; ytq_load
        for key in "${Q_ORDER[@]}"; do
            [[ "${Q_STATE[$key]:-}" == failed ]] || continue
            [[ "$target" == all || "$target" == "$key" ]] || continue
            Q_STATE[$key]=queued
            Q_TS[$key]=0
            ytq_notify "$key" "$(ytq_label "${Q_MODE[$key]}") retrying" "$(ytq_name "$key")"
            echo "Retrying $key"
        done
        ytq_save; ytq_unlock
        ytq_ensure_worker ;;

    history)
        tail -n "${1:-20}" "$YTQ_HISTORY" ;;

    *)
        echo "Unknown command: $cmd" >&2
        exit 1 ;;
esac
