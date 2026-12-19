import Foundation
import GRDB

/// Adds rows. Each function returns the id of the new row.
enum Inserts {
    static func group(_ db: Database, name: String, notes: String, icon: Data? = nil) throws -> Int64 {
        try insert(db, into: "origin_groups", ["name": name, "notes": notes, "icon": icon])
    }

    static func tag(_ db: Database, groupId: Int64, name: String, color: Int32) throws -> Int64 {
        try insert(db, into: "tags", ["group_id": groupId, "name": name, "color": color])
    }

    static func family(
        _ db: Database, groupId: Int64, name: String, notes: String, tagId: Int64?, sortOrder: Int
    ) throws -> Int64 {
        try insert(db, into: "families", [
            "group_id": groupId, "name": name, "notes": notes, "tag_id": tagId, "sort_order": sortOrder,
        ])
    }

    static func person(
        _ db: Database, familyId: Int64, name: String, role: Role, notes: String, isPlaceholder: Bool, sortOrder: Int
    ) throws -> Int64 {
        try insert(db, into: "persons", [
            "family_id": familyId, "name": name, "role": role, "role_label": "", "notes": notes,
            "is_placeholder": isPlaceholder, "sort_order": sortOrder,
        ])
    }

    static func photo(_ db: Database, personId: Int64, image: Data, thumb: Data) throws -> Int64 {
        try insert(db, into: "photos", ["person_id": personId, "image": image, "thumb": thumb])
    }

    private static func insert(
        _ db: Database, into table: String, _ values: [String: (any DatabaseValueConvertible)?]
    ) throws -> Int64 {
        var values = values
        values["created_at"] = Int64(Date.now.timeIntervalSince1970 * 1000)
        // Sorted, so that the same statement is prepared only once.
        let columns = values.keys.sorted()
        try db.cachedStatement(sql: """
            INSERT INTO \(table) (\(columns.joined(separator: ", ")))
            VALUES (\(columns.map { ":\($0)" }.joined(separator: ", ")))
            """).execute(arguments: StatementArguments(values))
        return db.lastInsertedRowID
    }
}

/// Changes rows.
enum Updates {
    static func setThumbnail(_ db: Database, personId: Int64, photoId: Int64?) throws {
        try db.execute(
            sql: "UPDATE persons SET thumbnail_photo_id = ? WHERE id = ?", arguments: [photoId, personId])
    }
}
