import Foundation
import MusicFixCore

/// `musicfix write-test [--id PERSISTENT_ID]`
/// SAFE single-track round-trip against the live library: change one track's
/// album to a marked value, pause so the change can be confirmed in Music.app,
/// then revert it exactly via the undo receipt.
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

    print("Test track:")
    print("  \(track.effectiveAlbumArtist) — “\(track.name)”")
    print("  persistent ID: \(track.persistentID)")
    print("  current album: \"\(track.album)\"")

    let testAlbum = track.album + " [MusicFix ✓]"
    let merger = AlbumMerger(library: library)
    let result = merger.apply(MergePlan(targetAlbum: testAlbum, trackIDs: [track.persistentID]))

    guard result.isFullSuccess, result.updatedTrackIDs.count == 1 else {
        fail("write failed: \(result.failures)")
    }

    let afterWrite = (try? library.fetchTrack(persistentID: track.persistentID)) ?? nil
    print("\n✅ Wrote new album. Music.app now reports: \"\(afterWrite?.album ?? "?")\"")
    print("\n👉 Open Music.app, find “\(track.name)”, and confirm its album reads:")
    print("     \"\(testAlbum)\"")
    print("   (It may help to sort by album or search the track name.)")
    print("\nPress Return here to revert it back to \"\(track.album)\"…", terminator: "")
    _ = readLine()

    let undo = merger.undo(result.undo)
    let afterUndo = (try? library.fetchTrack(persistentID: track.persistentID)) ?? nil
    if undo.isFullSuccess, afterUndo?.album == track.album {
        print("✅ Reverted. Album is back to \"\(track.album)\". Your library is unchanged.")
    } else {
        fail("""
        ⚠️  Revert did not fully succeed (failures: \(undo.failures)).
        Restore manually in Music.app: set this track's album back to:
            "\(track.album)"
        """)
    }
}
