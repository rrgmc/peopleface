import CoreGraphics
import Foundation
import GRDB
import ImageIO
import Testing
import UniformTypeIdentifiers
import ZIPFoundation
@testable import PeopleFaceCore

struct GroupFileTests {
    private let folder: TemporaryFolder
    /// The database of the app, with one group of its own.
    private let database: AppDatabase
    private let current = SharedGroup(name: "Book club", notes: "Old data", icon: true, tags: [], families: [])

    init() async throws {
        folder = try TemporaryFolder()
        database = try await AppDatabase.open(at: folder.file("peopleface.db"))
        try insert([current], into: database)
    }

    // MARK: Files for the tests

    /// A group file with one person, who has photo 0. Each test changes what it is about.
    private struct File {
        var json = """
            {"format":"peopleface-group","version":1,"name":"Club A","notes":"","icon":true,
             "tags":[{"name":"Bus","color":-14776091}],
             "families":[{"name":"Silva","notes":"","tag":0,"people":[
               {"name":"Bia","role":"CHILD","notes":"","placeholder":false,"photos":[0],"thumbnail":0}]}]}
            """
        var entries: [(name: String, data: Data)]

        init() throws {
            entries = [
                ("photos/0.jpg", try Shared.picture("0")), ("thumbs/0.jpg", try Shared.picture("0-thumb")),
                ("icon.jpg", try Shared.picture("icon")),
            ]
        }

        mutating func replace(_ old: String, _ new: String) {
            #expect(json.contains(old))
            json = json.replacingOccurrences(of: old, with: new)
        }

        mutating func set(_ name: String, _ data: Data?) {
            let position = entries.firstIndex { $0.name == name } ?? entries.endIndex
            entries.removeAll { $0.name == name }
            if let data { entries.insert((name, data), at: position) }
        }

        func write(to url: URL, compression: CompressionMethod = .deflate) throws {
            try? FileManager.default.removeItem(at: url)
            let archive = try Archive(url: url, accessMode: .create, pathEncoding: nil)
            for (name, data) in entries + [("group.json", Data(json.utf8))] {
                try archive.addEntry(
                    with: name, type: .file, uncompressedSize: Int64(data.count), compressionMethod: compression
                ) { position, size in
                    data.subdata(in: Int(position)..<Int(position) + size)
                }
            }
        }
    }

    /// The kind of error when the file is added, or nil. An error must leave the database as it was.
    private func addError(_ url: URL, sourceLocation: SourceLocation = #_sourceLocation) async throws -> String? {
        do throws(GroupFileError) {
            _ = try await database.addGroup(from: url)
            return nil
        } catch {
            #expect(try storedGroups(database) == [current], sourceLocation: sourceLocation)
            let rows = try await database.queue.read { db in
                try ["tags", "families", "persons", "photos"].map {
                    try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \($0)")
                }
            }
            #expect(rows == [0, 0, 0, 0], sourceLocation: sourceLocation)
            return error.kind
        }
    }

    private func addError(
        _ change: (inout File) throws -> Void, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> String? {
        var file = try File()
        try change(&file)
        let url = folder.file("test.peopleface")
        try file.write(to: url)
        return try await addError(url, sourceLocation: sourceLocation)
    }

    private func picture(width: Int, height: Int, type: UTType = .jpeg) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let data = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(target))
        return data as Data
    }

    // MARK: Adding

    @Test func sampleIsAddedAsANewGroup() async throws {
        let expected = try Shared.expectedGroups(version: 6)[0]
        let id = try await database.addGroup(from: Shared.groupFile)
        #expect(try storedGroups(database) == [current, expected])
        #expect(try await database.queue.read { try Queries.group($0, id: id)?.name } == "Colégio Aurora")
        let createdAt = try await database.queue.read { try Queries.group($0, id: id)?.createdAt }
        #expect(abs(Double(try #require(createdAt)) / 1000 - Date.now.timeIntervalSince1970) < 60)

        // Once more makes a second copy.
        #expect(try await database.addGroup(from: Shared.groupFile) != id)
        #expect(try storedGroups(database) == [current, expected, expected])
    }

    @Test func previewShowsTheSample() async throws {
        let expected = try Shared.expectedGroups(version: 6)[0]
        let preview = try await database.previewGroup(at: Shared.groupFile)
        #expect(preview.name == expected.name)
        #expect(try preview.icon == Shared.picture("icon"))
        #expect(preview.familyCount == expected.families.count && preview.personCount == expected.people.count)
        let withFace = expected.people.filter { $0.thumbnail != nil }.prefix(5)
        #expect(preview.faces.map(\.role.rawValue) == withFace.map(\.role))
        #expect(try preview.faces.map(\.thumb) == withFace.map { try Shared.picture("\($0.thumbnail!)-thumb") })
        #expect(!preview.nameExists)
        #expect(try storedGroups(database) == [current])

        try await database.queue.write { try $0.execute(sql: "UPDATE origin_groups SET name = 'COLÉGIO aurora'") }
        #expect(try await database.previewGroup(at: Shared.groupFile).nameExists)
    }

    @Test func unknownKeysAndEntriesAreIgnored() async throws {
        #expect(try await addError { file in
            file.replace("\"version\":1", "\"version\":1,\"later\":{\"a\":[1]}")
            file.replace("\"placeholder\":false", "\"placeholder\":false,\"birthday\":\"2015-01-01\"")
            file.set("../../evil.txt", Data("x".utf8))
            file.set("photos/7.jpg", Data("not used".utf8))
        } == nil)
        #expect(try folder.names().subtracting(["peopleface.db", "peopleface.db-journal"]) == ["test.peopleface"])
    }

    @Test func tagAndThumbnailAreOptional() async throws {
        #expect(try await addError { file in
            file.replace("\"tag\":0,", "\"tag\":null,")
            file.replace(",\"thumbnail\":0", "")
        } == nil)
        let added = try #require(try storedGroups(database).last)
        #expect(added.families[0].tag == nil && added.people[0].thumbnail == nil && added.people[0].photos == [0])
    }

    @Test func storedEntriesAreRead() async throws {
        try File().write(to: folder.file("stored.peopleface"), compression: .none)
        #expect(try await addError(folder.file("stored.peopleface")) == nil)
    }

    // MARK: Refusing

    @Test func newerVersionIsNotCalledDamaged() async throws {
        #expect(try await addError { $0.json = #"{"format":"peopleface-group","version":2}"# } == "newerVersion")
        #expect(try await addError { $0.replace("\"version\":1", "\"version\":2") } == "newerVersion")
        #expect(try await addError { $0.json = #"{"format":"other","version":2}"# } == "notAGroup")
    }

    @Test func otherFilesAreRefused() async throws {
        let contents = [
            Data(), Data("SQLite format 3\0".utf8), Data("PK".utf8), try Shared.picture("0"),
            try Data(contentsOf: Shared.database(version: 6)),
        ]
        for content in contents {
            try content.write(to: folder.file("other"))
            #expect(try await addError(folder.file("other")) == "notAGroup")
        }
        #expect(try await addError(folder.file("missing")) == "failed")
    }

    @Test(arguments: [
        ("\"format\":\"peopleface-group\",", ""), ("\"version\":1", "\"version\":\"one\""),
        ("\"name\":\"Club A\"", "\"name\":\" \\n\""), ("\"name\":\"Club A\",", ""), ("\"name\":\"Club A\"", "\"name\":3"),
        ("\"notes\":\"\",\"icon\"", "\"icon\""), ("\"icon\":true,", ""), ("\"color\":-14776091", "\"color\":4280191205"),
        ("\"tag\":0", "\"tag\":1"), ("\"tag\":0", "\"tag\":-1"), ("\"tag\":0", "\"tag\":\"Bus\""),
        ("\"role\":\"CHILD\"", "\"role\":\"ROBOT\""), ("\"placeholder\":false,", ""),
        ("\"photos\":[0],", ""), ("\"photos\":[0]", "\"photos\":[1]"), ("\"photos\":[0]", "\"photos\":[0,-1]"),
        ("\"thumbnail\":0", "\"thumbnail\":1"), ("]}]}", "]}]"),
    ])
    func wrongContentIsRefused(old: String, new: String) async throws {
        #expect(try await addError { $0.replace(old, new) } == "notAGroup")
    }

    @Test func missingPicturesAreRefused() async throws {
        for name in ["photos/0.jpg", "thumbs/0.jpg", "icon.jpg"] {
            #expect(try await addError { $0.set(name, nil) } == "notAGroup", "\(name)")
            #expect(try await addError { $0.set(name, Data("not a picture".utf8)) } == "notAGroup", "\(name)")
        }
    }

    @Test func nothingIsAddedWhenTheLastPictureIsBad() async throws {
        let bad = folder.file("bad.peopleface")
        try FileManager.default.copyItem(at: Shared.groupFile, to: bad)
        do {
            let archive = try Archive(url: bad, accessMode: .update, pathEncoding: nil)
            try archive.remove(try #require(archive["thumbs/4.jpg"]))
        }
        #expect(try await addError(bad) == "notAGroup")
    }

    // MARK: Limits

    @Test func pictureSizesAreLimited() async throws {
        let small = try picture(width: 512, height: 512)
        #expect(try await addError { $0.set("photos/0.jpg", try picture(width: 513, height: 10)) } == "notAGroup")
        #expect(try await addError { $0.set("thumbs/0.jpg", try picture(width: 10, height: 513)) } == "notAGroup")
        #expect(try await addError { $0.set("icon.jpg", try picture(width: 600, height: 600)) } == "notAGroup")
        #expect(try await addError { $0.set("photos/0.jpg", try picture(width: 9, height: 9, type: .png)) } == "notAGroup")

        func padded(_ bytes: Int) -> Data { small + Data(count: bytes - small.count) }
        #expect(try await addError { $0.set("photos/0.jpg", padded(1024 * 1024 + 1)) } == "notAGroup")
        #expect(try await addError { $0.set("thumbs/0.jpg", padded(256 * 1024 + 1)) } == "notAGroup")
        #expect(try await addError { $0.set("icon.jpg", padded(256 * 1024 + 1)) } == "notAGroup")
        #expect(try await addError {
            $0.set("photos/0.jpg", padded(1024 * 1024))
            $0.set("thumbs/0.jpg", padded(256 * 1024))
        } == nil)
    }

    @Test func textsAndPhotosAreLimited() async throws {
        #expect(try await addError { $0.replace("Silva", String(repeating: "a", count: 100_001)) } == "notAGroup")
        // Each of these is one character, but two UTF-16 units.
        #expect(try await addError { $0.replace("Bia", String(repeating: "😀", count: 50_001)) } == "notAGroup")
        let photos = Array(repeating: "0", count: 10_001).joined(separator: ",")
        #expect(try await addError { $0.replace("[0]", "[\(photos)]") } == "notAGroup")
        #expect(try await addError { $0.replace("}]}]}", "}]}]" + String(repeating: " ", count: 16 << 20) + "}") }
            == "notAGroup")
        #expect(try await addError { $0.replace("Bia", String(repeating: "😀", count: 50_000)) } == nil)
    }

    /// The zip says the picture is small, but much more comes out.
    @Test(arguments: [true, false])
    func wrongSizesInTheZipDoNotHelp(isCompressed: Bool) async throws {
        var file = try File()
        let size = 50_000_000
        file.set("photos/0.jpg", try Shared.picture("0") + Data(count: size - Shared.picture("0").count))
        let url = folder.file("bomb.peopleface")
        try file.write(to: url, compression: isCompressed ? .deflate : .none)
        var bytes = try Data(contentsOf: url)
        let real = withUnsafeBytes(of: UInt32(size).littleEndian) { Data($0) }
        let small = withUnsafeBytes(of: UInt32(9000).littleEndian) { Data($0) }
        // The uncompressed size, in the local header and in the central directory.
        for (signature, offset) in [("PK\u{3}\u{4}", 22), ("PK\u{1}\u{2}", 24)] {
            var start = bytes.startIndex
            while let found = bytes.range(of: Data(signature.utf8), in: start..<bytes.endIndex) {
                let field = found.lowerBound + offset..<found.lowerBound + offset + 4
                if bytes[field] == real { bytes.replaceSubrange(field, with: small) }
                start = found.upperBound
            }
        }
        try bytes.write(to: url)
        #expect(try await addError(url) == "notAGroup")
    }

    @Test func duplicateEntriesAreRefused() async throws {
        #expect(try await addError { $0.entries.append($0.entries[0]) } == "notAGroup")
    }

    // MARK: Damaged files

    @Test func truncatedFilesAreRefused() async throws {
        let sample = try Data(contentsOf: Shared.groupFile)
        for size in stride(from: 1, to: sample.count, by: 997) {
            try sample.prefix(size).write(to: folder.file("part"))
            #expect(try await addError(folder.file("part")) == "notAGroup", "\(size) bytes")
        }
    }

    /// The zip says that the compressed data is shorter than it is.
    @Test func dataThatEndsTooEarlyIsRefused() async throws {
        var file = try File()
        var noise = SystemRandomNumberGenerator()
        file.set("photos/0.jpg", try Shared.picture("0") + Data((0..<200_000).map { _ in UInt8.random(in: 0...255, using: &noise) }))
        let url = folder.file("test.peopleface")
        try file.write(to: url)
        var bytes = try Data(contentsOf: url)
        // Cuts the compressed size of the first entry to a whole number of read buffers.
        let found = try #require(bytes.range(of: Data("PK\u{1}\u{2}".utf8)))
        let field = found.lowerBound + 20..<found.lowerBound + 24
        bytes.replaceSubrange(field, with: withUnsafeBytes(of: UInt32(32 * 1024).littleEndian) { Data($0) })
        try bytes.write(to: url)
        #expect(try await addError(url) == "notAGroup")
    }

    /// Changes single bytes everywhere in a file. Reading it may fail, but never crash, hang, or add something
    /// other than the original pictures.
    @Test func changedBytesNeverCrash() async throws {
        let url = folder.file("test.peopleface")
        try File().write(to: url)
        let original = try Data(contentsOf: url)
        let directory = try #require(original.range(of: Data("PK\u{1}\u{2}".utf8))).lowerBound
        let pictures = try [Shared.picture("0"), Shared.picture("0-thumb"), Shared.picture("icon")]
        let positions = Array(0..<60) + Array(stride(from: 60, to: directory, by: 211)) + Array(directory..<original.count)
        for position in positions {
            for value in [0, 0xFF, original[position] ^ 0x01] as [UInt8] {
                var bytes = original
                bytes[position] = value
                try bytes.write(to: url)
                do throws(GroupFileError) {
                    let read = try await readPictures(url)
                    #expect(read == pictures || read == pictures.dropLast(), "byte \(position) as \(value)")
                } catch {
                    #expect(error.kind != "failed", "byte \(position) as \(value)")
                }
            }
        }
    }

    private func readPictures(_ url: URL) async throws(GroupFileError) -> [Data] {
        try await inBackground(mapError: { GroupFileError($0) }) {
            let reader = try GroupFileReader(url: url)
            return try [reader.photo(0), reader.thumb(0), reader.icon()].compactMap { $0 }
        }
    }

    // MARK: Receiving

    @Test func receivedFileIsCopied() async throws {
        let copy = folder.file("copy.peopleface")
        try await GroupFile.receive(Shared.groupFile, as: copy)
        #expect(try Data(contentsOf: copy) == Data(contentsOf: Shared.groupFile))
    }

    @Test func fileThatCannotBeReceivedLeavesNoCopy() async throws {
        let copy = folder.file("copy.peopleface")
        func error(_ source: URL, maxBytes: Int = GroupFile.maxFileBytes) async -> String? {
            do throws(GroupFileError) {
                try await GroupFile.receive(source, as: copy, maxBytes: maxBytes)
                return nil
            } catch {
                return error.kind
            }
        }
        let size = try Data(contentsOf: Shared.groupFile).count
        #expect(await error(folder.file("missing")) == "failed")
        #expect(await error(folder.url) == "notAGroup")
        #expect(await error(Shared.groupFile, maxBytes: size - 1) == "notAGroup")
        #expect(!FileManager.default.fileExists(atPath: copy.path()))
        #expect(await error(Shared.groupFile, maxBytes: size) == nil)
    }
}
