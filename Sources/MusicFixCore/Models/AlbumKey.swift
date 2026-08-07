import Foundation

/// The identity Music.app uses (informally) to group tracks into an album in the
/// library: the pair of album-artist and album title. Two tracks with the same
/// `AlbumKey` show up as one album; a "split" is when tracks that *should* share a
/// key have drifted into different keys.
public struct AlbumKey: Equatable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let albumArtist: String
    public let album: String

    public init(albumArtist: String, album: String) {
        self.albumArtist = albumArtist
        self.album = album
    }

    public var description: String {
        "\(albumArtist) — \(album)"
    }
}
