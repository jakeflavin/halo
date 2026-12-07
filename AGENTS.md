# Working on Halo

These are the rules for anyone changing Halo, people and coding agents alike. Read this file first, then the doc for the area you're touching. Where code and docs disagree, the docs say what should be true: fix the code, or update the doc in the same change.

## What Halo is

A Mac menu bar app (Swift 6, AppKit and SwiftUI, AVFoundation) that shows your camera at once: a quick look before a call, or a close-up mirror with zoom and a ring light. It also makes quick captures (a face clip, or your screen with your face in a bubble) and has an optional local MCP server for AI agents.

**Scope:** Apple Silicon, macOS 26 or later, one person's own Mac. No servers, accounts or analytics.

## Never

- **Never slow the preview.** Nothing sits between the camera and the screen but `AVCaptureVideoPreviewLayer`. Nothing on the main thread waits on the camera. Check the speed table in [Docs/TESTING.md](Docs/TESTING.md) after any camera or window change.
- **Never add a floating window.** Halo has two surfaces, the menu bar panel and the mirror window. Everything else grows out of them. Settings is the one normal window ([Docs/DESIGN.md](Docs/DESIGN.md)).
- **Never make a network call** other than Sparkle's update check. Video, audio, transcripts and captures stay on the Mac ([Docs/PRIVACY.md](Docs/PRIVACY.md)).
- **Never add third-party code.** Apple frameworks only. Sparkle, for updates, is the one exception.
- **Never let an agent turn on the camera, mic or screen recording** without the on-screen Allow ([Docs/FEATURES.md](Docs/FEATURES.md), F-24).
- **Never commit personal data, keys, signing settings or machine paths.** `Config/Local.xcconfig` is ignored for a reason.

## Read before you touch

| You're changing | Read |
|---|---|
| Anything | [Docs/OVERVIEW.md](Docs/OVERVIEW.md), [Docs/STANDARDS.md](Docs/STANDARDS.md) |
| A feature's behaviour (F-xx and its acceptance criteria) | [Docs/FEATURES.md](Docs/FEATURES.md) |
| Any window, control, icon or text | [Docs/DESIGN.md](Docs/DESIGN.md) |
| The camera, windows, targets, the MCP server or files | [Docs/ARCHITECTURE.md](Docs/ARCHITECTURE.md) |
| Permissions, network calls or anything stored | [Docs/PRIVACY.md](Docs/PRIVACY.md) |
| Tests and speed checks | [Docs/TESTING.md](Docs/TESTING.md) |
| Versions and releases | [Docs/RELEASING.md](Docs/RELEASING.md) |

## Layout

```
Halo/           the app: one folder per area (Camera, Windows, Capture, Agents, Settings, ...)
HaloKit/        pure logic with tests. No capture session code.
HaloControls/   the Control Center and menu bar control (WidgetKit)
HaloMCP/        halo-mcp, the MCP helper the agent starts
Shared/         code shared by the app and the control
Config/         build settings: version, Sparkle key, signing
Scripts/        build and release
Site/           the website and the update feed
Docs/           the docs above
```

`Halo.xcodeproj` is generated from `project.yml` and ignored by git. Don't edit it by hand.

## Set up and check a change

```bash
Scripts/bootstrap.sh                      # once: checks Xcode 27 and XcodeGen, runs xcodegen generate
xcodegen generate                         # again after changing project.yml
swift test --package-path HaloKit         # logic
Scripts/build.sh Debug                    # or Release; app in .dd/Build/Products/<configuration>/
```

Before you call a change done:

1. HaloKit tests pass, and new logic in HaloKit has a test.
2. The app builds with no new warnings.
3. You tried it in a Release build on a real screen, and walked the feature's acceptance criteria. UI changes are checked in light and dark.
4. Docs are updated in the same commit if behaviour, architecture, a setting, a permission or a network call changed. No date lines in docs.

## Style in one breath

Plain, short sentences in the app's text: no jokes, no metaphors. Swift 6 strict concurrency: camera work on the engine's queue, UI on the main actor. Every tuning number lives in `HaloKit/Tuning.swift`. Comments say why. Match the code around you. [Docs/STANDARDS.md](Docs/STANDARDS.md) has the details.
