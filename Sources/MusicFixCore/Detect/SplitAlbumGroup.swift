import Foundation

/// One cluster within a detected split: a set of tracks that currently sit on one
/// side of an inconsistent compilation flag.
public struct AlbumCluster: Equatable, Codable, Sendable {
    public let key: AlbumKey
    public let trackIDs: [String]
    /// Album title / artist as shown on these tracks (for display).
    public let displayAlbum: String
    public let displayAlbumArtist: String
    /// How many tracks in this fragment are Apple Music streams (`subscription`).
    public let streamedTrackCount: Int

    public init(
        key: AlbumKey,
        trackIDs: [String],
        displayAlbum: String,
        displayAlbumArtist: String,
        streamedTrackCount: Int = 0
    ) {
        self.key = key
        self.trackIDs = trackIDs
        self.displayAlbum = displayAlbum
        self.displayAlbumArtist = displayAlbumArtist
        self.streamedTrackCount = streamedTrackCount
    }

    public var trackCount: Int { trackIDs.count }
}

/// A detected split album: two or more `AlbumCluster`s (the two sides of an
/// inconsistent compilation flag) the detector believes are one album, plus the
/// suggested compilation value to unify them under and a confidence score. This
/// is a *suggestion* — the user reviews/overrides it before anything is written.
public struct SplitAlbumGroup: Equatable, Codable, Sendable, Identifiable {
    public let id: UUID
    /// Which detector produced this (for provenance in checkpoints).
    public let detectorID: String
    /// Album title, for display.
    public let suggestedAlbum: String
    /// Album artist, for display.
    public let suggestedAlbumArtist: String
    /// Compilation flag to unify across the album. `nil` means "don't touch it".
    public let suggestedCompilation: Bool?
    /// The fragments. Count >= 2 for a real split.
    public let clusters: [AlbumCluster]
    /// 0...1; higher means the detector is more sure these belong together.
    public let confidence: Double
    /// Stray tracks to re-file so Music recomputes their album (album-ID splits).
    /// `nil` when the merge is purely a compilation-flag change.
    public let refileTrackIDs: [String]?

    public init(
        id: UUID = UUID(),
        detectorID: String,
        suggestedAlbum: String,
        suggestedAlbumArtist: String,
        suggestedCompilation: Bool? = nil,
        clusters: [AlbumCluster],
        confidence: Double,
        refileTrackIDs: [String]? = nil
    ) {
        self.id = id
        self.detectorID = detectorID
        self.suggestedAlbum = suggestedAlbum
        self.suggestedAlbumArtist = suggestedAlbumArtist
        self.suggestedCompilation = suggestedCompilation
        self.clusters = clusters
        self.confidence = confidence
        self.refileTrackIDs = refileTrackIDs
    }

    /// Tracks across all fragments that are Apple Music streams.
    public var streamedTrackCount: Int {
        clusters.reduce(0) { $0 + $1.streamedTrackCount }
    }

    /// True when this split involves Apple Music streamed tracks — the compilation
    /// regroup is exactly what merges their catalog-grouped tiles.
    public var isStreamed: Bool { streamedTrackCount > 0 }

    /// All track IDs across every cluster.
    public var allTrackIDs: [String] {
        clusters.flatMap(\.trackIDs)
    }

    public var totalTrackCount: Int {
        clusters.reduce(0) { $0 + $1.trackCount }
    }

    /// Turn this suggestion into an executable plan. `compilation` overrides the
    /// suggested value (the per-album user choice); otherwise the detector's
    /// suggestion is used.
    public func mergePlan(compilation: Bool? = nil) -> MergePlan {
        MergePlan(
            label: suggestedAlbum,
            targetCompilation: compilation ?? suggestedCompilation,
            trackIDs: allTrackIDs,
            refileTrackIDs: refileTrackIDs
        )
    }
}
