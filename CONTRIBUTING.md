# Contributing to Halo

Thanks for helping. Bug reports, ideas, docs fixes and code are all welcome.

## Before you start

- **Bugs:** use the [bug form](https://github.com/jakeflavin/halo/issues/new?template=bug.yml).
- **Ideas:** use the [feature request form](https://github.com/jakeflavin/halo/issues/new?template=feature.yml).
- **Larger changes:** open an issue first, so we can agree on the approach before you spend time on it.
- **Security problems:** report them privately, as [SECURITY.md](SECURITY.md) explains.

Halo is a Mac app that keeps everything on your Mac. Changes that need a server, an account, analytics or third-party code (other than Sparkle for updates) won't be merged.

## Set up

You need a Mac with Apple Silicon, macOS 26 or later, Xcode 27, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) from [Homebrew](https://brew.sh) (`brew install xcodegen`).

```bash
git clone https://github.com/jakeflavin/halo.git
cd halo
Scripts/bootstrap.sh        # checks the tools and generates Halo.xcodeproj
Scripts/build.sh Debug      # or Release; runs the HaloKit tests first
```

The app lands in `.dd/Build/Products/<Debug|Release>/Halo.app`. You can also open `Halo.xcodeproj` in Xcode. It is generated from `project.yml` and ignored by git: run `xcodegen generate` (or `Scripts/bootstrap.sh`) again after pulling changes to `project.yml`.

With no signing team, builds are signed ad hoc and run on your Mac only, and macOS asks for camera access again after each rebuild. To sign with your own Apple team, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and put your team ID in it. That file is ignored by git.

## Making a change

1. Read [AGENTS.md](AGENTS.md). It has the rules for people and coding agents alike, and says which doc to read for each area.
2. Branch from `main`. Keep each pull request small and to one change.
3. Follow [Docs/STANDARDS.md](Docs/STANDARDS.md) and, for anything on screen, [Docs/DESIGN.md](Docs/DESIGN.md).
4. Check it:
   - `swift test --package-path HaloKit`
   - `Scripts/build.sh Release`, then try the change in that build on a real screen
   - after a camera or window change, the speed checks in [Docs/TESTING.md](Docs/TESTING.md)
5. Update the docs in the same pull request if behaviour, architecture, settings, permissions or network calls changed.
6. Open the pull request and fill in the template. CI runs the HaloKit tests and a build.

## Commits

Short subject in the imperative ("Keep the mirror window on every Space"), with the feature ID if there is one, and a body that says why if it isn't obvious. Coding agents may add a `Co-Authored-By` line.

## Licence

By contributing, you agree your contribution is released under the [GPL-3.0](LICENSE), the same as the rest of Halo.

## Conduct

Be kind and assume good intent. See the [Code of Conduct](CODE_OF_CONDUCT.md).
