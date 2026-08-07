import Foundation

/// One cluster within a detected split: a set of tracks that currently share an
/// `AlbumKey` (i.e. one of the fragments Music.app created).
public struct AlbumCluster: Equatable, Codable, Sendable {
    public let key: AlbumKey
    public let trackIDs: [String]
    /// Raw album title as it appears on these tracks (for display / choosing a
    /// canonical title).
    public let displayAlbum: String
    public let displayAlbumArtist: String
    /// This fragment's Sort Album / Sort Album Artist (the hidden grouping key).
    /// Used to surface sort divergence and to pick the canonical sort values.
    public let displaySortAlbum: String
    public let displaySortAlbumArtist: String
    /// How many tracks in this fragment are Apple Music streams (`subscription`),
    /// which Music groups by catalog album regardless of edited tags.
    public let streamedTrackCount: Int

    public init(
        key: AlbumKey,
        trackIDs: [String],
        displayAlbum: String,
        displayAlbumArtist: String,
        displaySortAlbum: String = "",
        displaySortAlbumArtist: String = "",
        streamedTrackCount: Int = 0
    ) {
        self.key = key
        self.trackIDs = trackIDs
        self.displayAlbum = displayAlbum
        self.displayAlbumArtist = displayAlbumArtist
        self.displaySortAlbum = displaySortAlbum
        self.displaySortAlbumArtist = displaySortAlbumArtist
        self.streamedTrackCount = streamedTrackCount
    }

    public var trackCount: Int { trackIDs.count }
}

/// A detected split album: two or more `AlbumCluster`s the detector believes are
/// really one album, plus a suggested canonical identity and a confidence score.
/// This is a *suggestion* — the user reviews/edits it before anything is written.
public struct SplitAlbumGroup: Equatable, Codable, Sendable, Identifiable {
    public let id: UUID
    /// Which detector produced this (for provenance in checkpoints).
    public let detectorID: String
    /// Suggested canonical album title (usually the shortest fragment title).
    public let suggestedAlbum: String
    /// Suggested canonical album artist.
    public let suggestedAlbumArtist: String
    /// Suggested canonical Sort Album / Sort Album Artist — by default the base
    /// fragment's values, written to every track so Music regroups the album.
    public let suggestedSortAlbum: String
    public let suggestedSortAlbumArtist: String
    /// Compilation flag to unify across the album, when the split is caused by an
    /// inconsistent compilation flag. `nil` means "don't touch the flag".
    public let suggestedCompilation: Bool?
    /// The fragments. Always count >= 2 for a real split.
    public let clusters: [AlbumCluster]
    /// 0...1; higher means the detector is more sure these belong together.
    public let confidence: Double

    public init(
        id: UUID = UUID(),
        detectorID: String,
        suggestedAlbum: String,
        suggestedAlbumArtist: String,
        suggestedSortAlbum: String = "",
        suggestedSortAlbumArtist: String = "",
        suggestedCompilation: Bool? = nil,
        clusters: [AlbumCluster],
        confidence: Double
    ) {
        self.id = id
        self.detectorID = detectorID
        self.suggestedAlbum = suggestedAlbum
        self.suggestedAlbumArtist = suggestedAlbumArtist
        self.suggestedSortAlbum = suggestedSortAlbum
        self.suggestedSortAlbumArtist = suggestedSortAlbumArtist
        self.suggestedCompilation = suggestedCompilation
        self.clusters = clusters
        self.confidence = confidence
    }

    /// True when the fragments *genuinely* disagree on Sort Album / Sort Album
    /// Artist. Comparison is article- and edition-insensitive (and a blank sort
    /// field is treated as the album/artist title), so a difference that's only an
    /// edition suffix — e.g. "Rain Dogs" vs "Rain Dogs (2023 Remaster)" — is not
    /// counted as a sort split.
    public var hasSortDivergence: Bool {
        let n = AlbumNormalizer()
        let albums = clusters.map { n.canonicalSortAlbum($0.displaySortAlbum.isEmpty ? $0.displayAlbum : $0.displaySortAlbum) }
        let artists = clusters.map { n.canonicalSortArtist($0.displaySortAlbumArtist.isEmpty ? $0.displayAlbumArtist : $0.displaySortAlbumArtist) }
        return Set(albums).count > 1 || Set(artists).count > 1
    }

    /// True when merging this group will unify the compilation flag.
    public var hasCompilationFix: Bool { suggestedCompilation != nil }

    /// Tracks across all fragments that are Apple Music streams.
    public var streamedTrackCount: Int {
        clusters.reduce(0) { $0 + $1.streamedTrackCount }
    }

    /// True when this split involves Apple Music streamed tracks. Music groups
    /// those by catalog album, so a metadata merge may not visually regroup them
    /// until they're downloaded — callers should warn rather than claim success.
    public var isStreamed: Bool { streamedTrackCount > 0 }

    /// All track IDs across every cluster.
    public var allTrackIDs: [String] {
        clusters.flatMap(\.trackIDs)
    }

    public var totalTrackCount: Int {
        clusters.reduce(0) { $0 + $1.trackCount }
    }

    /// Turn this suggestion into an executable plan using the suggested (or
    /// caller-overridden) canonical identity. Sort Album / Sort Album Artist are
    /// unified to the base fragment's values only when the fragments actually
    /// disagree on them — we don't churn sort metadata that's already consistent.
    public func mergePlan(album: String? = nil, albumArtist: String? = nil) -> MergePlan {
        MergePlan(
            targetAlbum: album ?? suggestedAlbum,
            targetAlbumArtist: albumArtist ?? suggestedAlbumArtist,
            targetCompilation: suggestedCompilation,
            targetSortAlbum: hasSortDivergence ? suggestedSortAlbum : nil,
            targetSortAlbumArtist: hasSortDivergence ? suggestedSortAlbumArtist : nil,
            trackIDs: allTrackIDs
        )
    }
}
