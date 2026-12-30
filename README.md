# Share to Termux

Two Android share apps that send YouTube links to a background download queue in Termux:

- **Video to Termux** (`video/`): adds links to the video queue (MKV, resolution from config).
- **Audio to Termux** (`audio/`): adds links to the audio queue (MP3).

Sharing a link adds it to the queue and returns straight away. No Termux window opens. A background worker downloads the files, and Android notifications report progress.

## Install

### 1. Termux packages

```sh
pkg install yt-dlp ffmpeg nodejs curl termux-api git
```

Also install the **Termux:API** app (F-Droid), and allow it to send notifications (Android 13+).

### 2. Allow Termux to run commands from other apps

```sh
mkdir -p ~/.termux
echo "allow-external-apps = true" >> ~/.termux/termux.properties
termux-reload-settings
```

### 3. Put the scripts in ~/Download

```sh
git clone https://github.com/ndu-ik/ShareToTermux ~/ShareToTermux
mkdir -p ~/Download
cp ~/ShareToTermux/scripts/*.sh ~/Download/
chmod +x ~/Download/*.sh
```

Files:

| File | Purpose |
|---|---|
| `ytq-lib.sh` | shared helpers (config, queue file, notifications) |
| `ytq-add.sh` | adds a link to the queue (called by the apps) |
| `ytq-worker.sh` | background worker: downloads, auto pause/retry, notifications |
| `ytq-ctl.sh` | terminal control: status, limits, pause, resume, retry, history |
| `ter2.sh` | video downloader (interactive, or `--app` for the queue) |
| `ter2-audio.sh` | audio downloader (interactive, or `--app` for the queue) |
| `queue-process.sh` | processes queue files from the test app; `--watch` is the fallback |

The config file `~/.yt-dlp-helper/ytq.conf` is created on first use:

```
RESOLUTION=480      default video resolution
QUEUE_AUDIO=2       simultaneous audio downloads
QUEUE_VIDEO=2       simultaneous video downloads
AUTO=1              auto pause on connection errors, resume when online
```

Change it by hand, or with `ytq-ctl.sh`:

```sh
~/Download/ytq-ctl.sh set q 3        # both queues
~/Download/ytq-ctl.sh set q a 2      # audio only
~/Download/ytq-ctl.sh set q v 4      # video only
~/Download/ytq-ctl.sh set r 720      # default resolution
~/Download/ytq-ctl.sh status
```

### 4. Install the apps

Build with GitHub Actions (download the APKs from the latest run's **Artifacts**), or build locally with `gradle assembleDebug`. Install both APKs. If an older "Share to Termux" app is installed, uninstall it first.

Open either app once and allow the "Termux: Run commands" permission when asked.

## Notes

- `~/Download/yt-share.sh` is no longer used by the apps. It can be deleted.
- The original `ytq.sh` (interactive) still works from a terminal, but it uses its own in-memory queue and is not connected to the apps.
- Logs: `~/.yt-dlp-helper/worker.log` and per-job logs in `~/.yt-dlp-helper/queue/logs/`.
- History: `ytq-ctl.sh history`.
