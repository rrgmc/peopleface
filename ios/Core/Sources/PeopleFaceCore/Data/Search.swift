import Foundation

/// People that can be searched by name, family, group, tag and notes.
public struct PeopleSearch: Equatable, Sendable {
    public struct Entry: Identifiable, Equatable, Sendable {
        public let row: PersonRow
        /// Tells the family apart from others, as "Silva · Rui & Teresa". See `PeopleSearch.familyLabels`.
        public let familyLabel: String
        /// All texts to search, normalized, one on each line.
        fileprivate let text: String

        public var id: Int64 { row.id }
    }

    /// Everybody, in the order they were given.
    public let people: [Entry]

    /// `rows` must have all the members of each family, because people are also found by the names of their family.
    public init(_ rows: [PersonRow]) {
        let labels = Self.familyLabels(rows)
        people = rows.map { row in
            let label = labels[row.id] ?? ""
            let texts = [
                // A placeholder such as "Dad" is not a real name.
                row.person.isPlaceholder ? "" : row.person.name,
                row.person.notes, row.familyName, row.groupName, row.tagName ?? "", label,
            ]
            return Entry(row: row, familyLabel: label, text: Self.normalize(texts.joined(separator: "\n")))
        }
    }

    /// The people for whom every word of `query` is part of one of their texts, ignoring case and accents. They keep
    /// the order of `people`. A blank query finds nobody.
    public func matching(_ query: String) -> [Entry] {
        let words = Self.normalize(query).split(whereSeparator: \.isWhitespace)
        if words.isEmpty { return [] }
        // UTF-8 is compared, as Swift would otherwise not find a part of a joined emoji or of a Korean syllable.
        return people.filter { entry in words.allSatisfy { entry.text.utf8.contains($0.utf8) } }
    }

    /// Lower case without accents, so that "jose" finds "José".
    static func normalize(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: text.decomposedStringWithCanonicalMapping.unicodeScalars.filter {
            $0.properties.generalCategory != .nonspacingMark
        })
        return String(scalars).lowercased()
    }

    /// For each person (by id), a short text that tells their family apart from others, for example for two
    /// children with the same name. It has the family name, if any, and the names of the adults, or of the other
    /// members when there are no adults. It never has the person's own name, nor placeholders such as "Dad", which
    /// would make every child match a search for "dad".
    public static func familyLabels(_ rows: [PersonRow]) -> [Int64: String] {
        let families = Dictionary(grouping: rows, by: \.person.familyId)
        return rows.reduce(into: [:]) { labels, row in
            let others = (families[row.person.familyId] ?? [])
                .filter { $0.id != row.id && !$0.person.isPlaceholder }
            let adults = others.filter { $0.person.role == .adult }
            let members = adults.isEmpty
                ? others.map(\.person.name).joined(separator: ", ")
                : adults.map(\.person.name).joined(separator: " & ")
            labels[row.id] = [row.familyName, members].filter { !$0.isBlank }.joined(separator: " · ")
        }
    }
}

extension AppDatabase {
    /// The people of all groups, sorted by name and ready to be searched, like `groups()`.
    public func peopleSearch() -> some AsyncSequence<PeopleSearch, any Error> & Sendable {
        observe { PeopleSearch(try Queries.allPersonRows($0)) }
    }

    /// The people of one group, sorted by name and ready to be searched, like `groups()`.
    public func people(groupId: Int64) -> some AsyncSequence<PeopleSearch, any Error> & Sendable {
        observe { PeopleSearch(try Queries.personRows($0, groupId: groupId).sortedByName { $0.person.name }) }
    }

    /// The people of one family in their chosen order, like `people(groupId:)`.
    public func people(familyId: Int64) -> some AsyncSequence<PeopleSearch, any Error> & Sendable {
        observe { PeopleSearch(try Queries.personRows($0, familyId: familyId)) }
    }
}
