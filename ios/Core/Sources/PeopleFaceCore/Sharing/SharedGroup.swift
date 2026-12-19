/// One group as it travels between phones: the content of `group.json` in a group file, without the `format` and
/// `version` (see "Contract 1" in `ios/PLAN.md`). The names of the coding keys are those of the file.
///
/// Decoding only checks that every key is there and has the right type. `GroupFileReader` checks the rest.
struct SharedGroup: Codable, Equatable, Sendable {
    var name: String
    var notes: String
    var hasIcon: Bool
    var tags: [Tag]
    var families: [Family]

    var people: [Person] { families.flatMap(\.people) }

    struct Tag: Codable, Equatable, Sendable {
        var name: String
        /// ARGB as a signed number, as in the database.
        var color: Int32
    }

    struct Family: Codable, Equatable, Sendable {
        var name: String
        var notes: String
        /// A position in `tags`.
        var tag: Int?
        var people: [Person]
    }

    struct Person: Codable, Equatable, Sendable {
        var name: String
        var role: Role
        var notes: String
        var placeholder: Bool
        /// Numbers of photos in the group file.
        var photos: [Int]
        /// The one of `photos` used as the person's picture.
        var thumbnail: Int?
    }

    enum CodingKeys: String, CodingKey {
        case name, notes, tags, families
        case hasIcon = "icon"
    }
}
