# Security

## Reporting a problem

Please report security problems privately, not in a public issue.

1. Go to the [Security tab](https://github.com/jakeflavin/halo/security) of the repository.
2. Choose **Report a vulnerability**, or go straight to the [private report form](https://github.com/jakeflavin/halo/security/advisories/new).
3. Describe the problem, the Halo version and macOS version, and the steps to reproduce it.

You'll get a reply within a week. Fixes ship in the next release, and the advisory is published once people have had time to update.

## Supported versions

Only the latest release gets fixes. Halo updates itself, so most people are on the latest version.

## What counts

- Anything that sends video, audio, transcripts or captures off your Mac.
- Anything that turns on the camera, microphone or screen recording without you knowing, or without the on-screen Allow when an agent asks.
- Ways for another user or process on the Mac to use Halo's agent connection.
- Ways for an agent to read files outside Halo's own captures.
- Updates that could be swapped for something else.

## The sensitive parts

- **Camera, microphone and screen recording.** Halo asks macOS for each one the first time it is needed. Video goes only to the screen and to on-device checks, and is saved only when you take a snapshot or record. [Docs/PRIVACY.md](Docs/PRIVACY.md) lists every permission and everything stored.
- **The local MCP server for agents.** It is off by default and has no network port. When you turn it on in Settings › Agents, Halo opens a Unix socket in its Application Support folder. The socket is readable and writable by your user only (0600, in a 0700 folder), and Halo checks the user of every connection. An agent can't turn on the camera, microphone or screen recording without an on-screen Allow each time, and every agent action is listed in Settings for 7 days. [Docs/ARCHITECTURE.md](Docs/ARCHITECTURE.md) describes how it works.

## How Halo is built to stay safe

- No account, analytics or crash reporting. The only network call is Sparkle's update check.
- Updates are signed with an EdDSA key and checked by Sparkle before they install.
- Debug hooks for test scripts are compiled into Debug builds only, never into releases.
