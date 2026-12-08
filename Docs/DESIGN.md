# Design

This file records the decided look. Open choices are marked **Open**.


## Rules

- **The video is the screen.** No title bars, frames or labels around the feed. Corners follow macOS 26 window radius.
- **Controls on glass (panel layout A, picked).** One strip of icon buttons on Liquid Glass at the bottom of the video: zoom, flip, guides, ring light, snapshot, then pop out after a divider. It fades out 2 s after the pointer leaves. The light dot sits top right. The camera list is in the right-click menu. Icons are SF Symbols.
- **Resize grip.** The panel's edges and bottom corners resize it with the system resize cursors. A small white two-line grip sits inside the bottom-right corner while the controls show, and fades with them; none over an open drawer.
- **One hint at a time.** Framing and light hints are a single short line in a glass capsule at the top of the video. Never more than one.
- **Plain words.** Short sentences, no jokes, no helper paragraphs.
- **Native.** System font (SF Pro), system controls in Settings, standard menu bar behaviour, standard shortcuts.
- **No floating windows.** Halo has two surfaces only: the menu bar panel and the mirror window. Everything else grows out of them as one surface: ring light width and warmth, the zoom slider, compare, the record choices, the before-meeting card and an agent's Allow request. The surface grows taller and the drawer is part of it: the video's bottom corners square off, the drawer continues the same shape underneath with no gap, and the glow goes round both (a drawer with its own glass and a gap read as a separate floating panel). Never a popover, card or window of its own. Settings is the one normal window, opened from the menu.
- **Capture tray: the one exception.** Finished snapshots and recordings do not show in the preview. They land in a tray at the bottom right of the screen, like CleanShot: a stack of cards, newest at the bottom, that floats over other apps on every Space and never takes focus from the app in front. Cards stay until closed.
- **Disabled, not hidden.** Features the camera can't do (Center Stage on a camera without it) are dimmed with the reason as a VoiceOver hint.

## Capture (F-20 to F-23)

- **Record button** on the strip, after Snapshot: click (or ⌘R) for a face clip, right-click for Record Screen…. While recording it becomes a stop button and a red dot with the time shows at the top of the video.
- **Record bar** (the form-style drawer looked unlike the app). Clicking Record turns the glass strip into a record bar, like the macOS screenshot toolbar, in the same glass and icon buttons: Cancel; Face clip, Whole screen, One window (the chosen one highlighted); icon toggles for face in a circle, microphone, system sound and show clicks (the screen-only ones hidden for a face clip); a red-dot Record button (Return). Esc cancels. One short capsule above it only when needed: Screen Recording access, or "After Record, click the window to record." ⌘R still starts a face clip straight away. On a small preview the bar uses narrower buttons and Record shows only its red dot; in the circle mirror the strip and the bar shrink and lift so their ends stay inside the circle.
- **The bubble** is the mirror window as a circle. During a screen recording its strip shrinks to the time and Stop, so the recording stays clean; before it starts, to a Cancel button.
- **Capture card** in the tray, 220 pt wide: the picture or the recording's first frame, rounded 10 pt, with a shadow. Drag the card into any app or Finder. On hover (icons only, no big buttons): a light veil, X at the top left, which moves the file to the Trash (one control for "I don't want this"; to keep a capture, leave it or drag it out), and small round icons at the bottom right: Copy and Edit (Preview, for Markup) for a snapshot, Play and Trim for a recording, then More. More holds the rest: Copy File, Copy for AI, Save for AI in a Folder, Make GIF, Show Transcript, Show in Finder (Open for a snapshot). A recording's length and transcript state show under the picture. Play and Trim grow the card to 380 pt with the system player; Show Transcript grows it to show the text with Copy. A short note ("Copied") shows on the card for a moment.

## Agents (F-24)

- **Allow request:** a drawer under the video in the panel, about 92 pt: "<agent> wants to <action>." with Don't Allow (Esc), Allow (prominent) and, for recordings, Allow for 10 Minutes. A system beep when it appears. Closing the panel is Don't Allow.
- **Settings › Agents:** one switch, the setup lines for Claude Code and the Claude desktop app with Copy, and the activity list with Clear.

## Signature

**The light is the brand (picked).** A warm ring of light (the ring light's warm white, about #FFE8C7) glows around the preview for a moment each time it opens, and around the mirror window while the ring light is on. The menu bar icon is a plain ring, filled while the camera is on. The app icon is that warm ring on a near-black tile.

## Name

**Halo** (picked). Folder `code/halo`, bundle ID `com.jakeflavin.halo`. Before going public, check the name against the video game of the same name.
