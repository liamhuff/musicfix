import Foundation

/// Catches albums whose tracks agree on every tag yet sit under different Music
/// album IDs — typically a streamed track Apple Music linked to another release
/// (a single, another edition). Tags can't explain the split, so only the album ID
/// (`Track.albumID`, from `MusicLibraryExtras`) reveals it.
///
/// Tracks are grouped by exact album title and album artist (case-insensitive) —
/// not the edition-stripping canonical title, since "X" and "X (Deluxe)" are
/// different albums here. The largest album-ID fragment is taken as the real
/// album and the rest are re-filed into it. A group with no single largest
/// fragment (e.g. two one-track albums that share a title) is skipped as
/// ambiguous. Albums whose tracks disagree on the compilation flag are left to
/// `CompilationDetector`.
public struct AlbumIDDetector: SplitAlbumDetector {
    public let id = "album-id"
    public let displayName = "Album ID Split"

    private let normalizer: AlbumNormalizer

    public init(normalizer: AlbumNormalizer = AlbumNormalizer()) {
        self.normalizer = normalizer
    }

    public func detect(in tracks: [Track]) -> [SplitAlbumGroup] {
        var order: [AlbumKey] = []
        var byKey: [AlbumKey: [Track]] = [:]
        for t in tracks where t.albumID != nil {
            let title = t.album.trimmingCharacters(in: .whitespaces).lowercased()
            guard !title.isEmpty else { continue }
            let key = AlbumKey(albumArtist: normalizer.canonicalArtist(t.effectiveAlbumArtist), album: title)
            if byKey[key] == nil { order.append(key) }
            byKey[key, default: []].append(t)
        }

        var groups: [SplitAlbumGroup] = []
        for key in order {
            let group = byKey[key] ?? []
            guard Set(group.map(\.compilation)).count == 1 else { continue }

            var fragmentOrder: [String] = []
            var fragments: [String: [Track]] = [:]
            for t in group {
                let albumID = t.albumID!
                if fragments[albumID] == nil { fragmentOrder.append(albumID) }
                fragments[albumID, default: []].append(t)
            }
            guard fragments.count > 1 else { continue }

            let sorted = fragmentOrder.map { fragments[$0]! }.sorted { $0.count > $1.count }
            guard sorted[0].count > sorted[1].count else { continue }
            let main = sorted[0]
            let strays = sorted.dropFirst().flatMap { $0 }

            let displayAlbum = main[0].album
            let artist = CompilationDetector.mostCommon(main.map(\.effectiveAlbumArtist))
            let clusters = sorted.enumerated().map { i, tracks in
                cluster(tracks, album: displayAlbum, artist: artist, tag: i == 0 ? "main album" : "split off")
            }

            // Mostly-intact album with a few strays → high; near-even → lower.
            let dominance = Double(main.count) / Double(group.count)
            let confidence = min(0.5 + dominance * 0.4, 0.9)

            groups.append(
                SplitAlbumGroup(
                    detectorID: id,
                    suggestedAlbum: displayAlbum,
                    suggestedAlbumArtist: artist,
                    suggestedCompilation: nil,
                    clusters: clusters,
                    confidence: confidence,
                    refileTrackIDs: strays.map(\.persistentID)
                )
            )
        }
        return groups
    }

    private func cluster(_ tracks: [Track], album: String, artist: String, tag: String) -> AlbumCluster {
        AlbumCluster(
            key: AlbumKey(albumArtist: "\(artist) [\(tracks[0].albumID ?? "")]", album: album),
            trackIDs: tracks.map(\.persistentID),
            displayAlbum: album,
            displayAlbumArtist: "\(artist) — \(tag)",
            streamedTrackCount: tracks.filter(\.isStreamed).count
        )
    }
}
