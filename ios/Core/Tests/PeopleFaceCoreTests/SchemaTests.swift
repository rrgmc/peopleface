import Foundation
import GRDB
import Testing
@testable import PeopleFaceCore

struct SchemaTests {
    /// A schema file that Room exported from the Android app.
    struct RoomSchema: Decodable {
        struct File: Decodable { var database: RoomSchema }
        struct Entity: Decodable {
            var tableName: String
            var createSql: String
            var fields: [Field]
            var primaryKey: PrimaryKey
            var indices: [Index]?
            var foreignKeys: [ForeignKey]?
        }
        struct Field: Decodable {
            var columnName: String
            var affinity: String
            var notNull: Bool?
            var defaultValue: String?
        }
        struct PrimaryKey: Decodable { var columnNames: [String] }
        struct Index: Decodable {
            var name: String
            var unique: Bool
            var columnNames: [String]
            var createSql: String
        }
        struct ForeignKey: Decodable {
            var table: String
            var onDelete: String
            var onUpdate: String
            var columns: [String]
            var referencedColumns: [String]
        }

        var version: Int
        var identityHash: String
        var entities: [Entity]
        var setupQueries: [String]

        init(version: Int) throws {
            let data = try Data(contentsOf: Shared.schemas.appending(path: "\(version).json"))
            self = try JSONDecoder().decode(File.self, from: data).database
        }

        var createSql: [String] {
            entities.flatMap { entity in
                ([entity.createSql] + (entity.indices ?? []).map(\.createSql))
                    .map { $0.replacingOccurrences(of: "${TABLE_NAME}", with: entity.tableName) }
            }
        }
    }

    /// Fails when Android has a newer version: then this package needs the new SQL and a migration.
    @Test func sqlIsThatOfTheNewestAndroidVersion() throws {
        let newest = try #require(Shared.versions.last)
        #expect(Schema.version == newest)
        let room = try RoomSchema(version: newest)
        #expect(Schema.createSql == room.createSql)
        #expect(Schema.setupQueries == room.setupQueries)
        #expect(Schema.tables.sorted() == room.entities.map(\.tableName).sorted())
        #expect(Migrations.steps.count == newest - 1)
    }

    @Test func newDatabaseHasTheNewestSchema() async throws {
        let folder = try TemporaryFolder()
        let database = try await AppDatabase.open(at: folder.file("new/peopleface.db"))
        try expectNewestSchema(database)
        #expect(try storedGroups(database).isEmpty)
    }

    @Test(arguments: Shared.versions)
    func migratedDatabaseHasTheNewestSchema(version: Int) async throws {
        let folder = try TemporaryFolder()
        // Made from the schema file of that version, like a database of the Android app.
        let old = try RoomSchema(version: version)
        try await DatabaseQueue(path: folder.file("old.db").path()).write { db in
            for sql in old.createSql + old.setupQueries { try db.execute(sql: sql) }
            try Schema.setVersion(version, db)
        }
        try expectNewestSchema(try await AppDatabase.open(at: folder.file("old.db")))
    }

    private func expectNewestSchema(_ database: AppDatabase) throws {
        let room = try RoomSchema(version: Shared.versions.last!)
        try database.queue.read { db in
            #expect(try Schema.version(of: db) == room.version)
            #expect(
                try String.fetchAll(db, sql: "SELECT identity_hash FROM room_master_table WHERE id = 42")
                    == [room.identityHash])
            for entity in room.entities {
                let shape = try TableShape(of: entity.tableName, in: db)
                #expect(shape.columns == Set(entity.fields.map { field in
                    TableShape.Column(
                        name: field.columnName, type: field.affinity, notNull: field.notNull ?? false,
                        defaultValue: field.defaultValue,
                        isPrimaryKey: entity.primaryKey.columnNames.contains(field.columnName))
                }))
                #expect(shape.indexes == Set((entity.indices ?? []).map {
                    TableShape.Index(name: $0.name, isUnique: $0.unique, columns: $0.columnNames)
                }))
                #expect(shape.foreignKeys == Set((entity.foreignKeys ?? []).map {
                    TableShape.ForeignKey(
                        table: $0.table, onDelete: $0.onDelete, onUpdate: $0.onUpdate,
                        from: $0.columns[0], to: $0.referencedColumns[0])
                }))
            }
        }
    }

    @Test func connectionKeepsOneFileAndChecksForeignKeys() async throws {
        let folder = try TemporaryFolder()
        let database = try await AppDatabase.open(at: folder.file("peopleface.db"))
        try await database.queue.writeWithoutTransaction { db in
            let journalMode = try String.fetchOne(db, sql: "PRAGMA journal_mode")
            let foreignKeys = try Bool.fetchOne(db, sql: "PRAGMA foreign_keys")
            #expect(journalMode == "truncate")
            #expect(foreignKeys == true)
        }
    }
}
