# Contributing to MusicFix

Thanks for your interest! MusicFix repairs Apple Music "split album" metadata,
and it's built to be extended — especially with new detection heuristics.

## Requirements

- macOS 13 or later
- A recent Swift toolchain (Swift 5.9+; developed against Swift 6.x)
- Music.app — only needed to test against your *live* library; the test suite and
  demo mode run entirely offline.

## Build, test, run

```bash
swift build
swift test          # 150+ unit tests, no Music.app required
swift run musicfix fix --demo        # exercise the CLI against synthetic data
swift run MusicFixApp                # launch the GUI in Demo mode
```

## Architecture

Read [SCAFFOLD.md](SCAFFOLD.md) first — it explains the module layout and, most
importantly, the seam that keeps everything testable: all Music.app access hides
behind the `ScriptRunner` / `MusicLibrary` protocols, so detection, merging,
undo, and checkpointing are exercised against `InMemoryMusicLibrary` with no live
library. Only `AppleScriptLibrary` (via `OSAScriptRunner`) actually talks to
Music.app.

## Adding a detector (the most common contribution)

Detection strategies are pluggable. To add one:

1. Create a type conforming to `SplitAlbumDetector` in
   `Sources/MusicFixCore/Detect/Heuristics/`:

   ```swift
   public struct MyDetector: SplitAlbumDetector {
       public let id = "my-detector"
       public let displayName = "My Strategy"
       public init() {}
       public func detect(in tracks: [Track]) -> [SplitAlbumGroup] { /* ... */ }
   }
   ```

2. Register it in `DetectorRegistry.standard()`
   (`Sources/MusicFixCore/Detect/SplitAlbumDetector.swift`).
3. Add tests using `[Track]` fixtures — see `DetectorTests.swift` for the pattern.

The AppleScript layer is also testable without Music.app: inject a
`FakeScriptRunner` that returns canned output (see `AppleScriptLibraryTests.swift`
and `BatchUpdateTests.swift`).

## Guidelines

- **Add tests** for behavior changes. The bar is that `swift test` stays green.
- **Match the surrounding style** — doc comments on public API, small focused
  types, deterministic output from detectors.
- **Nothing writes to the library without a reviewable `MergePlan`**, and every
  merge must remain reversible (capture prior state → `MergeUndo`). Preserve that
  invariant.
- Keep the AppleScript generation in pure, testable string-producing functions.

## Pull requests

1. Fork and branch from `main`.
2. Make your change with tests; ensure `swift build` and `swift test` pass.
3. Open a PR describing the change and, for detectors, the kind of split it
   catches and how false positives are avoided.

By contributing you agree that your contributions are licensed under the
project's [MIT License](LICENSE).
