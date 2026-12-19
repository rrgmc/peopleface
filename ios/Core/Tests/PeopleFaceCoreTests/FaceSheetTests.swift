import Foundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers
@testable import PeopleFaceCore

struct FaceSheetTests {
    private typealias Person = FaceSheet.Person
    private typealias Section = FaceSheet.Section

    private static func open(_ sheet: FaceSheet) throws -> PDFDocument {
        try #require(PDFDocument(data: sheet.pdf()))
    }

    /// The text of the PDF with every run of white space as one space.
    private static func text(_ document: PDFDocument) -> String {
        (document.string ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    @Test func groupOfTheDatabaseIsWrittenWithoutNotes() async throws {
        let folder = try TemporaryFolder()
        let database = try await AppDatabase.open(at: folder.copyOfSample(6))
        let group = try #require(try Shared.expectedGroups(version: 6).first { $0.name == "Colégio Aurora" })
        let id = try #require(try await database.queue.read { try Queries.groups($0) }
            .first { $0.group.name == group.name }?.id)
        let file = folder.file("sheet.pdf")
        try await database.writeFaceSheet(groupId: id, individualsTitle: "Individuals", to: file)

        let document = try #require(PDFDocument(url: file))
        #expect(document.pageCount == 1)
        let size = try #require(document.page(at: 0)).bounds(for: .mediaBox).size
        #expect(size == CGSize(width: 595, height: 842))
        let text = Self.text(document)
        let people = group.families.flatMap(\.people)
        for name in [group.name] + people.map(\.name) { #expect(text.contains(name), "\(name)") }
        let notes = ([group.notes] + group.families.map(\.notes) + people.map(\.notes)).filter { !$0.isEmpty }
        #expect(!notes.isEmpty)
        for note in notes { #expect(!text.contains(note), "\(note)") }
    }

    @Test func missingGroupFails() async throws {
        let folder = try TemporaryFolder()
        let database = try await AppDatabase.open(at: folder.copyOfSample(6))
        let kind = await errorKind { () async throws(DatabaseFileError) in
            try await database.writeFaceSheet(groupId: 999, individualsTitle: "", to: folder.file("sheet.pdf"))
        }
        #expect(kind == "failed")
        #expect(try !folder.names().contains("sheet.pdf"))
    }

    @Test func individualsComeFirstSortedByNameWithTheirOwnTags() async throws {
        let folder = try TemporaryFolder()
        let database = try await AppDatabase.open(at: folder.file("new.db"))
        func person(_ name: String) -> SharedGroup.Person {
            .init(name: name, role: "ADULT", notes: "", placeholder: false, photos: [], thumbnail: nil)
        }
        try insert(
            [
                SharedGroup(
                    name: "Club", notes: "", icon: false, tags: [.init(name: "Bus", color: -1)],
                    families: [
                        .init(name: "Souza", notes: "", tag: 0, people: [person("Rui"), person("Eva")]),
                        .init(name: "Lima", notes: "", tag: 0, people: [person("Zeca")]),
                        .init(name: "Nobody", notes: "", tag: nil, people: []),
                        .init(name: "", notes: "", tag: nil, people: [person("Ângela")]),
                    ])
            ], into: database)
        let sheet = try await database.queue.read { db in
            try FaceSheet(
                groupName: "Club", individualsTitle: "Individuals", families: Queries.families(db, groupId: 1),
                people: Queries.personRows(db, groupId: 1))
        }
        let bus = FaceSheet.Tag(name: "Bus", color: -1)
        #expect(sheet == FaceSheet(
            title: "Club",
            sections: [
                Section(title: "Individuals", people: [
                    Person(name: "Ângela", role: .adult), Person(name: "Zeca", role: .adult, tag: bus),
                ]),
                Section(title: "Souza", tag: bus, people: [
                    Person(name: "Rui", role: .adult), Person(name: "Eva", role: .adult),
                ]),
            ]))
    }

    @Test func emptyGroupHasOnePageWithItsName() throws {
        let document = try Self.open(
            FaceSheet(groupName: "Club", individualsTitle: "Individuals", families: [], people: []))
        #expect(document.pageCount == 1)
        #expect(Self.text(document) == "Club")
    }

    @Test func manyPeopleGoOverSeveralPages() throws {
        let thumb = try Shared.picture("0-thumb")
        let people = (1...200).map { Person(name: "P\($0)x", role: .child, thumb: thumb) }
        let sheet = FaceSheet(title: "Club", sections: [Section(title: "All", people: people)])
        let document = try Self.open(sheet)
        #expect(document.pageCount == layoutSheet([200]).last!.page + 1)
        #expect(document.pageCount > 3)
        let text = Self.text(document)
        for person in people { #expect(text.contains(person.name)) }
        #expect(text.ranges(of: "Club").count == 1)
        #expect(text.ranges(of: "All").count == 1)
    }

    @Test func longTextsAreCutAndLineBreaksRemoved() throws {
        let long = String(repeating: "Maximiliana ", count: 20) + "End"
        let tag = FaceSheet.Tag(name: long, color: -14_776_091)
        let document = try Self.open(FaceSheet(title: long + long, sections: [
            Section(title: long, tag: tag, people: [
                Person(name: long, role: .adult, tag: tag),
                Person(name: String(repeating: "W", count: 500), role: .adult),
                Person(name: "Ana\nLu", role: .adult),
                Person(name: "", role: .adult, tag: .init(name: "", color: 0)),
            ])
        ]))
        let text = Self.text(document)
        // PDFKit leaves the drawn "…" out of the text.
        #expect(text.contains("Maximiliana"))
        #expect(!text.contains("End"))
        #expect(text.contains("Ana Lu"))
    }

    @Test func otherScriptsHaveGlyphs() throws {
        let names = ["山田太郎", "Мария", "Ελένη", "김민준"]
        let document = try Self.open(FaceSheet(title: "Club", sections: [
            Section(title: "", people: names.map { Person(name: $0, role: .adult) })
        ]))
        let text = Self.text(document)
        for name in names { #expect(text.contains(name), "\(name)") }
    }

    @Test func facesAreUprightAndDamagedPicturesBecomeFigures() throws {
        // Red above blue, and wider than high with green sides, which are cut off.
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let bitmap = try #require(CGContext(
            data: nil, width: 300, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        for (color, rect) in [
            ([0, 1, 0], CGRect(x: 0, y: 0, width: 300, height: 100)),
            ([1, 0, 0], CGRect(x: 100, y: 50, width: 100, height: 50)),
            ([0, 0, 1], CGRect(x: 100, y: 0, width: 100, height: 50)),
        ] as [([CGFloat], CGRect)] {
            bitmap.setFillColor(CGColor(srgbRed: color[0], green: color[1], blue: color[2], alpha: 1))
            bitmap.fill(rect)
        }
        let jpeg = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil))
        let secret = "Secret place"
        CGImageDestinationAddImage(target, try #require(bitmap.makeImage()), [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: secret]
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(target))
        #expect((jpeg as Data).range(of: Data(secret.utf8)) != nil)

        let pdf = try FaceSheet(title: "", sections: [
            Section(title: "", people: [
                Person(name: "", role: .adult, thumb: jpeg as Data),
                Person(name: "", role: .adult, thumb: Data("no picture".utf8)),
            ])
        ]).pdf()
        // The picture is in the PDF as a JPEG, but without what else its file said.
        #expect(pdf.range(of: Data("DCTDecode".utf8)) != nil)
        #expect(pdf.range(of: Data(secret.utf8)) == nil)

        let page = try #require(PDFDocument(data: pdf)?.page(at: 0)?.pageRef)
        let canvas = try #require(CGContext(
            data: nil, width: 595, height: 842, bitsPerComponent: 8, bytesPerRow: 595 * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        canvas.drawPDFPage(page)
        let pixels = try #require(canvas.data).assumingMemoryBound(to: UInt8.self)
        func pixel(_ x: CGFloat, _ y: CGFloat) -> [Int] {
            let start = (Int(y) * 595 + Int(x)) * 4
            return (0..<3).map { Int(pixels[start + $0]) }
        }
        let centerX = SheetSize.margin + SheetSize.cellWidth / 2
        let centerY = SheetSize.margin + SheetSize.headerHeight + SheetSize.titleHeight + 2 + 32
        func isClose(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) < 30 } }
        #expect(isClose(pixel(centerX, centerY - 15), [255, 0, 0]))
        #expect(isClose(pixel(centerX, centerY + 15), [0, 0, 255]))
        #expect(isClose(pixel(centerX - 28, centerY - 6), [255, 0, 0]))
        // The shoulders of the figure.
        #expect(isClose(pixel(centerX + SheetSize.cellWidth, centerY + 10), [0x8A, 0x84, 0x78]))
    }
}
