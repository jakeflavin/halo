# Privacy

- **Camera:** video goes only to the screen and to on-device checks. It is saved only when you take a snapshot or record, to the folder you choose.
- **Screen Recording (F-21):** asked the first time you record your screen. Used only while you record.
- **Recordings (F-20, F-21):** saved only when you record, to the capture folder. The microphone is asked for on the first recording with sound if the mic check hasn't asked already; without it, clips are picture only.
- **Transcripts (F-22):** made on device with the Speech framework, which asks for speech recognition access the first time. If on-device recognition isn't available, no transcript is made; audio is never sent away. Saved next to the recording as .txt and .vtt, and can be turned off.
- **Agents (F-24):** off by default. Local only, no network port. An agent can't turn on the camera, mic or screen recording without an on-screen Allow each time. Every agent action is listed in Settings for 7 days, in `~/Library/Application Support/Halo/agent-activity.json`, and Clear removes it. Agents can read only Halo's own files in the capture folder. Snapshots and recordings an agent makes are saved there like your own; an agent's snapshot never touches the clipboard.
- **Microphone (F-16):** optional, off by default, asked only when you turn the mic check on. Only the level is measured; no audio is recorded or stored. It stops with the camera.
- **Calendar (F-10):** optional, off by default. Read only for event times, titles and links, on device. Nothing stored beyond the next event's ID.
- **Network:** one request only: Sparkle's update check to `https://jakeflavin.github.io/halo/appcast.xml`, once a day, in release builds that carry the update key. Sparkle sends the app and macOS versions with it, nothing else. Settings › General turns it off. Debug builds never check.
- **Stored:** settings in `UserDefaults`, the last blurred frame in memory only (never on disk).
- No account, analytics or crash reporting.
