# MusicFix — Scaffold & Architecture

## Goal

Apple Music ("Music.app", formerly iTunes) periodically rewrites library metadata
when its backend catalog changes. A common symptom: a single album gets **split**
— some tracks stay on `"Album"` while others move to `"Album (Deluxe Edition)"`,
or the `album artist` / `compilation` flag changes so the album fragments into two
groupings in your library.

MusicFix detects these splits and **merges** the fragments back into one coherent
album by rewriting the offending track metadata, with a human in the loop.

## Platform & language

- **Swift 5.9+ / Swift Package Manager**, macOS 13+.
- **AppleScript (OSA)** is the only supported way to read/write Music.app library
  metadata. We generate AppleScript source from Swift and execute it via `osascript`.
- Everything builds & tests with `swift build` / `swift test`. No Xcode project
  required. The GUI is a SwiftPM macOS executable using SwiftUI.

## Design principles

1. **The AppleScript boundary is the only impure part.** It hides behind protocols
   (`ScriptRunner`, `MusicLibrary`) so that *all* business logic — detection,
   merging, checkpointing — runs against an in-memory fake and is fully unit-tested
   with no live Music.app required.
2. **Detection is pluggable.** A `SplitAlbumDetector` protocol lets us swap the
   heuristic (string-normalization today; fuzzy edit-distance, audio fingerprint, or
   ML later) without touching the merge/UI layers. Detectors are registered in a
   `DetectorRegistry`.
3. **Nothing mutates the library without an explicit, reviewable plan.** Detection
   produces *suggestions*; the user approves/edits them into a `Scan` checkpoint;
   only then does the merger apply `MergePlan`s.
4. **Checkpoints are durable & re-editable.** Scans persist as JSON so a user can
   close the app, reopen a scan, change decisions, and apply later.

## Module map

```
Package.swift
SCAFFOLD.md                      ← this file
Sources/
  MusicFixCore/                  ← pure library; the heart of the system
    Models/
      Track.swift                ← immutable snapshot of a Music.app track
      TrackChanges.swift         ← a set of field edits to apply to one track
      AlbumKey.swift             ← grouping identity (artist + album)
      AlbumNormalizer.swift      ← strips "(Deluxe Edition)" etc. → canonical form
    Library/
      ScriptRunner.swift         ← protocol: run AppleScript source → String
      OSAScriptRunner.swift      ← real impl via /usr/bin/osascript
      MusicLibrary.swift         ← protocol: fetchTracks / updateTrack
      AppleScriptLibrary.swift   ← MusicLibrary over a ScriptRunner (script gen+parse)
      InMemoryMusicLibrary.swift ← test/dev fake; records all writes
    Merge/
      MergePlan.swift            ← compilation value + track ids to write
      MergeUndo.swift            ← per-track inverse receipt for reversal
      AlbumMerger.swift          ← applies MergePlans to a MusicLibrary (batched)
    Detect/
      SplitAlbumGroup.swift      ← one detected split (the two flag-fragments)
      SplitAlbumDetector.swift   ← protocol + DetectorRegistry
      Heuristics/
        CompilationDetector.swift  ← the built-in: group by title, flag mixed compilation
    Checkpoint/
      Scan.swift                 ← Codable checkpoint: groups + user decisions
      CheckpointStore.swift      ← load/save scans as JSON in a directory
  musicfix/                      ← the unified CLI (detect/merge/fix/undo/…)
    main.swift
  musicfix-detect/               ← CLI: scan library, print/save detected splits
    main.swift
  MusicFixApp/                   ← SwiftUI GUI tying detect + merge + checkpoints
    MusicFixApp.swift
    AppModel.swift
    ContentView.swift
Tests/
  MusicFixCoreTests/
    AlbumNormalizerTests.swift
    DetectorTests.swift
    AlbumMergerTests.swift
    AppleScriptLibraryTests.swift
    CheckpointTests.swift
    EndToEndTests.swift
```

## Data flow

```
                 ┌──────────────────────┐
   Music.app ◄───┤  AppleScriptLibrary  │  (osascript via ScriptRunner)
                 └──────────┬───────────┘
                            │ [Track] snapshot
                            ▼
                 ┌──────────────────────┐
                 │  SplitAlbumDetector  │  (heuristic, pluggable)
                 └──────────┬───────────┘
                            │ [SplitAlbumGroup]
                            ▼
                 ┌──────────────────────┐   save/load JSON
                 │   Scan (checkpoint)  │◄────────────────► CheckpointStore
                 │  + user decisions    │
                 └──────────┬───────────┘
                            │ approved groups → [MergePlan]
                            ▼
                 ┌──────────────────────┐
                 │     AlbumMerger      │──► updateTrack(...) ──► Music.app
                 └──────────────────────┘
```

## Key types (contracts)

- `protocol ScriptRunner { func run(_ source: String) throws -> String }`
- `protocol MusicLibrary { func fetchTracks() throws -> [Track]; func updateTrack(persistentID:String, changes:TrackChanges) throws }`
- `protocol SplitAlbumDetector { var id:String; var displayName:String; func detect(in:[Track]) -> [SplitAlbumGroup] }`
- `struct MergePlan { targetAlbum; targetAlbumArtist?; trackIDs; perTrackOverrides }`
- `struct Scan: Codable { id; createdAt; detectorID; groups:[ScanGroup] }`

## Why this is testable despite AppleScript

- Script **generation** (`AppleScriptLibrary.readScript()`, `.updateScript(...)`) are
  pure functions returning `String` → asserted in tests.
- Script **execution** is behind `ScriptRunner`; a `FakeScriptRunner` returns canned
  delimited output, so `fetchTracks()` **parsing** is unit-tested.
- All detection/merge/checkpoint logic runs on `InMemoryMusicLibrary`.
- A live, manual integration path exists via `OSAScriptRunner` + the CLIs.

## TCC / permissions note

Controlling Music.app requires the user to grant **Automation** permission (Apple
Events) on first run. A packaged `.app` additionally needs
`NSAppleEventsUsageDescription` in its Info.plist. During development via
`swift run`, macOS prompts the first time an Apple Event is sent.

## Roadmap hooks (future work)

- Additional detectors (audio fingerprint, MusicBrainz lookup, ML classifier) just
  conform to `SplitAlbumDetector` and register in `DetectorRegistry`.
- Disc-renumbering strategies for true multi-disc deluxe merges live in `MergePlan`
  `perTrackOverrides` and can grow into a `RenumberStrategy` protocol.
- Undo (**implemented**): `AlbumMerger` captures each track's prior values *before*
  writing (skipping any write whose prior state can't be read) and returns a
  `MergeUndo` receipt; it is stored on the applied `ScanGroup` and replayed by
  `AlbumMerger.undo(_:)`. Undo is itself undoable. See `Merge/MergeUndo.swift`.
