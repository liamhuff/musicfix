import Foundation

/// Orchestrates several detectors in a single pass and **merges overlapping
/// suggestions** so one real album that trips multiple heuristics (e.g. a deluxe
/// edition that *also* has a divergent Sort Album and an inconsistent compilation
/// flag) becomes one combined suggestion carrying every fix — instead of three
/// near-duplicate rows.
///
/// Two sub-detector groups are merged when they share any track (a track belongs
/// to exactly one album, so a shared track means the same album). The merged
/// group's fragments are rebuilt with `Clustering.fineClusters` — a partition by
/// album *and* sort identity — which is non-overlapping yet still surfaces sort
/// divergence, so the combined `mergePlan()` applies the title, sort, and
/// compilation fixes together. Groups that don't overlap anything pass through
/// unchanged, preserving their detector-specific display.
public struct CombinedDetector: SplitAlbumDetector {
    public let id = "all"
    public let displayName = "All heuristics (combined)"

    private let detectors: [SplitAlbumDetector]

    /// - Parameter detectors: the high-precision sub-detectors to combine. Fuzzy
    ///   matching is intentionally excluded by default (it's exploratory and
    ///   lower-confidence); select it on its own when you want it.
    public init(detectors: [SplitAlbumDetector]) {
        self.detectors = detectors
    }

    public func detect(in tracks: [Track]) -> [SplitAlbumGroup] {
        let groups = detectors.flatMap { $0.detect(in: tracks) }
        guard !groups.isEmpty else { return [] }

        // Union-find: merge groups that share a track ID.
        var parent = Array(groups.indices)
        func find(_ x: Int) -> Int {
            var r = x
            while parent[r] != r { parent[r] = parent[parent[r]]; r = parent[r] }
            return r
        }
        func union(_ a: Int, _ b: Int) { parent[find(a)] = find(b) }

        var ownerByTrack: [String: Int] = [:]
        for (index, group) in groups.enumerated() {
            for id in group.allTrackIDs {
                if let prev = ownerByTrack[id] { union(index, prev) } else { ownerByTrack[id] = index }
            }
        }

        var membersByRoot: [Int: [Int]] = [:]
        var rootOrder: [Int] = []
        for index in groups.indices {
            let root = find(index)
            if membersByRoot[root] == nil { rootOrder.append(root) }
            membersByRoot[root, default: []].append(index)
        }

        let trackByID = Dictionary(tracks.map { ($0.persistentID, $0) }, uniquingKeysWith: { a, _ in a })
        var firstIndexByID: [String: Int] = [:]
        for (i, t) in tracks.enumerated() where firstIndexByID[t.persistentID] == nil {
            firstIndexByID[t.persistentID] = i
        }

        let combined: [SplitAlbumGroup] = rootOrder.map { root in
            let members = (membersByRoot[root] ?? []).map { groups[$0] }
            return members.count == 1 ? members[0] : combine(members, trackByID: trackByID)
        }

        // Deterministic output: order by the earliest library position touched.
        return combined.sorted { a, b in
            let ai = a.allTrackIDs.compactMap { firstIndexByID[$0] }.min() ?? Int.max
            let bi = b.allTrackIDs.compactMap { firstIndexByID[$0] }.min() ?? Int.max
            return ai < bi
        }
    }

    private func combine(_ members: [SplitAlbumGroup], trackByID: [String: Track]) -> SplitAlbumGroup {
        var seen = Set<String>()
        var unionIDs: [String] = []
        for member in members {
            for id in member.allTrackIDs where !seen.contains(id) {
                seen.insert(id)
                unionIDs.append(id)
            }
        }
        let unionTracks: [Track] = unionIDs.compactMap { trackByID[$0] }
        let clusters: [AlbumCluster] = Clustering.fineClusters(from: unionTracks)

        // Cleanest base title wins; album artist comes from the most confident
        // member; sort from the base fragment; compilation from any member.
        let titles: [String] = members.map(\.suggestedAlbum)
        let suggestedAlbum: String = titles.min { (a: String, b: String) -> Bool in
            a.count != b.count ? a.count < b.count : a < b
        } ?? ""
        let primary: SplitAlbumGroup? = members.max { $0.confidence < $1.confidence }
        let base: AlbumCluster? = Clustering.baseCluster(among: clusters, suggestedTitle: suggestedAlbum)
        let confidence: Double = members.map(\.confidence).max() ?? 0
        let compilation: Bool? = members.compactMap(\.suggestedCompilation).first

        return SplitAlbumGroup(
            detectorID: id,
            suggestedAlbum: suggestedAlbum,
            suggestedAlbumArtist: primary?.suggestedAlbumArtist ?? "",
            suggestedSortAlbum: base?.displaySortAlbum ?? "",
            suggestedSortAlbumArtist: base?.displaySortAlbumArtist ?? "",
            suggestedCompilation: compilation,
            clusters: clusters,
            confidence: confidence
        )
    }
}
