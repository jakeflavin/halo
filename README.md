<p align="center"><img src="Site/assets/readme-banner.png" alt="Halo: your camera in the menu bar" width="720"></p>

# Halo

A camera mirror for your Mac's menu bar. Click the ring or press ⌥` and your camera is on screen at once: check how you look before a call, or zoom in with a ring light for contacts and makeup.

**[Download Halo](https://github.com/jakeflavin/halo/releases/latest/download/Halo.dmg)** · [Website](https://jakeflavin.github.io/halo/) · Free and open source · macOS 26 or later · Apple Silicon

<p align="center"><a href="Site/assets/demo.mp4"><img src="Site/assets/demo-poster.jpg" alt="Watch the 20-second demo" width="640"></a><br><a href="Site/assets/demo.mp4">Watch the 20-second demo</a></p>

## What it does

<img src="Site/assets/feature-preview.png" alt="The preview panel under the menu bar" width="100%">

| | |
|---|---|
| **Instant preview** | From the menu bar or a shortcut, in a fraction of a second. Controls sit on the video and fade when you don't need them. |
| **Mirror window** | Pop the preview out into a rectangle or circle that floats on top. |
| **Close-up** | Zoom to 5×, freeze the picture, compare with a snapshot, and turn the screen edges into a warm ring light. |
| **Meeting check** | Framing and light hints in plain words, a mic level check, and a preview that opens a minute before calendar meetings with a video link. |
| **Quick capture** | Snapshots, face clips, and screen recordings with your face in a bubble. Trim, make a GIF, or copy the transcript and key frames for an AI. |
| **AI agents** | An optional local MCP server. Agents can read your captures and, with your OK each time, use the camera, mic or screen. |
| **Cameras** | Built-in, iPhone Continuity Camera or USB. Center Stage and the system video effects. Shortcuts and a Control Center control. |

<img src="Site/assets/feature-closeup.png" alt="Close-up with the ring light" width="49%"> <img src="Site/assets/feature-meeting.png" alt="Meeting check" width="49%">
<img src="Site/assets/feature-capture.png" alt="A finished recording" width="49%"> <img src="Site/assets/feature-agents.png" alt="An agent asking to use the camera" width="49%">

## Install

1. Download [Halo.dmg](https://github.com/jakeflavin/halo/releases/latest/download/Halo.dmg) and drag Halo to Applications.
2. Open Halo. The ring appears in the menu bar. Click it, or press ⌥`. Early releases aren't notarized yet: if macOS says it can't check Halo, open System Settings › Privacy & Security and click **Open Anyway** once.
3. Allow camera access when macOS asks.

Halo checks for updates once a day. You can turn this off in Settings › General.

## Privacy

- Video stays on screen. Halo saves a file only when you press Snapshot or Record, or allow an agent's request.
- Transcripts are made on your Mac. There are no accounts, analytics or uploads.
- The only network request is the update check, to this project's website.
- The preview and mirror window ask macOS to stay out of screen shares. Test once with your meeting app.

[Docs/PRIVACY.md](Docs/PRIVACY.md) has the details.

## Use Halo with AI agents

Turn on Settings › Agents, then add Halo to your agent. Settings shows the exact line with a Copy button. For Claude Code:

```sh
claude mcp add halo -- "/Applications/Halo.app/Contents/MacOS/halo-mcp"
```

Agents get these tools: `list_captures`, `get_capture`, `get_latest_capture`, `check_appearance`, `take_snapshot`, `start_recording`, `stop_recording`, `show_preview` and `hide_preview`. Anything that turns on the camera, mic or screen recording shows an Allow request in the panel first.

## Build from source

You need a Mac with Apple Silicon, macOS 26 and Xcode 27.

```sh
git clone https://github.com/jakeflavin/halo.git
cd halo
Scripts/build.sh Release
```

`Scripts/bootstrap.sh` (run by `build.sh`) installs XcodeGen with Homebrew if needed and generates `Halo.xcodeproj`. Builds are signed ad hoc unless you add your own team; see [CONTRIBUTING.md](CONTRIBUTING.md).

## Docs

| | |
|---|---|
| [Docs/OVERVIEW.md](Docs/OVERVIEW.md) | What Halo is and the principles behind it |
| [Docs/FEATURES.md](Docs/FEATURES.md) | Every feature with its acceptance criteria |
| [Docs/ARCHITECTURE.md](Docs/ARCHITECTURE.md) | How it's built |
| [Docs/RELEASING.md](Docs/RELEASING.md) | How releases are made |
| [AGENTS.md](AGENTS.md) | Rules for coding agents working on Halo |

## License

Halo is free software under the [GNU General Public License version 3](LICENSE). Updates use [Sparkle](https://sparkle-project.org) (MIT).
