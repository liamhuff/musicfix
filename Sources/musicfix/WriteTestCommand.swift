import Foundation
import MusicFixCore

/// `musicfix write-test [--id PERSISTENT_ID]`
/// SAFE single-track round-trip against the live library: flip one track's
/// compilation flag, pause so the change can be confirmed in Music.app, then
/// revert it exactly via the undo receipt.
func runWriteTest(_ argv: [String]) {
    let id = ArgScanner(argv).value("--id")
    let library = AppleScriptLibrary()
    let tracks: [Track]
    do { tracks = try library.fetchTracks() }
    catch { fail("error reading library: \(error)") }

    guard !tracks.isEmpty else { print("Your library has no tracks."); return }

    let track: Track
    if let id {
        guard let found = tracks.first(where: { $0.persistentID == id }) else {
            fail("""
            No track with persistent ID "\(id)".
            Tip: run `musicfix probe` and copy an ID from the sample list.
            """)
        }
        track = found
    } else {
        track = tracks[0]
        print("No --id given; using the first track in your library.\n")
    }

    let target = !track.compilation
    print("Test track:")
    print("  \(track.effectiveAlbumArtist) — “\(track.name)”")
    print("  persistent ID: \(track.persistentID)")
    print("  current compilation flag: \(track.compilation)  →  will set to \(target)")

    let merger = AlbumMerger(library: library)
    let result = merger.apply(MergePlan(label: track.album, targetCompilation: target, trackIDs: [track.persistentID]))

    guard result.isFullSuccess, result.updatedTrackIDs.count == 1 else {
        print("write failed:")
        reportFailures([(track.album, result.failures)])
        exit(1)
    }

    let afterWrite = (try? library.fetchTrack(persistentID: track.persistentID)) ?? nil
    print("\n✅ Wrote compilation = \(afterWrite?.compilation ?? target).")
    print("\n👉 In Music.app, Get Info on “\(track.name)” → Details, and confirm the")
    print("   \"Album is a compilation of songs by various artists\" checkbox is now \(target ? "checked" : "unchecked").")
    print("\nPress Return here to revert it back to compilation = \(track.compilation)…", terminator: "")
    _ = readLine()

    let undo = merger.undo(result.undo)
    let afterUndo = (try? library.fetchTrack(persistentID: track.persistentID)) ?? nil
    if undo.isFullSuccess, afterUndo?.compilation == track.compilation {
        print("✅ Reverted. compilation is back to \(track.compilation). Your library is unchanged.")
    } else {
        print("⚠️  Revert did not fully succeed:")
        reportFailures([(track.album, undo.failures)])
        exit(1)
    }
}
