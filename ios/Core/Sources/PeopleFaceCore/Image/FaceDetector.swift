import CoreGraphics
import Vision

/// Finds the faces in a picture.
public protocol FaceDetector: Sendable {
    /// Returns the faces in pixels of `picture`, from left to right, so stepping through them is predictable.
    func faces(in picture: SourcePicture) async throws -> [Box]
}

/// Face detection of iOS, on the device. It may not work in the simulator, where it throws.
public struct VisionFaceDetector: FaceDetector {
    public init() {}

    public func faces(in picture: SourcePicture) async throws -> [Box] {
        try Task.checkCancellation()
        let found = try await DetectFaceRectanglesRequest().perform(on: picture.cgImage)
        try Task.checkCancellation()
        return Self.boxes(found.map(\.boundingBox.cgRect), width: picture.width, height: picture.height)
    }

    /// Turns rectangles of Vision, which run from 0 to 1 from the **bottom** left, into boxes in a picture.
    static func boxes(_ rects: [CGRect], width: Int, height: Int) -> [Box] {
        rects.map { rect in
            Box(left: rect.minX, top: 1 - rect.maxY, right: rect.maxX, bottom: 1 - rect.minY)
                .scaled(width: width, height: height)
        }.leftToRight()
    }
}

/// "Finds" the same faces in every picture, for tests and the simulator.
public struct FixedFaceDetector: FaceDetector {
    private let faces: [Box]

    /// `faces` are parts of the picture: 0 to 1 from the top left, so they suit a picture of any size.
    public init(_ faces: [Box]) {
        self.faces = faces
    }

    public func faces(in picture: SourcePicture) async throws -> [Box] {
        try Task.checkCancellation()
        return faces.map { $0.scaled(width: picture.width, height: picture.height) }.leftToRight()
    }
}

extension Box {
    /// From parts of a picture (0 to 1) to its pixels. What lies outside the picture is cut off.
    fileprivate func scaled(width: Int, height: Int) -> Box {
        let width = Double(width), height = Double(height)
        return Box(
            left: (left * width).clamped(0, width), top: (top * height).clamped(0, height),
            right: (right * width).clamped(0, width), bottom: (bottom * height).clamped(0, height))
    }
}

extension [Box] {
    /// The order of the crop screen on Android: by centre, then by left side.
    fileprivate func leftToRight() -> [Box] {
        sorted { ($0.centerX, $0.left, $0.top) < ($1.centerX, $1.left, $1.top) }
    }
}
