import Foundation
import GRDB

// The rows of the five tables. Times are milliseconds since 1970. The rows are decoded with `Decodable`,
// which throws when a value has the wrong type, where GRDB's `row["column"]` would crash.

/// Where people are from: a school, a club, and so on.
public struct GroupRecord: Decodable, FetchableRecord, Identifiable, Equatable, Sendable {
    public var id: Int64
    public var name: String
    public var notes: String
    /// An optional square picture (a JPEG of thumbnail size) shown next to the name.
    public var icon: Data?
    public var createdAt: Int64

    enum CodingKeys: String, CodingKey {
        case id, name, notes, icon
        case createdAt = "created_at"
    }
}

/// A short colored label for families of a group, such as "Bus".
public struct TagRecord: Decodable, FetchableRecord, Identifiable, Equatable, Sendable {
    public var id: Int64
    public var groupId: Int64
    public var name: String
    /// The background color: ARGB in a signed 32-bit integer, so opaque colors are negative.
    public var color: Int32
    public var createdAt: Int64

    enum CodingKeys: String, CodingKey {
        case id, name, color
        case groupId = "group_id"
        case createdAt = "created_at"
    }
}

public struct FamilyRecord: Decodable, FetchableRecord, Identifiable, Equatable, Sendable {
    public var id: Int64
    public var groupId: Int64
    /// Optional, such as "Silva". When it is blank, the names of the members are shown instead.
    public var name: String
    public var notes: String
    /// An optional tag of the same group.
    public var tagId: Int64?
    public var createdAt: Int64
    /// The position in the group, set by dragging. Families that were never dragged can all have 0.
    public var sortOrder: Int32

    enum CodingKeys: String, CodingKey {
        case id, name, notes
        case groupId = "group_id"
        case tagId = "tag_id"
        case createdAt = "created_at"
        case sortOrder = "sort_order"
    }
}

public enum Role: String, Decodable, DatabaseValueConvertible, Sendable {
    case adult = "ADULT"
    case child = "CHILD"
}

public struct PersonRecord: Decodable, FetchableRecord, Identifiable, Equatable, Sendable {
    public var id: Int64
    public var familyId: Int64
    public var name: String
    public var role: Role
    /// No longer used, and always written as an empty string.
    public var roleLabel: String
    public var notes: String
    public var thumbnailPhotoId: Int64?
    public var sortOrder: Int32
    public var createdAt: Int64
    /// The name is only a label such as "Dad" until the real name is known. It is shown, but left out of
    /// search and the quiz.
    public var isPlaceholder: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, role, notes
        case familyId = "family_id"
        case roleLabel = "role_label"
        case thumbnailPhotoId = "thumbnail_photo_id"
        case sortOrder = "sort_order"
        case createdAt = "created_at"
        case isPlaceholder = "is_placeholder"
    }
}

/// A face cropped from a larger photo. Both pictures are JPEG files.
public struct PhotoRecord: Decodable, FetchableRecord, Identifiable, Equatable, Sendable {
    public var id: Int64
    public var personId: Int64
    public var image: Data
    public var thumb: Data
    public var createdAt: Int64

    enum CodingKeys: String, CodingKey {
        case id, image, thumb
        case personId = "person_id"
        case createdAt = "created_at"
    }
}

/// A group with the number of families and people in it.
public struct GroupWithCounts: Decodable, FetchableRecord, Identifiable, Equatable, Sendable {
    public var group: GroupRecord
    public var familyCount: Int
    public var personCount: Int

    public var id: Int64 { group.id }

    enum CodingKeys: String, CodingKey {
        case familyCount = "family_count"
        case personCount = "person_count"
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        group = try GroupRecord(from: decoder)
        familyCount = try values.decode(Int.self, forKey: .familyCount)
        personCount = try values.decode(Int.self, forKey: .personCount)
    }
}

/// A person with its thumbnail, the names of its family and group, and the tag of its family.
public struct PersonRow: Decodable, FetchableRecord, Identifiable, Equatable, Sendable {
    public var person: PersonRecord
    public var thumb: Data?
    public var familyName: String
    public var groupId: Int64
    public var groupName: String
    public var tagName: String?
    public var tagColor: Int32?

    public var id: Int64 { person.id }

    enum CodingKeys: String, CodingKey {
        case thumb
        case familyName = "family_name"
        case groupId = "group_id"
        case groupName = "group_name"
        case tagName = "tag_name"
        case tagColor = "tag_color"
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        person = try PersonRecord(from: decoder)
        thumb = try values.decodeIfPresent(Data.self, forKey: .thumb)
        familyName = try values.decode(String.self, forKey: .familyName)
        groupId = try values.decode(Int64.self, forKey: .groupId)
        groupName = try values.decode(String.self, forKey: .groupName)
        tagName = try values.decodeIfPresent(String.self, forKey: .tagName)
        tagColor = try values.decodeIfPresent(Int32.self, forKey: .tagColor)
    }
}

/// The thumbnail of one photo.
public struct PhotoThumb: Decodable, FetchableRecord, Identifiable, Equatable, Sendable {
    public var id: Int64
    public var thumb: Data
}
