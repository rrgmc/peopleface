import CoreGraphics

/// What the user looks at: how much the picture is enlarged, and which point of it is in the middle of the view.
/// Both are parts, so they stay right when the view gets another size, as when the phone is turned.
public struct CropFocus: Hashable, Sendable {
    public static let wholePicture = CropFocus(zoom: 1, centerX: 0.5, centerY: 0.5)

    /// 1 shows the whole picture.
    public var zoom: Double
    /// From 0 at the left side of the picture to 1 at its right side.
    public var centerX: Double
    /// From 0 at the top of the picture to 1 at its bottom.
    public var centerY: Double

    public init(zoom: Double, centerX: Double, centerY: Double) {
        self.zoom = zoom
        self.centerX = centerX
        self.centerY = centerY
    }

    public var isZoomed: Bool { ViewZoom(zoom: zoom).isZoomed }
}

/// Maps between the pixels of a picture and the points of the view that shows it.
public struct CropViewport: Hashable, Sendable {
    public let viewSize: CGSize
    public let imageWidth: Int
    public let imageHeight: Int
    let zoom: ViewZoom
    /// The picture fitted to the view, before `zoom`.
    private let fitScale: Double
    private let fitX: Double
    private let fitY: Double

    public init(viewSize: CGSize, imageWidth: Int, imageHeight: Int, focus: CropFocus = .wholePicture) {
        self.init(viewSize: viewSize, imageWidth: imageWidth, imageHeight: imageHeight) { fitScale, fitX, fitY in
            ViewZoom(
                zoom: focus.zoom,
                panX: viewSize.width / 2 - focus.zoom * (fitX + focus.centerX * Double(imageWidth) * fitScale),
                panY: viewSize.height / 2 - focus.zoom * (fitY + focus.centerY * Double(imageHeight) * fitScale))
        }
    }

    private init(
        viewSize: CGSize, imageWidth: Int, imageHeight: Int, zoom: (Double, Double, Double) -> ViewZoom
    ) {
        self.viewSize = viewSize
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        // A view has no size before its first layout.
        let scale = min(viewSize.width / Double(imageWidth), viewSize.height / Double(imageHeight))
        fitScale = scale > 0 && scale.isFinite ? scale : 1
        fitX = (viewSize.width - Double(imageWidth) * fitScale) / 2
        fitY = (viewSize.height - Double(imageHeight) * fitScale) / 2
        self.zoom = zoom(fitScale, fitX, fitY).clamped(viewWidth: viewSize.width, viewHeight: viewSize.height)
    }

    public var focus: CropFocus {
        CropFocus(
            zoom: zoom.zoom,
            centerX: ((viewSize.width / 2 - zoom.panX) / zoom.zoom - fitX) / fitScale / Double(imageWidth),
            centerY: ((viewSize.height / 2 - zoom.panY) / zoom.zoom - fitY) / fitScale / Double(imageHeight))
    }

    public func with(_ focus: CropFocus) -> CropViewport {
        CropViewport(viewSize: viewSize, imageWidth: imageWidth, imageHeight: imageHeight, focus: focus)
    }

    func with(_ zoom: ViewZoom) -> CropViewport {
        CropViewport(viewSize: viewSize, imageWidth: imageWidth, imageHeight: imageHeight) { _, _, _ in zoom }
    }

    // MARK: Mapping

    /// Points of the view for one pixel of the picture.
    public var scale: Double { fitScale * zoom.zoom }

    /// Where the whole picture is. When zoomed, it is larger than the view.
    public var imageRect: CGRect {
        toView(Box(left: 0, top: 0, right: Double(imageWidth), bottom: Double(imageHeight)))
    }

    public func toView(_ box: Box) -> CGRect {
        CGRect(
            x: fitX * zoom.zoom + zoom.panX + box.left * scale, y: fitY * zoom.zoom + zoom.panY + box.top * scale,
            width: box.width * scale, height: box.height * scale)
    }

    public func toImage(_ point: CGPoint) -> CGPoint {
        let origin = imageRect.origin
        return CGPoint(x: (point.x - origin.x) / scale, y: (point.y - origin.y) / scale)
    }

    /// The focus that brings `box` into the middle, or nil when the view can stay: it is not zoomed, or already
    /// shows the whole box.
    public func focus(revealing box: Box) -> CropFocus? {
        if !zoom.isZoomed || CGRect(origin: .zero, size: viewSize).contains(toView(box)) { return nil }
        return with(CropFocus(
            zoom: zoom.zoom, centerX: box.centerX / Double(imageWidth), centerY: box.centerY / Double(imageHeight))
        ).focus
    }
}
