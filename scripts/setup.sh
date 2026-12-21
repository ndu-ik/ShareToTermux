#!/data/data/com.termux/files/usr/bin/bash
# =============================================================================
# setup.sh — one-time setup for Share to Termux (run inside Termux).
#
#   bash ~/Download/setup.sh
#
# 1. Updates Termux and installs yt-dlp and ffmpeg (answers yes to prompts).
# 2. Gives Termux access to shared storage, if not already set up.
# 3. Allows other apps to run commands in Termux.
# =============================================================================
set -u

echo "== 1. Packages =="
pkg update -y -o Dpkg::Options::=--force-confnew \
  && pkg upgrade -y -o Dpkg::Options::=--force-confnew \
  && pkg install -y yt-dlp ffmpeg \
  || { echo "Package install failed. Check the network and run this script again."; exit 1; }

echo
echo "== 2. Storage =="
if [[ -d "$HOME/storage/shared" && -d "$HOME/storage/downloads" ]]; then
    echo "Storage links already set up:"
    ls -la "$HOME/storage/shared" "$HOME/storage/downloads" 2>/dev/null | head -n 4
else
    echo "Storage links missing. Allow the permission prompt that appears."
    termux-setup-storage
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        [[ -d "$HOME/storage/shared" && -d "$HOME/storage/downloads" ]] && break
        sleep 1
    done
    if [[ -d "$HOME/storage/shared" && -d "$HOME/storage/downloads" ]]; then
        echo "Storage is set up."
    else
        echo "Storage is still not set up. Run 'termux-setup-storage' again and allow access, then re-run this script."
        exit 1
    fi
fi

echo
echo "== 3. Allow external apps =="
mkdir -p "$HOME/.termux"
if grep -qs '^allow-external-apps *= *true' "$HOME/.termux/termux.properties"; then
    echo "Already enabled."
else
    echo "allow-external-apps = true" >> "$HOME/.termux/termux.properties"
    echo "Enabled."
fi
termux-reload-settings 2>/dev/null || echo "termux-reload-settings not found; restart Termux to apply."

echo
echo "Setup complete."
