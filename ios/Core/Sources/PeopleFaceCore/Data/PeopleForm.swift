/// What is typed on the screen that adds several people at once.
public struct PeopleForm: Equatable, Sendable {
    public enum Target: Hashable, Sendable {
        case newFamily(groupId: Int64)
        /// With the number of adults that are in the family already.
        case family(Int64, adults: Int)
        /// Each person becomes a family of one.
        case individuals(groupId: Int64)
    }

    public struct Row: Identifiable, Equatable, Sendable {
        public let id: Int
        public var name = ""
        public var role: Role
        public var isPlaceholder = false
    }

    public let target: Target
    /// Only used for a new family.
    public var familyName = ""
    /// There is always an empty row at the end, so the next person can just be typed in.
    public var rows: [Row] = [] {
        didSet { if rows.last?.name.isBlank != true { addRow() } }
    }
    private var nextId = 0

    /// Suggests two adults, or fewer if the family has some, and then a child.
    public init(_ target: Target) {
        self.target = target
        let adults = switch target {
        case .newFamily: 2
        case .family(_, let adults): max(2 - adults, 0)
        case .individuals: 0
        }
        for _ in 0..<adults { addRow(.adult) }
        addRow()
    }

    /// People added on their own are mostly adults, and those added to a family mostly children.
    private mutating func addRow(_ role: Role? = nil) {
        let usual: Role = if case .individuals = target { .adult } else { .child }
        let row = Row(id: nextId, role: role ?? usual)
        nextId += 1
        rows.append(row)
    }

    /// Whether something was typed.
    public var hasChanges: Bool { hasFamilyName || rows.contains { !$0.name.isEmpty } }
    public var canSave: Bool { hasFamilyName || rows.contains { !$0.name.isBlank } }

    private var hasFamilyName: Bool {
        if case .newFamily = target { !familyName.isBlank } else { false }
    }
}

extension AppDatabase {
    /// Adds what is in the form. Rows without a name are ignored. Returns the id of the new family, if it is for one.
    public func add(_ form: PeopleForm) async throws -> Int64? {
        let people = form.rows.map { NewPerson(name: $0.name, role: $0.role, isPlaceholder: $0.isPlaceholder) }
        switch form.target {
        case .newFamily(let groupId):
            return try await addFamily(groupId: groupId, name: form.familyName, people: people)
        case .family(let id, _):
            try await addPeople(familyId: id, people)
        case .individuals(let groupId):
            try await addIndividuals(groupId: groupId, people)
        }
        return nil
    }
}
