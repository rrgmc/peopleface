/// The user's zoom on top of the picture fitted to the view: screen = `zoom` * fitted + (`panX`, `panY`).
public struct ViewZoom: Hashable, Sendable {
    public static let minZoom = 1.0
    public static let maxZoom = 8.0

    public var zoom: Double
    public var panX: Double
    public var panY: Double

    public init(zoom: Double = 1, panX: Double = 0, panY: Double = 0) {
        self.zoom = zoom
        self.panX = panX
        self.panY = panY
    }

    public var isZoomed: Bool { zoom > 1.01 }

    /// Applies one step of a pinch: zooms by `zoomChange` around the point between the fingers and moves by
    /// (`dx`, `dy`). `zoomChange` is relative to the step before, not to the start of the gesture.
    public func transformed(
        centroidX: Double, centroidY: Double, zoomChange: Double, dx: Double, dy: Double,
        viewWidth: Double, viewHeight: Double
    ) -> ViewZoom {
        let newZoom = (zoom * zoomChange).clamped(Self.minZoom, Self.maxZoom)
        let change = newZoom / zoom
        return ViewZoom(
            zoom: newZoom,
            panX: centroidX - (centroidX - panX) * change + dx,
            panY: centroidY - (centroidY - panY) * change + dy
        ).clamped(viewWidth: viewWidth, viewHeight: viewHeight)
    }

    public func panned(dx: Double, dy: Double, viewWidth: Double, viewHeight: Double) -> ViewZoom {
        ViewZoom(zoom: zoom, panX: panX + dx, panY: panY + dy).clamped(viewWidth: viewWidth, viewHeight: viewHeight)
    }

    /// Leaves no gap between the zoomed content and the edges of the view.
    public func clamped(viewWidth: Double, viewHeight: Double) -> ViewZoom {
        ViewZoom(
            zoom: zoom, panX: panX.clamped(viewWidth * (1 - zoom), 0), panY: panY.clamped(viewHeight * (1 - zoom), 0))
    }
}
