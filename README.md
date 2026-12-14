# Share to Termux

A minimal Android app that adds itself to the share sheet for text. When you
share a link, it extracts the first `http(s)://` URL and runs
`~/bin/yt-share.sh <URL>` inside Termux.

## How it works

1. You share a link (for example from the YouTube app) and pick **Share to Termux**.
2. The app finds the first URL in the shared text.
3. It sends a RUN_COMMAND intent to Termux, which opens a terminal session and runs:
   `/data/data/com.termux/files/home/bin/yt-share.sh "<URL>"`
4. `yt-share.sh` pipes the link into `~/Download/ter2-audio.sh`.

## Setup (once)

1. Install **Termux** (the F-Droid build is recommended).
2. In Termux, allow external apps:
   ```sh
   mkdir -p ~/.termux
   echo "allow-external-apps = true" >> ~/.termux/termux.properties
   termux-reload-settings
   ```
3. Confirm the script exists and is executable:
   ```sh
   chmod +x ~/bin/yt-share.sh
   ```
4. Install this app (see Build below), open it once, and grant the
   **Termux: Run commands** permission when Android asks. If it does not
   ask, go to Android Settings → Apps → Share to Termux → Permissions, or
   check the Termux permission in Settings → Apps → Termux.

## Build

Open the project in Android Studio (Ladybug or newer), or from the command line with a local Gradle 8.7+:

```sh
gradle assembleDebug
```

The APK is in `app/build/outputs/apk/debug/`.

GitHub Actions also builds the APK on every push to `main` (see `.github/workflows/build.yml`). Download it from the workflow run's **Artifacts** section.

## Notes

- The script path is fixed to `~/bin/yt-share.sh`. Change `SCRIPT_PATH` in
  `ShareActivity.kt` if yours is elsewhere.
- The app does not show any UI; it finishes immediately after handing off to Termux.
- If nothing happens, check that `allow-external-apps` is set and that the
  permission was granted.
