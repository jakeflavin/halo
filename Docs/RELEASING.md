# Releasing

How a new version of Halo gets from `main` to people's Macs. Only maintainers release.

Halo has one channel, stable. Every release goes to everyone through the updater.

## Version numbers

- `MARKETING_VERSION` is the version people see (`0.1.0`). It comes from the tag.
- `CURRENT_PROJECT_VERSION` is the build number. In CI it is the run number, so it always goes up. Sparkle compares build numbers.

The values in `Config/Base.xcconfig` are only for local builds.

## Cutting a release

1. Make sure `main` is green in CI.
2. Move the `[Unreleased]` notes in `CHANGELOG.md` under a new `## [X.Y.Z]` heading and commit. The release notes are taken from that section, so the heading must match the tag without the `v`.
3. Tag and push:

   ```bash
   git tag v0.1.0
   git push origin v0.1.0
   ```

4. The `release` workflow (`.github/workflows/release.yml`) runs `Scripts/release.sh`, which:
   1. builds Release with the version from the tag;
   2. signs with the Developer ID certificate in a temporary keychain;
   3. sends the app to Apple's notary service and staples the ticket;
   4. makes `Halo.dmg` with `dmgbuild`, using the layout and background in `Scripts/dmg`, then signs and notarizes it;
   5. signs the update with Sparkle's `sign_update`;
   6. writes `sparkle.json` (version, build, update signature, length, minimum macOS).

   The workflow then creates the GitHub release with `Halo.dmg` and `sparkle.json` attached and the notes from `CHANGELOG.md`.
5. The Site workflow then writes `Site/appcast.xml` fresh from all the releases with `Scripts/appcast.py` and publishes `Site/` to GitHub Pages at https://jakeflavin.github.io/halo/. Nothing is committed to `main`.
6. Check the release page, download the DMG on a clean account, and open it. There should be no Gatekeeper warning.

## Secrets the workflow needs

Set these once in the repository's Settings › Secrets and variables › Actions.

| Secret | What it is |
|---|---|
| `APPLE_TEAM_ID` | The team the Developer ID certificate belongs to |
| `MACOS_CERT_P12` | Developer ID Application certificate and key, exported as .p12, base64 |
| `MACOS_CERT_PASSWORD` | Password of that .p12 |
| `NOTARY_KEY` | App Store Connect API key (.p8), base64 |
| `NOTARY_KEY_ID` | That key's ID |
| `NOTARY_ISSUER` | The issuer ID from App Store Connect › Users and Access › Integrations |
| `SPARKLE_PRIVATE_KEY` | Sparkle EdDSA private key (from `generate_keys -x`) |

## One-time setup

1. **Sparkle key.** Run Sparkle's `generate_keys --account halo` once. It keeps the private key in the login keychain and prints the public key. Put the public key in `SPARKLE_PUBLIC_KEY` in `Config/Base.xcconfig`, which becomes `SUPublicEDKey` in `Info.plist`. Export the private key with `generate_keys --account halo -x <file>` and store it as the `SPARKLE_PRIVATE_KEY` secret. Until the public key is set, Halo never checks for updates, and `Scripts/release.sh` stops because the key is missing from the build.
2. **Keep a copy of the private key** in a password manager. If it is lost, people can't update until they download a new build by hand.
3. **GitHub Pages.** In Settings › Pages, set the source to GitHub Actions, so the Site workflow can publish.

## Before the Developer ID certificate exists

Releases can be signed with a development certificate instead:

```bash
SIGN_IDENTITY="Apple Development" APPLE_TEAM_ID=… Scripts/release.sh v0.1.0
```

That build is not notarized. macOS blocks its first open: people open System Settings › Privacy & Security and click **Open Anyway** once. Permissions survive updates because the signing team stays the same, and updates still check the Sparkle signature. Once the Developer ID exists, the next release is notarized and reaches everyone through the updater.

## Releasing by hand

If CI is down, run the same script on a Mac with the Developer ID certificate and the Sparkle key in its keychain:

```bash
xcrun notarytool store-credentials halo-notary   # once
APPLE_TEAM_ID=… NOTARY_PROFILE=halo-notary Scripts/release.sh v0.1.0
```

Then create the release by hand with `build/release/Halo.dmg` and `build/release/sparkle.json` attached (`gh release create`), and run the Site workflow from the Actions tab.
