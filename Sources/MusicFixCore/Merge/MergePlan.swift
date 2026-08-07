import Foundation

/// A reviewable, declarative description of one album merge: "make all these
/// tracks share this album identity". Produced from an approved detection (or by
/// hand in the CLI), then handed to `AlbumMerger`. Nothing mutates the library
/// until a plan is applied.
public struct MergePlan: Equatable, Codable, Sendable {
    /// Canonical album title every track should end up with.
    public var targetAlbum: String
    /// Canonical album artist to set. `nil` leaves album artist untouched.
    public var targetAlbumArtist: String?
    /// Force the compilation flag (Music splits compilations oddly). `nil` leaves
    /// it untouched.
    public var targetCompilation: Bool?
    /// Sort Album to write on every track, unifying Music's hidden grouping key.
    /// `nil` leaves Sort Album untouched.
    public var targetSortAlbum: String?
    /// Sort Album Artist to write on every track. `nil` leaves it untouched.
    public var targetSortAlbumArtist: String?
    /// The tracks to bring into the album, by persistent ID.
    public var trackIDs: [String]
    /// Optional per-track overrides (e.g. disc/track renumbering for a true
    /// multi-disc deluxe merge). Applied on top of the canonical fields above.
    public var perTrackOverrides: [String: TrackChanges]

    public init(
        targetAlbum: String,
        targetAlbumArtist: String? = nil,
        targetCompilation: Bool? = nil,
        targetSortAlbum: String? = nil,
        targetSortAlbumArtist: String? = nil,
        trackIDs: [String],
        perTrackOverrides: [String: TrackChanges] = [:]
    ) {
        self.targetAlbum = targetAlbum
        self.targetAlbumArtist = targetAlbumArtist
        self.targetCompilation = targetCompilation
        self.targetSortAlbum = targetSortAlbum
        self.targetSortAlbumArtist = targetSortAlbumArtist
        self.trackIDs = trackIDs
        self.perTrackOverrides = perTrackOverrides
    }

    /// The exact `TrackChanges` that would be applied to `persistentID` under this
    /// plan (canonical fields, then per-track overrides on top).
    public func changes(for persistentID: String) -> TrackChanges {
        var base = TrackChanges(
            album: targetAlbum,
            albumArtist: targetAlbumArtist,
            compilation: targetCompilation,
            sortAlbum: targetSortAlbum,
            sortAlbumArtist: targetSortAlbumArtist
        )
        if let override = perTrackOverrides[persistentID] {
            base = base.merging(override)
        }
        return base
    }
}
