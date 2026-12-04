import Foundation

/// Outcome of a batched write: which persistent IDs were actually updated, and,
/// for those that weren't, the per-track reason (e.g. the raw Music/AppleScript
/// error). A resilient batch keeps going past a failing track, so a single
/// un-editable track ("no longer available" → error -54) no longer sinks the rest.
public struct BatchWriteResult: Sendable {
    public var updated: Set<String>
    /// persistentID → failure reason for tracks that were attempted but not written.
    public var failures: [String: String]

    public init(updated: Set<String> = [], failures: [String: String] = [:]) {
        self.updated = updated
        self.failures = failures
    }
}

/// The contract every album-level operation depends on. Detection reads via
/// `fetchTracks`; the merger writes via `updateTrack`. Both the live
/// AppleScript-backed implementation and the in-memory test fake conform, so all
/// business logic is exercised without touching Music.app.
public protocol MusicLibrary {
    /// Snapshot every track in the user's library.
    func fetchTracks() throws -> [Track]

    /// Snapshot a single track by persistent ID, or `nil` if it no longer exists.
    /// Used to capture prior state for undo immediately before a write.
    func fetchTrack(persistentID: String) throws -> Track?

    /// Apply a set of field edits to one track, identified by its persistent ID.
    func updateTrack(persistentID: String, changes: TrackChanges) throws

    /// Apply many edits in one operation, returning which tracks were updated and
    /// the per-track reason for any that weren't. AppleScript implements this as a
    /// *single* batched round-trip (one `osascript`) that isolates each track's
    /// write, so one failure neither aborts the batch nor loses its reason.
    func updateTracks(_ updates: [(persistentID: String, changes: TrackChanges)]) throws -> BatchWriteResult

    /// Copy the cover of `source` onto each of `targets`, returning which targets
    /// received it and why any didn't.
    func copyArtwork(from source: String, to targets: [String]) throws -> BatchWriteResult
}

public extension MusicLibrary {
    /// Default: scan the whole library. Concrete implementations override this
    /// with a targeted read where possible (AppleScript queries one track).
    func fetchTrack(persistentID: String) throws -> Track? {
        try fetchTracks().first { $0.persistentID == persistentID }
    }

    /// Default: apply each edit individually, in order, collecting per-track
    /// failures rather than aborting. Concrete implementations (AppleScript)
    /// override this to batch into one round-trip.
    func updateTracks(_ updates: [(persistentID: String, changes: TrackChanges)]) throws -> BatchWriteResult {
        var result = BatchWriteResult()
        for update in updates where !update.changes.isEmpty {
            do {
                try updateTrack(persistentID: update.persistentID, changes: update.changes)
                result.updated.insert(update.persistentID)
            } catch {
                result.failures[update.persistentID] = "\(error)"
            }
        }
        return result
    }
}
