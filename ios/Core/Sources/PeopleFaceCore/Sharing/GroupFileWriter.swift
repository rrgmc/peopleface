import Foundation
import GRDB
import ZIPFoundation

extension AppDatabase {
    /// Writes a group as a group file to `url`, replacing a file that is there. The notes may be private, so they are
    /// left out unless `includeNotes` is true. After an error, what was at `url` is still there as it was.
    public func writeGroup(_ id: Int64, includeNotes: Bool, to url: URL) async throws(GroupFileError) {
        try await inBackground(mapError: { GroupFileError($0) }) { [self] in
            try writeCompleteFile(at: url) { copy in
                // One transaction, so nothing can change between one picture and the next.
                try queue.read { db in
                    let writer = try GroupFileWriter(url: copy)
                    try writer.write(db, groupId: id, includeNotes: includeNotes)
                }
                // The other phone makes the same checks of the texts and the size, and refuses what does not pass.
                do {
                    _ = try GroupFileReader(url: copy)
                } catch GroupFileError.notAGroup {
                    throw GroupFileError.cannotBeSent
                }
            }
        }
    }
}

/// Writes a group file: first the pictures, one at a time, so that a large group is never all in memory, and then the
/// JSON that describes the group.
private final class GroupFileWriter {
    private let archive: Archive
    private var photoCount = 0
    private var byteCount = 0

    init(url: URL) throws {
        archive = try Archive(url: url, accessMode: .create, pathEncoding: nil)
    }

    func write(_ db: Database, groupId: Int64, includeNotes: Bool) throws {
        guard let group = try Queries.group(db, id: groupId) else {
            throw GroupFileError.failed(CocoaError(.fileNoSuchFile))
        }
        let tags = try Queries.tags(db, groupId: groupId)
        let members = try Dictionary(grouping: Queries.personRows(db, groupId: groupId), by: \.person.familyId)
        func notes(_ text: String) -> String { includeNotes ? text : "" }

        let families = try Queries.families(db, groupId: groupId).map { family in
            SharedGroup.Family(
                name: family.name, notes: notes(family.notes), tag: tags.firstIndex { $0.id == family.tagId },
                people: try (members[family.id] ?? []).map(\.person).map { person in
                    let photos = try addPhotos(db, personId: person.id)
                    return SharedGroup.Person(
                        name: person.name, role: person.role, notes: notes(person.notes),
                        placeholder: person.isPlaceholder, photos: photos.map(\.number),
                        thumbnail: photos.first { $0.id == person.thumbnailPhotoId }?.number)
                })
        }
        if let icon = group.icon { try addPicture(GroupFile.iconEntry, icon, maxBytes: GroupFile.maxThumbBytes) }
        let shared = SharedGroup(
            name: group.name, notes: notes(group.notes), hasIcon: group.icon != nil,
            tags: tags.map { SharedGroup.Tag(name: $0.name, color: $0.color) }, families: families)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try add(GroupFile.groupEntry, encoder.encode(Content(group: shared)), compression: .deflate)
    }

    /// Adds the photos of a person, and returns their numbers in the file.
    private func addPhotos(_ db: Database, personId: Int64) throws -> [(id: Int64, number: Int)] {
        try Queries.photoThumbs(db, personId: personId).compactMap { photo in
            try autoreleasepool {
                guard let image = try Queries.photoImage(db, id: photo.id) else { return nil }
                let number = photoCount
                photoCount += 1
                guard photoCount <= GroupFile.maxPhotos else { throw GroupFileError.cannotBeSent }
                try addPicture(GroupFile.photoEntry(number), image, maxBytes: GroupFile.maxPhotoBytes)
                try addPicture(GroupFile.thumbEntry(number), photo.thumb, maxBytes: GroupFile.maxThumbBytes)
                return (photo.id, number)
            }
        }
    }

    private func addPicture(_ name: String, _ data: Data, maxBytes: Int) throws {
        guard data.count <= maxBytes, GroupFile.isSmallPicture(data) else { throw GroupFileError.cannotBeSent }
        try add(name, data, compression: .none) // A JPEG hardly shrinks in a zip.
    }

    private func add(_ name: String, _ data: Data, compression: CompressionMethod) throws {
        byteCount += data.count
        guard byteCount <= GroupFile.maxFileBytes else { throw GroupFileError.cannotBeSent }
        try archive.addEntry(
            with: name, type: .file, uncompressedSize: Int64(data.count), compressionMethod: compression
        ) { position, size in
            data.dropFirst(Int(position)).prefix(size)
        }
    }

    /// The content of `group.json`.
    private struct Content: Encodable {
        let group: SharedGroup

        enum CodingKeys: CodingKey { case format, version }

        func encode(to encoder: any Encoder) throws {
            var header = encoder.container(keyedBy: CodingKeys.self)
            try header.encode(GroupFile.format, forKey: .format)
            try header.encode(GroupFile.version, forKey: .version)
            try group.encode(to: encoder)
        }
    }
}
