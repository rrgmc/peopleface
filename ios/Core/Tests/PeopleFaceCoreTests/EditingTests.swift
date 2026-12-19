import Foundation
import GRDB
import Testing
@testable import PeopleFaceCore

/// The changes the user can make. Most of these tests are those of `RepositoryTest.kt`.
struct EditingTests {
    private typealias NewPerson = AppDatabase.NewPerson

    private let folder: TemporaryFolder
    private let database: AppDatabase
    private let groupId: Int64

    init() async throws {
        folder = try TemporaryFolder()
        database = try await AppDatabase.open(at: folder.file("peopleface.db"))
        groupId = try await database.addGroup(name: " School ", notes: "\nGate code ")
    }

    private func group() throws -> GroupRecord? { try database.queue.read { try Queries.group($0, id: groupId) } }
    private func families() throws -> [FamilyRecord] {
        try database.queue.read { try Queries.families($0, groupId: groupId) }
    }
    private func members(_ familyId: Int64) throws -> [PersonRow] {
        try database.queue.read { try Queries.personRows($0, familyId: familyId) }
    }
    private func names(_ familyId: Int64) throws -> [String] { try members(familyId).map(\.person.name) }
    private func person(_ id: Int64) throws -> PersonRow? { try database.queue.read { try Queries.personRow($0, id: id) } }
    private func tags() throws -> [TagRecord] { try database.queue.read { try Queries.tags($0, groupId: groupId) } }

    /// Adds a family that has at least a name.
    private func addFamily(_ name: String, _ people: [NewPerson] = []) async throws -> Int64 {
        try #require(try await database.addFamily(groupId: groupId, name: name, people: people))
    }

    private func addPerson(_ name: String = "Leo") async throws -> Int64 {
        let family = try await addFamily("", [NewPerson(name: name, role: .child)])
        return try #require(try members(family).first).id
    }

    // MARK: Groups

    @Test func groupIsEditedWithoutLosingItsIcon() async throws {
        #expect(try group()?.name == "School" && group()?.notes == "Gate code" && group()?.icon == nil)
        try await database.setGroupIcon(groupId, Data([1, 2, 3]))
        try await database.updateGroup(groupId, name: " Club ", notes: " ")
        #expect(try group()?.name == "Club" && group()?.notes == "" && group()?.icon == Data([1, 2, 3]))
        try await database.setGroupIcon(groupId, nil)
        #expect(try group()?.icon == nil)
    }

    @Test func deletingAGroupDeletesWhatIsInIt() async throws {
        let leo = try await addPerson()
        let photo = try await database.addPhoto(personId: leo, image: Data([1]), thumb: Data([2]))
        _ = try await database.addTag(groupId: groupId, name: "Bus", color: -1)
        let other = try await database.addGroup(name: "Club", notes: "")
        try await database.deleteGroup(groupId)
        #expect(try group() == nil && person(leo) == nil && tags().isEmpty)
        #expect(try await database.photoImage(photo) == nil)
        #expect(try await database.queue.read { try Queries.groups($0).map(\.id) } == [other])
    }

    // MARK: Families

    @Test func familiesKeepTheOrderTheyAreDraggedTo() async throws {
        let silva = try await addFamily("Silva")
        let costa = try await addFamily("Costa")
        #expect(try families().map(\.name) == ["Silva", "Costa"]) // In the order added.
        try await database.reorderFamilies(groupId: groupId, [costa, silva])
        #expect(try families().map(\.name) == ["Costa", "Silva"])
        _ = try await addFamily("Abreu") // New families go last.
        #expect(try families().map(\.name) == ["Costa", "Silva", "Abreu"])
        #expect(try families().map(\.sortOrder) == [1, 2, 3])
    }

    @Test func familiesThatAreNotDraggedGoLast() async throws {
        var ids: [Int64] = []
        for name in ["A", "B", "C", "D"] { ids.append(try await addFamily(name)) }
        // One that is gone, or of another group, changes nothing.
        let other = try #require(
            try await database.addFamily(
                groupId: database.addGroup(name: "Club", notes: ""), name: "Other", people: []))
        try await database.reorderFamilies(groupId: groupId, [ids[3], other, 999, ids[1]])
        #expect(try families().map(\.name) == ["D", "B", "A", "C"])
        #expect(try families().map(\.sortOrder) == [1, 2, 3, 4])
        #expect(try await database.queue.read { try Queries.family($0, id: other)?.sortOrder } == 1)
    }

    @Test func familyIsEditedAndDeleted() async throws {
        let silva = try await addFamily("Silva", [NewPerson(name: "Ana", role: .child)])
        let ana = try #require(try members(silva).first)
        try await database.updateFamily(silva, name: " Souza ", notes: " Moved in May ")
        #expect(try families().map(\.name) == ["Souza"] && families().map(\.notes) == ["Moved in May"])
        #expect(try families().map(\.sortOrder) == [1])
        try await database.deleteFamily(silva)
        #expect(try families().isEmpty && person(ana.id) == nil)
        try await database.updateFamily(silva, name: "Gone", notes: "")
        #expect(try families().isEmpty)
    }

    // MARK: People

    @Test func familyWithManyChildrenShowsAdultsFirst() async throws {
        let people: [(String, Role)] = [
            ("Ana", .child), ("Bia", .child), ("Grandma", .adult), ("Rita", .adult), ("Caio", .child), ("João", .adult),
        ]
        let family = try await addFamily("Silva", people.map { NewPerson(name: $0.0, role: $0.1) })
        #expect(try names(family) == ["Grandma", "Rita", "João", "Ana", "Bia", "Caio"])
        let ids = try members(family).map(\.id)
        try await database.reorderPeople([ids[3], ids[5], ids[4]]) // Caio above Bia.
        #expect(try names(family) == ["Grandma", "Rita", "João", "Ana", "Caio", "Bia"])
        // The same positions as before, given to other people.
        #expect(try members(family).map(\.person.sortOrder) == [3, 4, 6, 1, 2, 5])
    }

    @Test func peopleWithEqualPositionsCanBeReordered() async throws {
        let family = try await addFamily("", ["Ana", "Bia", "Caio"].map { NewPerson(name: $0, role: .child) })
        try await database.queue.write { try $0.execute(sql: "UPDATE persons SET sort_order = 0") }
        try await database.reorderPeople(members(family).map(\.id).reversed())
        #expect(try names(family) == ["Caio", "Bia", "Ana"])
    }

    @Test func peopleWithoutANameAreLeftOut() async throws {
        let family = try await addFamily("", [
            NewPerson(name: "  ", role: .adult), NewPerson(name: " Rita ", role: .adult),
            NewPerson(name: "Ana", role: .child), NewPerson(name: "", role: .child),
            NewPerson(name: "Bia", role: .child), NewPerson(name: "Dad", role: .adult, isPlaceholder: true),
        ])
        #expect(try names(family) == ["Rita", "Dad", "Ana", "Bia"])
        #expect(try members(family).map(\.person.isPlaceholder) == [false, true, false, false])
        // Adding more keeps the order of the children.
        try await database.addPeople(
            familyId: family, [NewPerson(name: "Caio", role: .child), NewPerson(name: "", role: .adult)])
        #expect(try names(family) == ["Rita", "Dad", "Ana", "Bia", "Caio"])
    }

    @Test func individualsAreFamiliesOfOne() async throws {
        try await database.addIndividuals(
            groupId: groupId, ["Ana", " ", "Rui"].map { NewPerson(name: $0, role: .adult) })
        let families = try families()
        #expect(families.map(\.name) == ["", ""] && families.map(\.sortOrder) == [1, 2])
        #expect(try families.map { try names($0.id) } == [["Ana"], ["Rui"]])
    }

    @Test func nothingToAddMakesNoFamily() async throws {
        let blank = [NewPerson(name: "", role: .child)]
        #expect(try await database.addFamily(groupId: groupId, name: " ", people: blank) == nil)
        #expect(try families().isEmpty)
        // A named family with nobody in it yet is allowed.
        #expect(try await database.addFamily(groupId: groupId, name: "Silva", people: blank) != nil)
        #expect(try families().map(\.name) == ["Silva"])
    }

    @Test func personIsEditedAndDeleted() async throws {
        let family = try await addFamily("", [NewPerson(name: "Dad", role: .adult, isPlaceholder: true)])
        let id = try #require(try members(family).first).id
        let photo = try await database.addPhoto(personId: id, image: Data([1]), thumb: Data([2]))
        try await database.updatePerson(id, name: " Roberto ", role: .child, notes: " Tall ", isPlaceholder: false)
        let changed = try #require(try person(id)).person
        #expect(changed.name == "Roberto" && changed.role == .child && changed.notes == "Tall")
        #expect(!changed.isPlaceholder && changed.thumbnailPhotoId == photo && changed.sortOrder == 1)
        try await database.deletePerson(id)
        #expect(try person(id) == nil && families().map(\.id) == [family])
    }

    // MARK: Tags

    @Test func tagIsShownOnMembersAndClearedWhenItIsDeleted() async throws {
        let family = try await addFamily("Silva", [NewPerson(name: "Ana", role: .child)])
        let other = try await database.addGroup(name: "Club", notes: "")
        let bus = try await database.addTag(groupId: groupId, name: " Bus ", color: TagColor.choices[5])
        _ = try await database.addTag(groupId: groupId, name: "Class B", color: TagColor.choices[0])
        _ = try await database.addTag(groupId: other, name: "Tennis", color: TagColor.choices[3])
        #expect(try tags().map(\.name) == ["Bus", "Class B"])
        #expect(try members(family)[0].tagName == nil)

        try await database.setFamilyTag(family, bus)
        #expect(try families().map(\.tagId) == [bus])
        #expect(try members(family)[0].tagName == "Bus" && members(family)[0].tagColor == -14_776_091)
        try await database.updateTag(bus, name: " Van ", color: -16_777_216)
        #expect(try members(family)[0].tagName == "Van" && members(family)[0].tagColor == -16_777_216)
        try await database.setFamilyTag(family, nil)
        #expect(try families().map(\.tagId) == [nil])

        try await database.setFamilyTag(family, bus)
        try await database.deleteTag(bus)
        #expect(try families().map(\.tagId) == [nil] && members(family)[0].tagName == nil)
        #expect(try tags().map(\.name) == ["Class B"])
    }

    @Test func tagsAreObserved() async throws {
        var tags = database.tags(groupId: groupId).makeAsyncIterator()
        #expect(try await tags.next() == [])
        let id = try await database.addTag(groupId: groupId, name: "Bus", color: TagColor.next(after: []))
        let added = try #require(try await tags.next())
        #expect(added.map(\.id) == [id] && added.map(\.color) == [TagColor.choices[0]])
        #expect(TagColor.next(after: added) == TagColor.choices[1])
    }

    @Test func tagNamesAreShort() {
        #expect(TagRecord.shortened("Class B") == "Class B")
        #expect(TagRecord.shortened("1234567890123") == "123456789012")
        #expect(TagRecord.shortened("12345678901😀") == "12345678901") // Two units, as Android counts.
    }

    // MARK: Photos

    @Test func firstPhotoBecomesThePictureAndDeletionFallsBack() async throws {
        let id = try await addPerson()
        let first = try await database.addPhoto(personId: id, image: Data([1]), thumb: Data([11]))
        let second = try await database.addPhoto(personId: id, image: Data([2]), thumb: Data([22]))
        #expect(try person(id)?.person.thumbnailPhotoId == first && person(id)?.thumb == Data([11]))
        try await database.setThumbnail(personId: id, photoId: second)
        #expect(try person(id)?.thumb == Data([22]))
        try await database.deletePhoto(second)
        #expect(try person(id)?.person.thumbnailPhotoId == first)
        try await database.deletePhoto(first)
        #expect(try person(id)?.person.thumbnailPhotoId == nil)
    }

    // MARK: The form for several people

    @Test func formSuggestsWhoIsMissing() {
        #expect(PeopleForm(.newFamily(groupId: 1)).rows.map(\.role) == [.adult, .adult, .child])
        #expect(PeopleForm(.family(1, adults: 1)).rows.map(\.role) == [.adult, .child])
        #expect(PeopleForm(.family(1, adults: 3)).rows.map(\.role) == [.child])
        #expect(PeopleForm(.individuals(groupId: 1)).rows.map(\.role) == [.adult])
    }

    @Test func formKeepsAnEmptyRowAtTheEnd() {
        var form = PeopleForm(.individuals(groupId: 1))
        #expect(!form.canSave && !form.hasChanges)
        form.rows[0].name = " "
        #expect(form.rows.count == 1 && !form.canSave && form.hasChanges)
        form.rows[0].name = "Ana"
        #expect(form.rows.map(\.name) == ["Ana", ""] && form.canSave)
        form.rows[0].name = "Anabela"
        #expect(form.rows.count == 2)
        form.rows.remove(at: 1)
        #expect(form.rows.map(\.name) == ["Anabela", ""])
        form.rows.removeAll()
        #expect(form.rows.map(\.name) == [""])
        #expect(Set(form.rows.map(\.id)).count == form.rows.count)
    }

    @Test func formIsAdded() async throws {
        var form = PeopleForm(.newFamily(groupId: groupId))
        #expect(!form.canSave)
        form.familyName = "Silva"
        #expect(form.canSave)
        form.rows[0].name = "Dad"
        form.rows[0].isPlaceholder = true
        form.rows[2].name = "Bia"
        let family = try #require(try await database.add(form))
        #expect(try names(family) == ["Dad", "Bia"] && members(family)[0].person.isPlaceholder)

        form = PeopleForm(.family(family, adults: 1))
        form.rows[0].name = "Rita"
        #expect(try await database.add(form) == nil)
        #expect(try names(family) == ["Dad", "Rita", "Bia"])

        form = PeopleForm(.individuals(groupId: groupId))
        form.rows[0].name = "Wilson"
        #expect(try await database.add(form) == nil)
        #expect(try families().map(\.name) == ["Silva", ""])
    }
}
