import Testing
@testable import PeopleFaceCore

/// The cases and numbers of `ViewZoomTest.kt`.
struct ViewZoomTests {
    private let width = 1000.0
    private let height = 800.0

    private func isNear(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= 0.001 }

    @Test func zoomKeepsCentroidInPlace() {
        let zoom = ViewZoom().transformed(
            centroidX: 400, centroidY: 300, zoomChange: 2, dx: 0, dy: 0, viewWidth: width, viewHeight: height)
        #expect(isNear(zoom.zoom, 2))
        // The point under the fingers (400,300) must still map to (400,300).
        #expect(isNear(400 * zoom.zoom + zoom.panX, 400))
        #expect(isNear(300 * zoom.zoom + zoom.panY, 300))
        #expect(zoom.isZoomed)
    }

    @Test func zoomIsLimited() {
        let most = ViewZoom().transformed(
            centroidX: 0, centroidY: 0, zoomChange: 100, dx: 0, dy: 0, viewWidth: width, viewHeight: height)
        #expect(isNear(most.zoom, ViewZoom.maxZoom))
        let out = ViewZoom().transformed(
            centroidX: 500, centroidY: 400, zoomChange: 0.2, dx: 0, dy: 0, viewWidth: width, viewHeight: height)
        #expect(isNear(out.zoom, 1))
        #expect(!out.isZoomed)
    }

    @Test func panStaysWithinContent() {
        let zoom = ViewZoom(zoom: 2)
        #expect(zoom.panned(dx: 500, dy: 500, viewWidth: width, viewHeight: height) == ViewZoom(zoom: 2))
        #expect(
            zoom.panned(dx: -5000, dy: -5000, viewWidth: width, viewHeight: height)
                == ViewZoom(zoom: 2, panX: -1000, panY: -800))
        #expect(
            zoom.panned(dx: -100, dy: -50, viewWidth: width, viewHeight: height)
                == ViewZoom(zoom: 2, panX: -100, panY: -50))
    }

    @Test func noPanWithoutZoom() {
        #expect(ViewZoom().panned(dx: 300, dy: -300, viewWidth: width, viewHeight: height) == ViewZoom())
    }
}
