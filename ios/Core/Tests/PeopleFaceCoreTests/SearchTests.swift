import Foundation
import GRDB
import Testing
@testable import PeopleFaceCore

struct SearchTests {
    private let folder: TemporaryFolder
    private let database: AppDatabase

    init() async throws {
        folder = try TemporaryFolder()
        database = try await AppDatabase.open(at: folder.file("test.db"))
    }

    private func addGroup(_ name: String) async throws -> Int64 {
        try await database.queue.write { try Inserts.group($0, name: name, notes: "") }
    }

    @discardableResult
    private func addFamily(
        _ groupId: Int64, _ name: String = "", tagId: Int64? = nil, adults: [String] = [], children: [String] = [],
        placeholders: [String] = [], notes: String = ""
    ) async throws -> Int64 {
        try await database.queue.write { db in
            let id = try Inserts.family(
                db, groupId: groupId, name: name, notes: "family notes", tagId: tagId, sortOrder: 1)
            let people = placeholders.map { ($0, Role.adult, true) } + adults.map { ($0, .adult, false) }
                + children.map { ($0, .child, false) }
            for (position, (name, role, isPlaceholder)) in people.enumerated() {
                _ = try Inserts.person(
                    db, familyId: id, name: name, role: role, notes: notes, isPlaceholder: isPlaceholder,
                    sortOrder: position + 1)
            }
            return id
        }
    }

    private func search() async throws -> PeopleSearch {
        try await database.queue.read { PeopleSearch(try Queries.allPersonRows($0)) }
    }

    private func names(_ query: String) async throws -> [String] {
        try await search().matching(query).map(\.row.person.name)
    }

    @Test func ignoresAccentsAndCase() async throws {
        try await addFamily(addGroup("Clube Aurora"), "Conceição", adults: ["José"], notes: "Joga futebol")
        for query in ["jose", "JOSÉ", "Jose\u{301}", "conceicao aurora", "FUTEBOL", " jo \n  clube "] {
            #expect(try await names(query) == ["José"], "\(query)")
        }
        for query in ["maria", "jose maria", "jose-futebol", "joseconceicao"] {
            #expect(try await names(query) == [], "\(query)")
        }
    }

    @Test func blankQueryFindsNobody() async throws {
        try await addFamily(addGroup("G"), adults: ["Ana"])
        for query in ["", "  ", "\n", "\u{301}"] { #expect(try await names(query) == []) }
        #expect(try await search().people.count == 1)
    }

    @Test func findsPartsOfCharacters() async throws {
        try await addFamily(addGroup("G"), adults: ["한별"], notes: "👨‍👩‍👧")
        #expect(try await names("하") == ["한별"])
        #expect(try await names("👩") == ["한별"])
    }

    @Test func familyLabelsTellApartSameNames() async throws {
        let group = try await addGroup("School")
        let first = try await addFamily(group, adults: ["Roberto", "Teresa"], children: ["Valentina", "Helena"])
        let second = try await addFamily(group, "Silva", children: ["Valentina", "Leo"])
        let third = try await addFamily(group, children: ["Ana"])
        let people = try await search().people
        func label(_ family: Int64, _ name: String) -> String? {
            people.first { $0.row.person.familyId == family && $0.row.person.name == name }?.familyLabel
        }
        #expect(label(first, "Valentina") == "Roberto & Teresa")
        #expect(label(first, "Roberto") == "Teresa") // never their own name
        #expect(label(second, "Valentina") == "Silva · Leo")
        #expect(label(third, "Ana") == "")
        // Searching a parent's name finds the child.
        let found = try await search().matching("vale rob")
        #expect(found.map(\.row.person.familyId) == [first])
    }

    @Test func placeholderNamesAreLeftOut() async throws {
        try await addFamily(addGroup("School"), adults: ["Teresa"], children: ["Bento"], placeholders: ["Pai"])
        #expect(try await search().people.map(\.familyLabel) == ["Teresa", "Teresa", "Bento"])
        #expect(try await names("pai") == [])
        // The placeholder can still be found through the family.
        #expect(try await names("teresa") == ["Bento", "Pai", "Teresa"])

        try await database.queue.write {
            try $0.execute(sql: "UPDATE persons SET name = 'Roberto', is_placeholder = 0 WHERE name = 'Pai'")
        }
        #expect(try await names("roberto") == ["Bento", "Roberto", "Teresa"])
    }

    @Test func findsTagsButNotFamilyNotes() async throws {
        let group = try await addGroup("School")
        let tag = try await database.queue.write { try Inserts.tag($0, groupId: group, name: "Ônibus", color: -1) }
        try await addFamily(group, tagId: tag, children: ["Ana"])
        try await addFamily(group, children: ["Bia"])
        #expect(try await names("onibus") == ["Ana"])
        // The notes of a family are not searched on Android either.
        #expect(try await names("family") == [])
    }

    @Test func resultsAreSortedByNameOverAllGroups() async throws {
        try await addFamily(addGroup("Club B"), adults: ["Wilson", "bruno"])
        try await addFamily(addGroup("Club A"), adults: ["Ângela", "Zé"])
        #expect(try await names("club") == ["Ângela", "bruno", "Wilson", "Zé"])
    }

    @Test func resultsFollowChanges() async throws {
        let group = try await addGroup("Club")
        try await addFamily(group, adults: ["Ana"])
        var values = database.peopleSearch().makeAsyncIterator()
        #expect(try await values.next()?.matching("club").map(\.row.person.name) == ["Ana"])
        try await database.queue.write { try $0.execute(sql: "UPDATE persons SET name = 'Bia'") }
        #expect(try await values.next()?.matching("club").map(\.row.person.name) == ["Bia"])
        try await database.queue.write { try $0.execute(sql: "DELETE FROM origin_groups") }
        #expect(try await values.next()?.people.isEmpty == true)
    }

    @Test func peopleOfOneGroupOrFamily() async throws {
        let club = try await addGroup("Club")
        let silva = try await addFamily(club, "Silva", adults: ["Rui"], children: ["Ana"])
        try await addFamily(club, "Costa", adults: ["Eva"])
        try await addFamily(addGroup("School"), "Lima", adults: ["Bia"])

        var group = database.people(groupId: club).makeAsyncIterator()
        let people = try #require(try await group.next())
        #expect(people.people.map(\.row.person.name) == ["Ana", "Eva", "Rui"])
        #expect(people.matching("silva").map(\.familyLabel) == ["Silva · Rui", "Silva · Ana"])

        var family = database.people(familyId: silva).makeAsyncIterator()
        #expect(try await family.next()?.people.map(\.row.person.name) == ["Rui", "Ana"])
    }
}
