import PeopleFaceCore
import SwiftUI

/// The name of a person. Placeholder names such as "Dad" are in italics and a softer color, so they do not read
/// as real names.
struct PersonName: View {
    let person: PersonRecord

    var body: some View {
        if person.isPlaceholder {
            Text(person.name)
                .italic()
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text(verbatim: "\(person.name), \(String(localized: "Placeholder name"))"))
        } else {
            Text(person.name)
        }
    }
}

extension Role {
    var label: String {
        switch self {
        case .adult: String(localized: "Adult")
        case .child: String(localized: "Child")
        }
    }
}

extension FamilyContent {
    /// The title, also for a family without one.
    var displayTitle: String { title ?? String(localized: "Unnamed family") }
}

/// The parts that are not blank, as "Adult · Silva".
func joined(_ parts: String...) -> String {
    parts.filter { !$0.isBlank }.joined(separator: " · ")
}

/// Such as "3 families · 7 people".
func groupCounts(families: Int, people: Int) -> String {
    joined(String(localized: "\(families) families"), String(localized: "\(people) people"))
}
