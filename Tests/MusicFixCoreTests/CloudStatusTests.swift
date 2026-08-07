import XCTest
@testable import MusicFixCore

final class CloudStatusTests: XCTestCase {

    func testIsStreamedReflectsSubscription() {
        XCTAssertTrue(Track(persistentID: "1", cloudStatus: "subscription").isStreamed)
        XCTAssertFalse(Track(persistentID: "2", cloudStatus: "downloaded").isStreamed)
        XCTAssertFalse(Track(persistentID: "3", cloudStatus: "").isStreamed)
        XCTAssertFalse(Track(persistentID: "4", cloudStatus: "purchased").isStreamed)
    }

    func testDetectedGroupReportsStreamedTracks() {
        // An edition split where the deluxe fragment is streamed.
        let tracks = [
            Track(persistentID: "1", artist: "A", albumArtist: "A", album: "Rec"),
            Track(persistentID: "2", artist: "A", albumArtist: "A", album: "Rec"),
            Track(persistentID: "3", artist: "A", albumArtist: "A", album: "Rec (Deluxe Edition)", cloudStatus: "subscription"),
        ]
        let group = EditionSuffixDetector().detect(in: tracks).first
        XCTAssertEqual(group?.streamedTrackCount, 1)
        XCTAssertEqual(group?.isStreamed, true)
    }

    func testGroupNotStreamedWhenAllLocal() {
        let tracks = [
            Track(persistentID: "1", artist: "A", albumArtist: "A", album: "Rec", cloudStatus: "downloaded"),
            Track(persistentID: "2", artist: "A", albumArtist: "A", album: "Rec (Deluxe Edition)", cloudStatus: "purchased"),
        ]
        let group = EditionSuffixDetector().detect(in: tracks).first
        XCTAssertEqual(group?.streamedTrackCount, 0)
        XCTAssertEqual(group?.isStreamed, false)
    }

    func testStreamedCountSurvivesCombinedDetector() {
        let tracks = [
            Track(persistentID: "1", artist: "A", albumArtist: "A", album: "X", year: 2020, compilation: true, cloudStatus: "subscription"),
            Track(persistentID: "2", artist: "A", albumArtist: "A", album: "X", year: 2020, compilation: true, cloudStatus: "subscription"),
            Track(persistentID: "3", artist: "A", albumArtist: "A", album: "X (Deluxe Edition)", year: 2020, compilation: false, cloudStatus: "subscription"),
        ]
        let combined = CombinedDetector(detectors: [EditionSuffixDetector(), CompilationDetector()])
        let group = combined.detect(in: tracks).first
        XCTAssertEqual(group?.isStreamed, true)
        XCTAssertEqual(group?.streamedTrackCount, 3)
    }
}
