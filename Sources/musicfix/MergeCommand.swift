import Foundation
import MusicFixCore

/// `musicfix merge` — either the offline demo or a live single-album merge.
///
///   musicfix merge --demo
///       Merge a known split in the in-memory demo library and show undo.
///
///   musicfix merge --album "X" [--artist "Y"] [--into "Z"]
///                  [--sort-strategy base|clear|keep] [--dry-run]
///       Collect every track whose normalized album matches --album (and optional
///       --artist) and rewrite them to one canonical album title (--into).
func runMerge(_ argv: [String]) {
    let args = ArgScanner(argv)
    if args.flag("--demo") { runMergeDemo(); return }
    runMergeLive(args)
}

private func runMergeDemo() {
    let library = InMemoryMusicLibrary(tracks: DemoData.splitLibrary())
    let detector = EditionSuffixDetector()
    let all = (try? library.fetchTracks()) ?? []

    print("MusicFix merge — DEMO mode\n")
    print("Detected splits:")
    let groups = detector.detect(in: all)
    for g in groups {
        print("• \(g.suggestedAlbumArtist) — \"\(g.suggestedAlbum)\" (confidence \(String(format: "%.2f", g.confidence)))")
        for c in g.clusters {
            print("    fragment: \"\(c.displayAlbum)\" (\(c.trackCount) tracks)")
        }
    }

    guard let target = groups.first else { print("\nNothing to merge."); return }
    print("\nMerging first split: \"\(target.suggestedAlbum)\"")
    let originalAlbums = Set(target.allTrackIDs.compactMap { library.track($0)?.album })
    printTracks(target.allTrackIDs.compactMap { library.track($0) }, title: "Before")

    let merger = AlbumMerger(library: library)
    let result = merger.apply(target.mergePlan())

    printTracks(target.allTrackIDs.compactMap { library.track($0) }, title: "After")
    print("\nUpdated \(result.updatedTrackIDs.count) tracks, \(result.failures.count) failures.")
    let merged = Set(target.allTrackIDs.compactMap { library.track($0)?.album })
    print("All fragments now share one album: " + (merged.count == 1 ? "✅ \"\(merged.first ?? "")\"" : "❌ still split: \(merged)"))

    print("\nUndoing the merge using its receipt (\(result.undo.trackCount) tracks)…")
    _ = merger.undo(result.undo)
    printTracks(target.allTrackIDs.compactMap { library.track($0) }, title: "After undo")
    let restored = Set(target.allTrackIDs.compactMap { library.track($0)?.album })
    print("Restored to original titles: " + (restored == originalAlbums ? "✅ \(restored.sorted())" : "❌ got \(restored.sorted())"))
}

private func runMergeLive(_ args: ArgScanner) {
    guard let album = args.value("--album") else {
        fail("error: --album is required (or use --demo)", code: 2)
    }
    guard let strategy = SortStrategyArg(rawValue: args.value("--sort-strategy") ?? "base") else {
        fail("invalid --sort-strategy. Use base, clear, or keep.", code: 2)
    }
    let artist = args.value("--artist")
    let target = args.value("--into") ?? album
    let dryRun = args.flag("--dry-run")

    let library = AppleScriptLibrary()
    let normalizer = AlbumNormalizer()
    let tracks: [Track]
    do { tracks = try library.fetchTracks() }
    catch { fail("error reading library: \(error)") }

    let wantAlbum = normalizer.canonicalAlbum(album)
    let wantArtist = artist.map { normalizer.canonicalArtist($0) }
    let matches = tracks.filter { t in
        normalizer.canonicalAlbum(t.album) == wantAlbum &&
        (wantArtist == nil || normalizer.canonicalArtist(t.effectiveAlbumArtist) == wantArtist)
    }

    guard !matches.isEmpty else { print("No tracks matched album \"\(album)\"."); return }

    let streamed = matches.filter(\.isStreamed).count
    // Streamed tiles only merge when marked as a compilation; do that by default
    // for streamed albums unless --no-regroup is given.
    let regroup = streamed > 0 && !args.flag("--no-regroup")
    let sort = sortTargets(strategy, matched: matches)
    print("Will merge \(matches.count) tracks into album \"\(target)\":")
    printTracks(matches, title: "Matched")

    if streamed > 0 {
        print("\n⚠︎  \(streamed)/\(matches.count) of these are Apple Music streams (group by catalog album).")
        if regroup {
            print("   → will set compilation = true so Music regroups them (files under “Compilations”).")
            print("     Pass --no-regroup to write tags only instead.")
        } else {
            print("   --no-regroup: writing tags only; streamed tiles may stay split.")
        }
    }

    print("\nSort strategy: \(strategy.rawValue)")
    switch sort.album {
    case nil: print("  Sort Album: left unchanged")
    case let v? where v.isEmpty: print("  Sort Album: cleared on all \(matches.count) tracks")
    case let v?: print("  Sort Album: → \"\(v)\" on all \(matches.count) tracks")
    }

    if dryRun { print("\n--dry-run: no changes written."); return }

    let plan = MergePlan(
        targetAlbum: target,
        targetAlbumArtist: artist,
        targetCompilation: regroup ? true : nil,
        targetSortAlbum: sort.album,
        targetSortAlbumArtist: sort.albumArtist,
        trackIDs: matches.map(\.persistentID)
    )
    // Reuse the snapshot we already fetched (no second 4s library read).
    // One plan in → exactly one result out.
    let result = AlbumMerger(library: library).apply([plan], snapshot: tracks)[0]
    print("\nUpdated \(result.updatedTrackIDs.count) tracks, \(result.failures.count) failures.")
    reportFailures([(target, result.failures)])
    if regroup {
        print("\nMarked as a compilation to regroup the streamed tiles. They should now show as one")
        print("album under “Compilations”. To revert: set compilation = false on these tracks.")
    }
}
