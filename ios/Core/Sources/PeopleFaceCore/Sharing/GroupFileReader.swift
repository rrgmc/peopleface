import Foundation
import ZIPFoundation

/// Reads a group file. It comes from someone else, so everything in it is checked and limited in size before use,
/// and nothing is unpacked to disk. What is wrong with the file itself throws `notAGroup` or `newerVersion`.
///
/// Use it on one thread only.
final class GroupFileReader {
    let group: SharedGroup

    private let contents: ZipContents

    init(url: URL) throws {
        contents = try ZipContents(url: url)
        let json = try contents.read(GroupFile.groupEntry, maxBytes: GroupFile.maxGroupBytes)
        group = try Self.parse(json)
    }

    func photo(_ number: Int) throws -> Data {
        try picture(GroupFile.photoEntry(number), maxBytes: GroupFile.maxPhotoBytes)
    }

    func thumb(_ number: Int) throws -> Data {
        try picture(GroupFile.thumbEntry(number), maxBytes: GroupFile.maxThumbBytes)
    }

    func icon() throws -> Data? {
        guard group.hasIcon else { return nil }
        return try picture(GroupFile.iconEntry, maxBytes: GroupFile.maxThumbBytes)
    }

    private func picture(_ name: String, maxBytes: Int) throws -> Data {
        let data = try contents.read(name, maxBytes: maxBytes)
        guard GroupFile.isSmallPicture(data) else { throw GroupFileError.notAGroup }
        return data
    }

    // MARK: group.json

    private struct Header: Decodable {
        var format: String
        var version: Int
    }

    private static func parse(_ json: Data) throws -> SharedGroup {
        let decoder = JSONDecoder()
        // First only these two: the rest of a newer file may look different.
        guard let header = try? decoder.decode(Header.self, from: json), header.format == GroupFile.format else {
            throw GroupFileError.notAGroup
        }
        if header.version > GroupFile.version { throw GroupFileError.newerVersion }
        guard let group = try? decoder.decode(SharedGroup.self, from: json), isValid(group) else {
            throw GroupFileError.notAGroup
        }
        return group
    }

    private static func isValid(_ group: SharedGroup) -> Bool {
        func fits(_ texts: String...) -> Bool { texts.allSatisfy { $0.utf16.count <= GroupFile.maxTextLength } }
        let people = group.people
        return !group.name.isBlank && fits(group.name, group.notes)
            && group.tags.allSatisfy { fits($0.name) }
            && group.families.allSatisfy { family in
                fits(family.name, family.notes) && family.tag.map(group.tags.indices.contains) ?? true
            }
            && people.allSatisfy { person in
                fits(person.name, person.notes) && person.thumbnail.map(person.photos.contains) ?? true
            }
            && people.reduce(0) { $0 + $1.photos.count } <= GroupFile.maxPhotos
    }
}

/// The entries of a zip file from someone else, found by name and read into memory with a limit.
private final class ZipContents {
    private let archive: Archive
    private let entries: [String: Entry]
    private var unpackedBytes = 0

    private static let bufferSize = 16 * 1024
    /// A group file has at most two entries for each photo, and two more. Others are ignored, up to a point.
    private static let maxEntries = 4 * GroupFile.maxPhotos
    /// Pictures hardly shrink in a zip. Content far larger than the file is there to fill the phone.
    private static let maxUnpackedBytes = 2 * GroupFile.maxFileBytes

    init(url: URL) throws {
        let size = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[.size] as? Int
        guard let size, size <= GroupFile.maxFileBytes else { throw GroupFileError.notAGroup }
        guard let archive = try? Archive(url: url, accessMode: .read, pathEncoding: nil) else { throw GroupFileError.notAGroup }
        // Looking up a name in the archive goes through all entries every time, so that is done once, here.
        var entries: [String: Entry] = [:]
        var count = 0
        for entry in archive {
            count += 1
            guard count <= Self.maxEntries, entries.updateValue(entry, forKey: entry.path) == nil else {
                throw GroupFileError.notAGroup
            }
        }
        self.archive = archive
        self.entries = entries
    }

    /// The limits are on the bytes that really come out, because the sizes written in the zip can be wrong.
    func read(_ name: String, maxBytes: Int) throws -> Data {
        guard let entry = entries[name], entry.uncompressedSize <= maxBytes else { throw GroupFileError.notAGroup }
        var data = Data()
        // Each step uses up a buffer of input or fills one of output. Damaged data can make steps without end.
        var stepsLeft = 2 * (maxBytes / Self.bufferSize + 4)
        do {
            let checksum = try archive.extract(entry, bufferSize: Self.bufferSize) { chunk in
                stepsLeft -= 1
                guard stepsLeft > 0, data.count + chunk.count <= maxBytes else { throw GroupFileError.notAGroup }
                data.append(chunk)
            }
            guard checksum == entry.checksum else { throw GroupFileError.notAGroup }
        } catch {
            throw GroupFileError.notAGroup
        }
        unpackedBytes += data.count
        guard unpackedBytes <= Self.maxUnpackedBytes else { throw GroupFileError.notAGroup }
        return data
    }
}
