import XCTest
@testable import MusicFixCore

/// A ScriptRunner that records every script it runs and serves canned responses,
/// so we can prove how many round-trips a merge makes and what they contain.
final class CountingScriptRunner: ScriptRunner {
    private(set) var scripts: [String] = []
    var respond: (String) -> String

    init(respond: @escaping (String) -> String) { self.respond = respond }

    func run(_ source: String) throws -> String {
        scripts.append(source)
        return respond(source)
    }
}

final class BatchUpdateTests: XCTestCase {

    private let us = AppleScriptLibrary.unitSep
    private let cs = AppleScriptLibrary.columnSep

    /// Classify which of the three script kinds a source is.
    private func isWrite(_ s: String) -> Bool { s.contains("updatedIDs") }
    private func isFullRead(_ s: String) -> Bool { s.contains("sort composer of every track") }
    private func isIDRead(_ s: String) -> Bool { !isWrite(s) && !isFullRead(s) && s.contains("persistent ID of every track") }

    /// Build the full 17-column read output from rows.
    private func fullRead(_ rows: [[String]]) -> String {
        let padded = rows.map { $0 + Array(repeating: "", count: max(0, AppleScriptLibrary.fieldCount - $0.count)) }
        return (0..<AppleScriptLibrary.fieldCount).map { col in padded.map { $0[col] }.joined(separator: us) }
            .joined(separator: cs)
    }

    // MARK: - batchUpdateScript generation (indexed)

    func testBatchEmitsIndexedUpdatePerTrack() {
        let script = AppleScriptLibrary.batchUpdateScript([
            (index: 5, persistentID: "id1", changes: TrackChanges(album: "X", albumArtist: "A")),
            (index: 9, persistentID: "id2", changes: TrackChanges(album: "Y")),
        ])
        XCTAssertFalse(script.contains("whose"), "must not use the flaky `whose` filter")
        XCTAssertFalse(script.contains("is in {"))
        XCTAssertTrue(script.contains("set tk to track 5 of library playlist 1"))
        XCTAssertTrue(script.contains("set tk to track 9 of library playlist 1"))
        XCTAssertTrue(script.contains("set album of tk to \"X\""))
        XCTAssertTrue(script.contains("set album artist of tk to \"A\""))
        XCTAssertTrue(script.contains("set album of tk to \"Y\""))
        XCTAssertTrue(script.contains("set end of updatedIDs to \"id1\""))
    }

    func testBatchEmitsSortAndNumericSetters() {
        let script = AppleScriptLibrary.batchUpdateScript([
            (index: 1, persistentID: "id1", changes: TrackChanges(discNumber: 2, compilation: true, sortAlbum: "S"))
        ])
        XCTAssertTrue(script.contains("set disc number of tk to 2"))
        XCTAssertTrue(script.contains("set compilation of tk to true"))
        XCTAssertTrue(script.contains("set sort album of tk to \"S\""))
    }

    func testBatchEscapesQuotes() {
        let script = AppleScriptLibrary.batchUpdateScript([
            (index: 1, persistentID: "id\"1", changes: TrackChanges(album: #"A "B""#))
        ])
        XCTAssertTrue(script.contains(#"set end of updatedIDs to "id\"1""#))
        XCTAssertTrue(script.contains(#"set album of tk to "A \"B\"""#))
    }

    // MARK: - updateTracks resolves IDs → indices, then writes

    func testUpdateTracksReadsIDsThenWrites() throws {
        let runner = CountingScriptRunner { src in
            src.contains("updatedIDs") ? "id1\u{1F}id2" : "id1\u{1F}id2" // ID read & write echo
        }
        let lib = AppleScriptLibrary(runner: runner)
        let result = try lib.updateTracks([
            ("id1", TrackChanges(album: "X")),
            ("id2", TrackChanges(album: "X")),
        ])
        XCTAssertEqual(result.updated, ["id1", "id2"])
        XCTAssertTrue(result.failures.isEmpty)
        XCTAssertEqual(runner.scripts.count, 2, "one ID read + one batched write")
        XCTAssertEqual(runner.scripts.filter { $0.contains("updatedIDs") }.count, 1)
        // The write must reference the resolved indices (id1→1, id2→2).
        let write = runner.scripts.first { $0.contains("updatedIDs") }!
        XCTAssertTrue(write.contains("track 1 of library playlist 1"))
        XCTAssertTrue(write.contains("track 2 of library playlist 1"))
    }

    func testUpdateTracksCapturesPerTrackFailureReason() throws {
        // Write echoes id1 as updated and id2 as failed with a reason (the two
        // sections joined by the group separator).
        let gs = "\u{1D}", us = "\u{1F}"
        let runner = CountingScriptRunner { src in
            src.contains("updatedIDs") ? "id1\(gs)id2\(us)File permission error." : "id1\u{1F}id2"
        }
        let lib = AppleScriptLibrary(runner: runner)
        let result = try lib.updateTracks([
            ("id1", TrackChanges(album: "X")),
            ("id2", TrackChanges(album: "X")),
        ])
        XCTAssertEqual(result.updated, ["id1"])
        XCTAssertEqual(result.failures["id2"], "File permission error.")
    }

    func testUpdateTracksSkipsUnknownIDs() throws {
        // The ID read only knows id1; id2 isn't in the library → recorded as failure.
        let runner = CountingScriptRunner { src in src.contains("updatedIDs") ? "id1" : "id1" }
        let lib = AppleScriptLibrary(runner: runner)
        let result = try lib.updateTracks([
            ("id1", TrackChanges(album: "X")),
            ("id2", TrackChanges(album: "X")),
        ])
        XCTAssertEqual(result.updated, ["id1"])
        XCTAssertNotNil(result.failures["id2"])
    }

    func testUpdateTracksSkipsEmptyChangesWithoutRunning() throws {
        let runner = CountingScriptRunner { _ in "" }
        let lib = AppleScriptLibrary(runner: runner)
        let result = try lib.updateTracks([("id1", TrackChanges())])
        let updated = result.updated
        XCTAssertTrue(updated.isEmpty)
        XCTAssertTrue(runner.scripts.isEmpty)
    }

    // MARK: - AlbumMerger end-to-end through the fake runner

    func testMergeResolvesIndicesAndWritesOnce() {
        let rows = [
            ["ID1", "N1", "Art", "Art", "Old", "1", "1", "1", "2", "2020", "Pop", "false", "", "", "", "", ""],
            ["ID2", "N2", "Art", "Art", "Old", "1", "1", "2", "2", "2020", "Pop", "false", "", "", "", "", ""],
        ]
        let runner = CountingScriptRunner { [self] src in
            if isWrite(src) { return "ID1\u{1F}ID2" }
            if isIDRead(src) { return "ID1\u{1F}ID2" }
            return fullRead(rows)
        }
        let merger = AlbumMerger(library: AppleScriptLibrary(runner: runner))
        let result = merger.apply(MergePlan(label: "New", targetCompilation: true, trackIDs: ["ID1", "ID2"]))

        XCTAssertEqual(Set(result.updatedTrackIDs), ["ID1", "ID2"])
        XCTAssertTrue(result.isFullSuccess)
        XCTAssertEqual(result.undo.trackCount, 2)
        XCTAssertEqual(runner.scripts.filter { $0.contains("updatedIDs") }.count, 1, "exactly one batched write")
        XCTAssertFalse(runner.scripts.contains { $0.contains("whose") })
    }

    func testMergeBatchesManyPlansIntoOneWrite() {
        let rows = (1...6).map { i in
            ["ID\(i)", "N\(i)", "Art", "Art", "Old\(i % 2)", "1", "1", "\(i)", "6", "2020", "Pop", "false", "", "", "", "", ""]
        }
        let runner = CountingScriptRunner { [self] src in
            if isWrite(src) { return (1...6).map { "ID\($0)" }.joined(separator: us) }
            if isIDRead(src) { return (1...6).map { "ID\($0)" }.joined(separator: us) }
            return fullRead(rows)
        }
        let merger = AlbumMerger(library: AppleScriptLibrary(runner: runner))
        let results = merger.apply([
            MergePlan(label: "A", targetCompilation: true, trackIDs: ["ID1", "ID2", "ID3"]),
            MergePlan(label: "B", targetCompilation: true, trackIDs: ["ID4", "ID5", "ID6"]),
        ])
        XCTAssertEqual(results.count, 2)
        XCTAssertTrue(results.allSatisfy(\.isFullSuccess))
        XCTAssertEqual(runner.scripts.filter { $0.contains("updatedIDs") }.count, 1, "two plans, one write")
    }

    func testTracksNotEchoedBackBecomeFailures() {
        let rows = [
            ["ID1", "N", "A", "A", "Old", "1", "1", "1", "2", "2020", "P", "false", "", "", "", "", ""],
            ["ID2", "N", "A", "A", "Old", "1", "1", "2", "2", "2020", "P", "false", "", "", "", "", ""],
        ]
        let runner = CountingScriptRunner { [self] src in
            if isWrite(src) { return "ID1" }            // only ID1 confirmed
            if isIDRead(src) { return "ID1\u{1F}ID2" }
            return fullRead(rows)
        }
        let merger = AlbumMerger(library: AppleScriptLibrary(runner: runner))
        let result = merger.apply(MergePlan(label: "New", targetCompilation: true, trackIDs: ["ID1", "ID2"]))
        XCTAssertEqual(result.updatedTrackIDs, ["ID1"])
        XCTAssertEqual(result.failures.map(\.persistentID), ["ID2"])
        XCTAssertEqual(result.undo.trackCount, 1, "undo only covers writes that landed")
    }

    func testMergeSurfacesRealPerTrackReason() {
        // ID2 fails with a real Music error (like the -54 on "no longer available"
        // tracks); the merger must report that reason, not a generic one.
        let rows = [
            ["ID1", "N", "A", "A", "Old", "1", "1", "1", "2", "2020", "P", "false", "", "", "", "", ""],
            ["ID2", "N", "A", "A", "Old", "1", "1", "2", "2", "2020", "P", "false", "", "", "", "", ""],
        ]
        let gs = "\u{1D}", us = "\u{1F}"
        let runner = CountingScriptRunner { [self] src in
            if isWrite(src) { return "ID1\(gs)ID2\(us)Music got an error: File permission error." }
            if isIDRead(src) { return "ID1\u{1F}ID2" }
            return fullRead(rows)
        }
        let merger = AlbumMerger(library: AppleScriptLibrary(runner: runner))
        let result = merger.apply(MergePlan(label: "New", targetCompilation: true, trackIDs: ["ID1", "ID2"]))
        XCTAssertEqual(result.updatedTrackIDs, ["ID1"])
        let failure = result.failures.first { $0.persistentID == "ID2" }
        XCTAssertEqual(failure?.message, "Music got an error: File permission error.")
    }
}
