import Foundation

/// Shared helpers for detectors: grouping a flat track list into the album
/// fragments Music.app currently shows, and turning those into `AlbumCluster`s.
enum Clustering {

    /// A raw album fragment as it exists in the library right now.
    struct RawCluster {
        let key: AlbumKey
        var tracks: [Track]
    }

    /// Group tracks by their current `AlbumKey`, preserving first-seen order so
    /// detection output is deterministic (important for stable tests/checkpoints).
    static func rawClusters(from tracks: [Track]) -> [RawCluster] {
        var order: [AlbumKey] = []
        var byKey: [AlbumKey: [Track]] = [:]
        for track in tracks {
            let key = track.albumKey
            if byKey[key] == nil { order.append(key) }
            byKey[key, default: []].append(track)
        }
        return order.map { RawCluster(key: $0, tracks: byKey[$0] ?? []) }
    }

    static func albumCluster(from raw: RawCluster) -> AlbumCluster {
        let first = raw.tracks.first
        return AlbumCluster(
            key: raw.key,
            trackIDs: raw.tracks.map(\.persistentID),
            displayAlbum: first?.album ?? raw.key.album,
            displayAlbumArtist: first?.effectiveAlbumArtist ?? raw.key.albumArtist,
            displaySortAlbum: mostCommon(raw.tracks.map(\.sortAlbum)),
            displaySortAlbumArtist: mostCommon(raw.tracks.map(\.effectiveSortAlbumArtist)),
            streamedTrackCount: raw.tracks.filter(\.isStreamed).count
        )
    }

    /// The base fragment (the one whose title we keep) supplies the canonical sort
    /// values per the chosen "copy the base edition's" strategy.
    static func baseCluster(among clusters: [AlbumCluster], suggestedTitle: String) -> AlbumCluster? {
        clusters.first { $0.displayAlbum == suggestedTitle } ?? clusters.first
    }

    /// Most frequent string in a list (ties → first seen); "" if empty.
    static func mostCommon(_ values: [String]) -> String {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for v in values {
            if counts[v] == nil { order.append(v) }
            counts[v, default: 0] += 1
        }
        return order.max { (counts[$0] ?? 0) < (counts[$1] ?? 0) } ?? ""
    }

    /// Partition tracks by a *fine* key — album identity **and** sort identity —
    /// so the resulting clusters are non-overlapping yet still expose sort
    /// divergence (sort-differing tracks land in different clusters). Used by the
    /// combined detector to rebuild a coherent fragment view from the union of
    /// several detectors' track sets.
    static func fineClusters(from tracks: [Track]) -> [AlbumCluster] {
        struct Key: Hashable {
            let albumArtist: String
            let album: String
            let sortAlbum: String
            let sortAlbumArtist: String
        }
        var order: [Key] = []
        var byKey: [Key: [Track]] = [:]
        for t in tracks {
            let key = Key(albumArtist: t.effectiveAlbumArtist, album: t.album,
                          sortAlbum: t.sortAlbum, sortAlbumArtist: t.effectiveSortAlbumArtist)
            if byKey[key] == nil { order.append(key) }
            byKey[key, default: []].append(t)
        }
        return order.map { key in
            let ts = byKey[key] ?? []
            let first = ts.first
            return AlbumCluster(
                key: AlbumKey(albumArtist: key.albumArtist, album: key.album),
                trackIDs: ts.map(\.persistentID),
                displayAlbum: first?.album ?? key.album,
                displayAlbumArtist: first?.effectiveAlbumArtist ?? key.albumArtist,
                displaySortAlbum: first?.sortAlbum ?? key.sortAlbum,
                displaySortAlbumArtist: first?.effectiveSortAlbumArtist ?? key.sortAlbumArtist,
                streamedTrackCount: ts.filter(\.isStreamed).count
            )
        }
    }

    /// Pick the canonical display title among fragments: the shortest title wins,
    /// since "Album" is a prefix of "Album (Deluxe Edition)". Ties broken
    /// alphabetically for determinism.
    static func suggestedTitle(among clusters: [AlbumCluster]) -> String {
        clusters.map(\.displayAlbum).min { a, b in
            a.count != b.count ? a.count < b.count : a < b
        } ?? ""
    }

    /// The most common album-artist across fragments (ties → first seen).
    static func suggestedArtist(among clusters: [AlbumCluster]) -> String {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for c in clusters {
            if counts[c.displayAlbumArtist] == nil { order.append(c.displayAlbumArtist) }
            counts[c.displayAlbumArtist, default: 0] += 1
        }
        return order.max { (counts[$0] ?? 0) < (counts[$1] ?? 0) } ?? (clusters.first?.displayAlbumArtist ?? "")
    }
}
