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

    private func sampleScan(name: String = "Scan A") -> Scan {
        let groups = EditionSuffixDetector().detect(in: DemoData.splitLibrary())
        return Scan(name: name, detectorID: "edition-suffix", detected: groups)
    }

    func testSaveAndLoadRoundTrip() throws {
        let scan = sampleScan()
        try store.save(scan)
        let loaded = try store.load(id: scan.id)
        XCTAssertEqual(loaded.id, scan.id)
        XCTAssertEqual(loaded.name, scan.name)
        XCTAssertEqual(loaded.groups.count, scan.groups.count)
        XCTAssertEqual(loaded.groups.first?.group.suggestedAlbum,
                       scan.groups.first?.group.suggestedAlbum)
    }

    func testDecisionsPersist() throws {
        var scan = sampleScan()
        scan.groups[0].decision = .approved
        scan.groups[0].editedAlbum = "Custom Title"
        scan.groups[1].decision = .rejected
        try store.save(scan)

        let loaded = try store.load(id: scan.id)
        XCTAssertEqual(loaded.groups[0].decision, .approved)
        XCTAssertEqual(loaded.groups[0].targetAlbum, "Custom Title")
        XCTAssertEqual(loaded.groups[1].decision, .rejected)
    }

    func testReEditAfterReload() throws {
        var scan = sampleScan()
        scan.groups[0].decision = .approved
        try store.save(scan)

        var reloaded = try store.load(id: scan.id)
        XCTAssertEqual(reloaded.approvedCount, 1)
        reloaded.groups[0].decision = .rejected   // change your mind
        try store.save(reloaded)

        let finalScan = try store.load(id: scan.id)
        XCTAssertEqual(finalScan.approvedCount, 0)
    }

    func testLoadAllSortedNewestFirst() throws {
        let s1 = sampleScan(name: "Older")
        try store.save(s1)
        usleep(5_000) // ensure a distinct updatedAt (millisecond resolution)
        let s2 = sampleScan(name: "Newer")
        try store.save(s2)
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
        XCTAssertEqual(plans.first?.targetAlbum, scan.groups[0].targetAlbum)
    }

    func testTargetFallsBackToSuggestionWhenEditBlank() {
        var scan = sampleScan()
        scan.groups[0].editedAlbum = "   "  // whitespace → use suggestion
        XCTAssertEqual(scan.groups[0].targetAlbum, scan.groups[0].group.suggestedAlbum)
    }

    func testScanGroupIDMatchesGroupID() {
        let scan = sampleScan()
        for g in scan.groups {
            XCTAssertEqual(g.id, g.group.id)
        }
    }
}
