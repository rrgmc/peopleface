import PeopleFaceCore
import SwiftUI

/// One group: its families, each with the faces of its people.
struct GroupView: View {
    let database: AppDatabase
    let groupId: Int64

    @AppStorage(FaceSize.key) private var faceSize = FaceSize.normal
    @State private var isConfirmingDelete = false
    @Environment(Navigation.self) private var navigation

    var body: some View {
        ObservedDetail(route: .group(groupId), values: { database.group(groupId) }) { content in
            list(content)
                .navigationTitle(content.group.name)
                .toolbar {
                    ToolbarItem(placement: .principal) { title(content.group) }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("New family", systemImage: "plus") {
                            navigation.sheet = .addPeople(.newFamily(groupId: groupId))
                        }
                        menu(content)
                    }
                }
                .deleteConfirmation(
                    "Delete group?", isPresented: $isConfirmingDelete,
                    message: "\"\(content.group.name)\" and all its families, people and photos will be deleted."
                ) {
                    Task {
                        if await navigation.save({ try await database.deleteGroup(groupId) }) {
                            navigation.close([.group(groupId)])
                        }
                    }
                }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func menu(_ content: GroupContent) -> some View {
        Menu("More options", systemImage: "ellipsis") {
            let peopleCount = content.individuals.count + content.families.map(\.members.count).reduce(0, +)
            Button("Quiz", systemImage: "person.fill.questionmark") {
                navigation.path.append(.quiz(groupId: groupId, groupName: content.group.name))
            }
            if peopleCount > 0 {
                PhotoSourceMenu(use: .group(groupId)) { Label("Faces from a photo", systemImage: "camera") }
                Button("Share group", systemImage: "square.and.arrow.up") {
                    navigation.sheet = .shareGroup(content.group, peopleCount: peopleCount)
                }
            }
            addIndividualsButton
            Button("Tags", systemImage: "tag") { navigation.sheet = .tags(groupId: groupId) }
            Picker("Face size", systemImage: "person.crop.circle", selection: $faceSize) {
                ForEach(FaceSize.allCases) { Text($0.label) }
            }
            .pickerStyle(.menu)
            Section {
                PhotoSourceMenu(use: .groupIcon(groupId)) {
                    Label(content.group.icon == nil ? "Set icon" : "Change icon", systemImage: "photo")
                }
                if content.group.icon != nil {
                    Button("Remove icon", systemImage: "xmark.circle") {
                        Task { _ = await navigation.save { try await database.setGroupIcon(groupId, nil) } }
                    }
                }
            }
            Section {
                Button("Edit", systemImage: "pencil") { navigation.sheet = .editGroup(content.group) }
                Button("Delete", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
            }
        }
    }

    private var addIndividualsButton: some View {
        Button("Add individuals", systemImage: "person.badge.plus") {
            navigation.sheet = .addPeople(.individuals(groupId: groupId))
        }
    }

    private func title(_ group: GroupRecord) -> some View {
        HStack(spacing: 8) {
            if group.icon != nil { GroupIcon(icon: group.icon, baseSize: 28) }
            Text(group.name)
                .font(.headline)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func list(_ content: GroupContent) -> some View {
        List {
            if !content.group.notes.isBlank {
                Section { Text(content.group.notes) }
            }
            if content.individuals.isEmpty && content.families.isEmpty {
                Text("No families yet. A family can also be a single person.")
                    .foregroundStyle(.secondary)
            }
            // One-person families are shown together, and have no row of their own.
            if !content.individuals.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Individuals")
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                            Spacer()
                            addIndividualsButton
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                        }
                        Faces(people: content.individuals, size: faceSize, showsTags: true)
                    }
                }
            }
            Section {
                ReorderableRows(items: content.families) { order in
                    await navigation.save { try await database.reorderFamilies(groupId: groupId, order) }
                } row: {
                    FamilyRow(family: $0, faceSize: faceSize)
                }
            }
        }
        .listRowSpacing(8)
        .listSectionSpacing(8)
    }
}

/// The name of a family, which opens it, and the faces of its people, which open the person.
private struct FamilyRow: View {
    let family: FamilyContent
    let faceSize: FaceSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // A link would make the whole row one button.
            RouteButton(route: .family(family.id)) {
                HStack(spacing: 8) {
                    Text(family.displayTitle)
                        .font(.headline)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let tag = family.tag {
                        TagChip(tag)
                            .layoutPriority(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward")
                        .font(.footnote.bold())
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 32)
                .contentShape(.rect)
            }
            if !family.members.isEmpty {
                Faces(people: family.members, size: faceSize)
            }
        }
    }
}

/// The faces of people, with their names. Each one opens the person.
private struct Faces: View {
    let people: [PersonRow]
    let size: FaceSize
    /// Shows the tag of each person's family on their picture.
    var showsTags = false

    /// Larger text gets more room, and with it a larger face.
    @ScaledMetric(relativeTo: .caption) private var textScale = 1.0

    var body: some View {
        let scale = min(max(textScale, 1), 2)
        FlowLayout {
            ForEach(people) { row in
                RouteButton(route: .person(row.id)) {
                    VStack(spacing: 4) {
                        face(row, size: size.avatar * scale)
                        PersonName(person: row.person)
                            .font(.caption)
                            .lineLimit(1)
                    }
                    .frame(width: size.width * scale)
                    .contentShape(.rect)
                }
                .accessibilityValue(showsTags ? row.tagName ?? "" : "")
            }
        }
    }

    @ViewBuilder private func face(_ row: PersonRow, size: CGFloat) -> some View {
        let avatar = Avatar(thumb: row.thumb, role: row.person.role, size: size)
        if showsTags, let name = row.tagName, let color = row.tagColor {
            // Mostly below the picture, so the face stays visible.
            avatar
                .padding(.bottom, 10)
                .overlay(alignment: .bottom) {
                    TagChip(name: name, color: color, isCompact: true)
                        .accessibilityHidden(true) // The button says it after the name.
                }
        } else {
            avatar
        }
    }
}

/// Opens a screen, like `NavigationLink`, but several of them can be in one row of a list.
private struct RouteButton<Label: View>: View {
    let route: Route
    @ViewBuilder let label: Label
    @Environment(Navigation.self) private var navigation

    var body: some View {
        Button { navigation.path.append(route) } label: { label }
            .buttonStyle(.plain)
    }
}
