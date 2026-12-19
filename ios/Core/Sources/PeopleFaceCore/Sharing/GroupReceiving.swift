import Foundation
import GRDB

/// What to show about a received group before it is added.
public struct GroupPreview: Equatable, Sendable {
    public struct Face: Equatable, Sendable {
        public let thumb: Data
        public let role: Role
    }

    public let name: String
    public let icon: Data?
    public let familyCount: Int
    public let personCount: Int
    /// The pictures of the first people that have one.
    public let faces: [Face]
    /// Whether there is a group with this name already. Adding this one makes a second.
    public let nameExists: Bool

    static let maxFaces = 5
}

extension GroupFile {
    /// Copies a file from outside the app to `copy`, so it can be read later, when the permission to read the
    /// original is gone. The copy is not checked, except for its size. After an error there is no copy.
    public static func receive(_ source: URL, as copy: URL) async throws(GroupFileError) {
        try await receive(source, as: copy, maxBytes: maxFileBytes)
    }

    static func receive(_ source: URL, as copy: URL, maxBytes: Int) async throws(GroupFileError) {
        try await inBackground(mapError: { GroupFileError($0) }) {
            do {
                try Data().write(to: copy)
                let output = try FileHandle(forWritingTo: copy)
                defer { try? output.close() }
                try readOutsideFile(source, notAFile: GroupFileError.notAGroup) { input in
                    var bytes = 0
                    try input.forEachChunk { chunk in
                        bytes += chunk.count
                        guard bytes <= maxBytes else { throw GroupFileError.notAGroup }
                        try output.write(contentsOf: chunk)
                    }
                }
            } catch {
                try? FileManager.default.removeItem(at: copy)
                throw error
            }
        }
    }
}

extension AppDatabase {
    /// Reads what to show about the group file at `url`. Nothing is added.
    public func previewGroup(at url: URL) async throws(GroupFileError) -> GroupPreview {
        try await inBackground(mapError: { GroupFileError($0) }) { [self] in
            let reader = try GroupFileReader(url: url)
            let people = reader.group.people
            let names = try queue.read { try Queries.groups($0).map(\.group.name) }
            return GroupPreview(
                name: reader.group.name,
                icon: try reader.icon(),
                familyCount: reader.group.families.count,
                personCount: people.count,
                faces: try people.lazy.filter { $0.thumbnail != nil }.prefix(GroupPreview.maxFaces).map { person in
                    GroupPreview.Face(thumb: try reader.thumb(person.thumbnail!), role: person.role)
                },
                nameExists: names.contains { $0.compare(reader.group.name, options: .caseInsensitive) == .orderedSame })
        }
    }

    /// Adds the group in the file at `url` as a new group, and returns its id. After an error, nothing was added.
    public func addGroup(from url: URL) async throws(GroupFileError) -> Int64 {
        try await inBackground(mapError: { GroupFileError($0) }) { [self] in
            let reader = try GroupFileReader(url: url)
            return try queue.write { try Self.add(reader, to: $0) }
        }
    }

    private static func add(_ reader: GroupFileReader, to db: Database) throws -> Int64 {
        let shared = reader.group
        let groupId = try Inserts.group(db, name: shared.name, notes: shared.notes, icon: reader.icon())
        let tagIds = try shared.tags.map { try Inserts.tag(db, groupId: groupId, name: $0.name, color: $0.color) }
        for (position, family) in shared.families.enumerated() {
            let familyId = try Inserts.family(
                db, groupId: groupId, name: family.name, notes: family.notes,
                tagId: family.tag.map { tagIds[$0] }, sortOrder: position + 1)
            for (position, person) in family.people.enumerated() {
                let personId = try Inserts.person(
                    db, familyId: familyId, name: person.name, role: person.role, notes: person.notes,
                    isPlaceholder: person.placeholder, sortOrder: position + 1)
                for number in person.photos {
                    try autoreleasepool {
                        let photoId = try Inserts.photo(
                            db, personId: personId, image: reader.photo(number), thumb: reader.thumb(number))
                        if number == person.thumbnail { try Updates.setThumbnail(db, personId: personId, photoId: photoId) }
                    }
                }
            }
        }
        return groupId
    }
}
