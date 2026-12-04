import Foundation

/// A reviewable, declarative description of one album merge. MusicFix merges
/// split albums by unifying the hidden **compilation** flag ("set `compilation`
/// to this value on these tracks"), by **re-filing** tracks — renaming their
/// album and immediately restoring it, which makes Music recompute the album a
/// streamed track belongs to — and, for tracks Apple Music linked to another
/// release, by **retagging** them to match the album and copying its cover onto
/// them. Nothing mutates the library until a plan is applied.
public struct MergePlan: Equatable, Codable, Sendable {
    /// Album name, for display and undo-receipt labelling only.
    public var label: String
    /// The compilation flag to write on every track. `nil` leaves it untouched.
    public var targetCompilation: Bool?
    /// The tracks to regroup, by persistent ID.
    public var trackIDs: [String]
    /// Tracks to re-file (album renamed, then restored). `nil` for none.
    public var refileTrackIDs: [String]?
    /// Extra per-track edits (album, numbering) written alongside the compilation
    /// flag, keyed by persistent ID. Every key must also be in `trackIDs`.
    public var retag: [String: TrackChanges]?
    /// Track whose cover is copied onto every retagged track, so moved tracks
    /// stop showing the other release's artwork.
    public var artworkSourceID: String?

    public init(
        label: String = "",
        targetCompilation: Bool?,
        trackIDs: [String],
        refileTrackIDs: [String]? = nil,
        retag: [String: TrackChanges]? = nil,
        artworkSourceID: String? = nil
    ) {
        self.label = label
        self.targetCompilation = targetCompilation
        self.trackIDs = trackIDs
        self.refileTrackIDs = refileTrackIDs
        self.retag = retag
        self.artworkSourceID = artworkSourceID
    }

    /// The exact `TrackChanges` applied to `persistentID` under this plan.
    public func changes(for persistentID: String) -> TrackChanges {
        TrackChanges(compilation: targetCompilation).merging(retag?[persistentID] ?? TrackChanges())
    }
}
