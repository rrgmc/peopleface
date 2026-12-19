import SwiftUI

/// Size of the people's pictures in the list of families of a group, the same for every group. It is kept in the
/// settings of the app, not in the database. The raw values are those of Android.
enum FaceSize: String, CaseIterable, Identifiable {
    case small = "SMALL"
    case normal = "NORMAL"
    case large = "LARGE"

    static let key = "group_face_size"

    var id: Self { self }

    var label: LocalizedStringKey {
        switch self {
        case .small: "Small"
        case .normal: "Normal"
        case .large: "Large"
        }
    }

    var avatar: CGFloat {
        switch self {
        case .small: 48
        case .normal: 64
        case .large: 88
        }
    }

    /// Leaves room for the name too.
    var width: CGFloat {
        switch self {
        case .small: 60
        case .normal: 72
        case .large: 96
        }
    }
}
