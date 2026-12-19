import Foundation
import GRDB
import Testing
@testable import PeopleFaceCore

struct ContentTests {
    private let folder: TemporaryFolder
    private let database: AppDatabase
    private let groupId: Int64

    init() async throws {
        folder = try TemporaryFolder()
        database = try await AppDatabase.open(at: folder.copyOfSample(6))
        groupId = try await database.queue.read { try #require(try Queries.groups($0).first).id }
    }

    private func group() throws -> GroupContent {
        try #require(try database.queue.read { try GroupContent.fetch($0, id: groupId) })
    }

    @Test func groupHasFamiliesInOrderWithPeopleAndTags() throws {
        let group = try group()
        #expect(group.group.name == "Colégio Aurora")
        let expected = try Shared.expectedGroups(version: 6)[0]
        let families = expected.families.filter { $0.people.count != 1 }
        #expect(group.families.map(\.family.name) == families.map(\.name))
        #expect(group.families.map { $0.members.map(\.person.name) } == families.map { $0.people.map(\.name) })
        #expect(group.families.map { $0.tag?.name } == families.map { $0.tag.map { expected.tags[$0].name } })
    }

    @Test func onePersonFamiliesAreIndividualsSortedByName() async throws {
        let before = try group()
        try await database.queue.write { db in
            for (position, name) in ["Wilson", "Ângela", "bruno"].enumerated() {
                let family = try Inserts.family(
                    db, groupId: groupId, name: "", notes: "", tagId: nil, sortOrder: 90 - position)
                _ = try Inserts.person(
                    db, familyId: family, name: name, role: .adult, notes: "", isPlaceholder: false, sortOrder: 1)
            }
            // A family without people is not an individual.
            _ = try Inserts.family(db, groupId: groupId, name: "Empty", notes: "", tagId: nil, sortOrder: 99)
        }
        let after = try group()
        let added = after.individuals.filter { row in !before.individuals.contains(row) }
        #expect(added.map(\.person.name) == ["Ângela", "bruno", "Wilson"])
        #expect(after.individuals == after.individuals.sortedByName { $0.person.name })
        #expect(after.families.map(\.family.name) == before.families.map(\.family.name) + ["Empty"])
    }

    @Test func familyWithoutNameIsNamedAfterItsPeople() async throws {
        let id = try await database.queue.write { db in
            let id = try Inserts.family(db, groupId: groupId, name: " ", notes: "", tagId: nil, sortOrder: 9)
            _ = try Inserts.person(
                db, familyId: id, name: "Dad", role: .adult, notes: "", isPlaceholder: true, sortOrder: 1)
            return id
        }
        func title() async throws -> String? {
            try await database.queue.read { try #require(try FamilyContent.fetch($0, id: id)).title }
        }
        #expect(try await title() == nil)
        try await database.queue.write { db in
            for (name, role) in [("Caio", Role.child), ("Lia", .child), ("Rui", .adult)] {
                _ = try Inserts.person(
                    db, familyId: id, name: name, role: role, notes: "", isPlaceholder: false, sortOrder: 2)
            }
        }
        #expect(try await title() == "Rui, Caio, Lia")
        try await database.queue.write { db in
            try db.execute(sql: "UPDATE families SET name = 'Reis' WHERE id = ?", arguments: [id])
        }
        #expect(try await title() == "Reis")
    }

    @Test func screensSeeChangesAndDeletion() async throws {
        let bia = try #require(
            try await database.queue.read { try Queries.allPersonRows($0).first { $0.person.name == "Bia" } })
        var groups = database.group(groupId).makeAsyncIterator()
        var families = database.family(bia.person.familyId).makeAsyncIterator()
        var people = database.person(bia.id).makeAsyncIterator()
        #expect(try await groups.next()??.group.id == groupId)
        let family = try #require(try await families.next() ?? nil)
        #expect(family.title == "Silva" && family.tag?.name == "Bus" && family.members.contains(bia))
        let person = try #require(try await people.next() ?? nil)
        #expect(person.row == bia)
        #expect(try person.photos.map(\.thumb) == [Shared.picture("0-thumb"), Shared.picture("1-thumb")])
        #expect(try await database.photoImage(person.photos[0].id) == Shared.picture("0"))
        #expect(try await database.photoImage(999) == nil)

        try await database.queue.write { try $0.execute(sql: "DELETE FROM origin_groups") }
        #expect(try await groups.next() == .some(nil))
        #expect(try await families.next() == .some(nil))
        #expect(try await people.next() == .some(nil))
    }

    @Test func tagColors() {
        let blue = TagColor(-14_776_091) // 0xFF1E88E5
        #expect(blue.alpha == 1 && blue.red == 0x1E / 255.0 && blue.green == 0x88 / 255.0 && blue.blue == 0xE5 / 255.0)
        // Of the colors that Android offers, only yellow gets black text.
        let colors: [UInt32] = [
            0xFFE53935, 0xFFFB8C00, 0xFFFDD835, 0xFF43A047, 0xFF00897B, 0xFF1E88E5, 0xFF3949AB, 0xFF8E24AA,
            0xFFD81B60, 0xFF6D4C41, 0xFF757575, 0xFF212121,
        ]
        #expect(colors.filter { TagColor(Int32(bitPattern: $0)).needsDarkText } == [0xFFFDD835])
        #expect(TagColor(-1).needsDarkText)
    }
}
