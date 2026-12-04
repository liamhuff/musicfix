import Foundation
import MusicFixCore

/// `musicfix detect|scan [--demo] [--save NAME]`
/// Scan the library (or demo data) for compilation splits — albums whose tracks
/// disagree on the compilation flag — print them, and optionally persist a
/// reviewable checkpoint.
func runDetect(_ argv: [String]) {
    let args = ArgScanner(argv)
    let demo = args.flag("--demo")
    let saveName = args.value("--save")

    let detector = CompilationDetector()
    let library = makeLibrary(demo: demo)
    let tracks: [Track]
    do { tracks = try library.fetchTracks() }
    catch { fail("error reading library: \(error)") }

    print("Scanned \(tracks.count) tracks for compilation splits.\n")
    let groups = detector.detect(in: tracks)

    if groups.isEmpty {
        print("No compilation splits detected. 🎉")
        print("(Albums split only by title/sort/catalog aren't detectable from metadata —")
        print(" regroup those manually with: musicfix merge --album \"…\")")
    } else {
        print("Found \(groups.count) compilation split(s):\n")
        for (idx, g) in groups.enumerated() {
            let streamed = g.isStreamed ? "  [streamed]" : ""
            print("\(idx + 1). \(g.suggestedAlbumArtist) — \"\(g.suggestedAlbum)\"  (confidence \(String(format: "%.2f", g.confidence)), \(g.totalTrackCount) tracks)\(streamed)")
            for c in g.clusters {
                print("     ◦ \(c.displayAlbumArtist) (\(c.trackCount) tracks)")
            }
            if let comp = g.suggestedCompilation {
                print("       → will set compilation = \(comp) on all \(g.totalTrackCount) tracks")
            }
        }
    }

    if let name = saveName {
        let scan = Scan(name: name, detectorID: detector.id, detected: groups)
        do {
            let url = try CheckpointStore().save(scan)
            print("\nSaved checkpoint \"\(name)\" → \(url.path)")
            print("Review and apply it with `musicfix app`, or apply everything with `musicfix fix --apply`.")
        } catch {
            fail("error saving checkpoint: \(error)")
        }
    }
}

/// `musicfix list` — list saved checkpoints.
func runList(_ argv: [String]) {
    let store = CheckpointStore()
    let scans = (try? store.loadAll()) ?? []
    if scans.isEmpty {
        print("No saved checkpoints in \(store.directory.path)")
        return
    }
    for s in scans {
        print("• \(s.name)  [\(s.detectorID)]  \(s.groups.count) groups, \(s.approvedCount) approved, \(s.appliedCount) applied  (\(s.id))")
    }
}
