import Foundation

/// `MusicLibrary` backed by live Music.app via AppleScript. All script *text* is
/// produced by the pure static functions `readScript()` / `updateScript(...)` and
/// all parsing happens in `parse(...)`, so the interesting logic is unit-tested
/// against a `FakeScriptRunner` without a real library. Only `OSAScriptRunner`
/// actually talks to Music.app.
public struct AppleScriptLibrary: MusicLibrary {
    private let runner: ScriptRunner

    public init(runner: ScriptRunner = OSAScriptRunner()) {
        self.runner = runner
    }

    // MARK: - Wire format
    //
    // The read uses a *columnar* layout: one delimited string per property
    // (all persistent IDs, then all names, …), the 12 columns joined by
    // `columnSep`. This lets AppleScript build each column with a single
    // `list as text` coercion instead of an O(n²) per-track loop — the
    // difference between ~80s and a couple of seconds on a large library.

    /// Separates values *within* one column (ASCII Unit Separator) — never
    /// appears in metadata text.
    static let unitSep = "\u{1F}"
    /// Separates the 12 property columns (ASCII Record Separator).
    static let columnSep = "\u{1E}"
    /// Separates records within a section (ASCII Record Separator), e.g. the
    /// per-track failure records in a batched write result.
    static let recordSep = "\u{1E}"
    /// Separates the "updated" and "failed" sections of a batched write result
    /// (ASCII Group Separator).
    static let groupSep = "\u{1D}"

    /// Returned by the update script when no track matches the persistent ID.
    static let notFoundSentinel = "MUSICFIX_NOTFOUND"
    /// Returned by the update script on success.
    static let okSentinel = "MUSICFIX_OK"

    /// Field order shared by `readScript()`, `readTrackScript()` and `parse()`.
    /// Columns 0–11 are the core fields; 12–16 are the Sorting fields; 17 is the
    /// cloud status. Changing this requires changing all of those together.
    static let fieldCount = 18

    // MARK: - MusicLibrary

    public func fetchTracks() throws -> [Track] {
        let raw = try runner.run(Self.readScript())
        return Self.parse(raw)
    }

    public func fetchTrack(persistentID: String) throws -> Track? {
        let raw = try runner.run(Self.readTrackScript(persistentID: persistentID))
        return Self.parse(raw).first
    }

    public func updateTrack(persistentID: String, changes: TrackChanges) throws {
        guard !changes.isEmpty else { return }
        let result = try runner.run(Self.updateScript(persistentID: persistentID, changes: changes))
        if result == Self.notFoundSentinel {
            throw ScriptError.applicationError("no track with persistent ID \(persistentID)")
        }
    }

    public func updateTracks(_ updates: [(persistentID: String, changes: TrackChanges)]) throws -> BatchWriteResult {
        let nonEmpty = updates.filter { !$0.changes.isEmpty }
        guard !nonEmpty.isEmpty else { return BatchWriteResult() }

        // Music's `whose persistent ID is …` is unreliable for writes (intermittent
        // -10003). Indexed access (`track i of library playlist 1`) is reliable, so
        // resolve each persistent ID to its 1-based track index via one fast bulk
        // ID read, then write by index.
        let idsRaw = try runner.run(Self.persistentIDsScript())
        let order = idsRaw.isEmpty ? [] : idsRaw.components(separatedBy: Self.unitSep)
        var indexByID: [String: Int] = [:]
        for (i, id) in order.enumerated() where indexByID[id] == nil { indexByID[id] = i + 1 }

        var result = BatchWriteResult()
        let resolved: [(index: Int, persistentID: String, changes: TrackChanges)] = nonEmpty.compactMap {
            guard let index = indexByID[$0.persistentID] else {
                result.failures[$0.persistentID] = "track not found in library"
                return nil
            }
            return (index, $0.persistentID, $0.changes)
        }
        guard !resolved.isEmpty else { return result }

        let raw = try runner.run(Self.batchUpdateScript(resolved))
        Self.parseBatchResult(raw, into: &result)
        return result
    }

    public func copyArtwork(from source: String, to targets: [String]) throws -> BatchWriteResult {
        guard !targets.isEmpty else { return BatchWriteResult() }
        // Same indexed access as `updateTracks`, for the same reliability reason.
        let idsRaw = try runner.run(Self.persistentIDsScript())
        let order = idsRaw.isEmpty ? [] : idsRaw.components(separatedBy: Self.unitSep)
        var indexByID: [String: Int] = [:]
        for (i, id) in order.enumerated() where indexByID[id] == nil { indexByID[id] = i + 1 }

        var result = BatchWriteResult()
        guard let sourceIndex = indexByID[source] else {
            for target in targets { result.failures[target] = "artwork source track not found in library" }
            return result
        }
        let resolved: [(index: Int, persistentID: String)] = targets.compactMap {
            guard let index = indexByID[$0] else {
                result.failures[$0] = "track not found in library"
                return nil
            }
            return (index, $0)
        }
        guard !resolved.isEmpty else { return result }

        let raw = try runner.run(Self.copyArtworkScript(sourceIndex: sourceIndex, targets: resolved))
        Self.parseBatchResult(raw, into: &result)
        return result
    }

    /// Parse the batched write output: an `updated` section (unitSep-joined IDs),
    /// a group separator, then a `failed` section of `id<unitSep>reason` records
    /// separated by `recordSep`.
    static func parseBatchResult(_ raw: String, into result: inout BatchWriteResult) {
        let sections = raw.components(separatedBy: groupSep)
        let updatedPart = sections.first ?? ""
        if !updatedPart.isEmpty {
            for id in updatedPart.components(separatedBy: unitSep) where !id.isEmpty {
                result.updated.insert(id)
            }
        }
        guard sections.count > 1, !sections[1].isEmpty else { return }
        for record in sections[1].components(separatedBy: recordSep) where !record.isEmpty {
            let fields = record.components(separatedBy: unitSep)
            if fields.count >= 2 { result.failures[fields[0]] = fields[1] }
        }
    }

    /// Lightweight read of just the persistent IDs in playlist order — used to map
    /// IDs → track indices for indexed writes.
    public static func persistentIDsScript() -> String {
        """
        set us to (ASCII character 31)
        tell application "Music"
            set AppleScript's text item delimiters to us
            set outText to (persistent ID of every track of library playlist 1) as text
            set AppleScript's text item delimiters to ""
        end tell
        return outText
        """
    }

    // MARK: - Script generation (pure)

    /// AppleScript that dumps the whole library *columnarly*: each property of
    /// every track is coerced to one `unitSep`-joined string, and the 12 columns
    /// are joined by `columnSep`. Every coercion is a single `list as text` pass,
    /// so there is no per-track loop — this is the fast path. `parse()` zips the
    /// columns back into tracks. Field order is the `fieldCount` contract.
    public static func readScript() -> String {
        """
        set us to (ASCII character 31)
        set cs to (ASCII character 30)
        tell application "Music"
            set p to library playlist 1
            set AppleScript's text item delimiters to us
            set c1 to (persistent ID of every track of p) as text
            set c2 to (name of every track of p) as text
            set c3 to (artist of every track of p) as text
            set c4 to (album artist of every track of p) as text
            set c5 to (album of every track of p) as text
            set c6 to (disc number of every track of p) as text
            set c7 to (disc count of every track of p) as text
            set c8 to (track number of every track of p) as text
            set c9 to (track count of every track of p) as text
            set c10 to (year of every track of p) as text
            set c11 to (genre of every track of p) as text
            set c12 to (compilation of every track of p) as text
            set c13 to (sort name of every track of p) as text
            set c14 to (sort artist of every track of p) as text
            set c15 to (sort album of every track of p) as text
            set c16 to (sort album artist of every track of p) as text
            set c17 to (sort composer of every track of p) as text
            set c18 to (cloud status of every track of p) as text
        end tell
        set AppleScript's text item delimiters to cs
        set outText to {c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15, c16, c17, c18} as text
        set AppleScript's text item delimiters to ""
        return outText
        """
    }

    /// AppleScript that reads the 12 fields of a single track by persistent ID,
    /// emitting the same columnar format as `readScript()` (one value per column),
    /// so `parse()` handles it unchanged. Returns `""` when no track matches.
    public static func readTrackScript(persistentID: String) -> String {
        """
        set us to (ASCII character 31)
        set cs to (ASCII character 30)
        set theID to \(quoted(persistentID))
        tell application "Music"
            set matches to (every track of library playlist 1 whose persistent ID is theID)
            if (count of matches) is 0 then return ""
            set t to item 1 of matches
            set AppleScript's text item delimiters to cs
            set outText to {(persistent ID of t) as text, (name of t) as text, (artist of t) as text, (album artist of t) as text, (album of t) as text, (disc number of t) as text, (disc count of t) as text, (track number of t) as text, (track count of t) as text, (year of t) as text, (genre of t) as text, (compilation of t) as text, (sort name of t) as text, (sort artist of t) as text, (sort album of t) as text, (sort album artist of t) as text, (sort composer of t) as text, (cloud status of t) as text} as text
            set AppleScript's text item delimiters to ""
            return outText
        end tell
        """
    }

    /// AppleScript that finds the track by persistent ID and applies only the
    /// fields present in `changes`. Returns `okSentinel` / `notFoundSentinel`.
    public static func updateScript(persistentID: String, changes: TrackChanges) -> String {
        var lines: [String] = []
        lines.append("set theID to \(quoted(persistentID))")
        lines.append("tell application \"Music\"")
        lines.append("    set matches to (every track of library playlist 1 whose persistent ID is theID)")
        lines.append("    if (count of matches) is 0 then")
        lines.append("        return \(quoted(notFoundSentinel))")
        lines.append("    end if")
        lines.append("    set t to item 1 of matches")
        if let v = changes.album { lines.append("    set album of t to \(quoted(v))") }
        if let v = changes.albumArtist { lines.append("    set album artist of t to \(quoted(v))") }
        if let v = changes.discNumber { lines.append("    set disc number of t to \(v)") }
        if let v = changes.discCount { lines.append("    set disc count of t to \(v)") }
        if let v = changes.trackNumber { lines.append("    set track number of t to \(v)") }
        if let v = changes.trackCount { lines.append("    set track count of t to \(v)") }
        if let v = changes.compilation { lines.append("    set compilation of t to \(v ? "true" : "false")") }
        if let v = changes.sortAlbum { lines.append("    set sort album of t to \(quoted(v))") }
        if let v = changes.sortAlbumArtist { lines.append("    set sort album artist of t to \(quoted(v))") }
        lines.append("    return \(quoted(okSentinel))")
        lines.append("end tell")
        return lines.joined(separator: "\n")
    }

    /// AppleScript that applies many edits in **one** `osascript` round-trip via
    /// reliable **indexed** access (`track i of library playlist 1`). Each track's
    /// writes are wrapped in `try … on error`, so one un-editable track (e.g. a
    /// "no longer available" catalog track → error -54) is recorded with its
    /// reason instead of aborting the whole batch. Output is two sections joined by
    /// the group separator: the `unitSep`-joined written IDs, then `recordSep`-
    /// separated `id<unitSep>reason` records for failures. Indices are 1-based, in
    /// playlist order (as produced by `persistentIDsScript`).
    public static func batchUpdateScript(_ updates: [(index: Int, persistentID: String, changes: TrackChanges)]) -> String {
        var lines: [String] = []
        lines.append("set us to (ASCII character 31)")
        lines.append("set rs to (ASCII character 30)")
        lines.append("set gs to (ASCII character 29)")
        lines.append("set updatedIDs to {}")
        lines.append("set failedRecs to {}")
        lines.append("tell application \"Music\"")
        for update in updates where !update.changes.isEmpty {
            let id = quoted(update.persistentID)
            lines.append("    try")
            lines.append("        set tk to track \(update.index) of library playlist 1")
            for setter in setterLines(for: update.changes, on: "tk") {
                lines.append("        " + setter)
            }
            lines.append("        set end of updatedIDs to \(id)")
            lines.append("    on error errMsg")
            lines.append("        set end of failedRecs to (\(id) & us & errMsg)")
            lines.append("    end try")
        }
        lines.append("end tell")
        lines.append("set AppleScript's text item delimiters to us")
        lines.append("set uPart to updatedIDs as text")
        lines.append("set AppleScript's text item delimiters to rs")
        lines.append("set fPart to failedRecs as text")
        lines.append("set AppleScript's text item delimiters to \"\"")
        lines.append("return uPart & gs & fPart")
        return lines.joined(separator: "\n")
    }

    /// AppleScript that reads the cover of track `sourceIndex` once and writes it
    /// onto each target track, in the same updated/failed output format as
    /// `batchUpdateScript`.
    public static func copyArtworkScript(sourceIndex: Int, targets: [(index: Int, persistentID: String)]) -> String {
        var lines: [String] = []
        lines.append("set us to (ASCII character 31)")
        lines.append("set rs to (ASCII character 30)")
        lines.append("set gs to (ASCII character 29)")
        lines.append("set updatedIDs to {}")
        lines.append("set failedRecs to {}")
        lines.append("tell application \"Music\"")
        lines.append("    set img to raw data of artwork 1 of track \(sourceIndex) of library playlist 1")
        for target in targets {
            let id = quoted(target.persistentID)
            lines.append("    try")
            lines.append("        set data of artwork 1 of track \(target.index) of library playlist 1 to img")
            lines.append("        set end of updatedIDs to \(id)")
            lines.append("    on error errMsg")
            lines.append("        set end of failedRecs to (\(id) & us & errMsg)")
            lines.append("    end try")
        }
        lines.append("end tell")
        lines.append("set AppleScript's text item delimiters to us")
        lines.append("set uPart to updatedIDs as text")
        lines.append("set AppleScript's text item delimiters to rs")
        lines.append("set fPart to failedRecs as text")
        lines.append("set AppleScript's text item delimiters to \"\"")
        lines.append("return uPart & gs & fPart")
        return lines.joined(separator: "\n")
    }

    /// The `set <field> of <var> to <value>` lines for the non-nil fields of
    /// `changes`, where `var` refers to a single matched track.
    private static func setterLines(for changes: TrackChanges, on variable: String) -> [String] {
        var lines: [String] = []
        if let v = changes.album { lines.append("set album of \(variable) to \(quoted(v))") }
        if let v = changes.albumArtist { lines.append("set album artist of \(variable) to \(quoted(v))") }
        if let v = changes.discNumber { lines.append("set disc number of \(variable) to \(v)") }
        if let v = changes.discCount { lines.append("set disc count of \(variable) to \(v)") }
        if let v = changes.trackNumber { lines.append("set track number of \(variable) to \(v)") }
        if let v = changes.trackCount { lines.append("set track count of \(variable) to \(v)") }
        if let v = changes.compilation { lines.append("set compilation of \(variable) to \(v ? "true" : "false")") }
        if let v = changes.sortAlbum { lines.append("set sort album of \(variable) to \(quoted(v))") }
        if let v = changes.sortAlbumArtist { lines.append("set sort album artist of \(variable) to \(quoted(v))") }
        return lines
    }

    // MARK: - Parsing (pure)

    /// Zip the columnar read output back into `Track`s. Tolerates an empty
    /// library (returns `[]`) and column-length mismatches (missing cells read as
    /// empty). Returns `[]` if the column count doesn't match the contract.
    public static func parse(_ raw: String) -> [Track] {
        guard !raw.isEmpty else { return [] }
        let columns = raw.components(separatedBy: columnSep)
        guard columns.count == fieldCount else { return [] }

        // Split each column into its per-track values. An empty column means an
        // empty library (no tracks), not one blank value.
        let cells: [[String]] = columns.map { $0.isEmpty ? [] : $0.components(separatedBy: unitSep) }
        let ids = cells[0]
        guard !ids.isEmpty else { return [] }

        func value(_ column: Int, _ row: Int) -> String {
            row < cells[column].count ? cells[column][row] : ""
        }

        var tracks: [Track] = []
        tracks.reserveCapacity(ids.count)
        for row in ids.indices {
            let pid = ids[row]
            if pid.isEmpty { continue }
            tracks.append(
                Track(
                    persistentID: pid,
                    name: value(1, row),
                    artist: value(2, row),
                    albumArtist: value(3, row),
                    album: value(4, row),
                    discNumber: Int(value(5, row)) ?? 0,
                    discCount: Int(value(6, row)) ?? 0,
                    trackNumber: Int(value(7, row)) ?? 0,
                    trackCount: Int(value(8, row)) ?? 0,
                    year: Int(value(9, row)) ?? 0,
                    genre: value(10, row),
                    compilation: value(11, row) == "true",
                    sortName: value(12, row),
                    sortArtist: value(13, row),
                    sortAlbum: value(14, row),
                    sortAlbumArtist: value(15, row),
                    sortComposer: value(16, row),
                    cloudStatus: value(17, row)
                )
            )
        }
        return tracks
    }

    // MARK: - Escaping

    /// AppleScript string literal escaping: backslash and double-quote.
    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
         .replacingOccurrences(of: "\"", with: "\\\"")
    }

    static func quoted(_ s: String) -> String {
        "\"\(escape(s))\""
    }
}
