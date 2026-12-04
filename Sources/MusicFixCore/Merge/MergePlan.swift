import Foundation

/// A reviewable, declarative description of one album merge. MusicFix merges
/// split albums by unifying the hidden **compilation** flag — the one metadata
/// lever that actually regroups album tiles in Apple Music — so a plan is simply
/// "set `compilation` to this value on these tracks." Nothing mutates the library
/// until a plan is applied.
public struct MergePlan: Equatable, Codable, Sendable {
    /// Album name, for display and undo-receipt labelling only.
    public var label: String
    /// The compilation flag to write on every track. `nil` leaves it untouched.
    public var targetCompilation: Bool?
    /// The tracks to regroup, by persistent ID.
    public var trackIDs: [String]

    public init(label: String = "", targetCompilation: Bool?, trackIDs: [String]) {
        self.label = label
        self.targetCompilation = targetCompilation
        self.trackIDs = trackIDs
    }

    /// The exact `TrackChanges` applied to `persistentID` under this plan.
    public func changes(for persistentID: String) -> TrackChanges {
        TrackChanges(compilation: targetCompilation)
    }
}
