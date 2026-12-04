# Status & Roadmap

An honest read on what MusicFix does well today, its limitations, and where it
could go. See [SCAFFOLD.md](SCAFFOLD.md) for the architecture.

MusicFix does one thing: merge split albums by unifying the hidden **compilation**
flag — the only metadata lever that reliably regroups album tiles in Apple Music.
(Earlier versions also rewrote album titles and Sort fields; those didn't actually
regroup tracks, so they were removed.)

## What works

- **Detection** — `CompilationDetector` finds albums whose tracks disagree on the
  compilation flag (a genuinely detectable signal), grouped by normalized title
  with a year/album-artist coherence guard to avoid merging unrelated same-titled
  albums.
- **Album-ID splits** — `AlbumIDDetector` reads Music's internal album ID via the
  `iTunesLibrary` framework (AppleScript can't see it) and finds identically-tagged
  tracks filed under more than one album. The fix re-files the strays: rename the
  album, then restore it, so Music recomputes the album. Verified on streamed
  tracks; tags end up unchanged, so there's nothing to undo.
- **Tracks filed under another release** — `RelinkedTrackDetector` groups tracks
  by album artist and the second they were added (iTunesLibrary), and flags
  small fragments with a different title: another edition whose track number
  fills a gap in the album (confident), or a single/EP/best-of/box-set track
  when the album has room for it (needs review). The fix retags the strays, sets
  compilation on every track so Music merges them across releases, re-files
  them all together, and copies the album cover onto them. Verified on Björk's
  *Vespertine*.
- **Manual regroup** — for a split no detector catches,
  `musicfix merge --album …` forces the flag.
- **Fast reads** — the whole library is read via a columnar AppleScript dump
  (~4s for ~18k tracks).
- **Merging** — reviewable `MergePlan`s applied in a single batched write via
  reliable indexed access (`track i of library playlist 1`); each track's edit is
  isolated, so one un-editable track can't sink the batch.
- **Reversible** — every compilation merge captures the prior flag and stores a `MergeUndo`
  receipt; `musicfix undo` (and the GUI Undo button) restore exactly. Undo is
  itself undoable.
- **Per-album choice** — unify to the detector's majority value, or override
  true/false per album (CLI `--compilation`, GUI segmented control).
- **Cloud awareness** — reads `cloud status`; flags Apple Music streamed albums
  (the compilation flag is what regroups their catalog-split tiles).
- **Clear failures** — the real per-track Music error (e.g. -54 on read-only
  tracks) is surfaced in both the CLI and GUI, grouped by reason.
- **Checkpoints** — scans persist as JSON; decisions and undo receipts survive
  reopening.
- **Tested** — unit tests run offline against an in-memory library and a fake
  script runner; live read/write paths verified against Music.app.

## Known limitations

- **The compilation trick groups by album title.** It merges fragments that share
  a title (catalog splits, mixed-flag albums). Fragments under *different* titles
  (e.g. "X" vs "X (Deluxe)") can't be merged this way — and since title edits don't
  regroup streamed tracks anyway, those are out of scope.
- **"No longer available" tracks** are read-only — they can't be edited by any tool
  and will report a failure reason (the batch keeps going).
- **The GUI is a bare SwiftPM executable**, not a packaged/signed `.app`. A
  distributable app needs an `Info.plist` with `NSAppleEventsUsageDescription`
  and code signing.
- **Detection is heuristic** — review before applying; the coherence guard keeps
  false positives low but not zero.
- **Moved tracks may lack a track number.** When several strays could fill
  several gaps, there's no way to tell which goes where without the Apple Music
  catalog, so the number is left as it was.
- **Copied covers can't be undone.** Undo restores a moved track's tags, but it
  keeps the cover it was given.
- **Moving tracks across releases sets compilation on the whole album.** Music
  still files it under its album artist.
- **`swift test` needs Xcode's XCTest** (the Command Line Tools / swift.org
  toolchains don't ship macOS XCTest). CI runs it on GitHub's macOS runners.

## Ideas / roadmap

- Detect "no longer available" tracks up front and flag albums as
  *partially unfixable* before applying.
- Additional detectors (e.g. a MusicBrainz "this should be a compilation" lookup)
  — they just conform to `SplitAlbumDetector` and register in `DetectorRegistry`.
- Package a signed `.app` for non-developers.
- Confidence threshold / `--exclude` filters for `fix`.
