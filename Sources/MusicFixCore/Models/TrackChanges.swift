import Foundation

/// A set of field edits to apply to a single track. Every field is optional;
/// `nil` means "leave unchanged". This is the unit of mutation that crosses the
/// `MusicLibrary` boundary (and ultimately becomes `set <field> of track ...`
/// AppleScript statements).
public struct TrackChanges: Equatable, Hashable, Codable, Sendable {
    public var album: String?
    public var albumArtist: String?
    public var discNumber: Int?
    public var discCount: Int?
    public var trackNumber: Int?
    public var trackCount: Int?
    public var compilation: Bool?
    /// Sort Album ("Sort As" for the album). Album-level sort field we unify.
    public var sortAlbum: String?
    /// Sort Album Artist. Album-level sort field we unify.
    public var sortAlbumArtist: String?

    public init(
        album: String? = nil,
        albumArtist: String? = nil,
        discNumber: Int? = nil,
        discCount: Int? = nil,
        trackNumber: Int? = nil,
        trackCount: Int? = nil,
        compilation: Bool? = nil,
        sortAlbum: String? = nil,
        sortAlbumArtist: String? = nil
    ) {
        self.album = album
        self.albumArtist = albumArtist
        self.discNumber = discNumber
        self.discCount = discCount
        self.trackNumber = trackNumber
        self.trackCount = trackCount
        self.compilation = compilation
        self.sortAlbum = sortAlbum
        self.sortAlbumArtist = sortAlbumArtist
    }

    /// True when no field would actually change anything.
    public var isEmpty: Bool {
        album == nil && albumArtist == nil && discNumber == nil &&
        discCount == nil && trackNumber == nil && trackCount == nil &&
        compilation == nil && sortAlbum == nil && sortAlbumArtist == nil
    }

    /// Returns a copy where fields set in `other` override fields in `self`.
    public func merging(_ other: TrackChanges) -> TrackChanges {
        TrackChanges(
            album: other.album ?? album,
            albumArtist: other.albumArtist ?? albumArtist,
            discNumber: other.discNumber ?? discNumber,
            discCount: other.discCount ?? discCount,
            trackNumber: other.trackNumber ?? trackNumber,
            trackCount: other.trackCount ?? trackCount,
            compilation: other.compilation ?? compilation,
            sortAlbum: other.sortAlbum ?? sortAlbum,
            sortAlbumArtist: other.sortAlbumArtist ?? sortAlbumArtist
        )
    }

    /// The change-set that restores `current`'s values for exactly the fields
    /// this one touches. Applying `self` and then `self.inverse(restoring:)` (with
    /// the pre-change track) is a no-op — this is the basis of undo.
    public func inverse(restoring current: Track) -> TrackChanges {
        TrackChanges(
            album: album != nil ? current.album : nil,
            albumArtist: albumArtist != nil ? current.albumArtist : nil,
            discNumber: discNumber != nil ? current.discNumber : nil,
            discCount: discCount != nil ? current.discCount : nil,
            trackNumber: trackNumber != nil ? current.trackNumber : nil,
            trackCount: trackCount != nil ? current.trackCount : nil,
            compilation: compilation != nil ? current.compilation : nil,
            sortAlbum: sortAlbum != nil ? current.sortAlbum : nil,
            sortAlbumArtist: sortAlbumArtist != nil ? current.sortAlbumArtist : nil
        )
    }

    /// Applies these changes to a track, returning the updated copy. Used by
    /// `InMemoryMusicLibrary` and by callers that want a preview without writing.
    public func applied(to track: Track) -> Track {
        var t = track
        if let v = album { t.album = v }
        if let v = albumArtist { t.albumArtist = v }
        if let v = discNumber { t.discNumber = v }
        if let v = discCount { t.discCount = v }
        if let v = trackNumber { t.trackNumber = v }
        if let v = trackCount { t.trackCount = v }
        if let v = compilation { t.compilation = v }
        if let v = sortAlbum { t.sortAlbum = v }
        if let v = sortAlbumArtist { t.sortAlbumArtist = v }
        return t
    }
}
