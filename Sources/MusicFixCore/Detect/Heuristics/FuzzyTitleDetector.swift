import Foundation

/// **Alternative heuristic** demonstrating the pluggable detector contract. After
/// edition-suffix normalization, it additionally clusters *same-artist* fragments
/// whose titles are merely close (normalized Levenshtein similarity over a
/// threshold) — catching typos, punctuation drift, and inconsistent featured-
/// artist tagging that the exact-match detector misses.
///
/// It is intentionally more aggressive (and thus lower-confidence) than
/// `EditionSuffixDetector`; the UI surfaces confidence so the user can decide.
public struct FuzzyTitleDetector: SplitAlbumDetector {
    public let id = "fuzzy-title"
    public let displayName = "Fuzzy Title Similarity"

    private let normalizer: AlbumNormalizer
    private let threshold: Double

    /// - Parameter threshold: minimum similarity (0...1) to treat two same-artist
    ///   titles as the same album. Default 0.82 is conservative.
    public init(normalizer: AlbumNormalizer = AlbumNormalizer(), threshold: Double = 0.82) {
        self.normalizer = normalizer
        self.threshold = threshold
    }

    public func detect(in tracks: [Track]) -> [SplitAlbumGroup] {
        let raws = Clustering.rawClusters(from: tracks)

        // Bucket fragments by canonical artist; titles are clustered within a
        // single artist only (never merge across artists).
        var artistOrder: [String] = []
        var byArtist: [String: [Clustering.RawCluster]] = [:]
        for raw in raws {
            guard let sample = raw.tracks.first else { continue }
            let artist = normalizer.canonicalArtist(sample.effectiveAlbumArtist)
            if byArtist[artist] == nil { artistOrder.append(artist) }
            byArtist[artist, default: []].append(raw)
        }

        var groups: [SplitAlbumGroup] = []
        for artist in artistOrder {
            let fragments = byArtist[artist] ?? []
            guard fragments.count >= 2 else { continue }
            for component in connectedComponents(in: fragments) where component.count >= 2 {
                let clusters = component.map(Clustering.albumCluster(from:))
                let suggestedAlbum = Clustering.suggestedTitle(among: clusters)
                let base = Clustering.baseCluster(among: clusters, suggestedTitle: suggestedAlbum)
                groups.append(
                    SplitAlbumGroup(
                        detectorID: id,
                        suggestedAlbum: suggestedAlbum,
                        suggestedAlbumArtist: Clustering.suggestedArtist(among: clusters),
                        suggestedSortAlbum: base?.displaySortAlbum ?? "",
                        suggestedSortAlbumArtist: base?.displaySortAlbumArtist ?? "",
                        clusters: clusters,
                        confidence: componentConfidence(component)
                    )
                )
            }
        }
        return groups
    }

    // MARK: - Clustering by title similarity (union-find over a similarity graph)

    private func connectedComponents(in fragments: [Clustering.RawCluster]) -> [[Clustering.RawCluster]] {
        let titles = fragments.map { normalizer.canonicalAlbum($0.tracks.first?.album ?? "") }
        var parent = Array(0..<fragments.count)

        func find(_ x: Int) -> Int {
            var r = x
            while parent[r] != r { parent[r] = parent[parent[r]]; r = parent[r] }
            return r
        }
        func union(_ a: Int, _ b: Int) { parent[find(a)] = find(b) }

        for i in 0..<fragments.count {
            for j in (i + 1)..<fragments.count {
                if titles[i].isEmpty || titles[j].isEmpty { continue }
                if similarity(titles[i], titles[j]) >= threshold {
                    union(i, j)
                }
            }
        }

        var byRoot: [Int: [Clustering.RawCluster]] = [:]
        var rootOrder: [Int] = []
        for i in 0..<fragments.count {
            let r = find(i)
            if byRoot[r] == nil { rootOrder.append(r) }
            byRoot[r, default: []].append(fragments[i])
        }
        return rootOrder.compactMap { byRoot[$0] }
    }

    private func componentConfidence(_ component: [Clustering.RawCluster]) -> Double {
        // Fuzzy matches are inherently less certain; cap below the exact detector.
        let titles = component.map { normalizer.canonicalAlbum($0.tracks.first?.album ?? "") }
        var minSim = 1.0
        for i in 0..<titles.count {
            for j in (i + 1)..<titles.count {
                minSim = min(minSim, similarity(titles[i], titles[j]))
            }
        }
        // Map the weakest in-cluster similarity into a modest confidence band.
        return min(max(0.3 + (minSim - threshold) * 1.5, 0.3), 0.8)
    }

    // MARK: - String similarity

    /// 1 - normalizedLevenshtein. 1.0 == identical, 0.0 == completely different.
    func similarity(_ a: String, _ b: String) -> Double {
        if a == b { return 1.0 }
        let distance = Double(levenshtein(Array(a), Array(b)))
        let maxLen = Double(max(a.count, b.count))
        guard maxLen > 0 else { return 1.0 }
        return 1.0 - distance / maxLen
    }

    private func levenshtein(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var curr = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            curr[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &curr)
        }
        return prev[b.count]
    }
}
