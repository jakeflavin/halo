# Architecture

## Targets

| Target | What |
|---|---|
| `Halo` (app) | Menu bar app, `LSUIElement` (no Dock icon unless the setting is on). AppKit for the status item, panel, mirror window and ring light windows; SwiftUI inside them for controls and Settings. |
| `HaloControls` (WidgetKit extension) | The Control Center / menu bar control (F-17). Its intent posts a distributed notification the running app listens for, so the app is never brought forward (`allowedExecutionTargets` would do this directly but needs macOS 27). Shortcuts and Spotlight intents live in the app target and run in the app. |
| `halo-mcp` (command-line helper in the app bundle) | The MCP server (F-24). Started by the agent over stdio; passes lines to the running app over a Unix socket. Opens Halo in the background if it isn't running. |
| `HaloKit` (Swift package) | Pure logic with tests: framing and light rules (F-08, F-09), meeting link detection (F-10), zoom maths, warm-timer state, settings model. No AVFoundation session code. |

Apple frameworks only: AVFoundation, AVKit, ScreenCaptureKit, Speech, Vision, ImageIO, EventKit, Carbon (hot key), ServiceManagement (open at login), App Intents and WidgetKit (F-17). No third-party code.

## The fast path (F-02)

```
AVCaptureDevice ─▶ AVCaptureSession ─┬─▶ AVCaptureVideoPreviewLayer  (panel / mirror window)
                                     ├─▶ AVCaptureVideoDataOutput    (160×90 BGRA, 4 fps, own queue → checks)
                                     ├─▶ AVCapturePhotoOutput         (snapshot, F-13)
                                     └─▶ AVCaptureAudioDataOutput     (mic level only, F-16; added only when the mic check is on)
```

- **One `CameraEngine`**, an actor-isolated owner of the session, made at launch: device discovery, inputs and outputs added, `commitConfiguration()` done, not running. Opening the preview only calls `startRunning()` on the engine's serial queue.
- **One preview layer, moved, not rebuilt.** The panel and the mirror window share a single `AVCaptureVideoPreviewLayer`, re-parented between hosting views. Rebuilding a layer costs a frame or more.
- **The panel shows before the camera.** The status item click orders the panel front first, then starts the camera. The last frame seen (a small, blurred `CGImage` taken from the check output as the preview closes) fills the panel until the layer has a frame. The check output's connection is enabled only while a check is on or for that one closing frame, so a plain preview costs no per-frame work in the app.
- **Stay warm.** Closing the preview starts a timer (`WarmTimer`, in HaloKit). The session stops when it fires. Reopening cancels it. Sleep, screen lock and `AVCaptureSessionWasInterrupted` stop at once.
- **Checks never block video.** The data output has `alwaysDiscardsLateVideoFrames = true`, asks the camera to scale to 160×90 (macOS supports width and height in `videoSettings`), and drops frames to 4 fps before any work. Vision face detection runs on that buffer.
- **Zoom on the layer.** macOS has no `videoZoomFactor`, so zoom is a transform on the preview layer (GPU only). Past 1.5×, the engine switches `activeFormat` to the largest one inside `beginConfiguration`/`commitConfiguration`, keeping the session running.
- **Measure.** `os_signpost` intervals: click → panel visible, click → first frame (via `AVCaptureVideoPreviewLayer` session `isRunning` + first sample on the data output), format switch. TESTING.md has the numbers.

- **Freeze (F-18)** holds the latest full-resolution frame from the photo output in a layer over the preview; the session keeps running, so letting go costs nothing.
- **Compare (F-19)** draws the snapshot in its own layer beside or over the preview layer; the live layer is never copied or processed.

## Meeting check (F-08, F-09, F-10, F-16)

- **Checks** (`Checks.swift`) run on the analysis queue: Vision face rectangles on the 160×90 frame, then face, background and half-face brightness read straight from the BGRA bytes. Results go through `HintDebouncer` (HaloKit) on the main actor. Face detection runs only when framing hints or the light check are on.
- **One hint at a time**, chosen by `AppModel.hint`: mic, then light, then framing.
- **Mic check** (`MicCheck.swift`) adds the mic input and an `AVCaptureAudioDataOutput` to the camera session only while the check is on and allowed, so it starts and stops with the camera. Level is RMS in dBFS; mute and zero volume come from Core Audio on the same device. "Use for Calls" sets the system's default input, only when chosen.
- **Before-meeting preview** (`Meeting/CalendarWatcher.swift`) checks EventKit every 20 s and on calendar changes, and opens the panel without taking keyboard focus.

## Snapshot (F-13)

A still from `AVCapturePhotoOutput` (or the frozen frame, if frozen), flipped when "save mirrored" is on and the preview is mirrored, copied to the clipboard, and written as JPEG (quality 0.92) to `CaptureFolder`: Pictures/Halo by default, Downloads, Desktop, or an Other… folder kept as a bookmark. A missing folder makes the next snapshot ask for a new one. The camera's own (unmirrored) still becomes the compare snapshot (F-19).

## Capture (F-20 to F-23)

`Recorder` starts and stops recordings (one at a time) and hands the file to `CaptureView`; `Snapshot` hands it saved stills. `CaptureView` adds a card to `CaptureTray`, which owns the tray: an `NSPanel` (`.nonactivatingPanel`, `.floating`, `canJoinAllSpaces` + `fullScreenAuxiliary`) pinned to the bottom right of the screen with the pointer, sized to its SwiftUI cards, ordered out when empty. Each card's actions (play, trim, transcript, GIF, Copy for AI, Move to Trash) work on that card's file by id. Play and Trim use an `AVPlayerView` inside the card.

- **Face clip** (`FaceRecorder`): an `AVCaptureMovieFileOutput`, and the mic input if the mic check hasn't added it, join the running session when the record button is pressed, during the 3-2-1, so recording starts about 0.8 s after the count instead of 1.3 s. They leave the session when the clip ends, so the preview path is untouched the rest of the time. The camera writes QuickTime to a temporary file; a passthrough `AVAssetExportSession` rewraps it as .mp4 into the capture folder (no re-encode). H.264 or HEVC; mirrored to match Flip unless the setting saves unmirrored. Closing the preview ends a clip; an outside click doesn't close the panel while recording.
- **Screen and bubble** (`ScreenRecorder`): ScreenCaptureKit `SCStream` with an `SCRecordingOutput` writing .mp4 straight to the capture folder, with the mic (`captureMicrophone`) and optional system sound. Whole screen records the display under the pointer with Halo's windows left out except the bubble. One window: the next click picks the window under the pointer (`CGWindowListCopyWindowInfo`, front to back); the stream records that window's area of its display, showing only that window and the bubble. The bubble is the mirror window turned into a circle; it switches `sharingType` to `.readOnly` while recording so Halo's own stream includes it, and back afterwards, and its shape and pop-out state are put back. The menu bar icon shows a stop square and a click stops.
- **Transcript** (`Transcriber`): `SFSpeechURLRecognitionRequest` with `requiresOnDeviceRecognition`, run after the recording ends; a recognizer without on-device support is skipped, never sent to a server. Words are grouped into caption lines (`Transcript` in HaloKit) and saved as .txt and .vtt next to the recording.
- **Copy for AI** (`AIExport`): samples small frames across the file, scores each by how much it differs from the one before, and picks the start plus the biggest changes (`KeyFrames` in HaloKit; fewer for very short clips). The clipboard gets the text item first (name, length, frame times, timed transcript), then each picture as its own item. Save for AI writes the same into a "<name> for AI" folder.
- **Trim:** the player (`AVPlayerView`) takes the video area of the surface while playing or trimming; trimming uses its system control. Save exports the range with passthrough to a hidden temporary file in the same folder and swaps it in with `replaceItemAt`, so the original stays until the trim is written; the transcript is made again.
- **GIF** (`GIFMaker`): `AVAssetImageGenerator` frames at 15 fps, 640 px wide, up to the first 20 s, written with ImageIO, copied as GIF data plus the file URL.
- **Shortcuts:** Record Face Clip, Record Screen and Stop Recording intents.
- **Debug hooks** (`DebugHooks`, Debug builds only): a distributed notification `com.jakeflavin.halo.debug` carries commands (open, clip, stop, gif, ai, trimto:a-b, snap:path) so recording can be tested from a script without clicking. Not compiled into Release.

## Agents (F-24)

- **Transport:** the agent starts `Contents/MacOS/halo-mcp`, which passes newline-delimited JSON-RPC between stdio and a Unix socket at `~/Library/Application Support/Halo/agent.sock`. The socket exists only while Settings › Agents is on. It is 0600 in a 0700 folder, and `AgentServer` checks each connection's user with `getpeereid`. No network port. A Unix socket was chosen over XPC because the app is not sandboxed and a socket needs no launchd service or Mach name.
- **Protocol:** a small hand-written MCP layer in HaloKit (`JSON`, `MCPSession`, `AgentTools`, `ToolResult`), tested without the app. It answers `initialize` (2025-03-26, 2025-06-18, 2025-11-25) and `server/discover` (2026-07-28), `ping`, `tools/list` and `tools/call`. The official Swift MCP SDK was not used: the layer is about 300 lines and stays Apple-frameworks-only.
- **Tools:** `AgentBridge` runs each tool on the main actor. The app owns every permission and every Allow prompt, so the helper can never use the camera by itself. `ask` opens the panel without focus and the `.agent` drawer, one request at a time, Don't Allow after 60 s. If the panel was closed when the question came, Don't Allow closes it again so the camera goes off. "Allow for 10 Minutes" (`AgentGrants`) covers recordings only.
- **Activity:** `AgentLog` writes `agent-activity.json` in Application Support, entries older than 7 days dropped on load and save.
- **Debug hooks** add `allow` and `deny` so the prompt can be answered from a script.

## Release (F-25)

- **Updates:** `Updater` wraps Sparkle 2 (`SPUStandardUpdaterController`). It starts 5 s after launch so it never slows the first preview, and only in Release builds whose Info.plist has both `SUFeedURL` and `SUPublicEDKey` (from `SPARKLE_PUBLIC_KEY` in `Config/Base.xcconfig`). Check for Updates… appears in the menu and Settings › General only when it is running.
- **Scripts:** `bootstrap.sh` checks the Mac and generates the project; `build.sh` tests HaloKit and builds Debug or Release; `release.sh` makes the signed DMG and `sparkle.json`; `appcast.py` writes the feed from GitHub releases. Docs/RELEASING.md has the steps.
- **Workflows:** CI (HaloKit tests and an unsigned Release build), Release (on a `v*` tag) and Site (GitHub Pages with the feed). CI and Site skip while the repository is private.
- **Site:** `Site/index.html` and `Site/assets/site.css`, no build step. Share images and the DMG background are HTML in `Site/source/`, rendered by `swift Site/source/render.swift` with the Mac's WebKit. Product pictures are drawn, never camera captures, so no one's face is in the repository. The demo video (`Site/assets/demo.mp4`, 20 s) was made the same way: the site's CSS animated frame by frame in WebKit, a soundtrack synthesized in Python, encoded with ffmpeg; its working files stay in the git-ignored `brag-output/`.

## Hidden from screen sharing (F-03)

Every app window sets `sharingType = .none`. This has not always been honoured by screen capture on recent macOS releases, so it is a **known risk**: TESTING.md has a manual check with a real screen share and a screen recording, run on every macOS update. If it fails, the setting says so plainly instead of promising something it can't do.

## Windows

| Window | Type |
|---|---|
| Panel (F-01) | `NSPanel`, non-activating, borderless, attached under the status item. Not `MenuBarExtra`: it rebuilds its content on open, which costs time. |
| Mirror (F-03) | `NSPanel`, borderless, `.floating` level, `canJoinAllSpaces` + `fullScreenAuxiliary`, circle via a layer mask. |
| Ring light (F-06) | One borderless window per screen, level just below the preview, `ignoresMouseEvents = true`, drawn as a stroked rect. |
| Settings, first run | SwiftUI `Settings` and a plain window. |

## Controls and keys

Both surfaces share one `PreviewHostView` (video layers, gestures) and one SwiftUI `PreviewOverlay` (strip, messages, drawer). The overlay only takes clicks on its controls (`OverlayHostingView` hit-tests against the frames the controls report); every other click reaches the video for freeze, double-click zoom, pan and moving the mirror window. All actions go through `PreviewController`, so a menu item, a key and a button do the same thing.

| Key (preview or mirror focused) | Action |
|---|---|
| Space, or a click on the video | Freeze / let go (F-18) |
| + / − / 0 | Zoom in, out, back to 1× (F-05) |
| F | Mirror / as others see you (F-07) |
| C | Cycle compare (F-19) |
| G | Guides on or off (F-08) |
| ⌘L | Ring light (F-06) |
| ⌘S, ⌥⌘S | Snapshot, snapshot after 3 s (F-13) |
| Esc | Let go of a freeze, then close a drawer, then close |

The menu bar icon always opens the panel. The global shortcut opens the panel, or the mirror window after a pop out, until "Back to Menu Bar" or closing the mirror with its × (F-04).

## Files (planned)

```
Halo/
  App/        HaloApp.swift, AppDelegate.swift, StatusItemController.swift
  Camera/     CameraEngine.swift, CameraList.swift, SnapshotTaker.swift, VideoEffects.swift
  Windows/    PreviewPanel.swift, MirrorWindow.swift, PreviewHostView.swift, RingLight.swift, FirstRunWindow.swift
  Controls/   PreviewOverlay.swift (strip, drawer, messages), HintView.swift
  Meeting/    CalendarWatcher.swift
  Settings/   SettingsView.swift, ShortcutRecorder.swift, HotKey.swift
HaloKit/
  Sources/HaloKit/  Framing.swift, Light.swift, MeetingLink.swift, Zoom.swift, WarmTimer.swift, Mirror.swift, Shortcut.swift, Tuning.swift
```
