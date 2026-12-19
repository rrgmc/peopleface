import PeopleFaceCore
import SwiftUI

/// The round picture of a person, or a figure if there is none. The name is always near it, so VoiceOver skips it.
struct Avatar: View {
    let thumb: Data?
    let role: Role
    let size: CGFloat

    var body: some View {
        Group {
            if let thumb, let image = UIImage(data: thumb) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                PersonFigure(role: role, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}

/// Stands for a picture. A child is smaller than an adult, on the same baseline.
private struct PersonFigure: View {
    let role: Role
    let size: CGFloat

    var body: some View {
        let full = size * 0.6
        Image(systemName: "person.fill")
            .resizable()
            .scaledToFit()
            .frame(height: role == .child ? full * 0.7 : full)
            .frame(width: full, height: full, alignment: .bottom)
            .foregroundStyle(.secondary)
            .frame(width: size, height: size)
            .background(Color(.systemGray5))
    }
}
