import XCTest
@testable import MusicFixCore

final class CloudStatusTests: XCTestCase {

    func testIsStreamedReflectsSubscription() {
        XCTAssertTrue(Track(persistentID: "1", cloudStatus: "subscription").isStreamed)
        XCTAssertFalse(Track(persistentID: "2", cloudStatus: "downloaded").isStreamed)
        XCTAssertFalse(Track(persistentID: "3", cloudStatus: "").isStreamed)
        XCTAssertFalse(Track(persistentID: "4", cloudStatus: "purchased").isStreamed)
    }

    func testCompilationGroupReportsStreamedTracks() {
        // A mixed-flag album where one fragment is streamed.
        let tracks = [
            Track(persistentID: "1", artist: "A", albumArtist: "VA", album: "Mix", year: 2020, compilation: true),
            Track(persistentID: "2", artist: "B", albumArtist: "VA", album: "Mix", year: 2020, compilation: true),
            Track(persistentID: "3", artist: "C", albumArtist: "VA", album: "Mix", year: 2020, compilation: false, cloudStatus: "subscription"),
        ]
        let group = CompilationDetector().detect(in: tracks).first
        XCTAssertEqual(group?.streamedTrackCount, 1)
        XCTAssertEqual(group?.isStreamed, true)
    }

    func testGroupNotStreamedWhenAllLocal() {
        let tracks = [
            Track(persistentID: "1", artist: "A", albumArtist: "VA", album: "Mix", year: 2020, compilation: true, cloudStatus: "downloaded"),
            Track(persistentID: "2", artist: "B", albumArtist: "VA", album: "Mix", year: 2020, compilation: false, cloudStatus: "purchased"),
        ]
        let group = CompilationDetector().detect(in: tracks).first
        XCTAssertEqual(group?.streamedTrackCount, 0)
        XCTAssertEqual(group?.isStreamed, false)
    }
}
