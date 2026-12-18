# agent-cam

A zero-dependency macOS CLI (`cam`) and [Agent Skill](skills/cam/SKILL.md) that lets coding agents grab still frames, timestamped burst contact sheets, or short video + audio clips directly from any connected camera (USB webcams, built-in FaceTime cameras, HDMI capture cards, or iPhone Continuity Camera).

Written in a single Swift file against native `AVFoundation`, `AVAssetWriter`, and `CoreGraphics` — no Homebrew packages, no `ffmpeg`, no background daemon, and the camera LED stays off when idle.

## Requirements

- macOS 13+ (macOS 14+ for `systemPreferredCamera` & Continuity Camera support)
- Apple Command Line Tools (`xcode-select --install`) for `swiftc`

## Install

```bash
git clone https://github.com/jakecadams/agent-cam.git
cd agent-cam
./install.sh
```

`install.sh` compiles `cam` locally into `~/.local/bin/cam` (avoiding macOS Gatekeeper quarantine prompts) and installs the skill to `~/.agents/skills/cam` (plus a symlink at `~/.claude/skills/cam` if Claude Code is present).

Options:
- `./install.sh --bin-dir /usr/local/bin` — install binary to a custom directory
- `./install.sh --no-skill` — install only the CLI
- `./install.sh --link` — symlink the skill directory straight to your local clone

If you manage skills separately with the `skills` CLI:
```bash
npx skills add jakecadams/agent-cam
```

## Quick Start

```bash
# Check permissions, connected cameras/mics, config, and PATH
cam doctor

# List physical cameras & audio inputs (excludes screen-capture devices)
cam list

# Grab a 1080p JPEG frame -> prints saved file path
cam snap

# Grab 6 frames (0.5s apart) + a timestamped contact sheet (great for image-only agents)
cam burst

# Record a 5s 720p @ 15fps H.264 + AAC MP4 clip (video + audio by default)
cam clip 5
```

Every capture command prints the primary file path to `stdout` (so `open "$(cam snap)"` works), or structured metadata with `--json`.

## Commands

| Command | Description |
| --- | --- |
| `cam list [--json]` | List physical cameras and audio inputs, marking `[macos-default]` and `[active]` |
| `cam snap [options]` | Capture a single JPEG/PNG frame (default max height: `1080`) |
| `cam burst [count] [interval] [options]` | Capture `count` frames from one open session and stitch a labeled contact sheet (`sheet.jpg`) |
| `cam clip [seconds] [options]` | Record an H.264 + AAC `.mp4` clip (default: `5s`, `720p`, `15fps`, audio on) |
| `cam config [show\|path\|get <k>\|set <k> <v>\|reset]` | View or edit persistent settings |
| `cam doctor [--json]` | Diagnose macOS permissions, devices, config, cache, and `PATH` |

### Common Flags

```text
-d, --device <name>       Camera name substring or "system" (default: macOS preference)
--audio-device <name>     Mic name substring, "system", or "match_video"
--no-audio / --audio      Disable or enable mic audio on clips
-o, --output <path>       Save to a specific file or directory (bypasses rolling cache)
--max-height <px>         Max output height (default: 1080 snap/burst, 720 clip)
--fps <n>                 Video framerate for clip (default: 15)
--quality <0.1-1.0>       JPEG quality for snap/burst (default: 0.85)
--warmup <sec>            Auto-exposure settle time before capture (default: 0.8)
--interval <sec>          Seconds between burst frames (default: 0.5)
--sheet / --no-sheet      Toggle contact sheet generation on burst (default: on)
--confirm                 Force Allow/Cancel confirmation popup (default: on in config)
--notify / --no-notify    Override macOS notification banner
--no-fallback             Fail instead of falling back if configured device is unplugged
--json                    Output structured JSON metadata
```

## Camera & Mic Selection

By default, `cam` is camera-agnostic and follows macOS's system preferences (`AVCaptureDevice.userPreferredCamera` / `systemPreferredCamera` for video and `AVCaptureDevice.default(for: .audio)` for audio).

Switch cameras for one capture:
```bash
cam snap --device "iPhone"
cam clip 5 --device "Logitech" --audio-device match_video
```

Or set a persistent preference (with automatic fallback to macOS's default camera if that device is unplugged):
```bash
cam config set video_device "Logitech"
cam config set audio_device match_video   # use the active camera's built-in mic
cam config set video_device system        # revert to macOS system default
```

## Configuration & Environment Variables

Config is stored at `~/.config/cam/config.json` (or `$XDG_CONFIG_HOME/cam/config.json`) and created automatically on first run:

```json
{
  "agent_policy": "explicit",
  "audio_device": "system",
  "audio_enabled": true,
  "burst_count": 6,
  "burst_interval": 0.5,
  "burst_sheet": true,
  "cache_dir": "~/.cache/cam",
  "clip_duration": 5,
  "clip_fps": 15,
  "clip_max_height": 720,
  "confirm": true,
  "notify": true,
  "retention_days": 7,
  "snap_max_height": 1080,
  "snap_quality": 0.85,
  "video_device": "system",
  "warmup_seconds": 0.8
}
```

Captures without `-o` are written to `~/.cache/cam` (or `$XDG_CACHE_HOME/cam`) and automatically pruned once older than `retention_days`.

Supported environment overrides (precedence: CLI flag > env var > config file):
- `CAM_DEVICE`
- `CAM_AUDIO_DEVICE`
- `CAM_AUDIO_ENABLED`
- `CAM_NOTIFY`
- `CAM_AGENT_POLICY`
- `CAM_CACHE_DIR`
- `XDG_CONFIG_HOME`, `XDG_CACHE_HOME`

## Privacy & macOS Permissions

- **Built-in confirmation gate (`confirm: true` by default):** Before opening the camera or mic, `cam` opens a native macOS **Allow / Cancel** dialog naming the exact camera (and microphone for clips). Pressing Return does not approve it—you must explicitly click **Allow**—so typing in another window cannot accidentally trigger capture, and unanswered dialogs auto-cancel after 60 seconds. There is intentionally no `--no-confirm` CLI flag; to disable prompts permanently, run:
  ```bash
  cam config set confirm false
  ```
- **Camera & Microphone permissions (TCC):** macOS grants access to the parent terminal or IDE app running `cam`. The first capture triggers the standard macOS approval dialog; run `cam doctor` anytime to inspect permission status.
- **Notifications:** `notify` defaults to `true`, sending a macOS notification banner whenever capture starts. If notifications don't appear, check **System Settings → Notifications → Script Editor**.
- **Agent trigger policy:** `agent_policy` defaults to `"explicit"` — the bundled skill instructs agents to capture only when you directly ask. To let agents capture proactively when visual context helps (still prompting/notifying), run:
  ```bash
  cam config set agent_policy proactive
  ```

## Uninstall

```bash
./uninstall.sh          # removes binary and skill symlinks, keeps config & cache
./uninstall.sh --purge  # also removes config and cached captures
```

## License

[MIT](LICENSE)
