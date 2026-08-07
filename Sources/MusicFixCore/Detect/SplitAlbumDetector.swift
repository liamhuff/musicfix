import Foundation

/// The pluggable detection strategy. Today's implementation normalizes titles and
/// groups; tomorrow's might use fuzzy matching, MusicBrainz lookups, audio
/// fingerprints, or an ML model. Anything that can turn a library snapshot into a
/// list of suggested merges conforms here, and the rest of the system (UI,
/// checkpoints, merger) is unaffected.
public protocol SplitAlbumDetector {
    /// Stable identifier persisted in checkpoints (e.g. "edition-suffix").
    var id: String { get }
    /// Human-readable name for the UI.
    var displayName: String { get }
    /// Inspect a full library snapshot and return suggested split-album merges.
    func detect(in tracks: [Track]) -> [SplitAlbumGroup]
}

/// Lookup table of available detectors so the CLI/GUI can offer a choice and so
/// checkpoints can re-resolve the detector that produced them by `id`.
public struct DetectorRegistry {
    private var detectors: [String: SplitAlbumDetector]
    public private(set) var order: [String]

    public init(_ detectors: [SplitAlbumDetector]) {
        self.detectors = Dictionary(uniqueKeysWithValues: detectors.map { ($0.id, $0) })
        self.order = detectors.map(\.id)
    }

    /// The built-in detectors, default first.
    public static func standard() -> DetectorRegistry {
        let edition = EditionSuffixDetector()
        let sort = SortDivergenceDetector()
        let compilation = CompilationDetector()
        return DetectorRegistry([
            // Default: run the high-precision detectors together and merge overlaps.
            CombinedDetector(detectors: [edition, sort, compilation]),
            edition,
            sort,
            compilation,
            FuzzyTitleDetector(),
        ])
    }

    public func detector(id: String) -> SplitAlbumDetector? {
        detectors[id]
    }

    public var all: [SplitAlbumDetector] {
        order.compactMap { detectors[$0] }
    }

    public var defaultDetector: SplitAlbumDetector {
        all.first ?? EditionSuffixDetector()
    }
}
