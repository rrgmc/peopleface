import Foundation
import GRDB
import Testing
@testable import PeopleFaceCore

/// SplitMix64: always the same numbers for the same seed.
private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64

    init(_ seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

struct QuizTests {
    private let folder: TemporaryFolder
    private let database: AppDatabase

    init() async throws {
        folder = try TemporaryFolder()
        database = try await AppDatabase.open(at: folder.file("test.db"))
    }

    /// Adds a group with one family and returns the id of the group.
    @discardableResult
    private func addGroup(
        adults: [String] = [], children: [String] = [], placeholders: [String] = [], photos: Int = 1
    ) async throws -> Int64 {
        try await database.queue.write { db in
            let group = try Inserts.group(db, name: "G", notes: "")
            let family = try Inserts.family(db, groupId: group, name: "", notes: "", tagId: nil, sortOrder: 1)
            let people = adults.map { ($0, Role.adult, false) } + children.map { ($0, .child, false) }
                + placeholders.map { ($0, .adult, true) }
            for (name, role, isPlaceholder) in people {
                let id = try Inserts.person(
                    db, familyId: family, name: name, role: role, notes: "", isPlaceholder: isPlaceholder,
                    sortOrder: 1)
                for _ in 0..<photos { _ = try Inserts.photo(db, personId: id, image: Data([1]), thumb: Data([1])) }
            }
            return group
        }
    }

    private func quiz(_ groupId: Int64? = nil, seed: UInt64 = 1) async throws -> Quiz {
        try await database.quiz(groupId: groupId, random: SeededRandom(seed))
    }

    /// The names that a quiz asks for, which show up within a few questions.
    private func askedNames(_ groupId: Int64? = nil) async throws -> Set<String> {
        var quiz = try await quiz(groupId)
        var names: Set<String> = []
        for _ in 0..<100 {
            if let question = quiz.question { names.insert(question.person.person.name) }
            quiz.next()
        }
        return names
    }

    @Test func asksAboutPeopleWithPhotosAndRealNames() async throws {
        let school = try await addGroup(adults: ["Teresa"], children: ["Bento"], placeholders: ["Pai"])
        let club = try await addGroup(adults: ["Ana"])
        let empty = try await addGroup(adults: ["Rui"], photos: 0)
        #expect(try await askedNames(school) == ["Bento", "Teresa"])
        #expect(try await askedNames(club) == ["Ana"])
        #expect(try await askedNames(empty) == [])
        #expect(try await askedNames() == ["Ana", "Bento", "Teresa"])

        // Neither is an option.
        var quiz = try await quiz()
        for _ in 0..<20 {
            #expect(Set(try #require(quiz.question).options.map(\.person.name)) == ["Ana", "Bento", "Teresa"])
            quiz.next()
        }
    }

    @Test func optionsHaveTheTargetAndUniqueNames() async throws {
        try await addGroup(children: ["Ana", "Bia", "Caio", "Duda", "Eva", "ANA", "bia"])
        let people = try await database.queue.read { try Queries.allPersonRows($0) }
        let target = people[0]
        var random = SeededRandom(1)
        var positions: Set<Int> = []
        for _ in 0..<100 {
            let options = Quiz.options(for: target, among: people, using: &random)
            #expect(options.count == 4)
            #expect(Set(options.map { $0.person.name.lowercased() }).count == 4)
            positions.insert(try #require(options.firstIndex(of: target)))
        }
        #expect(positions == [0, 1, 2, 3])
    }

    @Test func wrongOptionsPreferTheSameRole() async throws {
        try await addGroup(adults: ["Rui", "Teresa", "Marcos", "Sara"], children: ["Ana", "Bia", "Caio"])
        let people = try await database.queue.read { try Queries.allPersonRows($0) }
        var random = SeededRandom(1)
        for target in people {
            for _ in 0..<20 {
                let options = Quiz.options(for: target, among: people, using: &random)
                let sameRole = options.filter { $0.person.role == target.person.role }.count
                // There are only three children, so an adult joins them.
                #expect(options.count == 4 && sameRole == (target.person.role == .adult ? 4 : 3))
            }
        }
    }

    @Test func nobodyToAsk() async throws {
        var quiz = try await quiz()
        #expect(quiz.question == nil && !quiz.canUseChoices && quiz.mode == .flashcard)
        quiz.next()
        quiz.reveal()
        quiz.choose(1)
        quiz.grade(knewIt: true)
        #expect(quiz.question == nil && !quiz.isRevealed && quiz.answer == nil && quiz.total == 0)
    }

    @Test func onePersonHasOnlyFlashcards() async throws {
        try await addGroup(adults: ["Ana"])
        var quiz = try await quiz()
        #expect(!quiz.canUseChoices && quiz.mode == .flashcard)
        quiz.mode = .choices
        #expect(quiz.mode == .flashcard)
        quiz.reveal()
        quiz.grade(knewIt: true)
        // The same person again, hidden.
        #expect(quiz.question?.person.person.name == "Ana" && !quiz.isRevealed && quiz.total == 1)
    }

    @Test func twoPeopleTakeTurnsWithTwoOptions() async throws {
        try await addGroup(adults: ["Ana", "Rui"])
        var quiz = try await quiz()
        #expect(quiz.canUseChoices && quiz.mode == .choices)
        for _ in 0..<20 {
            let question = try #require(quiz.question)
            #expect(question.options.count == 2)
            quiz.next()
            #expect(quiz.question?.person.id != question.person.id)
        }
    }

    @Test func peopleWithTheSameNameAreNotOptionsForEachOther() async throws {
        try await addGroup(adults: ["Ana", "ana"])
        let quiz = try await quiz()
        #expect(quiz.canUseChoices)
        #expect(quiz.question?.options == [try #require(quiz.question?.person)])
    }

    @Test func firstChoiceIsScored() async throws {
        try await addGroup(adults: ["Ana", "Rui", "Teresa"])
        var quiz = try await quiz()
        var question = try #require(quiz.question)
        let wrong = try #require(question.options.first { $0.id != question.person.id })
        quiz.choose(wrong.id)
        quiz.choose(question.person.id)
        #expect(quiz.answer == wrong.id && quiz.isRevealed && quiz.correct == 0 && quiz.total == 1)
        #expect(quiz.question == question)

        quiz.next()
        #expect(quiz.answer == nil && !quiz.isRevealed && quiz.total == 1)
        question = try #require(quiz.question)
        quiz.choose(question.person.id)
        #expect(quiz.answer == question.person.id && quiz.correct == 1 && quiz.total == 2)
    }

    @Test func flashcardsAreScoredByTheUser() async throws {
        try await addGroup(adults: ["Ana", "Rui"])
        var quiz = try await quiz()
        quiz.mode = .flashcard
        let first = try #require(quiz.question)
        quiz.grade(knewIt: true) // Not before the name was shown.
        #expect(quiz.question == first && quiz.total == 0)
        quiz.reveal()
        #expect(quiz.isRevealed && quiz.total == 0)
        quiz.grade(knewIt: true)
        #expect(quiz.question != first && !quiz.isRevealed && quiz.correct == 1 && quiz.total == 1)
        quiz.reveal()
        quiz.grade(knewIt: false)
        #expect(quiz.correct == 1 && quiz.total == 2 && quiz.mode == .flashcard)
    }

    @Test func changingTheModeDoesNotScoreAQuestionTwice() async throws {
        try await addGroup(adults: ["Ana", "Rui"])
        var quiz = try await quiz()
        let first = try #require(quiz.question)
        quiz.choose(first.person.id)
        quiz.mode = .flashcard
        #expect(quiz.question == first && quiz.isRevealed)
        quiz.grade(knewIt: true)
        #expect(quiz.question != first && quiz.correct == 1 && quiz.total == 1)
    }

    @Test func anyPhotoOfThePersonIsShown() async throws {
        try await addGroup(adults: ["Ana", "Rui"], photos: 3)
        var quiz = try await quiz()
        var shown: [Int64: Set<Int64>] = [:]
        for _ in 0..<100 {
            let question = try #require(quiz.question)
            shown[question.person.id, default: []].insert(question.photoId)
            quiz.next()
        }
        for (person, photos) in shown {
            let stored = try await database.queue.read { try Queries.photoThumbs($0, personId: person).map(\.id) }
            #expect(photos == Set(stored))
        }
        #expect(shown.count == 2)
    }

    @Test func sameRandomNumbersGiveTheSameQuiz() async throws {
        try await addGroup(adults: ["Ana", "Rui", "Teresa", "Marcos", "Sara"], photos: 2)
        func questions(seed: UInt64) async throws -> [Quiz.Question?] {
            var quiz = try await quiz(seed: seed)
            return (0..<10).map { _ in
                defer { quiz.next() }
                return quiz.question
            }
        }
        #expect(try await questions(seed: 7) == questions(seed: 7))
        #expect(try await questions(seed: 7) != questions(seed: 8))
    }
}
