#!/data/data/com.termux/files/usr/bin/bash
# =============================================================================
# ytq-worker.sh — background queue worker. Started by ytq-add.sh.
#
#   - starts queued jobs, up to QUEUE_AUDIO / QUEUE_VIDEO at a time
#   - auto mode: pauses running jobs on retry-type errors, resumes them when
#     PING_URL answers
#   - failed jobs are retried after RETRY_DELAY seconds, forever
#   - finished jobs are removed from the queue after DONE_DELAY seconds
#   - exits when the queue is empty
#
# The queue is re-read from its file on every loop, so changes made with
# ytq-ctl.sh (and edits to ytq.conf) take effect straight away.
# =============================================================================
source "$(dirname "${BASH_SOURCE[0]}")/ytq-lib.sh"
set -m   # each job gets its own process group, so it can be paused as one

exec 8>>"$YTQ_WLOCK"
flock -n 8 || exit 0          # another worker is already running

declare -A LOG_OFF=()         # bytes of each job log already checked
GRACE_UNTIL=0                 # ignore old retry lines until this time (after a resume)
LAST_PING=0

start_job() {  # key
    local key="$1" script="" cs="" ce=""
    local -a args=()
    case "${Q_MODE[$key]}" in
        audio) script=ter2-audio.sh; args=(--app "${Q_URL[$key]}") ;;
        video) script=ter2.sh;       args=(--app "${Q_URL[$key]}") ;;
        cut-*)
            script=ter2-cut.sh
            IFS='|' read -r cs ce <<< "${Q_RANGE[$key]:-}"
            args=(--app "${Q_MODE[$key]#cut-}" "${Q_URL[$key]}" "$cs" "$ce") ;;
    esac
    script="$YTQ_BIN/$script"
    rm -f "${YTQ_LOGDIR:?}/${key:?}.rc"
    LOG_OFF[$key]=0
    ytq_notify "$key" "$(ytq_label "${Q_MODE[$key]}") download started" "$(ytq_name "$key")"
    (
        YTQ_KEY="$key" YTQ_RES="$RESOLUTION" PYTHONUNBUFFERED=1 \
            bash "$script" "${args[@]}" < /dev/null > "$YTQ_LOGDIR/$key.log" 2>&1
        echo $? > "$YTQ_LOGDIR/$key.rc"
    ) 8>&- 9>&- &                 # close the lock fds so the job does not hold them
    Q_PID[$key]=$!
    Q_STATE[$key]=running
}

# Record finished jobs: done (rc 0 or 3) or failed (anything else).
reap() {
    local key rc label
    for key in "${Q_ORDER[@]}"; do
        case "${Q_STATE[$key]:-}" in running|paused) ;; *) continue ;; esac
        [[ -f "$YTQ_LOGDIR/$key.rc" ]] || continue
        rc="$(cat "$YTQ_LOGDIR/$key.rc")"
        label="$(ytq_label "${Q_MODE[$key]}")"
        Q_TS[$key]=$(date +%s)
        Q_AUTO[$key]=0
        if [[ "$rc" == 0 ]]; then
            Q_STATE[$key]=done
            ytq_notify "$key" "$label download complete" "$(ytq_name "$key")"
        elif [[ "$rc" == 3 ]]; then
            Q_STATE[$key]=done
            ytq_notify "$key" "$label already downloaded" "$(ytq_name "$key")"
        else
            Q_STATE[$key]=failed
            ytq_notify "$key" "$label failed, retrying in ${RETRY_DELAY}s" "$(ytq_name "$key")"
        fi
        ytq_history "$key" "${Q_STATE[$key]}"
    done
}

# failed -> queued after RETRY_DELAY; done -> removed after DONE_DELAY
expire() {
    local key now
    now=$(date +%s)
    for key in "${Q_ORDER[@]}"; do
        case "${Q_STATE[$key]:-}" in
            failed)
                if (( now - ${Q_TS[$key]} >= RETRY_DELAY )); then
                    Q_STATE[$key]=queued
                    ytq_notify "$key" "$(ytq_label "${Q_MODE[$key]}") retrying" "$(ytq_name "$key")"
                fi ;;
            done)
                (( now - ${Q_TS[$key]} >= DONE_DELAY )) && ytq_remove "$key" ;;
        esac
    done
}

# Start queued jobs while each mode has free slots.
schedule() {
    local mode limit active key
    for mode in audio video; do
        if [[ "$mode" == audio ]]; then limit=$QUEUE_AUDIO; else limit=$QUEUE_VIDEO; fi
        active=0
        for key in "${Q_ORDER[@]}"; do
            [[ "$(ytq_base_mode "${Q_MODE[$key]:-}")" == "$mode" ]] || continue
            case "${Q_STATE[$key]:-}" in running|paused) active=$((active + 1)) ;; esac
        done
        for key in "${Q_ORDER[@]}"; do
            (( active < limit )) || break
            [[ "$(ytq_base_mode "${Q_MODE[$key]:-}")" == "$mode" && "${Q_STATE[$key]:-}" == queued ]] || continue
            start_job "$key"
            active=$((active + 1))
        done
    done
}

pause_auto() {
    local key
    for key in "${Q_ORDER[@]}"; do
        if [[ "${Q_STATE[$key]:-}" == running ]]; then
            kill -STOP -- "-${Q_PID[$key]}" 2>/dev/null
            Q_STATE[$key]=paused
            Q_AUTO[$key]=1
            ytq_notify "$key" "$(ytq_label "${Q_MODE[$key]}") paused (connection problem)" "$(ytq_name "$key")"
        fi
    done
    LAST_PING=$(date +%s)
}

resume_auto_paused() {
    local key
    for key in "${Q_ORDER[@]}"; do
        if [[ "${Q_STATE[$key]:-}" == paused && "${Q_AUTO[$key]:-0}" == 1 ]]; then
            kill -CONT -- "-${Q_PID[$key]}" 2>/dev/null
            Q_STATE[$key]=running
            Q_AUTO[$key]=0
            ytq_notify "$key" "$(ytq_label "${Q_MODE[$key]}") resumed" "$(ytq_name "$key")"
        fi
    done
}

# Scan new job-log output for retry-type errors; pause all running jobs if found.
auto_check() {
    (( AUTO == 1 )) || return 0
    local key log size off new now
    now=$(date +%s)
    for key in "${Q_ORDER[@]}"; do
        [[ "${Q_STATE[$key]:-}" == running ]] || continue
        log="$YTQ_LOGDIR/$key.log"
        [[ -f "$log" ]] || continue
        size="$(wc -c < "$log")"
        off="${LOG_OFF[$key]:-0}"
        (( size > off )) || continue
        new="$(tail -c +$((off + 1)) "$log")"
        LOG_OFF[$key]=$size
        (( now < GRACE_UNTIL )) && continue
        if grep -Eq -- "$YTQ_RETRY_RE" <<< "$new"; then
            pause_auto
            return 0
        fi
    done
}

# While auto-paused jobs exist, ping PING_URL every PING_EVERY seconds and resume when it answers.
auto_resume() {
    local key waiting=0 now
    if (( AUTO != 1 )); then
        resume_auto_paused       # auto mode turned off: do not leave jobs paused
        return 0
    fi
    for key in "${Q_ORDER[@]}"; do
        [[ "${Q_STATE[$key]:-}" == paused && "${Q_AUTO[$key]:-0}" == 1 ]] && waiting=1
    done
    (( waiting )) || return 0
    now=$(date +%s)
    (( now - LAST_PING >= PING_EVERY )) || return 0
    LAST_PING=$now
    if curl -s -o /dev/null --max-time 5 "$PING_URL"; then
        resume_auto_paused
        GRACE_UNTIL=$(( $(date +%s) + 20 ))
    fi
}

while true; do
    ytq_load_config
    ytq_lock
    ytq_load
    reap
    expire
    auto_check
    auto_resume
    schedule
    ytq_save
    if (( ${#Q_STATE[@]} == 0 )); then
        exec 8>&-             # release the worker slot first, so ytq-add can start a new worker
        ytq_unlock
        exit 0
    fi
    ytq_unlock
    sleep 1
done
