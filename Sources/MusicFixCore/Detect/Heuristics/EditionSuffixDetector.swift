import Foundation

/// **Default heuristic.** Normalizes album titles (stripping "(Deluxe Edition)",
/// "[Remastered 2011]", "- Bonus Track Version", etc. via `AlbumNormalizer`) and
/// groups fragments that share the same canonical (artist, album). Any canonical
/// group made of two or more distinct raw album keys is reported as a split.
///
/// This catches the most common Apple Music breakage — the deluxe/expanded/
/// remastered re-catalog — with essentially no false positives, because it only
/// merges titles that differ purely by a known edition qualifier.
public struct EditionSuffixDetector: SplitAlbumDetector {
    public let id = "edition-suffix"
    public let displayName = "Edition Suffix (Deluxe / Remastered / Expanded)"

    private let normalizer: AlbumNormalizer

    public init(normalizer: AlbumNormalizer = AlbumNormalizer()) {
        self.normalizer = normalizer
    }

    public func detect(in tracks: [Track]) -> [SplitAlbumGroup] {
        let raws = Clustering.rawClusters(from: tracks)

        // Group raw fragments by their normalized (canonical) key.
        var order: [AlbumKey] = []
        var byCanonical: [AlbumKey: [Clustering.RawCluster]] = [:]
        for raw in raws {
            guard let sample = raw.tracks.first else { continue }
            let canonical = normalizer.canonicalKey(for: sample)
            // Ignore fragments whose canonical album is empty (untitled).
            guard !canonical.album.isEmpty else { continue }
            if byCanonical[canonical] == nil { order.append(canonical) }
            byCanonical[canonical, default: []].append(raw)
        }

        var groups: [SplitAlbumGroup] = []
        for canonical in order {
            guard let fragments = byCanonical[canonical], fragments.count >= 2 else { continue }
            let clusters = fragments.map(Clustering.albumCluster(from:))
            let suggestedAlbum = Clustering.suggestedTitle(among: clusters)
            let suggestedArtist = Clustering.suggestedArtist(among: clusters)
            let base = Clustering.baseCluster(among: clusters, suggestedTitle: suggestedAlbum)
            groups.append(
                SplitAlbumGroup(
                    detectorID: id,
                    suggestedAlbum: suggestedAlbum,
                    suggestedAlbumArtist: suggestedArtist,
                    suggestedSortAlbum: base?.displaySortAlbum ?? "",
                    suggestedSortAlbumArtist: base?.displaySortAlbumArtist ?? "",
                    clusters: clusters,
                    confidence: confidence(for: fragments, suggestedAlbum: suggestedAlbum)
                )
            )
        }
        return groups
    }

    /// Confidence is high for this detector since matches are exact-after-
    /// normalization, but we nudge it by corroborating signals.
    private func confidence(for fragments: [Clustering.RawCluster], suggestedAlbum: String) -> Double {
        var score = 0.6

        // A clean base edition (one fragment's raw title == suggested title)
        // strongly implies the others are variants of it.
        let hasCleanBase = fragments.contains { $0.tracks.first?.album == suggestedAlbum }
        if hasCleanBase { score += 0.25 }

        // Shared release year across fragments corroborates "same album".
        let years = Set(fragments.compactMap { $0.tracks.first?.year }.filter { $0 > 0 })
        if years.count == 1 { score += 0.1 }

        // Implausibly large merged albums are suspicious.
        let total = fragments.reduce(0) { $0 + $1.tracks.count }
        if total > 60 { score -= 0.2 }

        return min(max(score, 0.0), 0.99)
    }
}
