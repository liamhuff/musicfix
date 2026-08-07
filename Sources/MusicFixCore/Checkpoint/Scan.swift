import Foundation

/// The user's decision about a single detected split.
public enum MergeDecision: String, Codable, Sendable {
    case pending
    case approved
    case rejected
}

/// How a single merge should handle the hidden Sorting fields (`Sort Album` /
/// `Sort Album Artist`). Chosen per group so the user can override the default
/// when the base edition's sort value isn't the one they want.
public enum SortStrategy: String, Codable, Sendable, CaseIterable {
    /// Unify to the base edition's sort values (default). Only writes when the
    /// fragments actually disagree, so consistent sort data is never churned.
    case copyBase
    /// Clear the sort fields on every track so Music sorts by the visible title.
    case clear
    /// Leave the Sorting fields untouched.
    case keep

    public var label: String {
        switch self {
        case .copyBase: return "Base"
        case .clear: return "Clear"
        case .keep: return "Keep"
        }
    }

    public var detail: String {
        switch self {
        case .copyBase: return "Unify Sort Album / Sort Album Artist to the base edition's values"
        case .clear: return "Clear Sort Album / Sort Album Artist so Music sorts by the visible title"
        case .keep: return "Leave the Sorting fields untouched"
        }
    }
}

/// A detected split plus the user's review state. This is what makes a scan
/// *re-editable*: the original suggestion is preserved (`group`) alongside any
/// edits and the decision, so a user can reopen a checkpoint, change their mind,
/// and re-apply.
public struct ScanGroup: Codable, Sendable, Identifiable {
    public var id: UUID
    /// The original detector suggestion (immutable provenance).
    public var group: SplitAlbumGroup
    public var decision: MergeDecision
    /// User override of the canonical album title (nil → use suggestion).
    public var editedAlbum: String?
    /// User override of the canonical album artist (nil → use suggestion).
    public var editedAlbumArtist: String?
    /// When this group's merge was applied to the library, if ever.
    public var appliedAt: Date?
    /// Receipt for reverting this group's merge. Present only while applied.
    public var undo: MergeUndo?
    /// How this merge treats the Sorting fields. Optional for backward-compat with
    /// checkpoints saved before this existed (decodes to `nil` → `copyBase`).
    public var sortStrategy: SortStrategy?
    /// Whether to set `compilation = true` to force Music to regroup the album.
    /// This is the only lever that merges Apple Music **streamed** tiles (which
    /// group by catalog album), at the cost of filing the album under
    /// "Compilations". Optional; `nil` → default (on only for streamed splits).
    public var streamedRegroup: Bool?

    public init(group: SplitAlbumGroup, decision: MergeDecision = .pending) {
        self.id = group.id
        self.group = group
        self.decision = decision
    }

    /// The effective sort strategy, applying the `copyBase` default when unset.
    /// Settable so the UI can bind to it directly.
    public var effectiveSortStrategy: SortStrategy {
        get { sortStrategy ?? .copyBase }
        set { sortStrategy = newValue }
    }

    /// Whether this merge will set `compilation = true` to force a regroup.
    /// Defaults on for streamed splits (the only way to merge their tiles) and off
    /// otherwise. Settable so the UI can bind to it directly.
    public var effectiveStreamedRegroup: Bool {
        get { streamedRegroup ?? group.isStreamed }
        set { streamedRegroup = newValue }
    }

    /// The album title that would actually be written.
    public var targetAlbum: String {
        let edited = editedAlbum?.trimmingCharacters(in: .whitespaces)
        return (edited?.isEmpty == false ? edited! : group.suggestedAlbum)
    }

    /// The album artist that would actually be written.
    public var targetAlbumArtist: String {
        let edited = editedAlbumArtist?.trimmingCharacters(in: .whitespaces)
        return (edited?.isEmpty == false ? edited! : group.suggestedAlbumArtist)
    }

    public var isApplied: Bool { appliedAt != nil }

    /// The Sort Album / Sort Album Artist this group will write, per its strategy.
    /// `nil` means "leave that field untouched".
    public var targetSortValues: (album: String?, albumArtist: String?) {
        switch effectiveSortStrategy {
        case .keep:
            return (nil, nil)
        case .clear:
            return ("", "")
        case .copyBase:
            // Only unify when the fragments actually disagree, to avoid churn.
            guard group.hasSortDivergence else { return (nil, nil) }
            return (group.suggestedSortAlbum, group.suggestedSortAlbumArtist)
        }
    }

    /// Build the executable plan reflecting the user's chosen target identity and
    /// sort strategy.
    public func mergePlan() -> MergePlan {
        let sort = targetSortValues
        // A detector's explicit compilation decision wins; otherwise, a streamed
        // regroup sets compilation = true to merge catalog-grouped tiles.
        let compilation = group.suggestedCompilation ?? (effectiveStreamedRegroup ? true : nil)
        return MergePlan(
            targetAlbum: targetAlbum,
            targetAlbumArtist: targetAlbumArtist,
            targetCompilation: compilation,
            targetSortAlbum: sort.album,
            targetSortAlbumArtist: sort.albumArtist,
            trackIDs: group.allTrackIDs
        )
    }
}

/// A durable checkpoint of one library scan: which detector ran, what it found,
/// and the user's decisions. Persisted as JSON by `CheckpointStore`.
public struct Scan: Codable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date
    public var detectorID: String
    public var groups: [ScanGroup]

    public init(
        id: UUID = UUID(),
        name: String,
        createdAt: Date = Date(),
        detectorID: String,
        groups: [ScanGroup]
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.detectorID = detectorID
        self.groups = groups
    }

    /// Convenience constructor from raw detector output (all decisions pending).
    public init(name: String, detectorID: String, detected: [SplitAlbumGroup]) {
        self.init(
            name: name,
            detectorID: detectorID,
            groups: detected.map { ScanGroup(group: $0) }
        )
    }

    /// Plans for every approved-but-not-yet-applied group, in order.
    public func pendingApprovedPlans() -> [MergePlan] {
        groups
            .filter { $0.decision == .approved && !$0.isApplied }
            .map { $0.mergePlan() }
    }

    public var approvedCount: Int { groups.filter { $0.decision == .approved }.count }
    public var appliedCount: Int { groups.filter(\.isApplied).count }
}
