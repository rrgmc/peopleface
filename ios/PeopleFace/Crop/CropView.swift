import PeopleFaceCore
import SwiftUI

/// Cuts faces out of pictures. For one person or an icon, the screen closes after the last picture. For a family or a
/// group, each face is given to someone in turn.
struct CropView: View {
    let database: AppDatabase
    let use: CropUse

    @State private var session: CropSession
    @State private var people = PeopleSearch([])
    @State private var filter = ""
    /// The name of the person whose face was just saved.
    @State private var savedName: String?
    @State private var saveCount = 0
    @State private var isConfirmingLeave = false
    @State private var hasFailed = false
    @FocusState private var isFilterFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var textSize

    init(database: AppDatabase, request: CropRequest) {
        self.database = database
        use = request.use
        // Creating a session does nothing yet, so it does not matter that SwiftUI drops most of these.
        _session = State(initialValue: CropSession(sources: request.pictures, use: request.use.sessionUse) { cut in
            switch (cut, request.use) {
            case (.face(let pictures, let personId), _):
                _ = try await database.addPhoto(personId: personId, image: pictures.image, thumb: pictures.thumb)
            case (.groupIcon(let icon), .groupIcon(let groupId)):
                try await database.setGroupIcon(groupId, icon)
            case (.groupIcon, _):
                break
            }
        })
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                // In landscape there is little height, so the controls go beside the picture.
                let isWide = verticalSizeClass == .compact
                let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    canvas
                    controls(maxHeight: isWide ? .infinity : geometry.size.height * 0.6)
                        .frame(width: isWide ? geometry.size.width * 0.42 : nil)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: leave)
                }
                ToolbarItem(placement: .principal) { titleView }
            }
        }
        .alert("Leave this photo?", isPresented: $isConfirmingLeave) {
            Button("Stay", role: .cancel) {}
            Button("Leave", role: .destructive) { dismiss() }
        } message: {
            Text(verbatim: leaveMessage)
        }
        .saveFailureAlert(isPresented: $hasFailed)
        .accessibilityAction(.escape, leave)
        .task { await observePeople() }
        .onAppear { session.start() }
        .onDisappear { session.close() }
    }

    // MARK: Parts

    private var title: LocalizedStringKey {
        switch use {
        case .person: "Cut out the face"
        case .family, .group: "Faces from a photo"
        case .groupIcon: "Group icon"
        }
    }

    private var titleView: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.headline)
            if session.photoCount > 1 {
                Text("Photo \(session.photoIndex + 1) of \(session.photoCount)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var canvas: some View {
        CropCanvas(session: session)
            .overlay {
                switch session.state {
                case .loading:
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                case .ready:
                    EmptyView()
                case .failed:
                    Text("Could not open this image.")
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            .overlay(alignment: .top) {
                if let savedName {
                    Text("Photo saved for \(savedName)")
                        .font(.callout)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.7), in: .rect(cornerRadius: 16))
                        .padding(.top, 8)
                        .padding(.horizontal, 56) // Leaves room for the button that resets the zoom.
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .task(id: saveCount) {
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled { withAnimation { savedName = nil } }
            }
    }

    private func controls(maxHeight: CGFloat) -> some View {
        VStack(spacing: 12) {
            FittedScrollView(maxHeight: maxHeight) {
                VStack(alignment: .leading, spacing: 12) {
                    hintAndPreview
                    if isForSeveral {
                        PeopleChips(
                            people: shownPeople, showsFamilies: isForGroup, saved: session.savedFor,
                            selected: session.target
                        ) { id in
                            session.target = id
                            isFilterFocused = false // The search is over, and the button needs the room.
                        }
                    }
                    if textSize.isAccessibilitySize { hint }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .top])
            }
            buttons
                .padding([.horizontal, .bottom])
        }
        .background(Color(.systemBackground))
    }

    @ViewBuilder private var hintAndPreview: some View {
        // Very large text gets the whole width, and the hint comes after what the user needs each time.
        if textSize.isAccessibilitySize {
            HStack(spacing: 12) {
                preview
                question
            }
            searchField
        } else {
            HStack(alignment: .top, spacing: 12) {
                preview
                VStack(alignment: .leading, spacing: 8) {
                    hint
                    question
                    searchField
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if let picture = session.picture, let crop = session.crop {
            CropPreview(picture: picture, crop: crop)
        }
    }

    @ViewBuilder private var question: some View {
        if isForSeveral {
            Text("Who is this?")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder private var searchField: some View {
        if isForGroup {
            TextField("Search name…", text: $filter)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isFilterFocused)
        }
    }

    @ViewBuilder private var hint: some View {
        if session.picture != nil { hintText.font(.footnote) }
    }

    private var hintText: Text {
        if use.sessionUse == .groupIcon {
            Text("Drag the square or a corner to choose the icon, pinch to zoom.")
        } else if session.faces.isEmpty {
            Text("No face found. Drag the square over the person, or drag a corner to resize it.")
        } else {
            Text(verbatim: """
                \(String(localized: "\(session.faces.count) faces found.")) \
                \(String(localized: "Tap a face, drag the square or a corner, pinch to zoom."))
                """)
        }
    }

    private var buttons: some View {
        // One above the other when large text leaves no room beside each other.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { nextAndSave }
            VStack(spacing: 8) { nextAndSave }
        }
        .controlSize(.large)
    }

    @ViewBuilder private var nextAndSave: some View {
        if session.hasNextPhoto {
            Button {
                filter = ""
                session.nextPhoto()
            } label: {
                Label("Next photo", systemImage: "arrow.forward")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.bordered)
            .layoutPriority(1) // The other button takes what is left.
            .disabled(session.isSaving)
        }
        Button(action: save) {
            Text(use.sessionUse == .groupIcon ? "Save icon" : "Save face")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!session.canSave)
    }

    // MARK: People

    private var isForSeveral: Bool { use.sessionUse == .people }

    private var isForGroup: Bool {
        if case .group = use { true } else { false }
    }

    private var shownPeople: [PeopleSearch.Entry] {
        filter.isBlank ? people.people : people.matching(filter)
    }

    private func observePeople() async {
        do {
            switch use {
            case .family(let id): for try await people in database.people(familyId: id) { self.people = people }
            case .group(let id): for try await people in database.people(groupId: id) { self.people = people }
            case .person, .groupIcon: break
            }
        } catch {
            // The list stays as it was. Saving a face tells about the problem.
        }
    }

    // MARK: Actions

    private func save() {
        Task {
            do {
                let target = session.target
                guard try await session.save() else { return }
                if isForSeveral {
                    showSaved(personId: target)
                    session.advance()
                    filter = ""
                } else if session.hasNextPhoto {
                    session.nextPhoto()
                } else {
                    dismiss()
                }
            } catch {
                hasFailed = true
            }
        }
    }

    private func showSaved(personId: Int64?) {
        guard let name = people.people.first(where: { $0.id == personId })?.row.person.name else { return }
        withAnimation { savedName = name }
        saveCount += 1
        AccessibilityNotification.Announcement(String(localized: "Photo saved for \(name)")).post()
    }

    private func leave() {
        if session.isSaving { return }
        if session.isUnfinished { isConfirmingLeave = true } else { dismiss() }
    }

    private var leaveMessage: String {
        let saved = session.savedFor.isEmpty
            ? String(localized: "Nothing from this photo was saved yet.")
            : String(localized: "The faces you already saved are kept; the others from this photo will be lost.")
        if !session.hasNextPhoto { return saved }
        let skipped = String(
            localized: "\(session.remainingPhotos) more selected photos will be skipped (they stay in Recent photos).")
        return "\(saved)\n\n\(skipped)"
    }
}

extension CropUse {
    fileprivate var sessionUse: CropSession.Use {
        switch self {
        case .person(let id): .person(id)
        case .family, .group: .people
        case .groupIcon: .groupIcon
        }
    }
}

/// As high as its content, but no more than `maxHeight`: then the content scrolls.
private struct FittedScrollView<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: maxHeight.isFinite ? min(contentHeight, maxHeight) : nil)
    }
}

/// What will be saved, large enough to recognise the person.
private struct CropPreview: View {
    let picture: SourcePicture
    let crop: Box

    var body: some View {
        Group {
            if let part = picture.cgImage.cropping(
                to: CGRect(x: crop.left, y: crop.top, width: crop.width, height: crop.height))
            {
                Image(decorative: part, scale: 1)
                    .resizable()
                    .interpolation(.high)
            }
        }
        .frame(width: 96, height: 96)
        .clipShape(.rect(cornerRadius: 8))
    }
}

/// The people to choose from, in one row that scrolls.
private struct PeopleChips: View {
    let people: [PeopleSearch.Entry]
    /// Tells apart people with the same name.
    let showsFamilies: Bool
    let saved: Set<Int64>
    let selected: Int64?
    let choose: (Int64) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(people) { entry in
                    Button { choose(entry.id) } label: { chip(entry) }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(entry.id == selected ? .isSelected : [])
                        .accessibilityValue(saved.contains(entry.id) ? Text("Saved") : Text(verbatim: ""))
                }
            }
            .padding(.bottom, 10) // For the scroll bar, which shows that there are more people.
        }
        .scrollIndicatorsFlash(trigger: people.count)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func chip(_ entry: PeopleSearch.Entry) -> some View {
        let isSelected = entry.id == selected
        return HStack(spacing: 8) {
            Avatar(thumb: entry.row.thumb, role: entry.row.person.role, size: 32)
            VStack(alignment: .leading, spacing: 0) {
                PersonName(person: entry.row.person)
                    .font(.callout)
                if showsFamilies {
                    // Also when empty, so that all chips have the same height.
                    Text(verbatim: entry.familyLabel.isEmpty ? " " : entry.familyLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            if saved.contains(entry.id) {
                Image(systemName: "checkmark")
                    .font(.footnote.bold())
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isSelected ? AnyShapeStyle(.tint.opacity(0.2)) : AnyShapeStyle(Color(.secondarySystemBackground)),
                    in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2)
        }
        .contentShape(.rect)
    }
}
