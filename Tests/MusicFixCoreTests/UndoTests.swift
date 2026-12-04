import XCTest
@testable import MusicFixCore

final class UndoTests: XCTestCase {

    /// A "Tales" album whose tracks disagree on the compilation flag.
    private func splitFixture() -> InMemoryMusicLibrary {
        InMemoryMusicLibrary(tracks: [
            Track(persistentID: "1", artist: "Aurora", albumArtist: "Aurora", album: "Tales", compilation: false),
            Track(persistentID: "2", artist: "Aurora", albumArtist: "Aurora", album: "Tales", compilation: false),
            Track(persistentID: "3", artist: "Aurora", albumArtist: "Aurora", album: "Tales", compilation: true),
        ])
    }

    // MARK: - TrackChanges inverse (field-agnostic mechanics)

    func testInverseCapturesPriorValuesOfChangedFieldsOnly() {
        let current = Track(persistentID: "x", album: "Old Album", compilation: true)
        let forward = TrackChanges(compilation: false)
        let inverse = forward.inverse(restoring: current)
        XCTAssertEqual(inverse.compilation, true)
        XCTAssertNil(inverse.album, "fields not in forward must not be in inverse")
    }

    func testApplyThenInverseIsNoOp() {
        let original = Track(persistentID: "x", album: "Orig", compilation: false)
        let forward = TrackChanges(compilation: true)
        let mutated = forward.applied(to: original)
        let restored = forward.inverse(restoring: original).applied(to: mutated)
        XCTAssertEqual(restored, original)
    }

    // MARK: - Merger undo receipts

    func testApplyProducesUndoReceipt() {
        let lib = splitFixture()
        let result = AlbumMerger(library: lib).apply(
            MergePlan(label: "Tales", targetCompilation: true, trackIDs: ["1", "2", "3"])
        )
        XCTAssertEqual(result.undo.trackCount, 3)
        XCTAssertEqual(result.undo.label, "Tales")
        // Track 1's inverse should restore its original flag (false).
        let t1Undo = result.undo.trackUndos.first { $0.persistentID == "1" }
        XCTAssertEqual(t1Undo?.inverse.compilation, false)
    }

    func testUndoRestoresExactPriorState() throws {
        let lib = splitFixture()
        let before = try lib.fetchTracks()

        let merger = AlbumMerger(library: lib)
        let result = merger.apply(
            MergePlan(label: "Tales", targetCompilation: true, trackIDs: ["1", "2", "3"])
        )
        XCTAssertNotEqual(try lib.fetchTracks(), before)

        let undoResult = merger.undo(result.undo)
        XCTAssertTrue(undoResult.isFullSuccess)
        XCTAssertEqual(try lib.fetchTracks(), before, "undo must restore the library exactly")
    }

    func testUndoOnlyTouchesTheCompilationFlag() {
        let lib = splitFixture()
        let merger = AlbumMerger(library: lib)
        let result = merger.apply(MergePlan(label: "Tales", targetCompilation: true, trackIDs: ["1"]))
        merger.undo(result.undo)
        let undoWrite = lib.writes.last
        XCTAssertEqual(undoWrite?.changes.compilation, false)  // restored prior
        XCTAssertNil(undoWrite?.changes.album)                 // nothing else touched
    }

    func testUndoIsItselfUndoable() throws {
        let lib = splitFixture()
        let merger = AlbumMerger(library: lib)
        let merged = merger.apply(
            MergePlan(label: "Tales", targetCompilation: true, trackIDs: ["1", "2", "3"])
        )
        let afterMerge = try lib.fetchTracks()

        let undo = merger.undo(merged.undo)   // back to original
        let redo = merger.undo(undo.undo)     // undo the undo → back to merged
        XCTAssertTrue(redo.isFullSuccess)
        XCTAssertEqual(try lib.fetchTracks(), afterMerge)
    }

    func testNeverWritesWhenPriorStateUnreadable() {
        let lib = splitFixture()
        let result = AlbumMerger(library: lib).apply(
            MergePlan(label: "Tales", targetCompilation: true, trackIDs: ["1", "GHOST"])
        )
        XCTAssertEqual(result.updatedTrackIDs, ["1"])
        XCTAssertEqual(result.failures.count, 1)
        XCTAssertEqual(result.undo.trackCount, 1)
        XCTAssertFalse(lib.writes.contains { $0.persistentID == "GHOST" })
    }

    // MARK: - Persistence

    func testUndoReceiptCodableRoundTrip() throws {
        let lib = splitFixture()
        let result = AlbumMerger(library: lib).apply(
            MergePlan(label: "Tales", targetCompilation: true, trackIDs: ["1", "2", "3"])
        )
        let data = try JSONEncoder().encode(result.undo)
        let decoded = try JSONDecoder().decode(MergeUndo.self, from: data)
        XCTAssertEqual(decoded, result.undo)
    }

    func testScanGroupCarriesUndoThroughCheckpoint() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("MusicFixUndo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CheckpointStore(directory: dir)

        let lib = InMemoryMusicLibrary(tracks: DemoData.splitLibrary())
        var scan = Scan(name: "Undo", detectorID: "compilation",
                        detected: CompilationDetector().detect(in: try lib.fetchTracks()))
        let result = AlbumMerger(library: lib).apply(scan.groups[0].mergePlan())
        scan.groups[0].appliedAt = Date()
        scan.groups[0].undo = result.undo
        try store.save(scan)

        let reloaded = try store.load(id: scan.id)
        XCTAssertNotNil(reloaded.groups[0].undo)
        XCTAssertEqual(reloaded.groups[0].undo?.trackCount, result.undo.trackCount)
    }

    // MARK: - AppleScript single-track read (for undo capture)

    func testReadTrackScriptContainsIDAndProps() {
        let script = AppleScriptLibrary.readTrackScript(persistentID: "ABC123")
        XCTAssertTrue(script.contains("set theID to \"ABC123\""))
        XCTAssertTrue(script.contains("whose persistent ID is theID"))
        XCTAssertTrue(script.contains("(compilation of t) as text"))
    }

    func testFetchTrackParsesSingleColumnarRow() throws {
        let cs = AppleScriptLibrary.columnSep
        let row = ["ABC", "Name", "Art", "AArt", "Alb", "1", "1", "2", "9", "2005", "Jazz", "true",
                   "", "", "SortAlb", "SortAA", "", "subscription"]
        let raw = row.joined(separator: cs)
        let runner = FakeScriptRunner { _ in raw }
        let lib = AppleScriptLibrary(runner: runner)
        let track = try lib.fetchTrack(persistentID: "ABC")
        XCTAssertEqual(track?.persistentID, "ABC")
        XCTAssertEqual(track?.album, "Alb")
        XCTAssertEqual(track?.compilation, true)
        XCTAssertEqual(track?.cloudStatus, "subscription")
        XCTAssertEqual(track?.isStreamed, true)
    }

    func testFetchTrackReturnsNilWhenScriptReturnsEmpty() throws {
        let runner = FakeScriptRunner { _ in "" }
        let lib = AppleScriptLibrary(runner: runner)
        XCTAssertNil(try lib.fetchTrack(persistentID: "missing"))
    }
}
