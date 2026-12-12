import XCTest
@testable import PlaybackCore

final class DisplayEvidenceTests: XCTestCase {
    func testAudioAndMetadataDoNotEstablishVideo() {
        var report = DisplayEvidence()
        XCTAssertEqual(report.videoFinding, .unverified)
        report.carPlayAudio = .present
        report.metadataCard = .present
        XCTAssertEqual(report.videoFinding, .unverified)
    }

    func testRouteAloneIsNotVisualProof() {
        var report = DisplayEvidence()
        report.videoRoute = .present
        XCTAssertEqual(report.videoFinding, .routeOnly)
        report.externalPlaybackReported = true
        XCTAssertEqual(report.videoFinding, .routeOnly)
    }

    func testVisibleVideoRequiresCorroboration() {
        var report = DisplayEvidence()
        report.visibleVideo = .present
        XCTAssertEqual(report.videoFinding, .visualOnly)
        report.videoRoute = .present
        XCTAssertEqual(report.videoFinding, .visualOnly)
        report.externalPlaybackReported = true
        XCTAssertEqual(report.videoFinding, .observedExternalVideo)
    }

    func testNegativeRouteIsSpecificToThisTest() {
        var report = DisplayEvidence()
        report.videoRoute = .absent
        XCTAssertEqual(report.videoFinding, .routeNotFound)
        report.videoRoute = .notTested
        XCTAssertEqual(report.videoFinding, .unverified)
    }
}
