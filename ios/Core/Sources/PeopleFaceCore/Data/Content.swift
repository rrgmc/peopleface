import GRDB

// What the screens show, each read in one go so that its parts always fit together.

/// A group with its families, people and tags.
public struct GroupContent: Equatable, Sendable {
    public let group: GroupRecord
    /// The people of one-person families, sorted by name. They are shown together.
    public let individuals: [PersonRow]
    /// All other families, in their chosen order.
    public let families: [FamilyContent]

    static func fetch(_ db: Database, id: Int64) throws -> GroupContent? {
        guard let group = try Queries.group(db, id: id) else { return nil }
        let tags = try Dictionary(uniqueKeysWithValues: Queries.tags(db, groupId: id).map { ($0.id, $0) })
        let members = try Dictionary(grouping: Queries.personRows(db, groupId: id), by: \.person.familyId)
        let all = try Queries.families(db, groupId: id).map { family in
            FamilyContent(family: family, tag: family.tagId.flatMap { tags[$0] }, members: members[family.id] ?? [])
        }
        return GroupContent(
            group: group,
            individuals: all.filter(\.isIndividual).flatMap(\.members).sortedByName { $0.person.name },
            families: all.filter { !$0.isIndividual })
    }
}

/// A family with its people and tag.
public struct FamilyContent: Identifiable, Equatable, Sendable {
    public let family: FamilyRecord
    public let tag: TagRecord?
    /// Adults first, then children in their chosen order.
    public let members: [PersonRow]

    public var id: Int64 { family.id }
    var isIndividual: Bool { members.count == 1 }

    /// The name of the family. Without one, the names of its members, leaving out placeholders such as "Dad".
    /// It is `nil` when there are none of these either.
    public var title: String? {
        if !family.name.isBlank { return family.name }
        let names = members.filter { !$0.person.isPlaceholder }.map(\.person.name)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    static func fetch(_ db: Database, id: Int64) throws -> FamilyContent? {
        guard let family = try Queries.family(db, id: id) else { return nil }
        return FamilyContent(
            family: family,
            tag: try Queries.tags(db, groupId: family.groupId).first { $0.id == family.tagId },
            members: try Queries.personRows(db, familyId: id))
    }
}

/// A person with the thumbnails of all their photos.
public struct PersonContent: Equatable, Sendable {
    public let row: PersonRow
    /// Oldest first.
    public let photos: [PhotoThumb]

    static func fetch(_ db: Database, id: Int64) throws -> PersonContent? {
        guard let row = try Queries.personRow(db, id: id) else { return nil }
        return PersonContent(row: row, photos: try Queries.photoThumbs(db, personId: id))
    }
}

extension String {
    /// Whether there is nothing to read in it.
    public var isBlank: Bool { allSatisfy(\.isWhitespace) }

    /// The text without blanks at its start and end.
    var trimmed: String {
        guard let first = firstIndex(where: { !$0.isWhitespace }), let last = lastIndex(where: { !$0.isWhitespace })
        else { return "" }
        return String(self[first...last])
    }

    /// The start of the text, no longer than `count` UTF-16 units. No character is cut in half.
    func prefix(utf16Count count: Int) -> String {
        var units = 0
        return String(prefix {
            units += $0.utf16.count
            return units <= count
        })
    }
}
