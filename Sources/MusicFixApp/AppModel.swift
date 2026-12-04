import Foundation
import MusicFixCore

/// View model tying detection, checkpointing, and merging together. All heavy /
/// AppleScript work runs off the main actor via `nonisolated` statics that build
/// their own library instance; only `Sendable` values (`[SplitAlbumGroup]`,
/// `Scan`, `MergePlan`) cross back.
@MainActor
final class AppModel: ObservableObject {
    @Published var detectorID: String = DetectorRegistry.allID
    @Published var scan: Scan?
    @Published var savedScans: [Scan] = []
    @Published var status: String = "Ready."
    @Published var isBusy = false
    /// Per-group failure reasons from the last apply/undo (group id → distinct
    /// messages), shown inline on the affected rows.
    @Published var groupFailures: [UUID: [String]] = [:]

    let registry = DetectorRegistry.standard()
    let store = CheckpointStore()

    var detectors: [SplitAlbumDetector] { registry.all }

    func refreshSaved() {
        savedScans = (try? store.loadAll()) ?? []
    }

    func scanLibrary() {
        isBusy = true
        status = "Scanning Music.app…"
        let detectorID = self.detectorID
        Task {
            do {
                let (count, groups) = try await Self.performScan(detectorID: detectorID)
                let name = "\(self.registry.detector(id: detectorID)?.displayName ?? "Scan") — \(Self.timestamp())"
                self.groupFailures = [:]
                self.scan = Scan(name: name, detectorID: detectorID, detected: groups)
                self.status = "Scanned \(count) tracks · found \(groups.count) split album(s)."
            } catch {
                self.status = "Scan failed: \(error)"
            }
            self.isBusy = false
        }
    }

    func applyApproved() {
        guard let scan else { return }
        let pending = scan.groups.filter { $0.decision == .approved && !$0.isApplied }
        guard !pending.isEmpty else { status = "No approved merges to apply."; return }
        isBusy = true
        status = "Applying \(pending.count) merge(s)…"
        let items = pending.map { ($0.id, $0.mergePlan()) }
        Task {
            let results = await Self.performApply(items: items)
            var updated = 0, failures = 0
            if var s = self.scan {
                let now = Date()
                for (groupID, result) in results {
                    updated += result.updatedTrackIDs.count
                    failures += result.failures.count
                    self.groupFailures[groupID] = Self.distinctMessages(result.failures)
                    if let i = s.groups.firstIndex(where: { $0.id == groupID }) {
                        // Only mark applied when a write actually landed.
                        if !result.updatedTrackIDs.isEmpty {
                            s.groups[i].appliedAt = now
                            s.groups[i].undo = result.undo   // receipt enables undo later
                        }
                    }
                }
                self.scan = s
                _ = try? self.store.save(s)
                self.refreshSaved()
            }
            let failedAlbums = results.filter { !$0.1.failures.isEmpty }.count
            self.status = failures == 0
                ? "Applied merges: \(updated) tracks updated."
                : "Applied: \(updated) updated, \(failures) failed across \(failedAlbums) album(s) — see red notes below."
            self.isBusy = false
        }
    }

    /// Distinct failure messages (a whole-album failure repeats the same reason).
    nonisolated static func distinctMessages(_ failures: [AlbumMerger.Failure]) -> [String] {
        var seen: [String] = []
        for f in failures where !seen.contains(f.message) { seen.append(f.message) }
        return seen
    }

    func undoGroup(_ groupID: UUID) {
        guard let s = scan,
              let i = s.groups.firstIndex(where: { $0.id == groupID }),
              let receipt = s.groups[i].undo else { return }
        isBusy = true
        status = "Undoing “\(receipt.label)”…"
        Task {
            let result = await Self.performUndo(receipt: receipt)
            self.groupFailures[groupID] = Self.distinctMessages(result.failures)
            if var s = self.scan, let i = s.groups.firstIndex(where: { $0.id == groupID }) {
                // Only clear applied state if the revert actually landed.
                if result.failures.isEmpty {
                    s.groups[i].appliedAt = nil
                    s.groups[i].undo = nil
                    s.groups[i].decision = .pending
                }
                self.scan = s
                _ = try? self.store.save(s)
                self.refreshSaved()
            }
            self.status = result.failures.isEmpty
                ? "Undid merge: \(result.updatedTrackIDs.count) tracks restored."
                : "Undo: \(result.updatedTrackIDs.count) restored, \(result.failures.count) failed — see red note."
            self.isBusy = false
        }
    }

    func saveCheckpoint() {
        guard let scan else { return }
        do {
            try store.save(scan)
            refreshSaved()
            status = "Saved checkpoint “\(scan.name)”."
        } catch {
            status = "Save failed: \(error)"
        }
    }

    func loadCheckpoint(_ s: Scan) {
        scan = s
        detectorID = s.detectorID
        status = "Loaded checkpoint “\(s.name)”."
    }

    func deleteCheckpoint(_ s: Scan) {
        try? store.delete(id: s.id)
        if scan?.id == s.id { scan = nil }
        refreshSaved()
    }

    // MARK: - Off-main-actor workers

    nonisolated static func performScan(detectorID: String) async throws -> (Int, [SplitAlbumGroup]) {
        let library = AppleScriptLibrary()
        let registry = DetectorRegistry.standard()
        let tracks = MusicLibraryExtras.annotate(try library.fetchTracks())
        let groups = registry.detector(id: detectorID)?.detect(in: tracks) ?? registry.detectAll(in: tracks)
        return (tracks.count, groups)
    }

    nonisolated static func performApply(items: [(UUID, MergePlan)]) async -> [(UUID, AlbumMerger.Result)] {
        let library = AppleScriptLibrary()
        let merger = AlbumMerger(library: library)
        // One snapshot, one batched write for every plan.
        let snapshot = (try? library.fetchTracks()) ?? []
        let results = merger.apply(items.map(\.1), snapshot: snapshot)
        return zip(items.map(\.0), results).map { ($0, $1) }
    }

    nonisolated static func performUndo(receipt: MergeUndo) async -> AlbumMerger.Result {
        let merger = AlbumMerger(library: AppleScriptLibrary())
        return merger.undo(receipt)
    }

    nonisolated static func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "MMM d, HH:mm"
        return f.string(from: Date())
    }
}
