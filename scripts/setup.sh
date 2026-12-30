#!/data/data/com.termux/files/usr/bin/bash
# =============================================================================
# setup.sh — one-line setup for Share to Termux (run inside Termux).
#
#   curl -fsSL https://raw.githubusercontent.com/ndu-ik/sharetotermux/main/scripts/setup.sh | bash
#
# 1. Update packages, upgrade apt, install yt-dlp (ffmpeg comes with it) and termux-api.
# 2. Storage access and external app access.
# 3. Download every script in the repo's scripts/ folder to ~/Download and make them executable.
# 4. Download the APKs from the latest release to ~/storage/shared.
# 5. Start the notification panel and add it to ~/.bashrc.
# 6. Start the queue watcher (fallback for the Android test app) and add it to ~/.bashrc.
#
#   curl -fsSL https://raw.githubusercontent.com/ndu-ik/sharetotermux/main/scripts/setup.sh | bash -s -- --scripts-only
#
# --scripts-only: only step 3 (replace the scripts in ~/Download). Skips the rest.
#
# Answers yes to all prompts.
# =============================================================================
set -u

SCRIPTS_ONLY=0
if [[ "${1:-}" == "--scripts-only" ]]; then
    SCRIPTS_ONLY=1
fi

REPO="ndu-ik/sharetotermux"
RAW="https://raw.githubusercontent.com/$REPO/main/scripts"
API="https://api.github.com/repos/$REPO/releases/latest"
SCRIPT_DIR="$HOME/Download"
LIST_API="https://api.github.com/repos/$REPO/contents/scripts?ref=main"
YES=(-y -o Dpkg::Options::=--force-confnew)

if [[ $SCRIPTS_ONLY -eq 0 ]]; then
echo "== 1. Packages =="
pkg update "${YES[@]}" && pkg install "${YES[@]}" apt && pkg install "${YES[@]}" yt-dlp termux-api
if ! command -v yt-dlp >/dev/null 2>&1; then
    echo "yt-dlp did not install. Check the network and run the setup again."
    exit 1
fi
if ! command -v ffmpeg >/dev/null 2>&1; then
    pkg install "${YES[@]}" ffmpeg || { echo "ffmpeg did not install. Run the setup again."; exit 1; }
fi

echo
echo "== 2. Storage and external apps =="
if [[ -d "$HOME/storage/shared" && -d "$HOME/storage/downloads" ]]; then
    echo "Storage already set up."
else
    echo "Allow the storage permission that appears."
    termux-setup-storage
    for _ in $(seq 1 15); do
        [[ -d "$HOME/storage/shared" && -d "$HOME/storage/downloads" ]] && break
        sleep 1
    done
    if [[ ! -d "$HOME/storage/shared" ]]; then
        echo "Storage is still not set up. Run 'termux-setup-storage', allow access, then run the setup again."
        exit 1
    fi
fi
mkdir -p "$HOME/.termux"
if ! grep -qs '^allow-external-apps *= *true' "$HOME/.termux/termux.properties"; then
    echo "allow-external-apps = true" >> "$HOME/.termux/termux.properties"
fi
termux-reload-settings 2>/dev/null || true

echo
fi

echo "== 3. Scripts =="
mkdir -p "$SCRIPT_DIR"
# Ask GitHub for every .sh file in scripts/ first, so a failed listing deletes nothing.
names="$(curl -fsSL "$LIST_API" 2>/dev/null | grep -o '"name": *"[^"]*\.sh"' | sed 's/.*"\([^"]*\.sh\)"/\1/')"
if [[ -z "$names" ]]; then
    echo "Could not list the scripts. Check the network and run the setup again."
    exit 1
fi
# Delete the old .sh files in ~/Download before downloading the new ones.
rm -f "$SCRIPT_DIR"/*.sh
while IFS= read -r f; do
    if curl -fsSL "$RAW/$f" -o "$SCRIPT_DIR/$f"; then
        chmod +x "$SCRIPT_DIR/$f"
        echo "  $f"
    else
        echo "  FAILED: $f"
    fi
done <<< "$names"

if [[ $SCRIPTS_ONLY -eq 0 ]]; then
echo "== 4. Apps from the latest release =="
urls="$(curl -fsSL "$API" 2>/dev/null | grep -o '"browser_download_url": *"[^"]*\.apk"' | sed 's/.*"\(https[^"]*\)"/\1/')"
if [[ -z "$urls" ]]; then
    echo "No release with APKs found yet. Skipped."
else
    while IFS= read -r url; do
        name="$(basename "$url" | sed 's/%20/ /g')"
        if curl -fsSL "$url" -o "$HOME/storage/shared/$name"; then
            echo "  $name  ->  ~/storage/shared"
        else
            echo "  FAILED: $name"
        fi
    done <<< "$urls"
fi

echo
echo "== 5. Notification panel =="
LINE="bash \"\$HOME/Download/ytq-panel.sh\" show >/dev/null 2>&1; bash \"\$HOME/Download/ytq-panel.sh\" watch >/dev/null 2>&1 &"
touch "$HOME/.bashrc"
sed -i '/ytq-panel\.sh" \(show\|watch\)/d' "$HOME/.bashrc"
echo "$LINE" >> "$HOME/.bashrc"
echo "Added to ~/.bashrc."
bash "$SCRIPT_DIR/ytq-panel.sh" show >/dev/null 2>&1
bash "$SCRIPT_DIR/ytq-panel.sh" watch >/dev/null 2>&1 &
echo "Notification panel shown and watcher started."

echo
echo "== 6. Queue watcher =="
# Fallback for apps that write to ~/storage/downloads/ShareToTermux/queue.
# The watcher picks up files the app's trigger did not handle.
QLINE="bash \"\$HOME/Download/queue-process.sh\" --watch >/dev/null 2>&1 &"
sed -i '/queue-process\.sh" --watch/d' "$HOME/.bashrc"
echo "$QLINE" >> "$HOME/.bashrc"
bash "$SCRIPT_DIR/queue-process.sh" --watch >/dev/null 2>&1 &
echo "Queue watcher started."

fi

echo
if [[ $SCRIPTS_ONLY -eq 1 ]]; then
    echo "Scripts updated. Restart the queue watcher to use them."
else
    echo "Setup complete. Install the APKs from ~/storage/shared, then restart Termux."
fi
