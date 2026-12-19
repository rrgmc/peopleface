import Foundation
import GRDB
import Testing
@testable import PeopleFaceCore

/// The files both apps share. They are read from the repository and never changed.
enum Shared {
    static let repository = (1...5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    static let testData = repository.appending(path: "testdata")
    static let schemas = repository.appending(path: "app/schemas/com.rrgmc.peopleface.data.db.AppDatabase")
    static let groupFile = testData.appending(path: "sample.peopleface")
    static let iosBackup = testData.appending(path: "ios/backup.db")
    static let iosGroupFile = testData.appending(path: "ios/group.peopleface")

    /// Every version that has a schema file.
    static let versions: [Int] = {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: schemas.path())) ?? []
        return files.compactMap { $0.hasSuffix(".json") ? Int($0.dropLast(5)) : nil }.sorted()
    }()

    static func database(version: Int) -> URL { testData.appending(path: "db/v\(version).db") }

    /// What an app must show after opening the sample of `version`.
    static func expectedGroups(version: Int) throws -> [SharedGroup] {
        let data = try Data(contentsOf: testData.appending(path: "db/v\(version).json"))
        return try JSONDecoder().decode(SharedGroups.self, from: data).groups
    }

    static func picture(_ name: String) throws -> Data {
        try Data(contentsOf: testData.appending(path: "pictures/\(name).jpg"))
    }
}

struct SharedGroups: Decodable {
    var groups: [SharedGroup]
}

/// A group as the JSON files describe it. Core has a type of the same name, which the tests check against this one.
/// Photo numbers are those of the files in `pictures/`.
struct SharedGroup: Decodable, Equatable {
    struct Tag: Decodable, Equatable {
        var name: String
        var color: Int32
    }

    struct Family: Decodable, Equatable {
        var name: String
        var notes: String
        var tag: Int?
        var people: [Person]
    }

    struct Person: Decodable, Equatable {
        var name: String
        var role: String
        var notes: String
        var placeholder: Bool
        var photos: [Int]
        var thumbnail: Int?
    }

    var name: String
    var notes: String
    var icon: Bool
    var tags: [Tag]
    var families: [Family]

    var people: [Person] { families.flatMap(\.people) }
}

/// Everything in the database, read with the queries of the app. The pictures are compared byte by byte with the
/// files in `pictures/`.
func storedGroups(_ database: AppDatabase) throws -> [SharedGroup] {
    let pictures = try (0..<6).map { try Shared.picture("\($0)") }
    let thumbs = try (0..<6).map { try Shared.picture("\($0)-thumb") }
    let icon = try Shared.picture("icon")
    return try database.queue.read { db in
        try Queries.groups(db).map { item in
            if let stored = item.group.icon { #expect(stored == icon) }
            let tags = try Queries.tags(db, groupId: item.id)
            let families = try Queries.families(db, groupId: item.id).map { family in
                let people = try Queries.personRows(db, familyId: family.id).map { row in
                    var numbers: [Int64: Int] = [:]
                    let photos = try Queries.photoThumbs(db, personId: row.id).map { photo in
                        let number = try #require(try pictures.firstIndex(of: Queries.photoImage(db, id: photo.id)!))
                        #expect(photo.thumb == thumbs[number])
                        numbers[photo.id] = number
                        return number
                    }
                    let thumbnail = try row.person.thumbnailPhotoId.map { try #require(numbers[$0]) }
                    #expect(row.thumb == thumbnail.map { thumbs[$0] })
                    #expect(row.person.roleLabel == "")
                    return SharedGroup.Person(
                        name: row.person.name, role: row.person.role.rawValue, notes: row.person.notes,
                        placeholder: row.person.isPlaceholder, photos: photos, thumbnail: thumbnail)
                }
                return try SharedGroup.Family(
                    name: family.name, notes: family.notes,
                    tag: family.tagId.map { id in try #require(tags.firstIndex { $0.id == id }) }, people: people)
            }
            #expect(item.familyCount == families.count)
            #expect(item.personCount == families.map(\.people.count).reduce(0, +))
            return SharedGroup(
                name: item.group.name, notes: item.group.notes, icon: item.group.icon != nil,
                tags: tags.map { .init(name: $0.name, color: $0.color) }, families: families)
        }
    }
}

/// Adds the groups to a database, without the code of the app and always with the same times.
func insert(_ groups: [SharedGroup], into database: AppDatabase) throws {
    let createdAt: Int64 = 1_700_000_000_000
    try database.queue.write { db in
        for group in groups {
            try db.execute(
                sql: "INSERT INTO origin_groups (name, notes, icon, created_at) VALUES (?, ?, ?, ?)",
                arguments: [group.name, group.notes, group.icon ? Shared.picture("icon") : nil, createdAt])
            let groupId = db.lastInsertedRowID
            let tagIds = try group.tags.map { tag in
                try db.execute(
                    sql: "INSERT INTO tags (group_id, name, color, created_at) VALUES (?, ?, ?, ?)",
                    arguments: [groupId, tag.name, tag.color, createdAt])
                return db.lastInsertedRowID
            }
            for (position, family) in group.families.enumerated() {
                try db.execute(
                    sql: """
                        INSERT INTO families (group_id, name, notes, tag_id, created_at, sort_order)
                        VALUES (?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        groupId, family.name, family.notes, family.tag.map { tagIds[$0] }, createdAt, position + 1,
                    ])
                let familyId = db.lastInsertedRowID
                for (order, person) in family.people.enumerated() {
                    try db.execute(
                        sql: """
                            INSERT INTO persons (family_id, name, role, role_label, notes, sort_order, created_at, is_placeholder)
                            VALUES (?, ?, ?, '', ?, ?, ?, ?)
                            """,
                        arguments: [
                            familyId, person.name, person.role, person.notes, order + 1, createdAt, person.placeholder,
                        ])
                    let personId = db.lastInsertedRowID
                    for number in person.photos {
                        try db.execute(
                            sql: "INSERT INTO photos (person_id, image, thumb, created_at) VALUES (?, ?, ?, ?)",
                            arguments: [
                                personId, Shared.picture("\(number)"), Shared.picture("\(number)-thumb"),
                                createdAt + Int64(number),
                            ])
                        if number == person.thumbnail {
                            try db.execute(
                                sql: "UPDATE persons SET thumbnail_photo_id = ? WHERE id = ?",
                                arguments: [db.lastInsertedRowID, personId])
                        }
                    }
                }
            }
        }
    }
}

/// A folder for one test, removed after it.
final class TemporaryFolder: Sendable {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "PeopleFaceCoreTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func file(_ name: String) -> URL { url.appending(path: name) }

    func names() throws -> Set<String> {
        try Set(FileManager.default.contentsOfDirectory(atPath: url.path()))
    }

    /// A copy of the sample database of `version`.
    func copyOfSample(_ version: Int, name: String = "sample.db") throws -> URL {
        try FileManager.default.copyItem(at: Shared.database(version: version), to: file(name))
        return file(name)
    }

    /// Runs SQL on the database file `name`, creating it if needed.
    func change(_ name: String, _ sql: String) throws {
        try DatabaseQueue(path: file(name).path()).writeWithoutTransaction { try $0.execute(sql: sql) }
    }
}

extension DatabaseFileError {
    /// A short name, to compare errors in tests.
    var kind: String {
        switch self {
        case .notPeopleFace: "notPeopleFace"
        case .newerVersion(let version): "newerVersion \(version)"
        case .damaged: "damaged"
        case .failed: "failed"
        }
    }
}

extension GroupFileError {
    /// A short name, to compare errors in tests.
    var kind: String {
        switch self {
        case .notAGroup: "notAGroup"
        case .newerVersion: "newerVersion"
        case .cannotBeSent: "cannotBeSent"
        case .failed: "failed"
        }
    }
}

/// The kind of error that `work` throws, or nil.
func errorKind(_ work: () async throws(DatabaseFileError) -> Void) async -> String? {
    do {
        try await work()
        return nil
    } catch {
        return error.kind
    }
}
