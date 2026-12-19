import PeopleFaceCore
import SwiftUI

/// One person, with all their photos.
struct PersonView: View {
    let database: AppDatabase
    let personId: Int64

    @State private var isConfirmingDelete = false
    @Environment(Navigation.self) private var navigation

    var body: some View {
        ObservedDetail(route: .person(personId), values: { database.person(personId) }) { content in
            ScrollView {
                VStack(spacing: 24) {
                    PersonHeader(database: database, row: content.row)
                    photos(content)
                }
                .padding()
            }
            .navigationTitle(content.row.person.name)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Edit", systemImage: "pencil") { navigation.sheet = .editPerson(content.row.person) }
                    Button("Delete", systemImage: "trash") { isConfirmingDelete = true }
                }
            }
            .deleteConfirmation(
                "Delete person?", isPresented: $isConfirmingDelete,
                message: "\(content.row.person.name) and all their photos will be deleted."
            ) {
                Task {
                    if await navigation.save({ try await database.deletePerson(personId) }) {
                        navigation.close([.person(personId)])
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func photos(_ content: PersonContent) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // One above the other when very large text leaves no room beside each other.
            ViewThatFits(in: .horizontal) {
                HStack {
                    photosTitle(content)
                    Spacer()
                    addPhotoMenu
                }
                VStack(alignment: .leading) {
                    photosTitle(content)
                    addPhotoMenu
                }
            }
            if content.photos.isEmpty {
                Text("No photos yet. Add a photo and the app will cut out the face.")
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                ForEach(Array(content.photos.enumerated()), id: \.element.id) { index, photo in
                    let isThumbnail = photo.id == content.row.person.thumbnailPhotoId
                    Button { 
                        navigation.sheet = .photo(photo, personId: personId, isThumbnail: isThumbnail)
                    } label: {
                        PhotoImage(database: database, photoId: photo.id, thumb: photo.thumb)
                            .clipShape(.rect(cornerRadius: 8))
                            .overlay { if isThumbnail { ThumbnailMark() } }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Photo \(index + 1) of \(content.photos.count)"))
                    .accessibilityValue(isThumbnail ? Text("Thumbnail") : Text(verbatim: ""))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func photosTitle(_ content: PersonContent) -> some View {
        Text("Photos (\(content.photos.count))")
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }

    private var addPhotoMenu: some View {
        PhotoSourceMenu(use: .person(personId)) { Label("Add photo", systemImage: "camera") }
            .buttonStyle(.bordered)
    }
}

/// The face, name, family and notes of a person.
private struct PersonHeader: View {
    let database: AppDatabase
    let row: PersonRow
    @Environment(Navigation.self) private var navigation

    var body: some View {
        let person = row.person
        VStack(spacing: 12) {
            Group {
                if let photoId = person.thumbnailPhotoId {
                    PhotoImage(database: database, photoId: photoId, thumb: row.thumb)
                        .frame(width: 200, height: 200)
                        .clipShape(.circle)
                } else {
                    Avatar(thumb: nil, role: person.role, size: 200)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 4) {
                PersonName(person: person)
                    .font(.title.bold())
                    .accessibilityLabel(Text(person.name)) // The next line says whether it is a placeholder.
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: joined(
                    person.role.label, person.isPlaceholder ? String(localized: "Placeholder name") : "",
                    row.familyName, row.groupName))
                    .foregroundStyle(.secondary)
            }
            // One above the other when very large text leaves no room beside each other.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { familyAndTag }
                VStack(spacing: 12) { familyAndTag }
            }
            .buttonStyle(.bordered)
            if !person.notes.isBlank { Text(person.notes) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var familyAndTag: some View {
        // Also the way to one-person families, which have no row of their own in the group.
        NavigationLink(value: Route.family(row.person.familyId)) {
            Label("Family", systemImage: "person.2")
        }
        // The tag of the family.
        Button { navigation.sheet = .chooseTag(familyId: row.person.familyId) } label: {
            Label {
                if let name = row.tagName, let color = row.tagColor {
                    TagChip(name: name, color: color)
                } else {
                    Text("Tag")
                }
            } icon: {
                Image(systemName: "tag")
            }
        }
        .accessibilityLabel(Text("Tag"))
        .accessibilityValue(row.tagName ?? "")
    }
}

/// Marks the photo that is shown as the person's picture.
private struct ThumbnailMark: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .strokeBorder(.tint, lineWidth: 3)
            .overlay(alignment: .topTrailing) {
                Image(systemName: "star.fill")
                    .foregroundStyle(.tint)
                    .padding(8)
            }
    }
}

/// One photo, as large as the screen allows, with what can be done with it.
struct PhotoView: View {
    let database: AppDatabase
    let photo: PhotoThumb
    let personId: Int64
    /// Whether it is the picture of the person already.
    let isThumbnail: Bool

    @State private var isConfirmingDelete = false
    @State private var hasFailed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PhotoImage(database: database, photoId: photo.id, thumb: photo.thumb)
                .clipShape(.rect(cornerRadius: 12))
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Close") { dismiss() }
                    }
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button("Delete", systemImage: "trash") { isConfirmingDelete = true }
                        Spacer()
                        if !isThumbnail {
                            Button("Use as thumbnail") {
                                change { try await database.setThumbnail(personId: personId, photoId: photo.id) }
                            }
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .deleteConfirmation(
            "Delete photo?", isPresented: $isConfirmingDelete, message: "This photo of the person will be deleted."
        ) {
            change { try await database.deletePhoto(photo.id) }
        }
        .saveFailureAlert(isPresented: $hasFailed)
    }

    private func change(_ change: @escaping () async throws -> Void) {
        Task {
            do {
                try await change()
                dismiss()
            } catch {
                hasFailed = true
            }
        }
    }
}

/// A square photo. The thumbnail is shown until the photo itself is loaded.
private struct PhotoImage: View {
    let database: AppDatabase
    let photoId: Int64
    let thumb: Data?
    @State private var image: UIImage?

    var body: some View {
        Color(.systemGray5)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let shown = image ?? thumb.flatMap(UIImage.init(data:)) {
                    Image(uiImage: shown)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipped()
            .task(id: photoId) {
                image = nil
                guard let data = try? await database.photoImage(photoId) else { return }
                image = await UIImage(data: data)?.byPreparingForDisplay()
            }
    }
}
