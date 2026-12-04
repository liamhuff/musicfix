import Foundation

/// Catches splits caused by an inconsistent **compilation** flag. Music groups a
/// `compilation`-flagged album under "Compilations" by album title (ignoring the
/// per-track artists); an un-flagged track instead scatters to its own artist. So
/// when one album's tracks disagree on the flag, the album fragments — and the
/// title/sort detectors can't see it, because the flag is neither a title nor a
/// sort field.
///
/// Compilations span many track artists, so the album **title** is the only
/// reliable anchor. To avoid merging two genuinely different albums that happen
/// to share a title, a coherence guard requires the title-group to share a single
/// release year *or* a single album artist. The merge unifies the flag to the
/// album's **majority** value (so a lone stray flag is corrected either way).
public struct CompilationDetector: SplitAlbumDetector {
    public let id = "compilation"
    public let displayName = "Compilation Flag Inconsistency"

    private let normalizer: AlbumNormalizer

    public init(normalizer: AlbumNormalizer = AlbumNormalizer()) {
        self.normalizer = normalizer
    }

    public func detect(in tracks: [Track]) -> [SplitAlbumGroup] {
        // Group by normalized album title only.
        var order: [String] = []
        var byTitle: [String: [Track]] = [:]
        for t in tracks {
            let title = normalizer.canonicalAlbum(t.album)
            guard !title.isEmpty else { continue }
            if byTitle[title] == nil { order.append(title) }
            byTitle[title, default: []].append(t)
        }

        var groups: [SplitAlbumGroup] = []
        for title in order {
            let group = byTitle[title] ?? []
            guard group.count >= 2 else { continue }

            let comps = group.filter(\.compilation)
            let nonComps = group.filter { !$0.compilation }
            // A genuine inconsistency: some flagged, some not.
            guard !comps.isEmpty, !nonComps.isEmpty else { continue }

            // Coherence guard against same-titled-but-different albums.
            let years = Set(group.map(\.year).filter { $0 > 0 })
            let artists = Set(group.map { normalizer.canonicalArtist($0.effectiveAlbumArtist) })
            guard years.count <= 1 || artists.count == 1 else { continue }

            // Majority flag wins; the winning fragment supplies the album artist.
            let unifyToCompilation = comps.count >= nonComps.count
            let winners = unifyToCompilation ? comps : nonComps
            let displayAlbum = group.first?.album ?? title
            let suggestedArtist = Self.mostCommon(winners.map(\.effectiveAlbumArtist))

            let clusters = [
                cluster(comps, album: displayAlbum, tag: "compilation"),
                cluster(nonComps, album: displayAlbum, tag: "not compilation"),
            ]

            // Clear majority → higher confidence; near-even → lower.
            let dominance = Double(max(comps.count, nonComps.count)) / Double(group.count)
            let confidence = min(0.55 + dominance * 0.3 + (years.count == 1 ? 0.1 : 0), 0.9)

            groups.append(
                SplitAlbumGroup(
                    detectorID: id,
                    suggestedAlbum: displayAlbum,
                    suggestedAlbumArtist: suggestedArtist,
                    suggestedCompilation: unifyToCompilation,
                    clusters: clusters,
                    confidence: confidence
                )
            )
        }
        return groups
    }

    /// Most frequent value (ties → first seen); "" if empty.
    static func mostCommon(_ values: [String]) -> String {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for v in values {
            if counts[v] == nil { order.append(v) }
            counts[v, default: 0] += 1
        }
        return order.max { (counts[$0] ?? 0) < (counts[$1] ?? 0) } ?? ""
    }

    private func cluster(_ tracks: [Track], album: String, tag: String) -> AlbumCluster {
        let artist = Self.mostCommon(tracks.map(\.effectiveAlbumArtist))
        return AlbumCluster(
            key: AlbumKey(albumArtist: "\(artist) [\(tag)]", album: album),
            trackIDs: tracks.map(\.persistentID),
            displayAlbum: album,
            displayAlbumArtist: "\(artist.isEmpty ? "Various Artists" : artist) — \(tag)",
            streamedTrackCount: tracks.filter(\.isStreamed).count
        )
    }
}
