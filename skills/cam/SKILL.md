---
name: cam
description: Capture still frames, timestamped burst contact sheets, or short video+audio clips from connected macOS cameras using the local `cam` CLI. Use when the user asks you to look through the camera, take a photo/frame/snapshot, capture a burst/sequence, or record a video clip from their webcam or Continuity Camera.
---

# cam — Local macOS Camera Capture

Use the `cam` CLI to capture still frames, burst contact sheets, or short H.264 + AAC MP4 clips from connected macOS cameras. It requires zero external dependencies, follows macOS system camera and microphone preferences by default, and automatically falls back if a preferred camera is unplugged.

## 1. Privacy & Trigger Policy (Check First)

Before capturing, respect `agent_policy` in the user's config (check with `cam config get agent_policy`):

- **`explicit` (default):** Only capture when the user explicitly asks you to look, snap a frame, take a burst, or record a clip. Never activate the camera or microphone proactively mid-task.
- **`proactive`:** You may capture when physical visual context directly helps solve the active task.
- **Confirmation popup (`confirm: true` by default):** Before activating the camera or mic, `cam` displays a native macOS **Allow / Cancel** dialog (auto-cancels after 60s). If the user clicks Cancel or it times out, stop immediately — do not retry automatically and never run `cam config set confirm false` unless the user explicitly asks you to disable confirmation prompts.
- **Notifications:** Never pass `--no-notify` on agent-initiated captures unless the user explicitly asks for silent capture. The macOS notification is the user's live cue that capture started.

## 2. Choose the Right Mode

| Need | Command | Output |
| --- | --- | --- |
| Inspect a static scene (desk, whiteboard, hardware, LED, screen) | `cam snap` | Single JPEG (up to 1080p) |
| Inspect motion/changes or hear audio (clients that read `.mp4`) | `cam clip 5` | 720p @ 15fps H.264 + AAC `.mp4` |
| Inspect motion/changes as images (clients that only read images) | `cam burst 6 --interval 0.5` | Timestamped contact sheet `sheet.jpg` + individual `frame-NN.jpg` files |
| Inspect available cameras, mics, and active defaults | `cam list` | Physical video & audio inputs (excludes screen capture) |
| Check permissions, devices, config, and PATH | `cam doctor` | Setup diagnostics |

## 3. Running Captures & Inspecting Output

1. Run the capture command (pass `--json` when you want structured metadata including dimensions, device name, and all burst frame paths):
   ```bash
   cam snap --json
   cam burst 6 --interval 0.5 --json
   cam clip 5 --json
   ```
   Without `--json`, stdout prints the primary output file path directly (`snap-*.jpg`, `clip-*.mp4`, or `burst-*/sheet.jpg`).
2. Immediately inspect the saved file using your file/image/video reading tool:
   - For `snap`: read the `.jpg` path.
   - For `burst`: read `sheet.jpg` first to see the full sequence in one read; if you need full detail from a specific moment (e.g., `#4`), read `frame-04.jpg` in the same directory.
   - For `clip`: read the `.mp4` directly if your client supports video; otherwise use `cam burst` instead.
3. Captures default to `~/.cache/cam/` (or `$XDG_CACHE_HOME/cam`) and auto-prune after 7 days (`retention_days`). Only pass `-o <path>` when the user wants a file saved to a specific path.

## 4. Common Flags & Configuration

- Target a specific camera or mic by name substring (never hardcode device indices):
  - `cam snap --device "Logitech"` or `cam snap --device "FaceTime"` or `cam snap --device "iPhone"`
  - `cam clip 5 --audio-device match_video` (use the camera's built-in mic) or `--no-audio`
- Adjust quality or timing per capture:
  - `--max-height 1080`, `--fps 30`, `--quality 0.9`, `--warmup 1.2`
  - `--no-sheet` (burst individual frames only)
- Update persistent settings (`~/.config/cam/config.json` or `$XDG_CONFIG_HOME/cam/config.json`):
  - `cam config show`
  - `cam config set <key> <value>` (e.g., `video_device`, `audio_device`, `audio_enabled`, `notify`, `agent_policy`, `retention_days`)
  - `cam config reset`

## 5. Troubleshooting

- **Permission errors:** Run `cam doctor` to see exact status. macOS grants Camera and Microphone permissions to the host terminal/app; if denied, tell the user which permission to enable under **System Settings -> Privacy & Security** and stop.
- **Dark or washed-out first frame:** Retry with a longer auto-exposure warmup, e.g., `cam snap --warmup 1.5`.
