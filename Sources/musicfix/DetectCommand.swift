import Foundation
import MusicFixCore

/// `musicfix detect|scan [--demo] [--detector ID] [--save NAME]`
/// Scan the library (or demo data) with a chosen detector, print suggested
/// merges, and optionally persist a reviewable checkpoint.
func runDetect(_ argv: [String]) {
    let args = ArgScanner(argv)
    let demo = args.flag("--demo")
    let detectorID = args.value("--detector") ?? "all"
    let saveName = args.value("--save")

    let registry = DetectorRegistry.standard()
    guard let detector = registry.detector(id: detectorID) else {
        fail("unknown detector \"\(detectorID)\". Available: \(registry.order.joined(separator: ", "))", code: 2)
    }

    let library = makeLibrary(demo: demo)
    let tracks: [Track]
    do { tracks = try library.fetchTracks() }
    catch { fail("error reading library: \(error)") }

    print("Scanned \(tracks.count) tracks with \"\(detector.displayName)\".\n")
    let groups = detector.detect(in: tracks)

    if groups.isEmpty {
        print("No split albums detected. 🎉")
    } else {
        print("Found \(groups.count) likely split album(s):\n")
        for (idx, g) in groups.enumerated() {
            var tags = ""
            if g.hasSortDivergence { tags += "  [sort split]" }
            if g.hasCompilationFix { tags += "  [compilation]" }
            if g.isStreamed { tags += "  [streamed]" }
            print("\(idx + 1). \(g.suggestedAlbumArtist) — \"\(g.suggestedAlbum)\"  (confidence \(String(format: "%.2f", g.confidence)), \(g.totalTrackCount) tracks)\(tags)")
            for c in g.clusters {
                let sortInfo = g.hasSortDivergence
                    ? "  ·  Sort Album: \(c.displaySortAlbum.isEmpty ? "(blank)" : "\"\(c.displaySortAlbum)\"")"
                    : ""
                print("     ◦ \"\(c.displayAlbum)\" — \(c.displayAlbumArtist) (\(c.trackCount) tracks)\(sortInfo)")
            }
            if g.hasSortDivergence {
                let target = g.suggestedSortAlbum.isEmpty ? "(blank)" : "\"\(g.suggestedSortAlbum)\""
                print("       → will unify Sort Album to \(target) on all \(g.totalTrackCount) tracks")
            }
            if let comp = g.suggestedCompilation {
                print("       → will set compilation = \(comp) on all \(g.totalTrackCount) tracks")
            }
            if g.isStreamed {
                print("       ⚠︎  \(g.streamedTrackCount)/\(g.totalTrackCount) tracks are Apple Music streams — Music groups")
                print("          these by catalog album, so a tag merge may NOT visually regroup them.")
                print("          Download the tracks first (or accept it's an Apple Music limitation).")
            }
        }
    }

    if let name = saveName {
        let scan = Scan(name: name, detectorID: detector.id, detected: groups)
        do {
            let url = try CheckpointStore().save(scan)
            print("\nSaved checkpoint \"\(name)\" → \(url.path)")
            print("Review and apply it with `musicfix app`.")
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
