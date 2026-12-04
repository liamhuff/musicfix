import Foundation

/// The user's decision about a single detected split.
public enum MergeDecision: String, Codable, Sendable {
    case pending
    case approved
    case rejected
}

/// A detected split plus the user's review state. This is what makes a scan
/// *re-editable*: the original suggestion is preserved (`group`) alongside the
/// user's decision and their per-album compilation choice, so a user can reopen a
/// checkpoint, change their mind, and re-apply.
public struct ScanGroup: Codable, Sendable, Identifiable {
    public var id: UUID
    /// The original detector suggestion (immutable provenance).
    public var group: SplitAlbumGroup
    public var decision: MergeDecision
    /// User override of the compilation value to write (nil → use the detector's
    /// suggested/majority value).
    public var compilationOverride: Bool?
    /// When this group's merge was applied to the library, if ever.
    public var appliedAt: Date?
    /// Receipt for reverting this group's merge. Present only while applied.
    public var undo: MergeUndo?

    public init(group: SplitAlbumGroup, decision: MergeDecision = .pending) {
        self.id = group.id
        self.group = group
        self.decision = decision
    }

    public var isApplied: Bool { appliedAt != nil }

    /// The compilation value this merge will write: the user's override if set,
    /// otherwise the detector's suggestion (defaulting to `true` — regroup — if
    /// the detector left it unset). Settable so the UI can bind to it directly.
    public var effectiveCompilation: Bool {
        get { compilationOverride ?? group.suggestedCompilation ?? true }
        set { compilationOverride = newValue }
    }

    /// Build the executable plan reflecting the user's compilation choice. Only an
    /// explicit override replaces the suggestion, so a re-file-only group never
    /// picks up the `true` default above.
    public func mergePlan() -> MergePlan {
        group.mergePlan(compilation: compilationOverride)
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
