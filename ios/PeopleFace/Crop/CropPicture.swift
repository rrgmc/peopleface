import PeopleFaceCore
import SwiftUI
import UIKit

/// Connects `CropPictureView` to the crop session and to the zoom.
struct CropPicture: UIViewRepresentable {
    let content: CropPictureView.Content
    let session: CropSession
    let texts: CropCanvasTexts
    @Binding var focus: CropFocus

    func makeUIView(context: Context) -> CropPictureView {
        CropPictureView(texts: texts)
    }

    func updateUIView(_ view: CropPictureView, context: Context) {
        view.onTap = { session.selectFace(atX: $0.x, y: $0.y) }
        view.onStep = { step in
            switch step {
            case .move(let dx, let dy): session.moveCrop(dx: dx, dy: dy)
            case .resize(let x, let y): session.resizeCrop(toX: x, y: y)
            case .look(let focus): self.focus = focus
            }
        }
        view.onSelect = { session.selectFace($0) }
        view.onScale = { session.scaleCrop(by: $0) }
        view.content = content
    }
}

/// Shows the picture, the faces and the square, and handles all gestures on them.
///
/// This is UIKit because SwiftUI gestures do not tell how many fingers are down. Everything is a plain layer, so a
/// gesture only moves layers and draws nothing again. Lines and handles are outside the zoom and keep their size.
final class CropPictureView: UIView {
    struct Content {
        var image: CGImage
        var faces: [Box]
        var selectedFace: Int?
        var doneFaces: Set<Int>
        var crop: Box?
        var viewport: CropViewport
    }

    var content: Content? {
        didSet {
            if content?.image !== oldValue?.image { imageLayer.contents = content?.image }
            update()
        }
    }
    var onTap: (CGPoint) -> Void = { _ in }
    var onStep: (CropGesture<ObjectIdentifier>.Step) -> Void = { _ in }
    var onSelect: (Int) -> Void = { _ in }
    var onScale: (Double) -> Void = { _ in }

    private static let lineWidth = 2.0
    private static let handleRadius = 7.0
    private static let faceColor = UIColor(red: 1, green: 0.835, blue: 0.31, alpha: 1)
    private static let doneColor = UIColor(red: 0.4, green: 0.733, blue: 0.416, alpha: 1)

    private let texts: CropCanvasTexts
    private let imageLayer = CALayer()
    /// The four sides around the square. Light, so the photo does not look dark.
    private let shades = (0..<4).map { _ in CALayer() }
    private var faceLayers: [CALayer] = []
    private let cropLayer = CALayer()
    private let handles = (0..<4).map { _ in CALayer() }

    private var faceElements: [CanvasElement] = []
    private lazy var squareElement = makeSquareElement()

    init(texts: CropCanvasTexts) {
        self.texts = texts
        super.init(frame: .zero)
        clipsToBounds = true
        isMultipleTouchEnabled = true

        layer.addSublayer(imageLayer)
        for shade in shades {
            shade.backgroundColor = UIColor.black.withAlphaComponent(0.3).cgColor
            shade.zPosition = 2
            layer.addSublayer(shade)
        }
        cropLayer.borderColor = UIColor.white.cgColor
        cropLayer.borderWidth = Self.lineWidth
        cropLayer.zPosition = 3
        layer.addSublayer(cropLayer)
        for handle in handles {
            handle.backgroundColor = UIColor.white.cgColor
            handle.cornerRadius = Self.handleRadius
            handle.zPosition = 3
            layer.addSublayer(handle)
        }
        addGestureRecognizer(CropGestureRecognizer(view: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Layers

    private func update() {
        guard let content else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let viewport = content.viewport
        let imageRect = viewport.imageRect
        imageLayer.frame = imageRect

        while faceLayers.count < content.faces.count {
            let face = CALayer()
            face.borderWidth = Self.lineWidth
            face.zPosition = 1
            layer.addSublayer(face)
            faceLayers.append(face)
        }
        for (index, face) in faceLayers.enumerated() {
            // The square stands for the selected face.
            face.isHidden = !content.faces.indices.contains(index) || index == content.selectedFace
            if face.isHidden { continue }
            face.frame = outline(viewport.toView(content.faces[index]))
            face.borderColor = (content.doneFaces.contains(index) ? Self.doneColor : Self.faceColor).cgColor
        }

        for layer in shades + handles + [cropLayer] { layer.isHidden = content.crop == nil }
        if let crop = content.crop { place(square: viewport.toView(crop), over: imageRect) }
        CATransaction.commit()
        updateAccessibility(content)
    }

    private func place(square: CGRect, over image: CGRect) {
        let square = onPixels(square), image = onPixels(image)
        cropLayer.frame = outline(square)
        shades[0].frame = CGRect(x: image.minX, y: image.minY, width: image.width, height: square.minY - image.minY)
        shades[1].frame = CGRect(x: image.minX, y: square.maxY, width: image.width, height: image.maxY - square.maxY)
        shades[2].frame = CGRect(x: image.minX, y: square.minY, width: square.minX - image.minX, height: square.height)
        shades[3].frame = CGRect(x: square.maxX, y: square.minY, width: image.maxX - square.maxX, height: square.height)
        let corners = [square.minX, square.maxX].flatMap { x in [square.minY, square.maxY].map { CGPoint(x: x, y: $0) } }
        for (handle, corner) in zip(handles, corners) {
            handle.frame = CGRect(origin: corner, size: .zero).insetBy(dx: -Self.handleRadius, dy: -Self.handleRadius)
        }
    }

    /// The frame of a border with its middle on the sides of `rect`.
    private func outline(_ rect: CGRect) -> CGRect {
        onPixels(rect).insetBy(dx: -Self.lineWidth / 2, dy: -Self.lineWidth / 2)
    }

    /// Between two pixels, a line would be blurred and the shades would show a gap.
    private func onPixels(_ rect: CGRect) -> CGRect {
        let scale = max(traitCollection.displayScale, 1)
        func round(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        let origin = CGPoint(x: round(rect.minX), y: round(rect.minY))
        return CGRect(
            x: origin.x, y: origin.y, width: round(rect.maxX) - origin.x, height: round(rect.maxY) - origin.y)
    }

    // MARK: Gestures

    fileprivate func handle(_ step: CropGesture<ObjectIdentifier>.Step) {
        // The next step may come before SwiftUI sets the new content, and must start from here.
        if case .look(let focus) = step, let viewport = content?.viewport.with(focus) { content?.viewport = viewport }
        onStep(step)
    }

    // MARK: VoiceOver

    private func updateAccessibility(_ content: Content) {
        while faceElements.count < content.faces.count {
            let element = CanvasElement(accessibilityContainer: self)
            let index = faceElements.count
            element.onActivate = { [weak self] in self?.onSelect(index) }
            faceElements.append(element)
        }
        faceElements.removeLast(faceElements.count - content.faces.count)
        for (index, element) in faceElements.enumerated() {
            element.accessibilityLabel = String(localized: texts.face(index + 1, content.faces.count))
            element.accessibilityValue = content.doneFaces.contains(index) ? String(localized: texts.saved) : nil
            element.accessibilityTraits = index == content.selectedFace ? [.button, .selected] : .button
            element.accessibilityFrameInContainerSpace = content.viewport.toView(content.faces[index])
        }
        if let crop = content.crop {
            let viewport = content.viewport
            let part = crop.width / Double(min(viewport.imageWidth, viewport.imageHeight))
            squareElement.accessibilityValue = part.formatted(.percent.precision(.fractionLength(0)))
            squareElement.accessibilityFrameInContainerSpace = viewport.toView(crop)
        }
        let elements = faceElements + (content.crop == nil ? [] : [squareElement])
        if (accessibilityElements as? [CanvasElement]) != elements { accessibilityElements = elements }
    }

    private func makeSquareElement() -> CanvasElement {
        let element = CanvasElement(accessibilityContainer: self)
        element.accessibilityLabel = String(localized: texts.square)
        element.accessibilityTraits = .adjustable
        element.onAdjust = { [weak self] isLarger in self?.onScale(isLarger ? 1.1 : 1 / 1.1) }
        let moves: [(LocalizedStringResource, Double, Double)] = [
            (texts.moveLeft, -1, 0), (texts.moveRight, 1, 0), (texts.moveUp, 0, -1), (texts.moveDown, 0, 1),
        ]
        element.accessibilityCustomActions = moves.map { name, x, y in
            UIAccessibilityCustomAction(name: String(localized: name)) { [weak self] _ in
                guard let self, let size = content?.crop?.width else { return false }
                onStep(.move(dx: x * size / 10, dy: y * size / 10))
                return true
            }
        }
        return element
    }
}

/// A face or the square, for VoiceOver.
private final class CanvasElement: UIAccessibilityElement {
    var onActivate: (() -> Void)?
    var onAdjust: ((_ isLarger: Bool) -> Void)?

    override func accessibilityActivate() -> Bool {
        onActivate?()
        return onActivate != nil
    }

    override func accessibilityIncrement() { onAdjust?(true) }
    override func accessibilityDecrement() { onAdjust?(false) }
}

/// Follows all fingers on the view, and lets `CropGesture` decide what they do. One recognizer does it all: several
/// would each see only a part, such as a drag that becomes a zoom when the second finger comes down.
private final class CropGestureRecognizer: UIGestureRecognizer {
    private weak var picture: CropPictureView?
    private var gesture = CropGesture<ObjectIdentifier>()
    private var fingers: Set<UITouch> = []

    init(view: CropPictureView) {
        picture = view
        super.init(target: nil, action: nil)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        fingers.formUnion(touches)
        follow()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        follow()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        fingers.subtract(touches)
        if !fingers.isEmpty { return follow() }
        if let picture, let content = picture.content, let point = gesture.tap(in: content.viewport) {
            picture.onTap(point)
        }
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        fingers.subtract(touches)
        if fingers.isEmpty { state = gesture.isDrag ? .cancelled : .failed }
    }

    override func reset() {
        super.reset()
        gesture = CropGesture()
        fingers = []
    }

    private func follow() {
        guard let picture, let content = picture.content else { return }
        let positions = fingers.map { (ObjectIdentifier($0), $0.location(in: picture)) }
        let step = gesture.update(
            Dictionary(uniqueKeysWithValues: positions), in: content.viewport, crop: content.crop)
        // From here on, other recognizers such as swipe back are out.
        if gesture.isDrag { state = state == .possible ? .began : .changed }
        if let step { picture.handle(step) }
    }
}
