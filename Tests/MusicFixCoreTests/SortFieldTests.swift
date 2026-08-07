import XCTest
@testable import MusicFixCore

final class SortFieldTests: XCTestCase {

    // MARK: - SortDivergenceDetector

    func testDetectsSameAlbumDifferentSortAlbum() {
        let tracks = [
            Track(persistentID: "1", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "X"),
            Track(persistentID: "2", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "X"),
            Track(persistentID: "3", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "Z"),
        ]
        let groups = SortDivergenceDetector().detect(in: tracks)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.totalTrackCount, 3)
        XCTAssertEqual(groups.first?.clusters.count, 2) // two sort fragments
        XCTAssertTrue(groups.first?.hasSortDivergence == true)
    }

    func testSuggestedSortValueIsPredominant() {
        let tracks = [
            Track(persistentID: "1", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "Base"),
            Track(persistentID: "2", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "Base"),
            Track(persistentID: "3", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "Odd"),
        ]
        XCTAssertEqual(SortDivergenceDetector().detect(in: tracks).first?.suggestedSortAlbum, "Base")
    }

    func testIgnoresTrivialArticleSortDifferences() {
        // "The Suburbs" / "Suburbs" / blank / "Suburbs, The" are all the same album
        // sort-wise — must NOT be flagged as a split.
        let tracks = [
            Track(persistentID: "1", artist: "Band", albumArtist: "Band", album: "The Suburbs", sortAlbum: "Suburbs"),
            Track(persistentID: "2", artist: "Band", albumArtist: "Band", album: "The Suburbs", sortAlbum: ""),
            Track(persistentID: "3", artist: "Band", albumArtist: "Band", album: "The Suburbs", sortAlbum: "The Suburbs"),
            Track(persistentID: "4", artist: "Band", albumArtist: "Band", album: "The Suburbs", sortAlbum: "Suburbs, The"),
        ]
        XCTAssertTrue(SortDivergenceDetector().detect(in: tracks).isEmpty)
    }

    func testIgnoresEditionSuffixSortDifferences() {
        let tracks = [
            Track(persistentID: "1", artist: "B", albumArtist: "B", album: "Rec", sortAlbum: "Rec"),
            Track(persistentID: "2", artist: "B", albumArtist: "B", album: "Rec", sortAlbum: "Rec (Deluxe Edition)"),
        ]
        XCTAssertTrue(SortDivergenceDetector().detect(in: tracks).isEmpty)
    }

    func testStillFlagsGenuineSortDivergence() {
        let tracks = [
            Track(persistentID: "1", artist: "B", albumArtist: "B", album: "Rec", sortAlbum: "Rec"),
            Track(persistentID: "2", artist: "B", albumArtist: "B", album: "Rec", sortAlbum: "Recordings Vol 2"),
        ]
        XCTAssertEqual(SortDivergenceDetector().detect(in: tracks).count, 1)
    }

    func testNoDivergenceWhenSortFieldsAgree() {
        let tracks = [
            Track(persistentID: "1", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "X"),
            Track(persistentID: "2", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "X"),
        ]
        XCTAssertTrue(SortDivergenceDetector().detect(in: tracks).isEmpty)
    }

    func testTitleDetectorMissesSortOnlySplit() {
        // The whole point: edition-suffix sees one album here and reports nothing.
        let tracks = [
            Track(persistentID: "1", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "X"),
            Track(persistentID: "2", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "Z"),
        ]
        XCTAssertTrue(EditionSuffixDetector().detect(in: tracks).isEmpty)
        XCTAssertEqual(SortDivergenceDetector().detect(in: tracks).count, 1)
    }

    func testSortDivergenceOnDemoDataFindsParallelUniverse() {
        let groups = SortDivergenceDetector().detect(in: DemoData.splitLibrary())
        let nova = groups.first { $0.suggestedAlbum == "Parallel Universe" }
        XCTAssertNotNil(nova)
        XCTAssertEqual(nova?.suggestedSortAlbum, "Parallel Universe")
        XCTAssertEqual(nova?.totalTrackCount, 5)
    }

    func testRegistryIncludesSortDetector() {
        XCTAssertNotNil(DetectorRegistry.standard().detector(id: "sort-divergence"))
    }

    // MARK: - Merge unifies sort fields

    func testMergeUnifiesSortAlbumToBaseValue() throws {
        let lib = InMemoryMusicLibrary(tracks: [
            Track(persistentID: "1", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "X"),
            Track(persistentID: "2", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "X"),
            Track(persistentID: "3", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "Z"),
        ])
        let group = SortDivergenceDetector().detect(in: try lib.fetchTracks()).first!
        AlbumMerger(library: lib).apply(group.mergePlan())

        let sortAlbums = Set(try lib.fetchTracks().map(\.sortAlbum))
        XCTAssertEqual(sortAlbums, ["X"], "all tracks should share the base Sort Album")
    }

    func testMergeDoesNotWriteSortFieldsWhenAlreadyConsistent() {
        // Edition split where both fragments already share Sort Album → no churn.
        let lib = InMemoryMusicLibrary(tracks: [
            Track(persistentID: "1", artist: "A", albumArtist: "A", album: "Tales", sortAlbum: "Tales"),
            Track(persistentID: "2", artist: "A", albumArtist: "A", album: "Tales (Deluxe Edition)", sortAlbum: "Tales"),
        ])
        let group = EditionSuffixDetector().detect(in: (try? lib.fetchTracks()) ?? []).first!
        XCTAssertFalse(group.hasSortDivergence)
        AlbumMerger(library: lib).apply(group.mergePlan())
        // No write should carry a sortAlbum change.
        XCTAssertFalse(lib.writes.contains { $0.changes.sortAlbum != nil })
    }

    func testEditionMergeAlsoUnifiesDivergentSortAlbum() {
        // DemoData's Midnight Tales: base has blank Sort Album, deluxe has a value.
        let lib = InMemoryMusicLibrary(tracks: DemoData.splitLibrary())
        let group = EditionSuffixDetector().detect(in: (try? lib.fetchTracks()) ?? [])
            .first { $0.suggestedAlbum == "Midnight Tales" }!
        XCTAssertTrue(group.hasSortDivergence)
        AlbumMerger(library: lib).apply(group.mergePlan())
        let sortAlbums = Set((try? lib.fetchTracks())?
            .filter { $0.persistentID.hasPrefix("MID") }.map(\.sortAlbum) ?? [])
        XCTAssertEqual(sortAlbums.count, 1, "deluxe + base should share one Sort Album after merge")
    }

    // MARK: - Undo restores sort fields

    func testUndoRestoresSortAlbum() throws {
        let lib = InMemoryMusicLibrary(tracks: [
            Track(persistentID: "1", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "X"),
            Track(persistentID: "3", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "Z"),
        ])
        let before = try lib.fetchTracks()
        let merger = AlbumMerger(library: lib)
        let group = SortDivergenceDetector().detect(in: before).first!
        let result = merger.apply(group.mergePlan())
        XCTAssertNotEqual(try lib.fetchTracks(), before)
        merger.undo(result.undo)
        XCTAssertEqual(try lib.fetchTracks(), before, "undo must restore divergent Sort Album exactly")
    }

    // MARK: - TrackChanges plumbing for sort fields

    func testTrackChangesAppliesAndInvertsSortFields() {
        let original = Track(persistentID: "x", album: "X", sortAlbum: "Old", sortAlbumArtist: "OldAA")
        let forward = TrackChanges(sortAlbum: "New", sortAlbumArtist: "NewAA")
        let mutated = forward.applied(to: original)
        XCTAssertEqual(mutated.sortAlbum, "New")
        XCTAssertEqual(mutated.sortAlbumArtist, "NewAA")
        let restored = forward.inverse(restoring: original).applied(to: mutated)
        XCTAssertEqual(restored, original)
    }

    func testEmptySortChangesAreEmpty() {
        XCTAssertTrue(TrackChanges(sortAlbum: nil, sortAlbumArtist: nil).isEmpty)
        XCTAssertFalse(TrackChanges(sortAlbum: "").isEmpty) // setting to "" is a real change
    }

    // MARK: - Per-group SortStrategy in ScanGroup.mergePlan

    private func divergentScanGroup() -> ScanGroup {
        let tracks = [
            Track(persistentID: "1", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "Base"),
            Track(persistentID: "2", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "Base"),
            Track(persistentID: "3", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "Odd"),
        ]
        let group = SortDivergenceDetector().detect(in: tracks).first!
        return ScanGroup(group: group)
    }

    func testDefaultStrategyIsCopyBase() {
        let sg = divergentScanGroup()
        XCTAssertEqual(sg.effectiveSortStrategy, .copyBase)
        let plan = sg.mergePlan()
        XCTAssertEqual(plan.targetSortAlbum, "Base") // predominant value
    }

    func testClearStrategyWritesEmptySortFields() {
        var sg = divergentScanGroup()
        sg.effectiveSortStrategy = .clear
        let plan = sg.mergePlan()
        XCTAssertEqual(plan.targetSortAlbum, "")
        XCTAssertEqual(plan.targetSortAlbumArtist, "")
    }

    func testKeepStrategyLeavesSortFieldsUntouched() {
        var sg = divergentScanGroup()
        sg.effectiveSortStrategy = .keep
        let plan = sg.mergePlan()
        XCTAssertNil(plan.targetSortAlbum)
        XCTAssertNil(plan.targetSortAlbumArtist)
    }

    func testCopyBaseDoesNotChurnWhenNoDivergence() {
        // Edition split where sort fields already agree: copyBase writes nothing.
        let tracks = [
            Track(persistentID: "1", artist: "A", albumArtist: "A", album: "Tales", sortAlbum: "Tales"),
            Track(persistentID: "2", artist: "A", albumArtist: "A", album: "Tales (Deluxe Edition)", sortAlbum: "Tales"),
        ]
        let group = EditionSuffixDetector().detect(in: tracks).first!
        let sg = ScanGroup(group: group)
        XCTAssertNil(sg.mergePlan().targetSortAlbum)
    }

    func testClearStrategyAppliesEvenWithoutDivergence() {
        let tracks = [
            Track(persistentID: "1", artist: "A", albumArtist: "A", album: "Tales", sortAlbum: "Tales"),
            Track(persistentID: "2", artist: "A", albumArtist: "A", album: "Tales (Deluxe Edition)", sortAlbum: "Tales"),
        ]
        var sg = ScanGroup(group: EditionSuffixDetector().detect(in: tracks).first!)
        sg.effectiveSortStrategy = .clear
        XCTAssertEqual(sg.mergePlan().targetSortAlbum, "")
    }

    func testScanGroupMergePlanActuallyAppliesSortFields() throws {
        // Regression: the GUI path (ScanGroup.mergePlan) must write sort fields.
        let lib = InMemoryMusicLibrary(tracks: [
            Track(persistentID: "1", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "Base"),
            Track(persistentID: "3", artist: "Nova", albumArtist: "Nova", album: "X", sortAlbum: "Odd"),
        ])
        let sg = ScanGroup(group: SortDivergenceDetector().detect(in: try lib.fetchTracks()).first!)
        AlbumMerger(library: lib).apply(sg.mergePlan())
        XCTAssertEqual(Set(try lib.fetchTracks().map(\.sortAlbum)), ["Base"])
    }

    func testStrategyPersistsThroughCheckpointAndDefaultsForOldData() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("MusicFixStrategy-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CheckpointStore(directory: dir)

        var sg = divergentScanGroup()
        sg.effectiveSortStrategy = .clear
        var scan = Scan(name: "s", detectorID: "sort-divergence", groups: [sg])
        try store.save(scan)
        XCTAssertEqual(try store.load(id: scan.id).groups[0].effectiveSortStrategy, .clear)

        // Backward-compat: a group encoded without the field decodes to copyBase.
        scan.groups[0].sortStrategy = nil
        try store.save(scan)
        XCTAssertEqual(try store.load(id: scan.id).groups[0].effectiveSortStrategy, .copyBase)
    }
}
