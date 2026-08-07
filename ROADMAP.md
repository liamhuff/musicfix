# Status & Roadmap

An honest read on what MusicFix does well today, its limitations, and where it
could go. See [SCAFFOLD.md](SCAFFOLD.md) for the architecture.

## What works

- **Detection** — four pluggable heuristics plus a default **combined** detector
  that runs the high-precision ones (edition-suffix, sort-divergence,
  compilation) in one pass and merges overlapping suggestions per album. Fuzzy
  title matching is opt-in.
- **Fast reads** — the whole library is read via a columnar AppleScript dump
  (~4s for ~18k tracks).
- **Merging** — reviewable `MergePlan`s applied in a single batched write.
  Writes go through reliable indexed access (`track i of library playlist 1`),
  and each track's edit is isolated, so one un-editable track can't sink the
  batch.
- **Reversible** — every merge captures prior values and stores a `MergeUndo`
  receipt; `musicfix undo` (and the GUI Undo button) restore exactly. Undo is
  itself undoable.
- **Sort / compilation / cloud awareness** — unifies hidden Sort fields
  (article- and edition-insensitive), reconciles the compilation flag, and reads
  `cloud status` so it can warn about (and regroup) Apple Music streamed albums.
- **Clear failures** — the real per-track Music error (e.g. -54 on read-only
  tracks) is surfaced in both the CLI and GUI, grouped by reason.
- **Checkpoints** — scans persist as JSON; decisions and undo receipts survive
  reopening.
- **Tested** — 150+ unit tests run offline against an in-memory library and a
  fake script runner; live read/write paths verified against Music.app.

## Known limitations

- **Apple Music streamed tracks** group by the *catalog* album, so tag edits may
  not visually merge them. The compilation-regroup option is the workaround (it
  files the album under "Compilations").
- **"No longer available" tracks** are read-only — they can't be edited by any
  tool and will report a failure reason.
- **The GUI is a bare SwiftPM executable**, not a packaged/signed `.app`. A
  distributable app needs an `Info.plist` with `NSAppleEventsUsageDescription`
  and code signing.
- **Detection is heuristic** — review before applying; the coherence guards keep
  false positives low but not zero.
- **Multi-disc merges** don't auto-renumber discs/tracks yet
  (`MergePlan.perTrackOverrides` supports it, but nothing fills it in).
- **`swift test` needs Xcode's XCTest** (the Command Line Tools / swift.org
  toolchains don't ship macOS XCTest). CI runs it on GitHub's macOS runners.

## Ideas / roadmap

- Detect "no longer available" tracks up front and flag albums as
  *partially unfixable* before applying.
- A `RenumberStrategy` for true multi-disc deluxe merges.
- Additional detectors (MusicBrainz lookup, audio fingerprint, an ML classifier)
  — they just conform to `SplitAlbumDetector`.
- Package a signed `.app` for non-developers.
- Confidence threshold / `--exclude` filters for `fix`.
