import PeopleFaceCore
import SwiftUI

/// The picture of a crop session with the faces and the square, and buttons to go through the faces. It is empty
/// while there is no picture.
struct CropCanvas: View {
    let session: CropSession

    var body: some View {
        Group {
            if let picture = session.picture {
                ZoomedCanvas(session: session, picture: picture)
                    .id(session.photoIndex) // Another picture starts without zoom.
            } else {
                Color.clear
            }
        }
        // In landscape the sides are black too, but the picture stays in the safe area. The bars keep their color.
        .background(.black, ignoresSafeAreaEdges: .horizontal)
    }
}

private struct ZoomedCanvas: View {
    let session: CropSession
    let picture: SourcePicture

    @State private var focus = CropFocus.wholePicture

    var body: some View {
        GeometryReader { geometry in
            let viewport = CropViewport(
                viewSize: geometry.size, imageWidth: picture.width, imageHeight: picture.height, focus: focus)
            CropPicture(
                content: .init(
                    image: picture.cgImage, faces: session.faces, selectedFace: session.selectedFace,
                    doneFaces: session.doneFaces, crop: session.crop, viewport: viewport),
                session: session, focus: $focus)
                .onChange(of: session.selectedFace) {
                    // Keeps the view if the new face is already in it.
                    if let crop = session.crop, let focus = viewport.focus(revealing: crop) { self.focus = focus }
                }
        }
        .overlay(alignment: .topTrailing) {
            if focus.isZoomed {
                CanvasButton(text: "Reset zoom", systemImage: "arrow.down.right.and.arrow.up.left") {
                    focus = .wholePicture
                }
            }
        }
        .overlay(alignment: .bottom) {
            if session.faces.count > 1 { steps }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge) // Larger buttons would cover the picture.
    }

    private var steps: some View {
        HStack(spacing: 0) {
            CanvasButton(text: "Previous face", systemImage: "chevron.left") { session.previousFace() }
                .accessibilityValue(selectedFace)
            Text(verbatim: "\(session.selectedFace.map { "\($0 + 1)" } ?? "–")/\(session.faces.count)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.black.opacity(0.5), in: .capsule)
                .allowsHitTesting(false)
                .accessibilityHidden(true) // The buttons say it.
            CanvasButton(text: "Next face", systemImage: "chevron.right") { session.nextFace() }
                .accessibilityValue(selectedFace)
        }
        // The order of the faces in the picture is the same in every language.
        .environment(\.layoutDirection, .leftToRight)
    }

    private var selectedFace: Text {
        session.selectedFace.map { Text("Face \($0 + 1) of \(session.faces.count)") } ?? Text(verbatim: "")
    }
}

/// A round button on the picture.
private struct CanvasButton: View {
    let text: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(.black.opacity(0.5), in: .circle)
                .padding(8)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(text))
    }
}
