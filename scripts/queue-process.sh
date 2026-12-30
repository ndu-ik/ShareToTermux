#!/data/data/com.termux/files/usr/bin/bash
# Processes job files that the apps write to shared storage.
#
#   bash ~/Download/queue-process.sh <file.txt>   handle one file (sent by an app's trigger)
#   bash ~/Download/queue-process.sh --watch      check the queue every 5 seconds (fallback)
#
# Job files:
#   ytq-add      first line; the rest is the arguments for ytq-add.sh, one per line
#   anything else is logged only (used by the test app)
#
# Each file is claimed by moving it from queue/ to claimed/. A rename is
# atomic, so the trigger and the watcher can never both process the same file:
# whichever one moves it first does the work, and the other one skips it.

BASE="$HOME/storage/downloads/ShareToTermux"
QUEUE="$BASE/queue"
CLAIMED="$BASE/claimed"
LOG="$HOME/queue-process.log"

mkdir -p "$QUEUE" "$CLAIMED"
# The shared settings (ytq.conf, config.txt) live in ytq-lib.sh.
source "$HOME/Download/ytq-lib.sh"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
}

# Handles one file name from the queue folder. Returns 1 if it was skipped.
process_one() {
    name=$1
    case "$name" in
        *.txt) ;;
        *) return 1 ;;
    esac
    if ! mv "$QUEUE/$name" "$CLAIMED/$name" 2>/dev/null; then
        return 1   # already claimed by the other path, or gone
    fi

    first="$(head -n 1 "$CLAIMED/$name")"
    if [ "$first" = "ytq-add" ]; then
        mapfile -t ARGS < <(tail -n +2 "$CLAIMED/$name")
        YTQ_QUIET_DUPLICATE=1 bash "$HOME/Download/ytq-add.sh" "${ARGS[@]}" >> "$LOG" 2>&1
        log "ran ytq-add via $MODE for $name: ${ARGS[*]}"
    else
        log "processed $name via $MODE: $(cat "$CLAIMED/$name")"
    fi
    return 0
}

if [ "${1:-}" = "--watch" ]; then
    MODE=watcher
    # Only one watcher at a time: exit if another one is still running.
    PIDFILE="$HOME/.queue-watch.pid"
    if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
        exit 0
    fi
    echo $$ > "$PIDFILE"
    log "watcher started"
    while :; do
        ytq_apply_config_file >> "$LOG" 2>&1
        for f in "$QUEUE"/*.txt; do
            [ -e "$f" ] || continue
            process_one "$(basename "$f")"
        done
        sleep 5
    done
else
    MODE=trigger
    if ! process_one "${1:-}"; then
        log "skipped ${1:-}: already handled or not in queue"
    fi
fi
