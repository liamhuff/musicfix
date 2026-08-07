# MusicFix

Fixes the metadata "split album" problem in Apple Music — when catalog updates
move some tracks of an album onto a separate `(Deluxe Edition)` / `(Remastered)`
listing, or split it by hidden Sort / compilation / catalog metadata. MusicFix
detects those splits and merges them back into a single album, with a human
reviewing every change and full undo.

**Requirements:** macOS 13+, Swift 5.9+ (recent Swift 6.x recommended), and — for
live use — Music.app. The first live run triggers macOS's **Automation**
permission prompt (Apple Events); approve it. Everything runs offline in demo mode
without Music.app.

> Not affiliated with, or endorsed by, Apple. "Apple Music" and "Music" are
> trademarks of Apple Inc.

See [SCAFFOLD.md](SCAFFOLD.md) for the architecture and [ROADMAP.md](ROADMAP.md)
for status and known limitations.

## What's here

One unified `musicfix` CLI plus a GUI, both on a tested core library
(`MusicFixCore`):

| Command | What it does |
| --- | --- |
| `musicfix detect` (a.k.a. `scan`) | Scans the library and finds split albums via a **pluggable heuristic**. |
| `musicfix merge` | Rewrites track metadata to merge album fragments. |
| `musicfix probe` | Read-only sanity check: counts + a sample, no writes. |
| `musicfix write-test` | Safe single-track write+undo round-trip. |
| `musicfix list` | Lists saved scan checkpoints. |
| `musicfix app` | Launches the **SwiftUI GUI**. |

## Install

```bash
git clone https://github.com/liamhuff/musicfix.git
cd musicfix
./install.sh          # builds from source, installs → /usr/local/bin (asks for your password)
musicfix help
```

`install.sh` backs up any existing `/usr/local/bin/musicfix` first. Prefer not to
install system-wide? Just run in place with `swift run musicfix <command>`.

## Quick start (no Music.app required — uses demo data)

```bash
swift test                                 # all tests green
musicfix merge  --demo                     # see a merge + undo round-trip
musicfix detect --demo                     # see detection (edition-suffix)
musicfix detect --demo --detector sort-divergence
musicfix app                               # launches the GUI in Demo mode
```

(Before installing, you can run any command with `swift run musicfix <args>`.)

## Against your real library

The live path drives Music.app through AppleScript (`osascript`). The first run
triggers a macOS **Automation** permission prompt; approve it.

```bash
musicfix probe                             # confirm the read path works (no writes)
musicfix detect --save "first scan"        # detect + save a reviewable checkpoint

# preview, then merge one album
musicfix merge --album "Midnight Tales" --dry-run
musicfix merge --album "Midnight Tales" --into "Midnight Tales"

# control the Sorting fields (parity with the GUI): base (default) | clear | keep
musicfix merge --album "Midnight Tales" --sort-strategy clear --dry-run
```

In `MusicFixApp`, flip the source toggle from **Demo data** to **Live Music.app**,
**Scan**, review/approve/edit the suggestions, **Save** a checkpoint, then **Apply
approved**. Checkpoints live in `~/Library/Application Support/MusicFix/scans`.

### Undo

Every applied merge is **reversible**. The merger reads each track's prior values
*before* writing (and refuses to write anything whose prior state it can't read),
producing a `MergeUndo` receipt that is saved on the checkpoint. In the GUI, an
applied group shows an **Undo** button; replaying the receipt restores the exact
prior metadata. Undo is itself undoable. `musicfix merge --demo` shows a full
merge → undo round-trip.

## How the pieces fit (why it's testable despite AppleScript)

```
Music.app ⇄ AppleScriptLibrary ──▶ SplitAlbumDetector ──▶ Scan (checkpoint, JSON)
              (ScriptRunner seam)     (pluggable heuristic)        │
                                                                   ▼
                                            AlbumMerger ◀── approved MergePlans
```

- The only impure code is behind `ScriptRunner` / `MusicLibrary` protocols.
- Detection, merging, and checkpoints all run against `InMemoryMusicLibrary`, so
  the entire pipeline is unit-tested with no live library.
- New detection strategies (fuzzy, MusicBrainz, ML) just conform to
  `SplitAlbumDetector` and register in `DetectorRegistry` — nothing else changes.

## Sorting metadata

Music groups albums partly by hidden **Sorting** fields (Get Info → Sorting), so
two tracks with an *identical* visible Album can still split into two tiles when
their `Sort Album` / `Sort Album Artist` differ. MusicFix:

- **reads** all sort fields (`sort name/artist/album/album artist/composer`),
- detects sort-only splits with `SortDivergenceDetector` (the title detectors
  can't see these — same `AlbumKey`), and
- on merge, **unifies `Sort Album` + `Sort Album Artist`** to the base edition's
  values (only when fragments actually disagree, so consistent sort data is never
  churned). Undo restores the prior sort values.

Each detected sort split has a per-group **Sort strategy** in the GUI:
**Base** (copy the base edition's sort values — default), **Clear** (wipe the sort
fields so Music sorts by the visible title), or **Keep** (leave them untouched).
The choice is saved in the checkpoint.

```bash
musicfix detect --demo --detector sort-divergence
```

## Compilations

Music groups `compilation`-flagged albums under "Compilations" by album title
(ignoring per-track artists); an un-flagged track scatters to its own artist. So
when one album's tracks disagree on the flag, it fragments. `CompilationDetector`
groups by album title (with a year/album-artist coherence guard so unrelated
same-titled albums aren't merged) and unifies the flag to the album's **majority**
value — correcting a lone stray either way. Undo restores the per-track flags.

```bash
musicfix detect --demo --detector compilation
```

## Fixing many splits at once (`fix` / `undo`)

```bash
musicfix fix --streamed             # preview every streamed split that would be fixed
musicfix fix --streamed --apply     # apply them all in one batched write
musicfix undo --list                # see applied batches
musicfix undo fix-20260622-153000   # revert a whole batch
```

`fix` scans (default detector `all`), then for each split writes the unified
tags (+ sort, + `compilation=true` for streamed regroup). It is **dry-run unless
`--apply`**, and on apply it saves a checkpoint with undo receipts so the entire
batch is reversible via `musicfix undo`. Drop `--streamed` to fix every detected
split, not just streamed ones. Review the preview first — `--apply` writes to your
whole library at once.

## Combined scan (the default)

The default detector, **`all`**, runs the high-precision heuristics
(edition-suffix, sort-divergence, compilation) in one pass and **merges
overlapping suggestions**: an album that trips several heuristics (a deluxe
edition that *also* has a divergent Sort Album and an inconsistent compilation
flag) becomes one combined row carrying every fix, instead of three near-duplicate
rows. Groups that overlap are merged by shared track ID; non-overlapping ones pass
through unchanged, keeping their originating detector for provenance. Fuzzy
matching stays opt-in (`--detector fuzzy-title`).

```bash
musicfix detect            # uses --detector all by default
```

## Extending the heuristic

```swift
struct MyDetector: SplitAlbumDetector {
    let id = "my-detector"
    let displayName = "My Strategy"
    func detect(in tracks: [Track]) -> [SplitAlbumGroup] { /* ... */ }
}
// register it:
DetectorRegistry([EditionSuffixDetector(), FuzzyTitleDetector(), MyDetector()])
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for the full workflow.

## Safety

MusicFix **edits the metadata of tracks in your Music library**. It's built to be
careful, but read this first:

- **Nothing is written without review.** Detection only produces suggestions;
  `--apply` / the GUI's Apply button are the only things that write.
- **Everything is reversible.** Each merge captures the prior values before
  writing and stores an undo receipt (`musicfix undo`, or the GUI's Undo button).
  Writes are also resilient — one un-editable track no longer sinks a batch.
- **Some tracks can't be fixed.** Apple Music **streamed** tracks group by the
  catalog album, so tag edits may not visually merge them without the
  compilation-regroup option; **"no longer available"** tracks are read-only and
  will report a clear failure reason.
- **Back up first.** Consider `File ▸ Library ▸ Export Library…` in Music before a
  large batch. Use `musicfix probe` and `--dry-run` to preview.

Provided "as is", without warranty — see [LICENSE](LICENSE).

## Contributing & License

Contributions welcome — start with [CONTRIBUTING.md](CONTRIBUTING.md) and the
[Code of Conduct](CODE_OF_CONDUCT.md). Licensed under the [MIT License](LICENSE).
