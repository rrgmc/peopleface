import Foundation
import GRDB
import Testing
@testable import PeopleFaceCore

struct QueriesTests {
    private let folder: TemporaryFolder
    private let database: AppDatabase

    init() async throws {
        folder = try TemporaryFolder()
        database = try await AppDatabase.open(at: folder.copyOfSample(6))
    }

    @Test func personRowsHaveFamilyGroupAndTag() async throws {
        try await database.queue.read { db in
            let group = try #require(try Queries.groups(db).first)
            let rows = try Queries.personRows(db, groupId: group.id)
            #expect(rows.count == 7)
            let bia = try #require(rows.first { $0.person.name == "Bia" })
            #expect(bia.familyName == "Silva")
            #expect(bia.groupName == "Colégio Aurora")
            #expect(bia.groupId == group.id)
            #expect(bia.tagName == "Bus")
            #expect(bia.tagColor == -14_776_091)
            #expect(try bia.thumb == Shared.picture("1-thumb"))
            #expect(try Queries.personRow(db, id: bia.id) == bia)
            #expect(try Queries.person(db, id: bia.id) == bia.person)
            #expect(try Queries.personRow(db, id: 999) == nil)

            let joao = try #require(rows.first { $0.person.name == "João" })
            #expect(joao.tagName == nil && joao.tagColor == nil && joao.thumb == nil)
        }
    }

    @Test func allPeopleAreSortedByName() async throws {
        let names = try await database.queue.read { try Queries.allPersonRows($0).map(\.person.name) }
        #expect(names == ["Ângela", "Bia", "Caio", "Dad", "João", "José", "Márcia", "Wilson"])
    }

    @Test func peopleWithPhotosLeaveOutPlaceholders() async throws {
        try await database.queue.write { db in
            let groups = try Queries.groups(db)
            #expect(
                try Set(Queries.personRowsWithPhotos(db, groupId: nil).map(\.person.name))
                    == ["Ângela", "Bia", "José", "Márcia", "Wilson"])
            #expect(try Queries.personRowsWithPhotos(db, groupId: groups[1].id).map(\.person.name) == ["Wilson"])
            try db.execute(sql: "UPDATE persons SET is_placeholder = 1 WHERE name = 'Wilson'")
            #expect(try Queries.personRowsWithPhotos(db, groupId: groups[1].id).isEmpty)
        }
    }

    @Test func photosOfAPerson() async throws {
        try await database.queue.read { db in
            let bia = try #require(try Queries.allPersonRows(db).first { $0.person.name == "Bia" })
            let thumbs = try Queries.photoThumbs(db, personId: bia.id)
            #expect(try thumbs.map(\.thumb) == [Shared.picture("0-thumb"), Shared.picture("1-thumb")])
            #expect(try Queries.firstPhotoId(db, personId: bia.id) == thumbs[0].id)
            #expect(try Queries.personId(db, ofPhoto: thumbs[1].id) == bia.id)
            let random = try #require(try Queries.randomImage(db, personId: bia.id))
            #expect(try [Shared.picture("0"), Shared.picture("1")].contains(random))
        }
    }

    @Test func singleRowsAndPositions() async throws {
        try await database.queue.read { db in
            let group = try #require(try Queries.groups(db).first?.group)
            #expect(try Queries.group(db, id: group.id) == group)
            let families = try Queries.families(db, groupId: group.id)
            #expect(try Queries.family(db, id: families[0].id) == families[0])
            #expect(try Queries.maxFamilySortOrder(db, groupId: group.id) == 3)
            #expect(try Queries.maxPersonSortOrder(db, familyId: families[0].id) == 4)
            #expect(try Queries.maxFamilySortOrder(db, groupId: 999) == 0)
            #expect(try Queries.maxPersonSortOrder(db, familyId: 999) == 0)
        }
    }

    @Test func groupsAreObserved() async throws {
        var groups = database.groups().makeAsyncIterator()
        #expect(try await groups.next()?.map(\.group.name) == ["Colégio Aurora", "Tennis club"])
        try await database.queue.write { db in
            try db.execute(
                sql: "INSERT INTO origin_groups (name, notes, created_at) VALUES ('Álamo', '', 0)")
        }
        let changed = try #require(try await groups.next())
        #expect(changed.map(\.group.name) == ["Álamo", "Colégio Aurora", "Tennis club"])
        #expect(changed.map(\.familyCount) == [0, 3, 1])
        #expect(changed.map(\.personCount) == [0, 7, 1])
    }
}
