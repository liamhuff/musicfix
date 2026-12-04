import Foundation

/// An immutable snapshot of a single Music.app library track.
///
/// `persistentID` is Music.app's stable hex identifier (`persistent ID` in
/// AppleScript). It survives metadata edits, which is exactly why we key all
/// mutations off it rather than off album/title text.
public struct Track: Equatable, Hashable, Codable, Sendable {
    public let persistentID: String
    public var name: String
    public var artist: String
    public var albumArtist: String
    public var album: String
    public var discNumber: Int
    public var discCount: Int
    public var trackNumber: Int
    public var trackCount: Int
    public var year: Int
    public var genre: String
    public var compilation: Bool

    // Music.app "Sorting" fields (Get Info → Sorting). Music groups and orders
    // albums partly by these hidden values, so two tracks with identical visible
    // `album` text but different `sortAlbum` can show up as separate album tiles.
    public var sortName: String
    public var sortArtist: String
    public var sortAlbum: String
    public var sortAlbumArtist: String
    public var sortComposer: String

    /// Music's `cloud status` (e.g. "subscription", "downloaded", "purchased",
    /// "matched", "uploaded"). For `subscription` tracks, Music groups albums by
    /// the Apple Music *catalog* album, so editing tags can't regroup them.
    public var cloudStatus: String

    /// Music.app's internal album identity (the album tile this track sits in),
    /// read from the iTunesLibrary framework — AppleScript can't see it. Streamed
    /// tracks with identical tags can still carry different album IDs, which is
    /// what splits them across tiles. `nil` when unavailable.
    public var albumID: String?

    /// When the track was added to the library (iTunesLibrary framework). Tracks
    /// added in the same second came in together, normally from one album.
    public var dateAdded: Date?

    public init(
        persistentID: String,
        name: String = "",
        artist: String = "",
        albumArtist: String = "",
        album: String = "",
        discNumber: Int = 0,
        discCount: Int = 0,
        trackNumber: Int = 0,
        trackCount: Int = 0,
        year: Int = 0,
        genre: String = "",
        compilation: Bool = false,
        sortName: String = "",
        sortArtist: String = "",
        sortAlbum: String = "",
        sortAlbumArtist: String = "",
        sortComposer: String = "",
        cloudStatus: String = "",
        albumID: String? = nil,
        dateAdded: Date? = nil
    ) {
        self.persistentID = persistentID
        self.name = name
        self.artist = artist
        self.albumArtist = albumArtist
        self.album = album
        self.discNumber = discNumber
        self.discCount = discCount
        self.trackNumber = trackNumber
        self.trackCount = trackCount
        self.year = year
        self.genre = genre
        self.compilation = compilation
        self.sortName = sortName
        self.sortArtist = sortArtist
        self.sortAlbum = sortAlbum
        self.sortAlbumArtist = sortAlbumArtist
        self.sortComposer = sortComposer
        self.cloudStatus = cloudStatus
        self.albumID = albumID
        self.dateAdded = dateAdded
    }

    /// True for Apple Music streamed tracks, which Music groups by catalog album —
    /// metadata edits won't visually regroup them until they're downloaded.
    public var isStreamed: Bool { cloudStatus == "subscription" }

    /// The album-level sort artist. When `sortAlbumArtist` is blank, falls back to
    /// the (album) artist — **never** to the per-track `sortArtist`, which varies
    /// by featured artist and is not an album-grouping signal.
    public var effectiveSortAlbumArtist: String {
        sortAlbumArtist.trimmingCharacters(in: .whitespaces).isEmpty ? effectiveAlbumArtist : sortAlbumArtist
    }

    /// The effective album-artist used for grouping: falls back to `artist`
    /// when `albumArtist` is blank (Music.app frequently leaves it empty).
    public var effectiveAlbumArtist: String {
        albumArtist.trimmingCharacters(in: .whitespaces).isEmpty ? artist : albumArtist
    }

    /// The grouping identity this track currently belongs to.
    public var albumKey: AlbumKey {
        AlbumKey(albumArtist: effectiveAlbumArtist, album: album)
    }
}
