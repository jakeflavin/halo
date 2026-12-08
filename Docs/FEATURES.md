# Features

This is the full list of what version 1.0 does. If a feature is not in this file, it is not in 1.0.

Each feature has an ID (`F-xx`) so code, tests, commits and other docs can refer to it. **Acceptance criteria (AC)** say what "done" means. Numbers marked *(starting value)* are first guesses, tuned with real use, and each lives in one place in the code (`Tuning.swift`).

## Feature map

| Area | Features |
|---|---|
| Baseline | F-00 Project baseline |
| Preview | F-01 Menu bar preview, F-02 Fast start, F-03 Mirror window, F-04 Global shortcut, F-17 Shortcuts and Control Center |
| Close-up | F-05 Zoom, F-06 Ring light, F-07 Flip, F-18 Freeze frame, F-19 Compare with snapshot |
| Meeting check | F-08 Framing guides, F-09 Light check, F-10 Before-meeting preview, F-16 Mic check |
| Camera | F-11 Camera picker, F-12 Video effects, F-13 Snapshot |
| Capture | F-20 Face clip, F-21 Screen and face bubble, F-22 Transcript and Copy for AI, F-23 Trim and GIF |
| Agents | F-24 Local MCP server |
| Release | F-25 Public release kit |
| App | F-14 Settings and first run, F-15 Quality bar |

## 0. Project baseline

### F-00 Project baseline
A macOS 26 app (Swift 6, SwiftUI with AppKit where it is faster or needed), a `HaloKit` Swift package for logic that can be tested without a camera, XcodeGen `project.yml`, local git.

AC
- `swift test --package-path HaloKit` passes.
- A Release build launches into the menu bar with no Dock icon.
- The camera usage string is plain: "Halo shows your camera so you can see yourself. Video stays on this Mac."

## 1. Preview

### F-01 Menu bar preview
A menu bar icon. Click it and a panel drops down showing the live camera, about 360 × 240 pt *(starting value)*, mirrored.

AC
- Left click opens and closes the panel. Esc or a click elsewhere closes it.
- Right click (or Control-click) opens a menu: camera list, Pop Out Mirror, Ring Light, Settings…, Quit.
- Controls (zoom, flip, guides, light, snapshot, pop out) sit on the video in a glass strip that fades out after 2 s *(starting value)* without the pointer, and back in on hover.
- The panel can be resized by dragging its bottom edge, either side or a bottom corner, 280 to 720 pt wide *(starting value)*. It keeps the camera's shape and stays under the menu bar icon. A small grip shows in the bottom-right corner while the controls show. ⌘+ and ⌘− make it bigger or smaller. The size is remembered.
- The menu bar icon shows a filled state while the camera is on.

### F-02 Fast start
Speed is the main feature. The capture session is built once at launch and kept stopped; opening the preview only starts it.

AC
- The panel appears within 50 ms of the click, before the camera is ready, showing the last frame seen (blurred and dimmed) or a plain dark fill.
- First live frame within 600 ms of the click when the camera is cold, on the built-in camera *(starting value; measured and logged with `os_signpost`)*.
- **Stay warm:** after the preview closes, the camera keeps running for 30 s *(starting value, setting: Off, 10 s, 30 s, 2 min)*, so reopening is instant (the first frame on the next screen refresh). The camera light is on for that time; the menu bar icon shows it.
- Video goes from the camera to the screen through `AVCaptureVideoPreviewLayer` only. Checks (F-08, F-09) read a separate low-resolution output at 4 frames a second *(starting value)* and never hold up the preview.
- The camera stops at once when the Mac sleeps, the screen locks or another app takes the camera exclusively.

### F-03 Mirror window
Pop the preview out into its own floating window.

AC
- From the panel's pop-out button, the right-click menu, or the mirror window's own shortcut if you set one (F-04).
- Floats above other windows (setting: Float on top, on by default) and on every Space, including next to full-screen apps.
- Shapes: rectangle or circle. Resizable from any edge with the camera's aspect ratio kept; the circle stays a circle. ⌘+ and ⌘− make it bigger or smaller, keeping its top-left corner.
- Drag anywhere on the video to move. Snaps to screen corners. Position, size and shape are remembered per display.
- Has the same controls as the panel. Closing it stops the camera (after stay warm).
- **Hidden from screen sharing and recordings:** the mirror window, the panel and the ring light never show in a shared screen or a screen recording (setting, on by default). Checked with a real Zoom or Meet screen share and with macOS screen recording; see ARCHITECTURE.md for why this needs checking on every macOS release.

### F-04 Global shortcut
A keyboard shortcut that shows or hides the preview from any app.

AC
- Default ⌥` (Option + backtick); changed in Settings with a shortcut recorder.
- It shows or hides the panel. While the mirror window is open, it shows or hides the mirror window instead, so one shortcut covers both.
- The mirror window can have its own shortcut too, unset by default.
- Works in every app with no Accessibility permission (Carbon `RegisterEventHotKey`).
- If the shortcut is taken by another app, Settings says so and keeps the old one.

## 2. Close-up

### F-05 Zoom
Zoom in on your face or eye for contacts and makeup.

AC
- Pinch on the trackpad, scroll with ⌘, the + and − keys, or the zoom control: 1× to 5× *(starting value)*.
- Double-click a spot to zoom to 3× centred on it; double-click again to go back to 1×.
- When zoomed, drag to move around the picture.
- Zoom is done on the preview layer (no extra processing). On zooming past 1.5×, the camera switches to its highest-resolution format so the close-up stays sharp, without a black frame.
- The zoom level shows briefly while changing ("2.5×"). 0 goes back to 1×. The zoom button opens a drawer with a zoom slider.

### F-06 Ring light
Turn the screen into a light for your face.

AC
- Toggle from the controls, the right-click menu or ⌘L while the preview is open.
- Draws a soft glow around the edges of the screen the preview is on: full light at the edge, fading to nothing toward the middle (the hard band looked bad and covered content), behind the preview window, above other windows. Width (Thin, Medium, Wide) and warmth (cool to warm white) in a drawer that grows out of the preview from the ring light button (DESIGN.md: no floating windows).
- Off when the preview closes, unless the pin in its drawer is on (keep the ring light on).
- Clicks pass through the band to the apps under it.

### F-07 Flip
Mirrored by default (like a mirror). A flip button shows you unmirrored, the way others see you on a call.

AC
- Flip toggles mirroring on the preview layer. The state is shown ("Mirror" / "As others see you") for 1.5 s.
- Remembered between launches.

### F-18 Freeze frame
Hold the picture still to look closely.

AC
- Space, a click on the video, or the freeze button holds the current frame. Space, a click or Esc lets it go.
- Zoom and pan still work on the frozen frame, at full camera resolution.
- A small "Paused" capsule shows while frozen. The camera keeps running underneath, so letting go is instant.

### F-19 Compare with snapshot
Put your last snapshot next to the live picture.

AC
- The compare button (shown once there is a snapshot) cycles: Off, Side by side, Overlay.
- Side by side splits the panel or mirror window: snapshot left, live right, both at the same zoom.
- Overlay fades the snapshot over the live picture, with a slider for how strong (default 50%).
- Uses the snapshot taken in this session, or pick any earlier one from the snapshot folder.

## 3. Meeting check

### F-08 Framing guides
Help you sit well in the frame.

AC
- A guides toggle shows thin lines: a rule-of-thirds grid, an eye line at one third from the top, and a centre line down the middle for symmetry (eyeliner, brows, a parting). Each line can be turned off in Settings.
- Using on-device face detection (Vision, from the 4 fps output), one hint shows when needed: "Move up a little", "Move down a little", "Move left", "Move right", "Move back a little", "Move closer". No hint when framing is fine.
- Hints wait 1 s *(starting value)* before showing, so they don't flicker while you move.

### F-09 Light check
Tell you when the light is bad and what to do.

AC
- From the 4 fps output: average face brightness and background brightness.
- One hint at a time: "Too dark. Turn on a light or use the ring light." (with a Ring Light button), "Bright light behind you. Face the window or close the blind.", "Light is uneven on your face." No hint when light is fine.
- A small light dot in the controls: green fine, amber hint showing. Tapping it shows the hint again.

### F-10 Before-meeting preview
Show the preview just before a call starts.

AC
- Off by default. Turning it on in Settings asks for Calendar access.
- One minute before *(setting: 1, 2 or 5 min)* an event that has a video link (Zoom, Meet, Teams, Webex, FaceTime in its URL, location or notes), the preview opens with the meeting name and time, and a Join button that opens the link.
- Only events you accepted or organised. Never for all-day events.
- Choose which calendars count in Settings.

### F-16 Mic check
See that your microphone works, and which one it is, before a call.

AC
- Off by default. Turning it on in Settings › Meeting check asks for microphone access; it is never asked before that. Once on, a mic button in the controls shows or hides the meter.
- A thin level meter along the bottom edge of the video, with the input's name ("MacBook Pro Microphone", "AirPods Pro") under the controls when they show.
- One hint at a time, only when it applies: "Your mic is muted." (system input muted or volume at zero) or "This mic hears nothing. Pick another input." (no signal at all for 5 s, which means a disconnected or wrong device). Quiet rooms show no hint.
- Choose the input from the camera menu's Microphone section; the choice changes the system input only if you ask (a separate "Use for calls" item), never silently.
- Audio is only measured, never recorded or stored. The mic stops with the camera.

## 4. Camera

### F-11 Camera picker
Pick between cameras.

AC
- Lists the built-in camera, Continuity Camera (iPhone), USB and other external cameras, by name.
- Switching keeps the preview open; the new camera's first frame replaces the old without a black gap where the camera allows.
- The choice is remembered. If that camera is missing, the built-in camera is used, and the remembered one is used again when it comes back.
- A camera plugged in or an iPhone placed on its mount shows up in the list without reopening.

### F-12 Video effects
Quick access to the system video effects, since these change how you look on every call.

AC
- Center Stage toggle when the camera supports it (`centerStageControlMode = .cooperative`), kept in sync if changed in Control Center.
- Portrait and Studio Light show their current state; tapping opens the system Video Effects panel (`AVCaptureDevice.showSystemUserInterface(.videoEffects)`), since apps can't switch them directly.
- Effects not supported by the current camera are shown dimmed with the reason as a VoiceOver hint.

### F-13 Snapshot
Take a still to compare looks or send to someone.

AC
- Snapshot button or ⌘S takes a still from the camera at full resolution, mirrored to match what you see (setting).
- A short white flash, a soft shutter sound (setting), and the still is copied to the clipboard and saved to the snapshot folder.
- **Snapshot folder** is chosen in Settings › Snapshot: Pictures (default, `~/Pictures/Halo`), Downloads and Desktop as one-click choices, or Other… with a folder picker. The choice is kept across launches (a security-scoped bookmark, so it still works if the app is sandboxed later). If the folder is gone, the next snapshot asks for a new one instead of failing silently.
- Option-click the button for a 3 s timer.
- The still lands in the capture tray at the bottom right of the screen (see Capture): drag it into another app, Copy, Edit in Preview, Show in Finder, Move to Trash or Close.

## 5. Shortcuts and Control Center

### F-17 Shortcuts and Control Center
AC
- App Intents for the Shortcuts app and Spotlight: Show Halo, Hide Halo, Pop Out Mirror, Take Snapshot, Turn Ring Light On/Off, Switch Camera (with a camera parameter).
- A control for Control Center and the menu bar (macOS 26 Controls): tap to show or hide the preview.
- Each runs without bringing the app forward or showing a Dock icon.

## 6. Capture

Quick recordings to send to a person or an AI, built after the meeting preview (ROADMAP M6). Nothing fancy: record, stop, send.

All captures go to the captures folder (the snapshot folder from F-13, renamed "Captures folder" in Settings), are copied to the clipboard as a file, and land in the **capture tray** at the bottom right of the screen, like CleanShot. Each capture is a card: drag it into any app or Finder; hover for small icons: X moves it to the Trash; Copy and Edit for a still; Play and Trim for a recording; More for Copy for AI, GIF, transcript and Show in Finder. Cards stack, newest at the bottom, and stay until closed. The tray floats over other apps without taking focus and is left out of Halo's own screen recordings.

While recording, the menu bar icon turns red and shows the elapsed time; click it, or press ⌥` then Stop, to stop. Recording never slows the live preview: video is encoded by the Mac's hardware encoder off the main thread.

### F-20 Face clip
A short video of yourself, with sound.

AC
- Record button in the panel and mirror window controls (and ⌘R while either is open). A 3-2-1 count shows on the video first (setting).
- Records the camera at up to 1080p and the chosen mic. Mirrored or not to match Flip (F-07); a setting can save it unmirrored.
- Up to 5 min *(starting value)*; a gentle note at 4:30.
- H.264 .mp4 by default for anywhere-plays; HEVC as a setting for smaller files.
- Asks for microphone access on the first recording if the mic check (F-16) hasn't already.

### F-21 Screen and face bubble
Record a demo: your screen with your face in a circle.

AC
- Click Record in the preview's strip (or Record Screen… in the menu bar icon's menu, or Shortcuts): the record choices grow out of the preview. Pick Face Clip, Whole Screen or One Window (click to pick), and for the screen whether to show your face in a circle.
- The face bubble is the circle mirror window (F-03): drag to move, resize from the edge, before or during recording. Without the face, the bubble is hidden.
- Mic on by default; system sound off by default (toggle before starting).
- Asks for Screen Recording permission the first time, with one line saying why.
- The bubble appears in Halo's own recordings even though Halo hides its windows from other apps' screen sharing (F-03). If a call is sharing your screen at the same time, the bubble shows there too while you record; the record sheet says so.
- Clicks can be highlighted with a small ring (setting, off by default).

### F-22 Transcript and Copy for AI
Make recordings easy to read and to hand to an AI.

AC
- After each recording with sound, an on-device transcript is made (Speech framework, no network) and saved next to it as `.txt`, with a `.vtt` caption file. It shows in the capture card (More › Show Transcript) and can be copied.
- **Copy for AI** copies the transcript with timestamps plus 4–8 key frames (picked at scene changes, at most 1280 px wide) to the clipboard, ready to paste into an AI chat. Checked by pasting into Claude desktop and claude.ai; where a chat takes only one item, **Save for AI** writes the same set into a folder next to the recording.
- Transcription runs after recording, never during, and can be turned off.

### F-23 Trim and GIF
AC
- The capture card has Trim: drag the start and end on the timeline (system trimming control), then Save, which keeps the original until the trim is saved.
- Export GIF: the trimmed part, up to 20 s *(starting value)*, 640 px wide, 15 fps, saved next to the recording and copied to the clipboard.

## 7. Agents

### F-24 Local MCP server
Let AI agents on this Mac (Claude Code, Claude desktop and others that speak MCP) use Halo. Built last (ROADMAP M7).

AC
- Off by default. Settings › Agents turns it on and shows the setup to paste into an agent, with a Copy button.
- Local only: a small helper inside the app that the agent starts (MCP over stdio) and that talks to the running app. No network port, nothing leaves the Mac.
- Tools:
  - `list_captures`, `get_capture` (transcript, key frames as images, file path, length), `get_latest_capture`.
  - `check_appearance`: framing and light hints as text (F-08, F-09), no image.
  - `take_snapshot`: a camera photo returned as an image.
  - `start_recording` (face or screen) and `stop_recording`.
  - `show_preview`, `hide_preview`.
- **Anything that turns on the camera, mic or screen recording asks first:** an Allow / Don't Allow prompt, shown by opening the menu bar panel with the request in it (never a separate window), naming the agent and the action, every time (an "Allow for 10 minutes" choice for recordings). The camera light, flash and menu bar icon behave as if you had done it yourself.
- Reading captures and checking appearance don't ask, but only work while the server is on.
- Settings › Agents lists every agent action with its time, kept for 7 days.

## 8. Release

### F-25 Public release kit
Everything needed to make Halo a public open-source project worth sharing, ready while the repo is still private (ROADMAP M8).

AC
- Repo: README for the public (what it is, screenshots, install, build, privacy), LICENSE (GPL-3.0, as Chirp), AGENTS.md for coding agents, CONTRIBUTING, issue templates, no personal data anywhere, commits as the GitHub noreply address.
- Build: `Scripts/build.sh` (Debug and Release), `Scripts/release.sh` (versioned Release build, sign, notarize when a Developer ID exists, DMG with a designed background, Sparkle 2 update feed), GitHub Actions CI that builds and runs HaloKit tests on every push.
- Updates: Sparkle 2 with an appcast on the landing site (an exception to "Apple frameworks only", as in Chirp).
- Landing page in `Site/`, published with GitHub Pages when the repo goes public. The warm ring is its signature.
- Share assets: app icon set, social preview image (1280 × 640), featured images (one per main feature), App-Store-style screenshots, DMG background and volume icon.
- A short demo video (30–60 s) showing the preview opening, the ring light, a close-up, and a screen demo with the face bubble.

## 9. App

### F-14 Settings and first run
AC
- First run: a single small window with the app's name, one sentence, and a Continue button that asks for camera access, then opens the preview from the menu bar with an arrow to the icon. Shows the shortcut.
- If camera access is denied, the preview shows a short line and an Open System Settings button, never a blank frame.
- Settings (one window, sections by feature): General (open at login, show in Dock, shortcut), Camera (default camera, stay warm, resolution when zoomed), Mirror window (float on top, shape), Meeting check (guides, light check, before-meeting preview, calendars, lead time), Captures (folder: Pictures, Downloads, Desktop or Other…; shutter sound; mirror stills and clips; count-in; video format; transcripts), Agents (MCP on or off, setup, activity).

### F-15 Quality bar
AC
- Measured on a 13-inch M1 MacBook Pro, Release build: panel appears ≤ 50 ms, cold first frame ≤ 600 ms, warm first frame ≤ 1 screen refresh, app memory ≤ 60 MB while previewing *(starting values)*, no CPU use when the camera is off.
- With checks on, the app uses no more than 8% of one CPU core *(starting value)* while previewing.
- Every control has a VoiceOver label and a keyboard shortcut or Tab path. Reduce Motion turns off fades and zoom animation.
- Dark and light mode both look right; controls on the video stay readable over any picture.

## 10. Out of scope for 1.0

- Editing beyond trim (cuts, titles, zooms), uploading or share links. Captures are files; you send them with what you already use.
- Remote MCP or any network access for agents.
- Filters, beauty smoothing or backgrounds drawn by the app (the system effects cover this).
- A virtual camera for other apps.
- Manual exposure and white balance. macOS gives apps no exposure or white-balance control for the built-in camera, and changing only our preview would show a picture your call doesn't get. The light check (F-09) covers this instead.
- Opening from the notch.
- A see-through, click-through mirror window.
- iPhone or iPad versions.
