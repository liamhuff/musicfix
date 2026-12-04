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

    /// Pseudo-detector id meaning "run every detector" (the default scan).
    public static let allID = "all"

    /// The built-in detectors: tracks that disagree on the compilation flag,
    /// tracks with identical tags that Music still files under different albums,
    /// and tracks Apple Music linked to a different release than their album.
    public static func standard() -> DetectorRegistry {
        DetectorRegistry([CompilationDetector(), AlbumIDDetector(), RelinkedTrackDetector()])
    }

    /// Run every detector, in order, and concatenate their findings. A group that
    /// shares a track with an earlier one is dropped, so no track is planned twice.
    public func detectAll(in tracks: [Track]) -> [SplitAlbumGroup] {
        var claimed = Set<String>()
        return all.flatMap { $0.detect(in: tracks) }.filter { group in
            let ids = group.allTrackIDs
            guard claimed.isDisjoint(with: ids) else { return false }
            claimed.formUnion(ids)
            return true
        }
    }

    public func detector(id: String) -> SplitAlbumDetector? {
        detectors[id]
    }

    public var all: [SplitAlbumDetector] {
        order.compactMap { detectors[$0] }
    }

    public var defaultDetector: SplitAlbumDetector {
        all.first ?? CompilationDetector()
    }
}
