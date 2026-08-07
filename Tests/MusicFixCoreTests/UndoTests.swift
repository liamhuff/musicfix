import XCTest
@testable import MusicFixCore

final class UndoTests: XCTestCase {

    private func splitFixture() -> InMemoryMusicLibrary {
        InMemoryMusicLibrary(tracks: [
            Track(persistentID: "1", artist: "Aurora", albumArtist: "Aurora", album: "Tales", trackNumber: 1),
            Track(persistentID: "2", artist: "Aurora", albumArtist: "Aurora", album: "Tales", trackNumber: 2),
            Track(persistentID: "3", artist: "Aurora", albumArtist: "Aurora", album: "Tales (Deluxe Edition)", trackNumber: 1),
        ])
    }

    // MARK: - TrackChanges inverse

    func testInverseCapturesPriorValuesOfChangedFieldsOnly() {
        let current = Track(persistentID: "x", albumArtist: "Old Artist", album: "Old Album", discNumber: 1)
        let forward = TrackChanges(album: "New Album", discNumber: 2) // albumArtist untouched
        let inverse = forward.inverse(restoring: current)
        XCTAssertEqual(inverse.album, "Old Album")
        XCTAssertEqual(inverse.discNumber, 1)
        XCTAssertNil(inverse.albumArtist, "fields not in forward must not be in inverse")
    }

    func testApplyThenInverseIsNoOp() {
        let original = Track(persistentID: "x", albumArtist: "AA", album: "Orig", trackNumber: 7)
        let forward = TrackChanges(album: "Changed", albumArtist: "Different")
        let mutated = forward.applied(to: original)
        let restored = forward.inverse(restoring: original).applied(to: mutated)
        XCTAssertEqual(restored, original)
    }

    // MARK: - Merger undo receipts

    func testApplyProducesUndoReceipt() {
        let lib = splitFixture()
        let result = AlbumMerger(library: lib).apply(
            MergePlan(targetAlbum: "Tales", targetAlbumArtist: "Aurora", trackIDs: ["1", "2", "3"])
        )
        XCTAssertEqual(result.undo.trackCount, 3)
        XCTAssertEqual(result.undo.label, "Tales")
        // The deluxe fragment's inverse should restore its original title.
        let deluxeUndo = result.undo.trackUndos.first { $0.persistentID == "3" }
        XCTAssertEqual(deluxeUndo?.inverse.album, "Tales (Deluxe Edition)")
    }

    func testUndoRestoresExactPriorState() throws {
        let lib = splitFixture()
        let before = try lib.fetchTracks()

        let merger = AlbumMerger(library: lib)
        let result = merger.apply(
            MergePlan(targetAlbum: "Tales", targetAlbumArtist: "Aurora Skies", trackIDs: ["1", "2", "3"])
        )
        // sanity: state actually changed
        XCTAssertNotEqual(try lib.fetchTracks(), before)

        let undoResult = merger.undo(result.undo)
        XCTAssertTrue(undoResult.isFullSuccess)
        XCTAssertEqual(try lib.fetchTracks(), before, "undo must restore the library exactly")
    }

    func testUndoOnlyTouchesFieldsTheMergeChanged() {
        let lib = splitFixture()
        let merger = AlbumMerger(library: lib)
        // Merge sets album only (albumArtist nil → untouched).
        let result = merger.apply(MergePlan(targetAlbum: "Tales", trackIDs: ["3"]))
        merger.undo(result.undo)
        // Undo should only have restored album; no spurious albumArtist write.
        let undoWrite = lib.writes.last
        XCTAssertEqual(undoWrite?.changes.album, "Tales (Deluxe Edition)")
        XCTAssertNil(undoWrite?.changes.albumArtist)
    }

    func testUndoIsItselfUndoable() throws {
        let lib = splitFixture()
        let merger = AlbumMerger(library: lib)
        let merged = merger.apply(
            MergePlan(targetAlbum: "Tales", targetAlbumArtist: "Aurora", trackIDs: ["1", "2", "3"])
        )
        let afterMerge = try lib.fetchTracks()

        let undo = merger.undo(merged.undo)        // back to original
        let redo = merger.undo(undo.undo)          // undo the undo → back to merged
        XCTAssertTrue(redo.isFullSuccess)
        XCTAssertEqual(try lib.fetchTracks(), afterMerge)
    }

    func testNeverWritesWhenPriorStateUnreadable() {
        // A plan referencing a missing track: we can't read prior state, so we
        // must not write it, and it must not appear in the undo receipt.
        let lib = splitFixture()
        let result = AlbumMerger(library: lib).apply(
            MergePlan(targetAlbum: "Tales", trackIDs: ["1", "GHOST"])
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
            MergePlan(targetAlbum: "Tales", targetAlbumArtist: "Aurora", trackIDs: ["1", "2", "3"])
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
        var scan = Scan(name: "Undo", detectorID: "edition-suffix",
                        detected: EditionSuffixDetector().detect(in: try lib.fetchTracks()))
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
        XCTAssertTrue(script.contains("(album of t) as text"))
    }

    func testFetchTrackParsesSingleColumnarRow() throws {
        let cs = AppleScriptLibrary.columnSep
        let row = ["ABC", "Name", "Art", "AArt", "Alb", "1", "1", "2", "9", "2005", "Jazz", "true",
                   "", "", "SortAlb", "SortAA", "", "subscription"]
        let raw = row.joined(separator: cs) // one value per column
        let runner = FakeScriptRunner { _ in raw }
        let lib = AppleScriptLibrary(runner: runner)
        let track = try lib.fetchTrack(persistentID: "ABC")
        XCTAssertEqual(track?.persistentID, "ABC")
        XCTAssertEqual(track?.album, "Alb")
        XCTAssertEqual(track?.compilation, true)
        XCTAssertEqual(track?.sortAlbum, "SortAlb")
        XCTAssertEqual(track?.sortAlbumArtist, "SortAA")
        XCTAssertEqual(track?.cloudStatus, "subscription")
        XCTAssertEqual(track?.isStreamed, true)
    }

    func testFetchTrackReturnsNilWhenScriptReturnsEmpty() throws {
        let runner = FakeScriptRunner { _ in "" }
        let lib = AppleScriptLibrary(runner: runner)
        XCTAssertNil(try lib.fetchTrack(persistentID: "missing"))
    }
}
