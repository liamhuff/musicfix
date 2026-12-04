import Foundation

/// Applies `MergePlan`s to a `MusicLibrary`. This is the only component that
/// writes metadata. It is deliberately tiny and dumb: all the judgement lives in
/// building the plan; the merger just executes it and reports what happened.
///
/// Writes are **batched**: the merger takes one library snapshot up front (for
/// undo capture and existence checks), then hands every edit to
/// `MusicLibrary.updateTracks` in a single round-trip. On a large library this is
/// the difference between two `osascript` spawns per track and one batched call.
public struct AlbumMerger {
    private let library: MusicLibrary

    public init(library: MusicLibrary) {
        self.library = library
    }

    /// The outcome of applying one plan, including the receipt needed to undo it.
    public struct Result: Equatable, Sendable {
        public var updatedTrackIDs: [String] = []
        public var failures: [Failure] = []
        /// Replay this to revert the merge. Empty if nothing was written.
        public var undo: MergeUndo = MergeUndo(label: "", trackUndos: [])
        public var isFullSuccess: Bool { failures.isEmpty }
    }

    public struct Failure: Equatable, Sendable {
        public let persistentID: String
        public let message: String
    }

    // MARK: - Apply

    /// Apply a single plan (convenience over the batched path).
    @discardableResult
    public func apply(_ plan: MergePlan) -> Result {
        apply([plan]).first ?? Result()
    }

    /// Apply several plans in one batched write, returning per-plan results in
    /// order. Takes one snapshot of the library for undo capture; a track whose
    /// prior state can't be read is reported as a failure and never written — we
    /// never make a change we can't undo.
    @discardableResult
    public func apply(_ plans: [MergePlan]) -> [Result] {
        let snapshot: [String: Track]
        do { snapshot = try snapshotByID() }
        catch { return plans.map { unreadable($0.trackIDs, error: error) } }
        return apply(plans, snapshot: snapshot)
    }

    /// Apply several plans using a snapshot the caller already fetched (avoids a
    /// redundant library read when the caller just scanned).
    @discardableResult
    public func apply(_ plans: [MergePlan], snapshot tracks: [Track]) -> [Result] {
        apply(plans, snapshot: Dictionary(tracks.map { ($0.persistentID, $0) }, uniquingKeysWith: { a, _ in a }))
    }

    private func apply(_ plans: [MergePlan], snapshot: [String: Track]) -> [Result] {
        // Per-plan bookkeeping while we assemble one combined update list.
        struct Pending {
            var label: String
            var willWrite: [String] = []          // ids whose prior state was read
            var missing: [String] = []            // ids not in the library
            var undos: [TrackUndo] = []
            var refile: [String] = []             // ids to re-file (no undo needed)
            var refileAlbums: [String: String] = [:]  // album each re-filed track ends on
            var artwork: (source: String, targets: [String])?
        }

        var updates: [(persistentID: String, changes: TrackChanges)] = []
        var pendings: [Pending] = []
        for plan in plans {
            var pending = Pending(label: plan.label)
            for id in plan.trackIDs {
                let changes = plan.changes(for: id)
                if changes.isEmpty { continue }
                guard let prior = snapshot[id] else { pending.missing.append(id); continue }
                updates.append((id, changes))
                pending.willWrite.append(id)
                pending.undos.append(TrackUndo(persistentID: id, inverse: changes.inverse(restoring: prior)))
            }
            for id in plan.refileTrackIDs ?? [] {
                guard let prior = snapshot[id] else { pending.missing.append(id); continue }
                pending.refile.append(id)
                pending.refileAlbums[id] = plan.changes(for: id).album ?? prior.album
            }
            if let source = plan.artworkSourceID, let retag = plan.retag {
                pending.artwork = (source, plan.trackIDs.filter { retag[$0] != nil })
            }
            pendings.append(pending)
        }

        // One batched write for every plan.
        let write: BatchWriteResult
        do { write = try library.updateTracks(updates) }
        catch {
            return pendings.map { p in
                var r = Result(undo: MergeUndo(label: p.label, trackUndos: []))
                r.failures = (p.willWrite + p.refile + p.missing).map { Failure(persistentID: $0, message: "\(error)") }
                return r
            }
        }

        let refileAlbums = pendings.reduce(into: [String: String]()) { $0.merge($1.refileAlbums) { a, _ in a } }
        // Skip tracks whose main write failed: re-filing them would sneak a retag
        // album in through the rename.
        let writeFailed = Set(pendings.flatMap(\.willWrite)).subtracting(write.updated)
        let refiled = refile(pendings.flatMap(\.refile).filter { !writeFailed.contains($0) }, albums: refileAlbums)

        // Covers last: only onto tracks whose retag actually landed.
        var covered = BatchWriteResult()
        for pending in pendings {
            guard let artwork = pending.artwork else { continue }
            let targets = artwork.targets.filter(write.updated.contains)
            guard !targets.isEmpty else { continue }
            do {
                let r = try library.copyArtwork(from: artwork.source, to: targets)
                covered.updated.formUnion(r.updated)
                covered.failures.merge(r.failures) { a, _ in a }
            } catch {
                for id in targets { covered.failures[id] = "\(error)" }
            }
        }

        return pendings.map { pending in
            var result = Result(undo: MergeUndo(label: pending.label,
                                                trackUndos: pending.undos.filter { write.updated.contains($0.persistentID) }))
            for id in pending.willWrite {
                if write.updated.contains(id) { result.updatedTrackIDs.append(id) }
                else { result.failures.append(Failure(persistentID: id, message: write.failures[id] ?? "update did not apply")) }
            }
            for id in pending.refile where !writeFailed.contains(id) {
                if refiled.updated.contains(id) {
                    if !result.updatedTrackIDs.contains(id) { result.updatedTrackIDs.append(id) }
                } else {
                    result.failures.append(Failure(persistentID: id, message: refiled.failures[id] ?? "update did not apply"))
                }
            }
            for id in pending.artwork?.targets ?? [] {
                if let reason = covered.failures[id] {
                    result.failures.append(Failure(persistentID: id, message: "cover not copied: \(reason)"))
                }
            }
            for id in pending.missing {
                result.failures.append(Failure(persistentID: id, message: "track not found"))
            }
            return result
        }
    }

    // MARK: - Re-file

    /// Re-file tracks into the album their tags name (`albums`, after any retag):
    /// rename the album, then restore it, as two separate writes so Music sees a
    /// real change and recomputes the album the track belongs to. The net edit is
    /// nothing, so there is no undo receipt. A track whose restore fails is
    /// reported with the temporary title it was left under.
    private func refile(_ requested: [String], albums: [String: String]) -> BatchWriteResult {
        var result = BatchWriteResult()
        var seen = Set<String>()
        let ids = requested.filter { seen.insert($0).inserted }
        guard !ids.isEmpty else { return result }

        let renamed: BatchWriteResult
        do { renamed = try library.updateTracks(ids.map { ($0, TrackChanges(album: Self.refileAlbum(albums[$0]!))) }) }
        catch {
            for id in ids { result.failures[id] = "\(error)" }
            return result
        }
        result.failures = renamed.failures

        let restore = ids.filter(renamed.updated.contains)
        let restored: BatchWriteResult
        do { restored = try library.updateTracks(restore.map { ($0, TrackChanges(album: albums[$0]!)) }) }
        catch { restored = BatchWriteResult(failures: Dictionary(uniqueKeysWithValues: restore.map { ($0, "\(error)") })) }

        result.updated = restored.updated
        for id in restore where !restored.updated.contains(id) {
            let reason = restored.failures[id] ?? "update did not apply"
            result.failures[id] = "album left as “\(Self.refileAlbum(albums[id]!))”; rename it back by hand (\(reason))"
        }
        return result
    }

    /// The temporary album title used while re-filing.
    static func refileAlbum(_ album: String) -> String { album + " [musicfix]" }

    // MARK: - Undo

    /// Revert a previously applied merge by replaying its inverse edits in one
    /// batched write. The returned `Result.undo` is the inverse-of-the-inverse —
    /// a receipt to re-apply the original merge (so undo is itself undoable).
    @discardableResult
    public func undo(_ receipt: MergeUndo) -> Result {
        let entries = receipt.trackUndos.filter { !$0.inverse.isEmpty }
        guard !entries.isEmpty else { return Result(undo: MergeUndo(label: "Redo: \(receipt.label)", trackUndos: [])) }

        let snapshot: [String: Track]
        do { snapshot = try snapshotByID() }
        catch { return unreadable(entries.map(\.persistentID), error: error) }

        var updates: [(persistentID: String, changes: TrackChanges)] = []
        var redo: [TrackUndo] = []
        var missing: [String] = []
        for entry in entries {
            guard let prior = snapshot[entry.persistentID] else { missing.append(entry.persistentID); continue }
            updates.append((entry.persistentID, entry.inverse))
            redo.append(TrackUndo(persistentID: entry.persistentID, inverse: entry.inverse.inverse(restoring: prior)))
        }

        let write: BatchWriteResult
        do { write = try library.updateTracks(updates) }
        catch {
            var r = Result(undo: MergeUndo(label: "Redo: \(receipt.label)", trackUndos: []))
            r.failures = entries.map { Failure(persistentID: $0.persistentID, message: "\(error)") }
            return r
        }

        var result = Result(undo: MergeUndo(label: "Redo: \(receipt.label)",
                                            trackUndos: redo.filter { write.updated.contains($0.persistentID) }))
        for entry in entries {
            let id = entry.persistentID
            if write.updated.contains(id) { result.updatedTrackIDs.append(id) }
            else if missing.contains(id) { result.failures.append(Failure(persistentID: id, message: "track not found")) }
            else { result.failures.append(Failure(persistentID: id, message: write.failures[id] ?? "update did not apply")) }
        }
        return result
    }

    // MARK: - Helpers

    private func snapshotByID() throws -> [String: Track] {
        Dictionary(try library.fetchTracks().map { ($0.persistentID, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private func unreadable(_ ids: [String], error: Error) -> Result {
        var r = Result()
        r.failures = ids.map { Failure(persistentID: $0, message: "could not read library: \(error)") }
        return r
    }
}
