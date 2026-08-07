import Foundation

/// The inverse edit for one track: replaying it restores that track's metadata to
/// what it was immediately before a merge wrote to it.
public struct TrackUndo: Equatable, Codable, Sendable {
    public let persistentID: String
    public let inverse: TrackChanges

    public init(persistentID: String, inverse: TrackChanges) {
        self.persistentID = persistentID
        self.inverse = inverse
    }
}

/// A durable receipt produced when a `MergePlan` is applied. It records, per
/// track, exactly how to put the prior values back. Persisted alongside the scan
/// so a merge can be undone in a later session. `trackUndos` only contains tracks
/// whose prior state was captured (and therefore actually written).
public struct MergeUndo: Equatable, Codable, Sendable {
    public let appliedAt: Date
    /// Human-readable label (the merge's target album) for UI/logging.
    public let label: String
    public var trackUndos: [TrackUndo]

    public init(appliedAt: Date = Date(), label: String, trackUndos: [TrackUndo]) {
        self.appliedAt = appliedAt
        self.label = label
        self.trackUndos = trackUndos
    }

    public var isEmpty: Bool { trackUndos.isEmpty }
    public var trackCount: Int { trackUndos.count }
}
