# MusicFix

Merges split albums in Apple Music by unifying the hidden **compilation** flag.

When an album's tracks disagree on the "compilation" flag, Music fragments it into
separate tiles (flagged tracks file under *Compilations* by album title; un-flagged
ones scatter to their own artist). Setting the flag consistently is the one
metadata lever that actually regroups those tiles — so that's what MusicFix does,
with a human reviewing every change and full undo.

> **Why only the compilation flag?** Rewriting album titles, album artists, or the
> hidden Sort fields does **not** reliably regroup tracks in Apple Music —
> especially streamed tracks, which group by their catalog album regardless of your
> edits. The compilation flag is the lever that works, so MusicFix does that one
> thing well rather than pretending the others help.

**Requirements:** macOS 13+, Swift 5.9+ (recent Swift 6.x recommended), and — for
live use — Music.app. The first live run triggers macOS's **Automation** permission
prompt (Apple Events); approve it. Everything runs offline in demo mode without
Music.app.

> Not affiliated with, or endorsed by, Apple. "Apple Music" and "Music" are
> trademarks of Apple Inc.

See [SCAFFOLD.md](SCAFFOLD.md) for the architecture and [ROADMAP.md](ROADMAP.md)
for status and known limitations.

## What's here

One unified `musicfix` CLI plus a GUI, both on a tested core library
(`MusicFixCore`):

| Command | What it does |
| --- | --- |
| `musicfix detect` (a.k.a. `scan`) | Scans for compilation splits (tracks that disagree on the flag). |
| `musicfix merge` | Regroups an album by setting its compilation flag. |
| `musicfix fix` | Scans + fixes every detected split in one batched write. |
| `musicfix undo` | Reverts a previously-applied fix/scan. |
| `musicfix probe` | Read-only sanity check: counts + a sample, no writes. |
| `musicfix write-test` | Safe single-track compilation write+undo round-trip. |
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
swift test                     # all tests green
musicfix detect --demo         # find the demo's compilation splits
musicfix merge  --demo         # see a regroup + undo round-trip
musicfix fix    --demo         # preview fixing every split
musicfix app                   # launches the GUI in Demo mode
```

## Against your real library

```bash
musicfix probe                 # confirm the read path works (no writes)
musicfix detect --save "scan"  # find compilation splits + save a reviewable checkpoint
musicfix fix                   # preview every fix (dry-run)
musicfix fix --apply           # apply them all (reversible via `musicfix undo`)
```

### Two ways an album gets merged

1. **Detected** — `detect` / `fix` find albums whose tracks *disagree* on the
   compilation flag (a genuinely detectable signal) and unify it to the album's
   **majority** value.
2. **Manual** — for a catalog split where every track already reads the same flag
   (so nothing looks inconsistent, yet Music still shows two tiles), name the album
   yourself and force the regroup:

   ```bash
   musicfix merge --album "A Toda Cuba Le Gusta"              # sets compilation=true
   musicfix merge --album "Some Album" --compilation false    # or pull it out of Compilations
   ```

In `MusicFixApp`, flip the source toggle to **Live Music.app**, **Scan**, choose
the compilation value per album, then **Apply**. Checkpoints live in
`~/Library/Application Support/MusicFix/scans`.

### Undo

Every applied merge is **reversible**. The merger reads each track's prior flag
*before* writing and stores a `MergeUndo` receipt on the checkpoint. `musicfix undo`
(or the GUI's Undo button) replays it to restore the exact prior state; undo is
itself undoable. Writes are also resilient — one un-editable track (e.g. a "no
longer available" catalog track) is reported with its reason instead of sinking the
whole batch.

## How it fits together (why it's testable despite AppleScript)

```
Music.app  ⇄  AppleScriptLibrary  ──▶  CompilationDetector  ──▶  Scan (checkpoint, JSON)
                (ScriptRunner seam)                                   │
                                                                      ▼
                                            AlbumMerger  ◀──  approved MergePlans
```

- The only impure code sits behind the `ScriptRunner` / `MusicLibrary` protocols,
  so detection, merging, undo, and checkpoints run against `InMemoryMusicLibrary`
  with no live library — that's what the test suite exercises.
- Detection is still a pluggable `SplitAlbumDetector` protocol; `CompilationDetector`
  is the built-in strategy. A future strategy (e.g. MusicBrainz lookup) just
  conforms and registers in `DetectorRegistry` — see [CONTRIBUTING.md](CONTRIBUTING.md).

## Safety

MusicFix **edits the compilation flag of tracks in your Music library**. It's built
to be careful:

- **Nothing is written without review** — detection only produces suggestions;
  `--apply` / the GUI's Apply button are the only things that write.
- **Everything is reversible** via `musicfix undo` / the GUI Undo button.
- **Some tracks can't be edited** — "no longer available" catalog tracks are
  read-only and report a clear failure reason (the batch keeps going).
- **Marking an album a compilation files it under "Compilations"** and groups it by
  title — that's the point, but it's a reclassification, so review before applying.
- **Back up first.** Consider `File ▸ Library ▸ Export Library…` in Music, and use
  `musicfix probe` / `--dry-run` to preview.

Provided "as is", without warranty — see [LICENSE](LICENSE).

## Contributing & License

Contributions welcome — start with [CONTRIBUTING.md](CONTRIBUTING.md) and the
[Code of Conduct](CODE_OF_CONDUCT.md). Licensed under the [MIT License](LICENSE).
