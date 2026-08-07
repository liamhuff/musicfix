import Foundation
import MusicFixCore

/// Where the GUI reads/writes tracks from.
public enum LibrarySource: String, Sendable, CaseIterable, Identifiable {
    case demo   // synthetic split library, no Music.app needed
    case live   // the user's real Music.app library via AppleScript
    public var id: String { rawValue }
    public var label: String { self == .demo ? "Demo data" : "Live Music.app" }
}

/// View model tying detection, checkpointing, and merging together. All heavy /
/// AppleScript work runs off the main actor via `nonisolated` statics that build
/// their own library instance; only `Sendable` values (`[SplitAlbumGroup]`,
/// `Scan`, `MergePlan`) cross back.
@MainActor
final class AppModel: ObservableObject {
    @Published var source: LibrarySource = .demo
    @Published var detectorID: String = "all"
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
        status = "Scanning \(source.label)…"
        let source = self.source
        let detectorID = self.detectorID
        Task {
            do {
                let (count, groups) = try await Self.performScan(source: source, detectorID: detectorID)
                let name = "\(self.registry.detector(id: detectorID)?.displayName ?? detectorID) — \(Self.timestamp())"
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
        let source = self.source
        let items = pending.map { ($0.id, $0.mergePlan()) }
        Task {
            let results = await Self.performApply(items: items, source: source)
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
        let source = self.source
        Task {
            let result = await Self.performUndo(receipt: receipt, source: source)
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

    func setDecision(_ decision: MergeDecision, for groupID: UUID) {
        guard var s = scan, let i = s.groups.firstIndex(where: { $0.id == groupID }) else { return }
        s.groups[i].decision = decision
        scan = s
    }

    // MARK: - Off-main-actor workers

    nonisolated static func performScan(source: LibrarySource, detectorID: String) async throws -> (Int, [SplitAlbumGroup]) {
        let library: MusicLibrary = makeLibrary(source)
        let detector = DetectorRegistry.standard().detector(id: detectorID) ?? EditionSuffixDetector()
        let tracks = try library.fetchTracks()
        return (tracks.count, detector.detect(in: tracks))
    }

    nonisolated static func performApply(items: [(UUID, MergePlan)], source: LibrarySource) async -> [(UUID, AlbumMerger.Result)] {
        let library = makeLibrary(source)
        let merger = AlbumMerger(library: library)
        // One snapshot, one batched write for every plan.
        let snapshot = (try? library.fetchTracks()) ?? []
        let results = merger.apply(items.map(\.1), snapshot: snapshot)
        return zip(items.map(\.0), results).map { ($0, $1) }
    }

    nonisolated static func performUndo(receipt: MergeUndo, source: LibrarySource) async -> AlbumMerger.Result {
        let merger = AlbumMerger(library: makeLibrary(source))
        return merger.undo(receipt)
    }

    nonisolated static func makeLibrary(_ source: LibrarySource) -> MusicLibrary {
        switch source {
        case .demo: return InMemoryMusicLibrary(tracks: DemoData.splitLibrary())
        case .live: return AppleScriptLibrary()
        }
    }

    nonisolated static func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "MMM d, HH:mm"
        return f.string(from: Date())
    }
}
