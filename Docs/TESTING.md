# Testing

## Every change

1. `swift test --package-path HaloKit`.
2. Release build, launch, open the preview from the menu bar and with the shortcut. The camera must show.
3. For the feature touched, walk its AC in FEATURES.md on the real screen.
4. Any UI change: look at every surface it touches before handing over. In a Debug build, send commands with `swift Scripts/debug.swift <command>` (the full list is in `Halo/Support/DebugHooks.swift`): `settings:N` and `winsnap:<prefix>` draw each Settings section and every open Halo window; `open`, `showcontrols`, `drawer:<zoom|ring|compare|meeting|record>`, `kind:<face|screen|window>`, `width:280`, `popout`, `circle`, `firstrun` and `tray:<path>` reach the other states. Check at the narrowest panel (280 pt) and the circle mirror, and for clipped, wrapped or crowded text. These renders do not show Liquid Glass or the camera picture: glass, hover and the menu are checked on the real screen.

## Speed (F-02, F-15)

Release build only. Read the `os_signpost` intervals in Instruments (Points of Interest) or, after opening the preview, `/usr/bin/log show --last 2m --info --predicate 'subsystem == "com.jakeflavin.halo"'` (`log show`, not `log stream`: a stream never ends in a script).

| Measure | Target *(starting value)* |
|---|---|
| Click → panel visible | ≤ 50 ms |
| Click → first frame, cold | ≤ 600 ms |
| Click → first frame, warm | ≤ 1 refresh (17 ms) |
| Format switch on zoom | no black frame |
| Memory while previewing | ≤ 60 MB |
| CPU while previewing with checks | ≤ 8% of one core |
| CPU with camera off | 0% |

Take each measure 5 times and log the median in the commit message when it changes.

Measured on a 13-inch M1 MacBook Pro (8 GB, macOS 27), Release build, built-in camera, opened through the Control Center path:

| Measure | Result | |
|---|---|---|
| Panel visible | 8–14 ms; 65 ms on the first open before the launch warm-up was added | Pass |
| First frame, warm | 16–38 ms | About one refresh |
| First frame, cold | 1.2–1.4 s | Over target: the built-in camera itself takes this long to start. The panel and the blurred last frame show at once, so the wait is visible but not blank. Stay warm (30 s) covers repeat opens. |
| Memory, camera off | 21 MB footprint | Pass |
| CPU, camera off | 0% | Pass |
| CPU while previewing, checks off | 6.8% | Pass |
| CPU while previewing, light check on | 12–13% | Over target. Most of it is the small check frame the camera makes for every frame, not Vision: halving the check rate to 2 a second saved under 1%. |
| Memory while previewing | 119 MB checks off, 140 MB light check on | Over target. Footprint: about 62 MB malloc, 30 MB graphics and IOSurface, 15 MB Vision. Open item. |
| Memory after closing | 71 MB | Vision's model stays loaded once a check has run. |

## Recording (F-20 to F-23)

Debug builds take script commands (ARCHITECTURE.md, debug hooks), so clips, GIFs, Save for AI and trims can be checked without clicking. Send them with `swift Scripts/debug.swift <command>`. Read results with `/usr/bin/log show --last 1m --info --predicate 'subsystem == "com.jakeflavin.halo" && category == "debug"'`. The `snap:` command renders the controls offscreen for a layout check; glass and AppKit controls draw flatter or as placeholders there, so look on the real screen too.

Checked by script on the built-in camera: face clip saved as H.264 .mp4 at 1280×720 in the capture folder and a card appears in the capture tray; GIF 640 px wide; Save for AI folder with transcript.txt and pictures; trim from 1.86 s to 1.2 s replaced the file only after the export; closing the preview ends a clip.

Capture tray, checked by script in a Debug build: a snapshot and a face clip each add a card; the tray window sits at the screen's bottom right above the Dock and resizes for Play (420 pt wide) and the transcript, then back; Trim to 1–4 s saved a 3 s file into the same card; Copy put the file on the clipboard; GIF made; Move to Trash sent the clip and the still to the Trash and the tray closed when empty. Cards drawn with hover on to check the layout. Still to check by hand on the real screen: hover, dragging a card into another app, Edit opening Preview, and the system trim bar inside the card.

Checked by a person at the real screen (permissions only a person may grant):
- First clip with sound: macOS asks for the microphone; then the transcript asks for speech recognition.
- Screen recording, whole screen and one window, with and without the bubble; the bubble shows in the file but not in a Zoom or Meet share started before recording.
- Copy for AI pasted into Claude desktop and claude.ai: the text and the pictures arrive.
- Trim with the system control (drag the ends, Trim, then the file is shorter).

## Agents (F-24)

Scripted in a Debug build with Settings › Agents on: pipe JSON-RPC lines into `Halo.app/Contents/MacOS/halo-mcp` and answer the prompt with the `allow` and `deny` debug hooks.

| Check | Result |
|---|---|
| initialize, tools/list, list_captures, get_latest_capture | Pass |
| check_appearance with the camera off asks for show_preview | Pass |
| show_preview: Don't Allow closes the panel again; Allow opens it | Pass |
| check_appearance with the camera on gives framing and light | Pass |
| take_snapshot after Allow returns the picture and saves the file | Pass |
| start_recording face (no mic), stop_recording, get_latest_capture with key frames | Pass |
| Helper with Halo quit opens Halo; with agents off answers every request with an error after 5 s | Pass |

Still to check by hand on the real screen: the Allow drawer's look; adding Halo to Claude Code with the Settings line and asking "take a snapshot"; a screen recording started by an agent (needs Screen Recording permission); mic and speech prompts on first use.

## Release kit (F-25)

| Check | Result |
|---|---|
| Release build links Sparkle, signs and verifies (`codesign --verify --deep --strict`) | Pass |
| Updater stays off with no `SPARKLE_PUBLIC_KEY` (no menu item, no request) | Pass |
| dmgbuild makes Halo.dmg (about 4 MB) holding Halo.app, Applications, background and volume icon | Pass |
| `swift Site/source/render.swift` writes every share image; `check` renders the whole page at 1280 and 390 pt | Pass, looked at |
| Workflows parse; CI and Site skip while the repository is private | Parsed; not run on GitHub yet |
| `Scripts/release.sh` end to end | Pass: 0.1.0 with a development certificate, 0.1.1 with Developer ID and notarization (run locally) |

Still to check by hand: the DMG window in Finder, light and dark; the site on a phone; the update key and first release.

## Screen sharing (F-03)

On every macOS update: share the screen in Zoom or Meet and record it with ⌘⇧5 while the panel, the mirror window and the ring light are open. None may appear. If it fails, open an issue.

## Hardware

Built-in FaceTime HD camera always. Continuity Camera and a USB camera when one is on hand; say which were not checked.
