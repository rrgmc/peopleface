import CoreGraphics
import Testing
@testable import PeopleFaceCore

struct CropGestureTests {
    /// Half a point for a pixel, and no border around the picture.
    private let whole = CropViewport(viewSize: CGSize(width: 400, height: 400), imageWidth: 800, imageHeight: 800)
    /// One point for a pixel: from (200, 200) to (600, 600) of the picture is in view.
    private var zoomed: CropViewport { whole.with(CropFocus(zoom: 2, centerX: 0.5, centerY: 0.5)) }
    /// From (100, 100) to (300, 300) in both viewports.
    private let wholeCrop = Box(left: 200, top: 200, right: 600, bottom: 600)
    private let zoomedCrop = Box(left: 300, top: 300, right: 500, bottom: 500)

    /// One finger along `points`. Returns the steps, and what was tapped.
    private func drag(_ points: [CGPoint], in viewport: CropViewport, crop: Box?) -> ([CropGesture<Int>.Step], CGPoint?) {
        var gesture = CropGesture<Int>()
        let steps = points.compactMap { gesture.update([1: $0], in: viewport, crop: crop) }
        return (steps, gesture.tap(in: viewport))
    }

    private func focus(_ step: CropGesture<Int>.Step?) throws -> CropFocus {
        guard case .look(let focus) = try #require(step) else {
            Issue.record("Not a zoom or pan: \(step!)")
            return .wholePicture
        }
        return focus
    }

    @Test func tapIsWhereTheFingerWentDown() {
        let (steps, tapped) = drag([CGPoint(x: 50, y: 60), CGPoint(x: 54, y: 63)], in: whole, crop: wholeCrop)
        #expect(steps.isEmpty)
        #expect(tapped == CGPoint(x: 100, y: 120))
    }

    @Test func dragInsideMovesTheSquareInPixels() {
        let (steps, tapped) = drag(
            [CGPoint(x: 200, y: 200), CGPoint(x: 210, y: 200), CGPoint(x: 215, y: 190)], in: whole, crop: wholeCrop)
        #expect(steps == [.move(dx: 20, dy: 0), .move(dx: 10, dy: -20)])
        #expect(tapped == nil)
    }

    @Test(arguments: [CGPoint(x: 100, y: 100), CGPoint(x: 331, y: 69), CGPoint(x: 131, y: 331), CGPoint(x: 270, y: 270)])
    func dragNearACornerResizes(start: CGPoint) {
        let (steps, _) = drag([start, CGPoint(x: 20, y: 30)], in: whole, crop: wholeCrop)
        #expect(steps == [.resize(x: 40, y: 60)])
    }

    @Test func dragOutsideTheSquareMovesItOnlyWithoutZoom() throws {
        let points = [CGPoint(x: 40, y: 200), CGPoint(x: 60, y: 200)]
        #expect(drag(points, in: whole, crop: wholeCrop).0 == [.move(dx: 40, dy: 0)])

        let (steps, _) = drag(points, in: zoomed, crop: zoomedCrop)
        let viewport = zoomed.with(try focus(steps.first))
        #expect(viewport.imageRect.minX == zoomed.imageRect.minX + 20)
        #expect(viewport.imageRect.minY == zoomed.imageRect.minY)
    }

    @Test func dragWithoutASquareMovesNothing() throws {
        let (steps, tapped) = drag([CGPoint(x: 200, y: 200), CGPoint(x: 260, y: 200)], in: whole, crop: nil)
        #expect(whole.with(try focus(steps.first)).imageRect == whole.imageRect)
        #expect(tapped == nil)
    }

    @Test func pinchZoomsAroundTheFingers() throws {
        var gesture = CropGesture<Int>()
        #expect(gesture.update([1: CGPoint(x: 80, y: 100)], in: whole, crop: wholeCrop) == nil)
        let down = try focus(gesture.update(
            [1: CGPoint(x: 80, y: 100), 2: CGPoint(x: 120, y: 100)], in: whole, crop: wholeCrop))
        #expect(whole.with(down).imageRect == whole.imageRect)
        let spread = try focus(gesture.update(
            [1: CGPoint(x: 60, y: 100), 2: CGPoint(x: 140, y: 100)], in: whole, crop: wholeCrop))
        let viewport = whole.with(spread)
        #expect(abs(viewport.focus.zoom - 2) < 0.001)
        let between = viewport.toImage(CGPoint(x: 100, y: 100))
        #expect(hypot(between.x - 200, between.y - 200) < 0.001)
        #expect(gesture.tap(in: viewport) == nil)
    }

    @Test func liftingOneOfTwoFingersDoesNotDragTheSquare() throws {
        var gesture = CropGesture<Int>()
        _ = gesture.update([1: CGPoint(x: 150, y: 200), 2: CGPoint(x: 250, y: 200)], in: zoomed, crop: zoomedCrop)
        #expect(gesture.update([2: CGPoint(x: 250, y: 200)], in: zoomed, crop: zoomedCrop) == nil)
        #expect(gesture.update([2: CGPoint(x: 300, y: 260)], in: zoomed, crop: zoomedCrop) == nil)

        // Another finger goes on with the zoom, without a jump.
        let points = [2: CGPoint(x: 300, y: 260), 3: CGPoint(x: 20, y: 20)]
        let viewport = zoomed.with(try focus(gesture.update(points, in: zoomed, crop: zoomedCrop)))
        #expect(abs(viewport.imageRect.minX - zoomed.imageRect.minX) < 0.001)
        #expect(abs(viewport.focus.zoom - 2) < 0.001)
    }

    @Test func secondFingerTurnsADragIntoAZoom() throws {
        var gesture = CropGesture<Int>()
        _ = gesture.update([1: CGPoint(x: 200, y: 200)], in: zoomed, crop: zoomedCrop)
        #expect(gesture.update([1: CGPoint(x: 220, y: 200)], in: zoomed, crop: zoomedCrop) == .move(dx: 20, dy: 0))
        _ = gesture.update([1: CGPoint(x: 220, y: 200), 2: CGPoint(x: 300, y: 200)], in: zoomed, crop: zoomedCrop)
        let moved = try focus(gesture.update(
            [1: CGPoint(x: 230, y: 210), 2: CGPoint(x: 310, y: 210)], in: zoomed, crop: zoomedCrop))
        let viewport = zoomed.with(moved)
        #expect(abs(viewport.imageRect.minX - zoomed.imageRect.minX - 10) < 0.001)
        #expect(abs(viewport.imageRect.minY - zoomed.imageRect.minY - 10) < 0.001)
    }
}
