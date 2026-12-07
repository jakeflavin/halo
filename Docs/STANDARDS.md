# Standards

- Swift 6 strict concurrency. Camera work on the engine's own serial queue; UI on the main actor. No `DispatchQueue.main.sync`.
- Nothing on the main thread may wait on the camera: no `startRunning()`, `stopRunning()`, `lockForConfiguration()` or format change there.
- Every tuning number lives in `HaloKit/Tuning.swift`, named, with a comment on what it controls.
- Logic that can be tested without a camera goes in HaloKit, with tests.
- Apple frameworks only. No third-party packages.
- User-facing text follows DESIGN.md: short, plain, no jokes.
- Doc changes in the same commit as the code they describe. No date lines in docs.
