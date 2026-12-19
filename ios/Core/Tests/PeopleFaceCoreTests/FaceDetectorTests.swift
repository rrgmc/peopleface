import CoreGraphics
import Testing
@testable import PeopleFaceCore

/// The result of Vision itself is not tested: it may change with the system, and may not work on a CI runner.
struct FaceDetectorTests {
    @Test func visionRectanglesBecomePixelsFromTheTop() {
        // Near the top left of the picture: high in the coordinates of Vision.
        let boxes = VisionFaceDetector.boxes(
            [CGRect(x: 0.125, y: 0.75, width: 0.25, height: 0.125)], width: 2000, height: 800)
        #expect(boxes == [Box(left: 250, top: 100, right: 750, bottom: 200)])
    }

    @Test func facesAreCutOffAtTheBorders() {
        let boxes = VisionFaceDetector.boxes(
            [CGRect(x: -0.25, y: -0.25, width: 0.5, height: 0.5), CGRect(x: 0.75, y: 0.75, width: 0.5, height: 0.5)],
            width: 400, height: 800)
        #expect(boxes == [
            Box(left: 0, top: 600, right: 100, bottom: 800), Box(left: 300, top: 0, right: 400, bottom: 200),
        ])
    }

    @Test func facesGoFromLeftToRightByTheirCentre() async throws {
        let wide = Box(left: 0.25, top: 0, right: 0.75, bottom: 0.5)
        let narrow = Box(left: 0.3125, top: 0.5, right: 0.4375, bottom: 0.625)
        let last = Box(left: 0.875, top: 0.25, right: 1, bottom: 0.375)
        let picture = SourcePicture(cgImage: try drawn(800, 400) { _ in })
        #expect(try await FixedFaceDetector([last, wide, narrow]).faces(in: picture) == [
            Box(left: 250, top: 200, right: 350, bottom: 250),
            Box(left: 200, top: 0, right: 600, bottom: 200),
            Box(left: 700, top: 100, right: 800, bottom: 150),
        ])
    }
}
