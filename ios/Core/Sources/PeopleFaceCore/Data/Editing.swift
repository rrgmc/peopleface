import Foundation
import GRDB

// What the user changes, with the same results as `Repository.kt` on Android. Names and notes are stored without
// blanks around them. Changing or deleting something that is gone does nothing.

extension AppDatabase {
    // MARK: Groups

    public func addGroup(name: String, notes: String) async throws -> Int64 {
        try await queue.write { try Inserts.group($0, name: name.trimmed, notes: notes.trimmed) }
    }

    public func updateGroup(_ id: Int64, name: String, notes: String) async throws {
        try await queue.write { db in
            try db.execute(
                sql: "UPDATE origin_groups SET name = ?, notes = ? WHERE id = ?",
                arguments: [name.trimmed, notes.trimmed, id])
        }
    }

    /// Sets the icon to a JPEG of thumbnail size, or removes it.
    public func setGroupIcon(_ id: Int64, _ icon: Data?) async throws {
        try await queue.write { db in
            try db.execute(sql: "UPDATE origin_groups SET icon = ? WHERE id = ?", arguments: [icon, id])
        }
    }

    /// Deletes the group with its families, people, photos and tags.
    public func deleteGroup(_ id: Int64) async throws {
        try await queue.write { try $0.execute(sql: "DELETE FROM origin_groups WHERE id = ?", arguments: [id]) }
    }

    // MARK: Families

    public func updateFamily(_ id: Int64, name: String, notes: String) async throws {
        try await queue.write { db in
            try db.execute(
                sql: "UPDATE families SET name = ?, notes = ? WHERE id = ?",
                arguments: [name.trimmed, notes.trimmed, id])
        }
    }

    /// Puts a tag of the same group on the family, or removes its tag.
    public func setFamilyTag(_ id: Int64, _ tagId: Int64?) async throws {
        try await queue.write { db in
            try db.execute(sql: "UPDATE families SET tag_id = ? WHERE id = ?", arguments: [tagId, id])
        }
    }

    /// Puts the families `ids` of a group first, in this order, and its other families after them in the order they
    /// have now. The others are those shown together as individuals.
    public func reorderFamilies(groupId: Int64, _ ids: [Int64]) async throws {
        try await queue.write { db in
            let all = try Queries.families(db, groupId: groupId).map(\.id)
            let order = ids.filter(all.contains) + all.filter { !ids.contains($0) }
            for (position, id) in order.enumerated() {
                try db.execute(
                    sql: "UPDATE families SET sort_order = ? WHERE id = ?", arguments: [position + 1, id])
            }
        }
    }

    /// Deletes the family with its people and their photos.
    public func deleteFamily(_ id: Int64) async throws {
        try await queue.write { try $0.execute(sql: "DELETE FROM families WHERE id = ?", arguments: [id]) }
    }

    // MARK: People

    /// A person to be added.
    public struct NewPerson: Equatable, Sendable {
        public var name: String
        public var role: Role
        public var isPlaceholder: Bool

        public init(name: String, role: Role, isPlaceholder: Bool = false) {
            self.name = name
            self.role = role
            self.isPlaceholder = isPlaceholder
        }
    }

    /// Adds a family, after the others, with its people. People without a name are left out. Returns `nil`, and adds
    /// nothing, if there is neither a family name nor a person.
    public func addFamily(groupId: Int64, name: String, people: [NewPerson]) async throws -> Int64? {
        let people = people.filter { !$0.name.isBlank }
        if name.isBlank && people.isEmpty { return nil }
        return try await queue.write { try Self.addFamily($0, groupId: groupId, name: name, people: people) }
    }

    /// Adds people to a family, after the others. Those without a name are left out.
    public func addPeople(familyId: Int64, _ people: [NewPerson]) async throws {
        try await queue.write { try Self.add(people.filter { !$0.name.isBlank }, to: familyId, $0) }
    }

    /// Adds each person as a family of one, without a family name. Those without a name are left out.
    public func addIndividuals(groupId: Int64, _ people: [NewPerson]) async throws {
        try await queue.write { db in
            for person in people where !person.name.isBlank {
                _ = try Self.addFamily(db, groupId: groupId, name: "", people: [person])
            }
        }
    }

    private static func addFamily(
        _ db: Database, groupId: Int64, name: String, people: [NewPerson]
    ) throws -> Int64 {
        let id = try Inserts.family(
            db, groupId: groupId, name: name.trimmed, notes: "", tagId: nil,
            sortOrder: Int(Queries.maxFamilySortOrder(db, groupId: groupId)) + 1)
        try add(people, to: id, db)
        return id
    }

    private static func add(_ people: [NewPerson], to familyId: Int64, _ db: Database) throws {
        let last = try Int(Queries.maxPersonSortOrder(db, familyId: familyId))
        for (position, person) in people.enumerated() {
            _ = try Inserts.person(
                db, familyId: familyId, name: person.name.trimmed, role: person.role, notes: "",
                isPlaceholder: person.isPlaceholder, sortOrder: last + position + 1)
        }
    }

    public func updatePerson(
        _ id: Int64, name: String, role: Role, notes: String, isPlaceholder: Bool
    ) async throws {
        try await queue.write { db in
            try db.execute(
                sql: "UPDATE persons SET name = ?, role = ?, notes = ?, is_placeholder = ? WHERE id = ?",
                arguments: [name.trimmed, role, notes.trimmed, isPlaceholder, id])
        }
    }

    /// Gives members of one family the order of `ids`. They share out the positions that they have now, so the other
    /// members keep theirs.
    public func reorderPeople(_ ids: [Int64]) async throws {
        try await queue.write { db in
            let people = try ids.compactMap { try Queries.person(db, id: $0) }
            var previous = Int32.min
            for (person, position) in zip(people, people.map(\.sortOrder).sorted()) {
                // Equal positions are told apart, or the order would not change.
                previous = previous == .max ? .max : max(position, previous + 1)
                try db.execute(
                    sql: "UPDATE persons SET sort_order = ? WHERE id = ?", arguments: [previous, person.id])
            }
        }
    }

    /// Deletes the person with their photos. The family stays, even without people.
    public func deletePerson(_ id: Int64) async throws {
        try await queue.write { try $0.execute(sql: "DELETE FROM persons WHERE id = ?", arguments: [id]) }
    }

    // MARK: Tags

    /// The tags of a group sorted by name, like `groups()`.
    public func tags(groupId: Int64) -> some AsyncSequence<[TagRecord], any Error> & Sendable {
        observe { try Queries.tags($0, groupId: groupId) }
    }

    public func addTag(groupId: Int64, name: String, color: Int32) async throws -> Int64 {
        try await queue.write { try Inserts.tag($0, groupId: groupId, name: name.trimmed, color: color) }
    }

    public func updateTag(_ id: Int64, name: String, color: Int32) async throws {
        try await queue.write { db in
            try db.execute(
                sql: "UPDATE tags SET name = ?, color = ? WHERE id = ?", arguments: [name.trimmed, color, id])
        }
    }

    /// Deletes the tag. Families that have it are left without a tag.
    public func deleteTag(_ id: Int64) async throws {
        try await queue.write { try $0.execute(sql: "DELETE FROM tags WHERE id = ?", arguments: [id]) }
    }

    // MARK: Photos

    /// Adds a cropped face. The first photo of a person becomes their picture.
    public func addPhoto(personId: Int64, image: Data, thumb: Data) async throws -> Int64 {
        try await queue.write { db in
            let id = try Inserts.photo(db, personId: personId, image: image, thumb: thumb)
            if try Queries.person(db, id: personId)?.thumbnailPhotoId == nil {
                try Updates.setThumbnail(db, personId: personId, photoId: id)
            }
            return id
        }
    }

    /// Makes one of the photos of a person their picture.
    public func setThumbnail(personId: Int64, photoId: Int64) async throws {
        try await queue.write { try Updates.setThumbnail($0, personId: personId, photoId: photoId) }
    }

    /// Deletes a photo. If it was the picture of the person, their oldest photo takes its place.
    public func deletePhoto(_ id: Int64) async throws {
        try await queue.write { db in
            guard let personId = try Queries.personId(db, ofPhoto: id) else { return }
            let wasThumbnail = try Queries.person(db, id: personId)?.thumbnailPhotoId == id
            try db.execute(sql: "DELETE FROM photos WHERE id = ?", arguments: [id])
            if wasThumbnail {
                try Updates.setThumbnail(
                    db, personId: personId, photoId: Queries.firstPhotoId(db, personId: personId))
            }
        }
    }
}
