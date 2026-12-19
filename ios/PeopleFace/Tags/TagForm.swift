import PeopleFaceCore
import SwiftUI

/// Adds or edits a tag: a short name and a color.
struct TagForm: View {
    let database: AppDatabase
    let groupId: Int64
    /// Without a tag, a new one is added.
    let tag: TagRecord?

    @State private var name: String
    @State private var color: Int32
    @FocusState private var isNameFocused: Bool
    private let oldColor: Int32

    init(database: AppDatabase, groupId: Int64, tag: TagRecord?, newColor: Int32) {
        self.database = database
        self.groupId = groupId
        self.tag = tag
        oldColor = tag?.color ?? newColor
        _name = State(initialValue: tag?.name ?? "")
        _color = State(initialValue: oldColor)
    }

    var body: some View {
        EditSheet(
            title: tag == nil ? "New tag" : "Edit tag", hasChanges: name != tag?.name ?? "" || color != oldColor,
            canSave: !name.isBlank, save: save
        ) {
            Section {
                TextField("Short name", text: $name)
                    .nameInput()
                    .focused($isNameFocused)
                    .onChange(of: name) { name = TagRecord.shortened(name) }
            } footer: {
                HStack {
                    if !name.isBlank { TagChip(name: name, color: color) }
                    Spacer()
                    Text(verbatim: "\(name.utf16.count) / \(TagRecord.maxNameLength)")
                }
            }
            Section("Color") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
                    ForEach(TagColor.choices, id: \.self) { choice in
                        ColorButton(color: TagColor(choice), isSelected: choice == color) { color = choice }
                    }
                }
            }
        }
        .onAppear { isNameFocused = tag == nil }
    }

    private func save() async throws {
        if let tag {
            try await database.updateTag(tag.id, name: name, color: color)
        } else {
            _ = try await database.addTag(groupId: groupId, name: name, color: color)
        }
    }
}

private struct ColorButton: View {
    let color: TagColor
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            Circle()
                .fill(Color(color))
                .overlay {
                    if isSelected {
                        // The size of the circle is fixed too.
                        Image(systemName: "checkmark")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(color.needsDarkText ? .black : .white)
                    }
                }
                .padding(4)
                .overlay { if isSelected { Circle().strokeBorder(.primary, lineWidth: 2) } }
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: UIColor(Color(color)).accessibilityName))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
