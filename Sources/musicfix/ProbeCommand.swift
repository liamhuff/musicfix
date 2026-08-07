import Foundation
import MusicFixCore

/// `musicfix probe [--demo]` — read-only sanity check. Connects to the library,
/// reports counts and a small sample, and writes nothing. Use it to confirm the
/// AppleScript read path works before any merges.
func runProbe(_ argv: [String]) {
    let demo = ArgScanner(argv).flag("--demo")
    let source = demo ? "demo data" : "live Music.app"
    print("Probing \(source) (read-only)…")

    let library = makeLibrary(demo: demo)
    let start = Date()
    let probed: [Track]
    do {
        probed = try library.fetchTracks()
    } catch {
        fail("""
        ❌ Could not read the library: \(error)

        If this is the live library, make sure Music.app is running and that you
        granted Automation permission when macOS prompted. No changes were made.
        """)
    }
    let elapsed = String(format: "%.2fs", Date().timeIntervalSince(start))

    guard !probed.isEmpty else {
        print("✅ Connected, but read 0 tracks. Is the library empty?")
        return
    }

    let albums = Set(probed.map(\.albumKey))
    let artists = Set(probed.map { AlbumNormalizer().canonicalArtist($0.effectiveAlbumArtist) })
    let blankAlbumArtist = probed.filter { $0.albumArtist.trimmingCharacters(in: .whitespaces).isEmpty }.count
    let compilations = probed.filter(\.compilation).count

    print("✅ Read \(probed.count) tracks in \(elapsed).")
    print("   \(albums.count) distinct album groupings · \(artists.count) album artists")
    print("   \(blankAlbumArtist) tracks with a blank album artist · \(compilations) compilation tracks")
    print("\n   Sample tracks:")
    for t in probed.prefix(5) {
        print("     [\(t.persistentID)] \(t.effectiveAlbumArtist) — “\(t.album)” — \(t.name)")
    }
    print("\nRead path looks healthy. Nothing was written.")
}
