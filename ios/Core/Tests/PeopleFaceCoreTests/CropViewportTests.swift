import CoreGraphics
import Testing
@testable import PeopleFaceCore

struct CropViewportTests {
    /// A 2000 × 1000 picture in an upright view: 0.2 points for a pixel, with 300 points above and below it.
    private let upright = CropViewport(viewSize: CGSize(width: 400, height: 800), imageWidth: 2000, imageHeight: 1000)
    private let turned = CGSize(width: 800, height: 400)

    private func isNear(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) < 0.001 }

    @Test func fitsTheWholePicture() {
        #expect(upright.scale == 0.2)
        #expect(upright.imageRect == CGRect(x: 0, y: 300, width: 400, height: 200))
        #expect(!upright.focus.isZoomed)
        #expect(isNear(CGPoint(x: upright.focus.centerX, y: upright.focus.centerY), CGPoint(x: 0.5, y: 0.5)))
    }

    @Test func mapsThereAndBackWhenZoomed() {
        let viewport = upright.with(CropFocus(zoom: 4, centerX: 0.25, centerY: 0.5))
        #expect(viewport.scale == 0.8)
        // The focus is in the middle of the view.
        #expect(isNear(viewport.toImage(CGPoint(x: 200, y: 400)), CGPoint(x: 500, y: 500)))
        let rect = viewport.toView(Box(left: 500, top: 500, right: 600, bottom: 650))
        #expect(isNear(rect.origin, CGPoint(x: 200, y: 400)))
        #expect(isNear(CGPoint(x: rect.width, y: rect.height), CGPoint(x: 80, y: 120)))
        #expect(isNear(viewport.toImage(rect.origin), CGPoint(x: 500, y: 500)))
    }

    @Test func turningThePhoneKeepsTheMiddle() {
        let focus = upright.with(CropFocus(zoom: 4, centerX: 0.4, centerY: 0.6)).focus
        let viewport = CropViewport(viewSize: turned, imageWidth: 2000, imageHeight: 1000, focus: focus)
        #expect(isNear(viewport.toImage(CGPoint(x: 400, y: 200)), CGPoint(x: 800, y: 600)))
        #expect(viewport.focus.zoom == 4)
    }

    @Test func focusLeavesNoGapAtTheEdges() {
        let viewport = upright.with(CropFocus(zoom: 2, centerX: 0, centerY: 0.5))
        #expect(viewport.imageRect.minX == 0)
        #expect(abs(viewport.focus.centerX - 0.25) < 0.001)
    }

    @Test func revealsOnlyWhatIsOutOfView() throws {
        let face = Box(left: 1500, top: 400, right: 1600, bottom: 500)
        #expect(upright.focus(revealing: face) == nil)
        #expect(upright.with(CropFocus(zoom: 4, centerX: 0.75, centerY: 0.5)).focus(revealing: face) == nil)

        let away = upright.with(CropFocus(zoom: 4, centerX: 0.25, centerY: 0.5))
        let revealed = away.with(try #require(away.focus(revealing: face)))
        #expect(isNear(revealed.toImage(CGPoint(x: 200, y: 400)), CGPoint(x: 1550, y: 450)))
        #expect(revealed.focus.zoom == 4)
    }

    @Test func viewWithoutSizeIsHarmless() {
        let viewport = CropViewport(viewSize: .zero, imageWidth: 2000, imageHeight: 1000)
        #expect(viewport.scale == 1)
        #expect(viewport.focus.zoom == 1)
    }
}
