import Testing
@testable import PeopleFaceCore

/// The cases and numbers of `CropMathTest.kt`.
struct CropMathTests {
    private func isNear(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= 0.01 }

    private func expectInside(_ box: Box, _ width: Int, _ height: Int, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(
            box.left >= 0 && box.top >= 0 && box.right <= Double(width) + 0.01 && box.bottom <= Double(height) + 0.01,
            "\(box) inside \(width)x\(height)", sourceLocation: sourceLocation)
    }

    @Test func faceCropIsSquareAndLargerThanFace() {
        let face = Box(left: 400, top: 300, right: 500, bottom: 420)
        let crop = CropMath.faceToCrop(face, imageWidth: 2000, imageHeight: 1500)
        #expect(isNear(crop.width, crop.height))
        #expect(isNear(crop.width, 120 * CropMath.faceScale))
        #expect(crop.left < face.left && crop.right > face.right)
        #expect(crop.top < face.top && crop.bottom > face.bottom)
    }

    @Test func faceCropAtEdgeIsShiftedInside() {
        let crop = CropMath.faceToCrop(
            Box(left: 0, top: 0, right: 100, bottom: 100), imageWidth: 1000, imageHeight: 800)
        expectInside(crop, 1000, 800)
        #expect(isNear(crop.width, 190))
    }

    @Test func hugeFaceIsLimitedToImage() {
        let crop = CropMath.faceToCrop(
            Box(left: 100, top: 100, right: 700, bottom: 700), imageWidth: 800, imageHeight: 600)
        #expect(isNear(crop.width, 600))
        expectInside(crop, 800, 600)
    }

    @Test func defaultCropIsCentred() {
        let crop = CropMath.defaultCrop(imageWidth: 1000, imageHeight: 500)
        #expect(isNear(crop.width, 300))
        #expect(isNear(crop.centerX, 500))
        #expect(isNear(crop.centerY, 250))
    }

    @Test func moveStopsAtBorders() {
        let moved = CropMath.move(
            Box(left: 10, top: 10, right: 110, bottom: 110), dx: -50, dy: 1000, imageWidth: 500, imageHeight: 400)
        #expect(moved == Box(left: 0, top: 300, right: 100, bottom: 400))
    }

    @Test func resizeKeepsCentreAndSquare() {
        let resized = CropMath.resize(
            Box(left: 100, top: 100, right: 200, bottom: 200), toX: 250, y: 180, imageWidth: 1000, imageHeight: 1000)
        #expect(isNear(resized.centerX, 150))
        #expect(isNear(resized.centerY, 150))
        #expect(isNear(resized.width, 200))
        #expect(isNear(resized.height, 200))
    }

    @Test func resizeHasMinimum() {
        let resized = CropMath.resize(
            Box(left: 100, top: 100, right: 200, bottom: 200), toX: 150, y: 150, imageWidth: 1000, imageHeight: 1000)
        #expect(isNear(resized.width, CropMath.minSize))
    }

    @Test func sampleSize() {
        #expect(CropMath.sampleSize(width: 2000, height: 1000, maxSide: 2048) == 1)
        #expect(CropMath.sampleSize(width: 4096, height: 3000, maxSide: 2048) == 2)
        #expect(CropMath.sampleSize(width: 4000, height: 3000, maxSide: 2048) == 1)
        #expect(CropMath.sampleSize(width: 8192, height: 6000, maxSide: 2048) == 4)
    }
}
