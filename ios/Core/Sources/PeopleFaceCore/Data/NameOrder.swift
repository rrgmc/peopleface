import Foundation

extension Sequence {
    /// Sorts by a name the way people expect in the phone's language. Case and accents are ignored first
    /// ("Ângela" goes next to "Andreia", not after "Wilson"), and accents only break ties. Equal names keep
    /// their order. SQLite's `NOCASE` only knows A to Z, which is why this is done here.
    func sortedByName(locale: Locale = .current, _ name: (Element) -> String) -> [Element] {
        // With a locale, this comparison uses the sorting rules of the language, not character codes.
        sorted { a, b in
            name(a).compare(name(b), options: .caseInsensitive, locale: locale) == .orderedAscending
        }
    }
}
