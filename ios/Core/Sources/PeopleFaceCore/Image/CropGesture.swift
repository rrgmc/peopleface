import CoreGraphics

/// Tells what the fingers on the crop canvas do, from the first one down until the last one up.
///
/// One finger taps a face, drags the square or one of its corners, or moves the zoomed picture when it starts
/// outside the square. Two fingers zoom and move the picture; then the gesture does nothing else until all fingers
/// are up, so that lifting one of them does not drag the square.
public struct CropGesture<Finger: Hashable> {
    public enum Step: Hashable, Sendable {
        /// Move the square by this many pixels of the picture.
        case move(dx: Double, dy: Double)
        /// Resize the square, so that a corner is at this pixel of the picture.
        case resize(x: Double, y: Double)
        case look(CropFocus)
    }

    private enum Mode { case waiting, move, resize, pan, zoom }

    /// How close to a corner, in points to each side, a drag resizes the square.
    static var cornerReach: Double { 32 }
    /// How far a finger moves before it is a drag and not a tap.
    static var slop: Double { 8 }

    private var mode = Mode.waiting
    private var start: CGPoint?
    private var fingers: [Finger: CGPoint] = [:]

    public init() {}

    /// Whether this is more than a tap.
    public var isDrag: Bool { mode != .waiting }

    /// Call this when a finger goes down, moves, or goes up while others stay down. `fingers` are the positions of
    /// all that are down, in the view.
    public mutating func update(_ fingers: [Finger: CGPoint], in viewport: CropViewport, crop: Box?) -> Step? {
        let previous = self.fingers
        self.fingers = fingers
        if start == nil { start = fingers.values.first }

        if fingers.count > 1 { mode = .zoom }
        if mode == .zoom {
            return fingers.count > 1 ? Self.zoomStep(from: previous, to: fingers, in: viewport) : nil
        }

        guard let (finger, point) = fingers.first, let before = previous[finger], let start else { return nil }
        if mode == .waiting, hypot(point.x - start.x, point.y - start.y) > Self.slop {
            mode = Self.mode(from: start, in: viewport, crop: crop)
        }
        let dx = point.x - before.x, dy = point.y - before.y
        switch mode {
        case .waiting, .zoom:
            return nil
        case .move:
            return .move(dx: dx / viewport.scale, dy: dy / viewport.scale)
        case .resize:
            let target = viewport.toImage(point)
            return .resize(x: target.x, y: target.y)
        case .pan:
            let zoom = viewport.zoom.panned(
                dx: dx, dy: dy, viewWidth: viewport.viewSize.width, viewHeight: viewport.viewSize.height)
            return .look(viewport.with(zoom).focus)
        }
    }

    /// The pixel of the picture that was tapped, or nil if this was a drag. Call this when the last finger is up.
    public func tap(in viewport: CropViewport) -> CGPoint? {
        isDrag ? nil : start.map(viewport.toImage)
    }

    private static func mode(from start: CGPoint, in viewport: CropViewport, crop: Box?) -> Mode {
        guard let square = crop.map(viewport.toView) else { return .pan }
        let isNearCorner = [square.minX, square.maxX].contains { abs($0 - start.x) < cornerReach }
            && [square.minY, square.maxY].contains { abs($0 - start.y) < cornerReach }
        if isNearCorner { return .resize }
        // Without zoom there is nothing to pan, so a drag from anywhere moves the square.
        return square.contains(start) || !viewport.zoom.isZoomed ? .move : .pan
    }

    /// Only fingers that were already down count, so the picture does not jump when one is added or lifted.
    private static func zoomStep(
        from previous: [Finger: CGPoint], to fingers: [Finger: CGPoint], in viewport: CropViewport
    ) -> Step? {
        let common = fingers.keys.filter { previous[$0] != nil }
        if common.isEmpty { return nil }
        let (oldCenter, oldSpread) = spread(common.map { previous[$0]! })
        let (center, spread) = spread(common.map { fingers[$0]! })
        let zoom = viewport.zoom.transformed(
            centroidX: center.x, centroidY: center.y,
            zoomChange: oldSpread > 0 && spread > 0 ? spread / oldSpread : 1,
            dx: center.x - oldCenter.x, dy: center.y - oldCenter.y,
            viewWidth: viewport.viewSize.width, viewHeight: viewport.viewSize.height)
        return .look(viewport.with(zoom).focus)
    }

    /// The point between the fingers, and their average distance to it.
    private static func spread(_ points: [CGPoint]) -> (center: CGPoint, distance: Double) {
        let count = Double(points.count)
        let center = CGPoint(x: points.map(\.x).reduce(0, +) / count, y: points.map(\.y).reduce(0, +) / count)
        return (center, points.map { hypot($0.x - center.x, $0.y - center.y) }.reduce(0, +) / count)
    }
}

extension CropGesture: Sendable where Finger: Sendable {}
