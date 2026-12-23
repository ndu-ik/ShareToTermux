#!/data/data/com.termux/files/usr/bin/bash
# =============================================================================
# setup.sh — one-line setup for Share to Termux (run inside Termux).
#
#   curl -fsSL https://raw.githubusercontent.com/ndu-ik/sharetotermux/main/scripts/setup.sh | bash
#
# 1. Installs curl, updates Termux, installs yt-dlp and ffmpeg (yes to prompts).
# 2. Sets up shared storage and allows external apps.
# 3. Downloads the scripts to ~/Download and makes them executable.
# 4. Copies the APKs from the latest GitHub release to ~/storage/shared.
# 5. Adds the notification panel to ~/.bashrc (once).
# =============================================================================
set -u

REPO="ndu-ik/sharetotermux"
RAW="https://raw.githubusercontent.com/$REPO/main/scripts"
API="https://api.github.com/repos/$REPO/releases/latest"
SCRIPT_DIR="$HOME/Download"
SCRIPTS=(ytq-lib.sh ytq-add.sh ytq-worker.sh ytq-ctl.sh ytq-panel.sh ter2.sh ter2-audio.sh ter2-cut.sh)
OPTS=(-y -o Dpkg::Options::=--force-confnew)

echo "== 1. Packages =="
pkg install -y curl >/dev/null 2>&1 || true
pkg update "${OPTS[@]}" && pkg install "${OPTS[@]}" apt && pkg install "${OPTS[@]}" yt-dlp ffmpeg termux-api
if ! command -v yt-dlp >/dev/null 2>&1 || ! command -v ffmpeg >/dev/null 2>&1; then
    echo "yt-dlp or ffmpeg did not install. Check the network and run the setup again."
    exit 1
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
echo "== 3. Scripts =="
mkdir -p "$SCRIPT_DIR"
for f in "${SCRIPTS[@]}"; do
    if curl -fsSL "$RAW/$f" -o "$SCRIPT_DIR/$f"; then
        chmod +x "$SCRIPT_DIR/$f"
        echo "  $f"
    else
        echo "  FAILED: $f"
    fi
done

echo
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
LINE="bash \"\$HOME/Download/ytq-panel.sh\" watch >/dev/null 2>&1 &"
touch "$HOME/.bashrc"
# Replace any older panel line so there is one, and it is the watcher.
sed -i '/ytq-panel\.sh" \(show\|watch\)/d' "$HOME/.bashrc"
echo "$LINE" >> "$HOME/.bashrc"
echo "Added to ~/.bashrc (keeps the notification alive)."

echo
echo "Setup complete. Install the APKs from ~/storage/shared, then restart Termux."
