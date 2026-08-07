import Foundation
import MusicFixCore

/// `musicfix fix [--demo] [--streamed] [--detector ID] [--apply]`
/// Scan the library, then fix every detected split in one batched write. Safe by
/// default: it only previews (dry-run) unless `--apply` is given, and on apply it
/// saves a checkpoint with undo receipts so the whole batch can be reverted with
/// `musicfix undo`.
///
///   --streamed   Only fix Apple Music streamed splits (compilation-regroup).
///   --apply      Actually write the changes (otherwise: preview only).
func runFix(_ argv: [String]) {
    let args = ArgScanner(argv)
    let demo = args.flag("--demo")
    let streamedOnly = args.flag("--streamed")
    let apply = args.flag("--apply")
    let detectorID = args.value("--detector") ?? "all"

    let registry = DetectorRegistry.standard()
    guard let detector = registry.detector(id: detectorID) else {
        fail("unknown detector \"\(detectorID)\". Available: \(registry.order.joined(separator: ", "))", code: 2)
    }

    let library = makeLibrary(demo: demo)
    let tracks: [Track]
    do { tracks = try library.fetchTracks() }
    catch { fail("error reading library: \(error)") }

    var scan = Scan(name: "fix-\(Self_timestamp())", detectorID: detector.id,
                    detected: detector.detect(in: tracks))
    for i in scan.groups.indices { scan.groups[i].decision = .approved }

    let targets = scan.groups.indices.filter { streamedOnly ? scan.groups[$0].group.isStreamed : true }
    guard !targets.isEmpty else {
        print("No \(streamedOnly ? "streamed " : "")split albums to fix. 🎉")
        return
    }

    print("Found \(targets.count) album(s) to fix\(streamedOnly ? " (streamed only)" : ""):\n")
    for gi in targets {
        let g = scan.groups[gi].group
        var tags = ""
        if g.isStreamed { tags += " [streamed]" }
        if g.hasSortDivergence { tags += " [sort]" }
        print("• \(g.suggestedAlbumArtist) — \"\(g.suggestedAlbum)\"  (\(g.totalTrackCount) tracks)\(tags)")
        print("    \(planSummary(scan.groups[gi].mergePlan()))")
    }

    guard apply else {
        print("\nDry run — nothing written. Re-run with --apply to make these changes.")
        return
    }

    let plans = targets.map { scan.groups[$0].mergePlan() }
    let results = AlbumMerger(library: library).apply(plans, snapshot: tracks)

    var updated = 0, failures = 0
    var failureItems: [(album: String, failures: [AlbumMerger.Failure])] = []
    let now = Date()
    for (k, gi) in targets.enumerated() {
        updated += results[k].updatedTrackIDs.count
        failures += results[k].failures.count
        if !results[k].failures.isEmpty {
            failureItems.append((scan.groups[gi].group.suggestedAlbum, results[k].failures))
        }
        // Only mark groups that actually wrote something as applied.
        if !results[k].updatedTrackIDs.isEmpty {
            scan.groups[gi].appliedAt = now
            scan.groups[gi].undo = results[k].undo
        }
    }

    print("\nApplied \(targets.count) merge(s): \(updated) tracks updated, \(failures) failures.")
    reportFailures(failureItems)
    if demo {
        print("(demo library — changes not persisted)")
        return
    }
    do {
        try CheckpointStore().save(scan)
        print("Saved checkpoint “\(scan.name)”. Revert this batch with:  musicfix undo \(scan.name)")
    } catch {
        stderr("warning: could not save undo checkpoint: \(error)\n")
    }
}

/// `musicfix undo [--list] [NAME|ID]`
/// Revert a previously-applied `fix`/scan checkpoint by replaying its undo
/// receipts against the live library.
func runUndo(_ argv: [String]) {
    let args = ArgScanner(argv)
    let store = CheckpointStore()
    let applied = ((try? store.loadAll()) ?? []).filter { $0.appliedCount > 0 }

    let identifier = argv.first { !$0.hasPrefix("-") }
    if args.flag("--list") || identifier == nil {
        if applied.isEmpty { print("No applied checkpoints to undo."); return }
        print("Applied checkpoints (most recent first):")
        for s in applied {
            print("• \(s.name)  —  \(s.appliedCount) merge(s) applied  (\(s.id))")
        }
        print("\nUndo one with:  musicfix undo <name>")
        return
    }

    guard let scan = applied.first(where: { $0.name == identifier || $0.id.uuidString == identifier }) else {
        fail("no applied checkpoint named \"\(identifier!)\". Run `musicfix undo --list`.")
    }

    let merger = AlbumMerger(library: AppleScriptLibrary())
    var restored = 0, failures = 0
    var failureItems: [(album: String, failures: [AlbumMerger.Failure])] = []
    var updatedScan = scan
    for i in updatedScan.groups.indices where updatedScan.groups[i].isApplied {
        guard let receipt = updatedScan.groups[i].undo else { continue }
        let result = merger.undo(receipt)
        restored += result.updatedTrackIDs.count
        failures += result.failures.count
        if !result.failures.isEmpty {
            failureItems.append((updatedScan.groups[i].group.suggestedAlbum, result.failures))
        }
        // Only clear applied state for groups whose revert actually landed.
        if result.failures.isEmpty {
            updatedScan.groups[i].appliedAt = nil
            updatedScan.groups[i].undo = nil
        }
    }
    _ = try? store.save(updatedScan)
    print("Undid “\(scan.name)”: \(restored) tracks restored, \(failures) failures.")
    reportFailures(failureItems)
}

// MARK: - Helpers

private func planSummary(_ plan: MergePlan) -> String {
    var parts = ["album → \"\(plan.targetAlbum)\""]
    if let a = plan.targetAlbumArtist, !a.isEmpty { parts.append("album artist → \"\(a)\"") }
    if let s = plan.targetSortAlbum { parts.append("sort album → \(s.isEmpty ? "(blank)" : "\"\(s)\"")") }
    if let c = plan.targetCompilation { parts.append("compilation → \(c)") }
    return parts.joined(separator: "; ")
}

private func Self_timestamp() -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyyMMdd-HHmmss"
    return f.string(from: Date())
}
