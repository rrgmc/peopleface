import Foundation
import GRDB

/// Practice of names: it shows a photo of a random person and asks for the name. It starts with the first question,
/// and goes on for as long as the user likes.
public struct Quiz: Sendable {
    public enum Mode: Sendable {
        /// Choose the name among up to four.
        case choices
        /// Try to remember the name, then see it and tell whether it was known.
        case flashcard
    }

    public struct Question: Equatable, Sendable {
        public let person: PersonRow
        /// One of the photos of the person. Read it with `AppDatabase.photoImage`.
        public let photoId: Int64
        /// The person and up to three others with different names, in random order.
        public let options: [PersonRow]
    }

    struct Candidate: Sendable {
        let row: PersonRow
        let photoIds: [Int64]
    }

    private let candidates: [Candidate]
    private var random: AnyRandom

    /// It stays `.flashcard` when there are too few people for choices. It can change during a question.
    public var mode: Mode {
        didSet { if !canUseChoices { mode = .flashcard } }
    }
    /// It is `nil` only when there is nobody to ask about.
    public private(set) var question: Question?
    /// The id of the person chosen among the options of this question.
    public private(set) var answer: Int64?
    /// Whether the name may be shown.
    public private(set) var isRevealed = false
    public private(set) var correct = 0
    public private(set) var total = 0

    /// Multiple choice needs at least two people.
    public var canUseChoices: Bool { candidates.count >= 2 }

    init(candidates: [Candidate], random: any RandomNumberGenerator & Sendable) {
        self.candidates = candidates.filter { !$0.photoIds.isEmpty }
        self.random = AnyRandom(base: random)
        mode = self.candidates.count >= 2 ? .choices : .flashcard
        next()
    }

    /// Asks about another person, or about the same one if there is nobody else.
    public mutating func next() {
        let others = candidates.filter { $0.row.id != question?.person.id }
        guard let target = (others.isEmpty ? candidates : others).randomElement(using: &random),
            let photoId = target.photoIds.randomElement(using: &random)
        else { return }
        question = Question(
            person: target.row, photoId: photoId,
            options: Self.options(for: target.row, among: candidates.map(\.row), using: &random))
        answer = nil
        isRevealed = false
    }

    /// Chooses one of the options and reveals the name. Only the first answer to a question counts.
    public mutating func choose(_ personId: Int64) {
        guard let question, answer == nil else { return }
        answer = personId
        isRevealed = true
        score(personId == question.person.id)
    }

    /// Shows the name of a flashcard.
    public mutating func reveal() {
        if question != nil { isRevealed = true }
    }

    /// Scores a revealed flashcard and asks the next question. A question that was already answered by choosing an
    /// option is not scored again.
    public mutating func grade(knewIt: Bool) {
        guard isRevealed else { return }
        if answer == nil { score(knewIt) }
        next()
    }

    private mutating func score(_ isCorrect: Bool) {
        total += 1
        if isCorrect { correct += 1 }
    }

    /// The target and others with different names, ignoring case. People of the same role are preferred, so that it
    /// isn't too easy.
    static func options(
        for target: PersonRow, among people: [PersonRow], count: Int = 4, using random: inout some RandomNumberGenerator
    ) -> [PersonRow] {
        var names: Set = [target.person.name.lowercased()]
        let others = people
            .filter { $0.id != target.id && names.insert($0.person.name.lowercased()).inserted }
            .shuffled(using: &random)
        let sameRole = others.filter { $0.person.role == target.person.role }
        let otherRole = others.filter { $0.person.role != target.person.role }
        return ([target] + (sameRole + otherRole).prefix(count - 1)).shuffled(using: &random)
    }
}

/// Lets the quiz hold any random source, as an `any` value cannot be passed on as a generator itself.
private struct AnyRandom: RandomNumberGenerator, Sendable {
    var base: any RandomNumberGenerator & Sendable

    mutating func next() -> UInt64 { base.next() }
}

private struct PhotoOwner: Decodable, FetchableRecord {
    var id: Int64
    var personId: Int64

    enum CodingKeys: String, CodingKey {
        case id
        case personId = "person_id"
    }
}

extension AppDatabase {
    /// A quiz about the people of a group, or of all groups without `groupId`. It asks about people with a photo and a
    /// real name, as they are now: later changes do not affect it.
    public func quiz(
        groupId: Int64? = nil, random: any RandomNumberGenerator & Sendable = SystemRandomNumberGenerator()
    ) async throws -> Quiz {
        let candidates = try await queue.read { db in
            let photos = try PhotoOwner.fetchAll(db, sql: "SELECT id, person_id FROM photos ORDER BY person_id, id")
            let photoIds = Dictionary(grouping: photos, by: \.personId)
            return try Queries.personRowsWithPhotos(db, groupId: groupId).map { row in
                Quiz.Candidate(row: row, photoIds: (photoIds[row.id] ?? []).map(\.id))
            }
        }
        return Quiz(candidates: candidates, random: random)
    }
}
