import Foundation
import GRDB

/// The read queries of the Android app: the SQL is that of `Daos.kt`, and the sorting by name that of
/// `Repository.kt`. Each one can be used in a `ValueObservation`.
enum Queries {
    private static let personRowSelect = """
        SELECT p.*, ph.thumb AS thumb, f.name AS family_name, g.id AS group_id, g.name AS group_name,
            t.name AS tag_name, t.color AS tag_color
        FROM persons p
        JOIN families f ON f.id = p.family_id
        JOIN origin_groups g ON g.id = f.group_id
        LEFT JOIN photos ph ON ph.id = p.thumbnail_photo_id
        LEFT JOIN tags t ON t.id = f.tag_id
        """

    /// Adults first, then children in their chosen order.
    private static let personOrder = """
        CASE p.role WHEN 'ADULT' THEN 0 ELSE 1 END,
        p.sort_order, p.id
        """

    // MARK: Groups

    static func groups(_ db: Database) throws -> [GroupWithCounts] {
        try GroupWithCounts.fetchAll(db, sql: """
            SELECT g.*,
                (SELECT COUNT(*) FROM families f WHERE f.group_id = g.id) AS family_count,
                (SELECT COUNT(*) FROM persons p JOIN families f ON f.id = p.family_id WHERE f.group_id = g.id) AS person_count
            FROM origin_groups g ORDER BY g.name COLLATE NOCASE
            """).sortedByName { $0.group.name }
    }

    static func group(_ db: Database, id: Int64) throws -> GroupRecord? {
        try GroupRecord.fetchOne(db, sql: "SELECT * FROM origin_groups WHERE id = ?", arguments: [id])
    }

    // MARK: Families

    /// In the order set by dragging, then by name.
    static func families(_ db: Database, groupId: Int64) throws -> [FamilyRecord] {
        try FamilyRecord.fetchAll(
            db,
            sql: "SELECT * FROM families WHERE group_id = ? ORDER BY name COLLATE NOCASE, id",
            arguments: [groupId]
        )
        .sortedByName { $0.name }
        .sorted { $0.sortOrder < $1.sortOrder }
    }

    static func family(_ db: Database, id: Int64) throws -> FamilyRecord? {
        try FamilyRecord.fetchOne(db, sql: "SELECT * FROM families WHERE id = ?", arguments: [id])
    }

    static func maxFamilySortOrder(_ db: Database, groupId: Int64) throws -> Int32 {
        try Int32.fetchOne(
            db,
            sql: "SELECT COALESCE(MAX(sort_order), 0) FROM families WHERE group_id = ?",
            arguments: [groupId]
        ) ?? 0
    }

    // MARK: Tags

    static func tags(_ db: Database, groupId: Int64) throws -> [TagRecord] {
        try TagRecord.fetchAll(
            db,
            sql: "SELECT * FROM tags WHERE group_id = ? ORDER BY name COLLATE NOCASE, id",
            arguments: [groupId]
        )
        .sortedByName { $0.name }
    }

    // MARK: Persons

    static func personRows(_ db: Database, groupId: Int64) throws -> [PersonRow] {
        try PersonRow.fetchAll(
            db,
            sql: "\(personRowSelect) WHERE f.group_id = ? ORDER BY \(personOrder)",
            arguments: [groupId]
        )
    }

    static func personRows(_ db: Database, familyId: Int64) throws -> [PersonRow] {
        try PersonRow.fetchAll(
            db,
            sql: "\(personRowSelect) WHERE p.family_id = ? ORDER BY \(personOrder)",
            arguments: [familyId]
        )
    }

    static func personRow(_ db: Database, id: Int64) throws -> PersonRow? {
        try PersonRow.fetchOne(db, sql: "\(personRowSelect) WHERE p.id = ?", arguments: [id])
    }

    static func allPersonRows(_ db: Database) throws -> [PersonRow] {
        try PersonRow.fetchAll(db, sql: "\(personRowSelect) ORDER BY p.name COLLATE NOCASE")
            .sortedByName { $0.person.name }
    }

    /// People with a real name (not a placeholder) and at least one photo. Without `groupId`, those of
    /// all groups.
    static func personRowsWithPhotos(_ db: Database, groupId: Int64?) throws -> [PersonRow] {
        try PersonRow.fetchAll(
            db,
            sql: """
                \(personRowSelect)
                WHERE p.is_placeholder = 0
                  AND EXISTS (SELECT 1 FROM photos x WHERE x.person_id = p.id)
                  AND (:groupId = 0 OR f.group_id = :groupId)
                """,
            arguments: ["groupId": groupId ?? 0]
        )
    }

    static func person(_ db: Database, id: Int64) throws -> PersonRecord? {
        try PersonRecord.fetchOne(db, sql: "SELECT * FROM persons WHERE id = ?", arguments: [id])
    }

    static func maxPersonSortOrder(_ db: Database, familyId: Int64) throws -> Int32 {
        try Int32.fetchOne(
            db,
            sql: "SELECT COALESCE(MAX(sort_order), 0) FROM persons WHERE family_id = ?",
            arguments: [familyId]
        ) ?? 0
    }

    // MARK: Photos

    static func photoThumbs(_ db: Database, personId: Int64) throws -> [PhotoThumb] {
        try PhotoThumb.fetchAll(
            db,
            sql: "SELECT id, thumb FROM photos WHERE person_id = ? ORDER BY created_at, id",
            arguments: [personId]
        )
    }

    static func photoImage(_ db: Database, id: Int64) throws -> Data? {
        try Data.fetchOne(db, sql: "SELECT image FROM photos WHERE id = ?", arguments: [id])
    }

    static func randomImage(_ db: Database, personId: Int64) throws -> Data? {
        try Data.fetchOne(
            db,
            sql: "SELECT image FROM photos WHERE person_id = ? ORDER BY RANDOM() LIMIT 1",
            arguments: [personId]
        )
    }

    static func firstPhotoId(_ db: Database, personId: Int64) throws -> Int64? {
        try Int64.fetchOne(
            db,
            sql: "SELECT id FROM photos WHERE person_id = ? ORDER BY created_at, id LIMIT 1",
            arguments: [personId]
        )
    }

    static func personId(_ db: Database, ofPhoto id: Int64) throws -> Int64? {
        try Int64.fetchOne(db, sql: "SELECT person_id FROM photos WHERE id = ?", arguments: [id])
    }
}
