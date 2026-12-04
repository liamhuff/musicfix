import Foundation
import MusicFixCore

/// `musicfix merge` — regroup a split album by unifying its compilation flag.
///
///   musicfix merge --album "X" [--artist "Y"] [--compilation true|false] [--dry-run]
///       Collect every track whose album matches --album (and optional --artist)
///       and set `compilation` on all of them so Music regroups the album into one
///       tile. Defaults to compilation=true (the regroup); pass --compilation false
///       to instead pull the album out of "Compilations".
func runMerge(_ argv: [String]) {
    let args = ArgScanner(argv)
    guard let album = args.value("--album") else {
        fail("error: --album is required", code: 2)
    }
    let artist = args.value("--artist")
    let dryRun = args.flag("--dry-run")
    // Default: regroup by marking the album a compilation. --compilation overrides.
    let compilation = parseCompilation(args.value("--compilation")) ?? true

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

    print("Will set compilation = \(compilation) on \(matches.count) track(s) of \"\(album)\":")
    printTracks(matches, title: "Matched")
    let alreadyUniform = Set(matches.map(\.compilation)) == [compilation]
    if alreadyUniform {
        print("\nNote: every matched track already has compilation = \(compilation); this will be a no-op.")
    }
    if compilation {
        print("\n→ Music will regroup these under “Compilations” (grouped by album title).")
    }

    if dryRun { print("\n--dry-run: no changes written."); return }

    let plan = MergePlan(label: album, targetCompilation: compilation, trackIDs: matches.map(\.persistentID))
    // Reuse the snapshot we already fetched. One plan in → one result out.
    let result = AlbumMerger(library: library).apply([plan], snapshot: tracks)[0]
    print("\nUpdated \(result.updatedTrackIDs.count) tracks, \(result.failures.count) failures.")
    reportFailures([(album, result.failures)])
    if !result.updatedTrackIDs.isEmpty {
        print("To revert: musicfix merge --album \"\(album)\"\(artist.map { " --artist \"\($0)\"" } ?? "") --compilation \(!compilation)")
    }
}
