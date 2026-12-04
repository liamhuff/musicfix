import XCTest
@testable import MusicFixCore

final class CheckpointTests: XCTestCase {

    private var tempDir: URL!
    private var store: CheckpointStore!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("MusicFixTests-\(UUID().uuidString)")
        store = CheckpointStore(directory: tempDir)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    /// Two albums, each with a mixed compilation flag → two detected groups.
    private func twoSplits() -> [Track] {
        [
            Track(persistentID: "A1", artist: "x", albumArtist: "Various Artists", album: "Sampler A", year: 2019, compilation: true),
            Track(persistentID: "A2", artist: "y", albumArtist: "Various Artists", album: "Sampler A", year: 2019, compilation: false),
            Track(persistentID: "B1", artist: "p", albumArtist: "Various Artists", album: "Sampler B", year: 2020, compilation: true),
            Track(persistentID: "B2", artist: "q", albumArtist: "Various Artists", album: "Sampler B", year: 2020, compilation: false),
        ]
    }

    private func sampleScan(name: String = "Scan A") -> Scan {
        let groups = CompilationDetector().detect(in: twoSplits())
        return Scan(name: name, detectorID: "compilation", detected: groups)
    }

    func testSaveAndLoadRoundTrip() throws {
        let scan = sampleScan()
        XCTAssertEqual(scan.groups.count, 2)
        try store.save(scan)
        let loaded = try store.load(id: scan.id)
        XCTAssertEqual(loaded.id, scan.id)
        XCTAssertEqual(loaded.name, scan.name)
        XCTAssertEqual(loaded.groups.count, scan.groups.count)
        XCTAssertEqual(loaded.groups.first?.group.suggestedAlbum,
                       scan.groups.first?.group.suggestedAlbum)
    }

    func testDecisionsAndOverridePersist() throws {
        var scan = sampleScan()
        scan.groups[0].decision = .approved
        scan.groups[0].compilationOverride = false
        scan.groups[1].decision = .rejected
        try store.save(scan)

        let loaded = try store.load(id: scan.id)
        XCTAssertEqual(loaded.groups[0].decision, .approved)
        XCTAssertEqual(loaded.groups[0].compilationOverride, false)
        XCTAssertEqual(loaded.groups[0].effectiveCompilation, false)
        XCTAssertEqual(loaded.groups[1].decision, .rejected)
    }

    func testReEditAfterReload() throws {
        var scan = sampleScan()
        scan.groups[0].decision = .approved
        try store.save(scan)

        var reloaded = try store.load(id: scan.id)
        XCTAssertEqual(reloaded.approvedCount, 1)
        reloaded.groups[0].decision = .rejected
        try store.save(reloaded)

        XCTAssertEqual(try store.load(id: scan.id).approvedCount, 0)
    }

    func testLoadAllSortedNewestFirst() throws {
        try store.save(sampleScan(name: "Older"))
        usleep(5_000) // ensure a distinct updatedAt (millisecond resolution)
        try store.save(sampleScan(name: "Newer"))
        let all = try store.loadAll()
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(all.first?.name, "Newer")
    }

    func testDelete() throws {
        let scan = sampleScan()
        try store.save(scan)
        XCTAssertEqual(try store.loadAll().count, 1)
        try store.delete(id: scan.id)
        XCTAssertEqual(try store.loadAll().count, 0)
    }

    func testLoadAllOnMissingDirectoryReturnsEmpty() throws {
        let emptyStore = CheckpointStore(directory: tempDir.appendingPathComponent("nope"))
        XCTAssertTrue(try emptyStore.loadAll().isEmpty)
    }

    func testPendingApprovedPlansExcludesAppliedAndRejected() {
        var scan = sampleScan()
        scan.groups[0].decision = .approved
        scan.groups[1].decision = .approved
        scan.groups[1].appliedAt = Date()  // already applied → excluded
        let plans = scan.pendingApprovedPlans()
        XCTAssertEqual(plans.count, 1)
        XCTAssertEqual(plans.first?.label, scan.groups[0].group.suggestedAlbum)
    }

    func testEffectiveCompilationFallsBackToSuggestion() {
        let scan = sampleScan()
        let g = scan.groups[0]
        XCTAssertNil(g.compilationOverride)
        XCTAssertEqual(g.effectiveCompilation, g.group.suggestedCompilation ?? true)
    }

    func testScanGroupIDMatchesGroupID() {
        for g in sampleScan().groups {
            XCTAssertEqual(g.id, g.group.id)
        }
    }
}
