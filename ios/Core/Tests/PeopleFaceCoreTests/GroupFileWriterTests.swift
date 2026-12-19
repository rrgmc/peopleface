import Foundation
import GRDB
import Testing
import ZIPFoundation
@testable import PeopleFaceCore

struct GroupFileWriterTests {
    private let folder: TemporaryFolder
    /// The sample database, with both sample groups.
    private let database: AppDatabase
    private let groupId: Int64
    private let file: URL

    init() async throws {
        folder = try TemporaryFolder()
        database = try await AppDatabase.open(at: folder.copyOfSample(6))
        groupId = try await database.queue.read { try #require(try Queries.groups($0).first).id }
        file = folder.file("group.peopleface")
    }

    private func change(_ sql: String, _ arguments: StatementArguments = []) async throws {
        try await database.queue.write { try $0.execute(sql: sql, arguments: arguments) }
    }

    private func writeError(includeNotes: Bool = true) async -> String? {
        do throws(GroupFileError) {
            try await database.writeGroup(groupId, includeNotes: includeNotes, to: file)
            return nil
        } catch {
            return error.kind
        }
    }

    /// The names and contents of the entries of a zip, in their order.
    private func entries(_ url: URL) throws -> [(name: String, data: Data)] {
        let archive = try Archive(url: url, accessMode: .read, pathEncoding: nil)
        return try archive.map { entry in
            var data = Data()
            _ = try archive.extract(entry) { data.append($0) }
            return (entry.path, data)
        }
    }

    @Test func writtenGroupIsAddedWithEverything() async throws {
        let expected = try Shared.expectedGroups(version: 6)
        try await database.writeGroup(groupId, includeNotes: true, to: file)
        _ = try await database.addGroup(from: file)
        #expect(try storedGroups(database) == [expected[0], expected[0], expected[1]])
        #expect(try folder.names().subtracting(["sample.db", "sample.db-journal"]) == ["group.peopleface"])
    }

    @Test func everyKeyIsWritten() async throws {
        try await change("UPDATE origin_groups SET icon = NULL")
        try await change("DELETE FROM photos")
        try await database.writeGroup(groupId, includeNotes: false, to: file)
        let entries = try entries(file)
        #expect(entries.map(\.name) == ["group.json"])
        let json = try #require(try JSONSerialization.jsonObject(with: entries[0].data) as? [String: Any])
        #expect(Set(json.keys) == ["format", "version", "name", "notes", "icon", "tags", "families"])
        #expect(json["format"] as? String == "peopleface-group" && json["version"] as? Int == 1)
        #expect(json["icon"] as? Bool == false)
        let tags = try #require(json["tags"] as? [[String: Any]])
        #expect(tags.contains { $0["name"] as? String == "Bus" && $0["color"] as? Int == -14_776_091 })
        let families = try #require(json["families"] as? [[String: Any]])
        for family in families {
            #expect(Set(family.keys).subtracting(["tag"]) == ["name", "notes", "people"])
            for person in try #require(family["people"] as? [[String: Any]]) {
                #expect(Set(person.keys) == ["name", "role", "notes", "placeholder", "photos"])
            }
        }
    }

    @Test func notesAreLeftOutUnlessAskedFor() async throws {
        try await database.writeGroup(groupId, includeNotes: false, to: file)
        let group = try GroupFileReader(url: file).group
        let written = [group.notes] + group.families.map(\.notes) + group.people.map(\.notes)
        #expect(Set(written) == [""])
        // Not even hidden somewhere else in the file.
        let expected = try Shared.expectedGroups(version: 6)[0]
        let json = try #require(try entries(file).last).data
        for notes in [expected.notes] + expected.families.map(\.notes) + expected.people.map(\.notes) where !notes.isEmpty {
            #expect(json.range(of: Data(notes.utf8)) == nil)
        }
    }

    @Test func anOlderFileIsReplacedOnlyByACompleteOne() async throws {
        try Data("old".utf8).write(to: file)
        try await change("UPDATE photos SET thumb = ? WHERE id = (SELECT MIN(id) FROM photos)", [Data("bad".utf8)])
        #expect(await writeError() == "cannotBeSent")
        #expect(try Data(contentsOf: file) == Data("old".utf8))
        #expect(try folder.names().subtracting(["sample.db", "sample.db-journal"]) == ["group.peopleface"])

        try await change("UPDATE photos SET thumb = ?", [Shared.picture("0-thumb")])
        #expect(await writeError() == nil)
        #expect(try GroupFileReader(url: file).group.name == "Colégio Aurora")
    }

    @Test func groupThatIsGoneLeavesNoFile() async throws {
        try await database.deleteGroup(groupId)
        #expect(await writeError() == "failed")
        #expect(!FileManager.default.fileExists(atPath: file.path()))
    }

    // MARK: Limits

    @Test func picturesAreLimited() async throws {
        let small = try Shared.picture("0")
        func padded(_ bytes: Int) -> Data { small + Data(count: bytes - small.count) }
        let large = try encoded(noise(513, 10))
        let first = "WHERE id = (SELECT MIN(id) FROM photos)"
        for (sql, good, bad) in [
            ("UPDATE photos SET image = ? \(first)", padded(1 << 20), [padded(1 << 20 + 1), large, Data()]),
            ("UPDATE photos SET thumb = ? \(first)", padded(1 << 18), [padded(1 << 18 + 1), large, Data()]),
            ("UPDATE origin_groups SET icon = ?", padded(1 << 18), [padded(1 << 18 + 1), large, Data()]),
        ] {
            for picture in bad {
                try await change(sql, [picture])
                #expect(await writeError() == "cannotBeSent", "\(sql), \(picture.count) bytes")
            }
            try await change(sql, [good])
            #expect(await writeError() == nil, "\(sql)")
        }
    }

    @Test func textsAreLimited() async throws {
        try await change("UPDATE persons SET notes = ?", [String(repeating: "😀", count: 50_001)])
        #expect(await writeError() == "cannotBeSent")
        #expect(await writeError(includeNotes: false) == nil)
        try await change("UPDATE persons SET notes = ?", [String(repeating: "😀", count: 50_000)])
        #expect(await writeError() == nil)
        try await change("UPDATE origin_groups SET name = ' '")
        #expect(await writeError() == "cannotBeSent")
    }

    @Test func descriptionIsLimited() async throws {
        try await change("UPDATE persons SET notes = ?", [String(repeating: "a", count: 100_000)])
        for _ in 0..<170 { try await change("""
            INSERT INTO persons (family_id, name, role, role_label, notes, sort_order, created_at, is_placeholder)
            SELECT family_id, name, role, role_label, notes, sort_order, created_at, is_placeholder FROM persons LIMIT 1
            """) }
        #expect(await writeError() == "cannotBeSent")
        #expect(await writeError(includeNotes: false) == nil)
    }

    /// As many photos as a file may have.
    @Test func photosAreLimited() async throws {
        try await change("DELETE FROM photos")
        let picture = try encoded(noise(8, 8))
        try await change("""
            WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 10000)
            INSERT INTO photos (person_id, image, thumb, created_at)
            SELECT (SELECT p.id FROM persons p JOIN families f ON f.id = p.family_id WHERE f.group_id = ? LIMIT 1), ?, ?, i FROM n
            """, [groupId, picture, picture])
        #expect(await writeError() == nil)
        #expect(try GroupFileReader(url: file).group.people.map(\.photos.count).reduce(0, +) == 10_000)
        try await change("""
            INSERT INTO photos (person_id, image, thumb, created_at) SELECT person_id, image, thumb, 0 FROM photos LIMIT 1
            """)
        #expect(await writeError() == "cannotBeSent")
    }

    @Test func fileNamesAreSafe() {
        #expect(GroupFile.fileName(for: "Class 3/B", extension: "pdf") == "Class 3_B.pdf")
        #expect(GroupFile.fileName(for: " .. ") == "group.peopleface")
        #expect(GroupFile.fileName(for: "Colégio Aurora") == "Colégio Aurora.peopleface")
        #expect(GroupFile.fileName(for: "../a\\b:c*d?e\"f<g>h|i\nj") == "_a_b_c_d_e_f_g_h_i_j.peopleface")
        #expect(GroupFile.fileName(for: String(repeating: "👨‍👩‍👧", count: 60)).utf8.count < 255)
    }

    // MARK: The sample for Android

    /// `testdata/ios/group.peopleface` is what this app writes, and an Android test adds it. To write it again:
    ///
    ///     PEOPLEFACE_WRITE_SAMPLE=1 swift test --filter ForAndroidIsWhatThisAppWrites
    @Test func groupFileForAndroidIsWhatThisAppWrites() async throws {
        let expected = try Shared.expectedGroups(version: Schema.version)[0]
        let new = try await AppDatabase.open(at: folder.file("new.db"))
        try insert([expected], into: new)
        let id = try await new.queue.read { try #require(try Queries.groups($0).first).id }
        try await new.writeGroup(id, includeNotes: true, to: file)

        if ProcessInfo.processInfo.environment["PEOPLEFACE_WRITE_SAMPLE"] == "1" {
            try Data(contentsOf: file).write(to: Shared.iosGroupFile)
        }
        let (written, sample) = try (entries(file), entries(Shared.iosGroupFile))
        #expect(written.map(\.name) == sample.map(\.name))
        #expect(written.map(\.data) == sample.map(\.data))

        try await new.deleteGroup(id)
        _ = try await new.addGroup(from: Shared.iosGroupFile)
        #expect(try storedGroups(new) == [expected])
    }
}
