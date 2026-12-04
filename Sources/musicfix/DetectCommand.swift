import Foundation
import MusicFixCore

/// `musicfix detect|scan [--save NAME]`
/// Scan the library for split albums — tracks that disagree on the compilation
/// flag, or that Music files under different album IDs despite identical tags —
/// print them, and optionally persist a reviewable checkpoint.
func runDetect(_ argv: [String]) {
    let args = ArgScanner(argv)
    let saveName = args.value("--save")

    let registry = DetectorRegistry.standard()
    let library = AppleScriptLibrary()
    let tracks: [Track]
    do { tracks = MusicAlbumIDs.annotate(try library.fetchTracks()) }
    catch { fail("error reading library: \(error)") }

    print("Scanned \(tracks.count) tracks for split albums.\n")
    let groups = registry.detectAll(in: tracks)

    if groups.isEmpty {
        print("No split albums detected. 🎉")
        print("(Albums split by differing titles aren't detected —")
        print(" regroup those manually with: musicfix merge --album \"…\")")
    } else {
        print("Found \(groups.count) split album(s):\n")
        for (idx, g) in groups.enumerated() {
            let streamed = g.isStreamed ? "  [streamed]" : ""
            print("\(idx + 1). \(g.suggestedAlbumArtist) — \"\(g.suggestedAlbum)\"  (confidence \(String(format: "%.2f", g.confidence)), \(g.totalTrackCount) tracks)\(streamed)")
            for c in g.clusters {
                print("     ◦ \(c.displayAlbumArtist) (\(c.trackCount) tracks)")
            }
            if let comp = g.suggestedCompilation {
                print("       → will set compilation = \(comp) on all \(g.totalTrackCount) tracks")
            }
            if let refile = g.refileTrackIDs, !refile.isEmpty {
                print("       → will re-file \(refile.count) split-off track(s) into the main album")
            }
        }
    }

    if let name = saveName {
        let scan = Scan(name: name, detectorID: DetectorRegistry.allID, detected: groups)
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
