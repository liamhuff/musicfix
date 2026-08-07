import Foundation

/// Catches the split the title-based detectors **cannot see**: tracks whose
/// *visible* Album and Album Artist are identical, but whose hidden Sorting
/// fields (`sort album` / `sort album artist`) disagree. Music groups albums
/// partly by those sort values, so a single album can fragment into two tiles
/// even though the on-screen "Album" text matches.
///
/// Because the title detectors key on the visible `AlbumKey`, they collapse these
/// tracks into one cluster and report nothing. This detector instead groups by
/// the visible album, then sub-partitions by the sort identity and flags any
/// album that resolves to more than one sort fragment. The merge unifies the
/// sort fields to the album's predominant ("base") values.
public struct SortDivergenceDetector: SplitAlbumDetector {
    public let id = "sort-divergence"
    public let displayName = "Sort Metadata Divergence (same album, different Sort As)"

    private let normalizer: AlbumNormalizer

    public init(normalizer: AlbumNormalizer = AlbumNormalizer()) {
        self.normalizer = normalizer
    }

    public func detect(in tracks: [Track]) -> [SplitAlbumGroup] {
        // Group by the visible album identity.
        var order: [AlbumKey] = []
        var byKey: [AlbumKey: [Track]] = [:]
        for t in tracks {
            let key = t.albumKey
            if byKey[key] == nil { order.append(key) }
            byKey[key, default: []].append(t)
        }

        var groups: [SplitAlbumGroup] = []
        for key in order {
            guard !key.album.isEmpty else { continue }
            let groupTracks = byKey[key] ?? []
            guard groupTracks.count >= 2 else { continue }

            // Sub-partition by the *normalized* sort identity, so only genuine
            // divergence counts — article prefixes ("The Suburbs" vs "Suburbs"),
            // edition suffixes, and blank-vs-title sort fields all collapse and are
            // not treated as splits.
            var sortOrder: [String] = []
            var bySort: [String: [Track]] = [:]
            for t in groupTracks {
                let albumPart = t.sortAlbum.isEmpty ? t.album : t.sortAlbum
                let artistPart = t.effectiveSortAlbumArtist.isEmpty ? t.effectiveAlbumArtist : t.effectiveSortAlbumArtist
                let sortKey = normalizer.canonicalSortAlbum(albumPart) + "\u{1}" + normalizer.canonicalSortArtist(artistPart)
                if bySort[sortKey] == nil { sortOrder.append(sortKey) }
                bySort[sortKey, default: []].append(t)
            }
            guard sortOrder.count >= 2 else { continue } // sort fields agree → fine

            let clusters = sortOrder.map { sortKey -> AlbumCluster in
                let ts = bySort[sortKey] ?? []
                let f = ts.first
                return AlbumCluster(
                    key: key,
                    trackIDs: ts.map(\.persistentID),
                    displayAlbum: f?.album ?? key.album,
                    displayAlbumArtist: f?.effectiveAlbumArtist ?? key.albumArtist,
                    displaySortAlbum: f?.sortAlbum ?? "",
                    displaySortAlbumArtist: f?.effectiveSortAlbumArtist ?? "",
                    streamedTrackCount: ts.filter(\.isStreamed).count
                )
            }

            // "Copy the base edition's": the album's predominant sort values win.
            groups.append(
                SplitAlbumGroup(
                    detectorID: id,
                    suggestedAlbum: key.album,
                    suggestedAlbumArtist: key.albumArtist,
                    suggestedSortAlbum: Clustering.mostCommon(groupTracks.map(\.sortAlbum)),
                    suggestedSortAlbumArtist: Clustering.mostCommon(groupTracks.map(\.effectiveSortAlbumArtist)),
                    clusters: clusters,
                    // Same visible album → very likely the same album; high confidence.
                    confidence: 0.9
                )
            )
        }
        return groups
    }
}
