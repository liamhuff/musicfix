import Foundation

/// A reviewable, declarative description of one album merge. MusicFix merges
/// split albums two ways: by unifying the hidden **compilation** flag ("set
/// `compilation` to this value on these tracks"), and by **re-filing** stray
/// tracks — renaming their album and immediately restoring it, which makes Music
/// recompute the album a streamed track belongs to. Nothing mutates the library
/// until a plan is applied.
public struct MergePlan: Equatable, Codable, Sendable {
    /// Album name, for display and undo-receipt labelling only.
    public var label: String
    /// The compilation flag to write on every track. `nil` leaves it untouched.
    public var targetCompilation: Bool?
    /// The tracks to regroup, by persistent ID.
    public var trackIDs: [String]
    /// Tracks to re-file (album renamed, then restored). `nil` for none.
    public var refileTrackIDs: [String]?

    public init(label: String = "", targetCompilation: Bool?, trackIDs: [String], refileTrackIDs: [String]? = nil) {
        self.label = label
        self.targetCompilation = targetCompilation
        self.trackIDs = trackIDs
        self.refileTrackIDs = refileTrackIDs
    }

    /// The exact `TrackChanges` applied to `persistentID` under this plan.
    public func changes(for persistentID: String) -> TrackChanges {
        TrackChanges(compilation: targetCompilation)
    }
}
