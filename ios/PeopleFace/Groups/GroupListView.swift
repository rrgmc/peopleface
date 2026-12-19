import PeopleFaceCore
import SwiftUI

/// The first screen: all groups. All other screens open on top of it.
struct GroupListView: View {
    let database: AppDatabase
    @Bindable var navigation: Navigation

    @State private var isChoosingFile = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack(path: $navigation.path) {
            ObservedContent(values: { database.groups() }) { list($0) }
                .navigationTitle(Text(verbatim: "PeopleFace"))
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Quiz", systemImage: "person.fill.questionmark") { navigation.path.append(.quiz()) }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        newGroupButton
                        Button("Settings", systemImage: "gearshape") { navigation.sheet = .settings }
                        Menu("More options", systemImage: "ellipsis") { addSharedGroupButton }
                    }
                }
                // With its own identity: when one group replaces another on the same level, such as a received group,
                // the screen must not go on with the old one.
                .navigationDestination(for: Route.self) { screen($0).id($0) }
        }
        .sheet(item: $navigation[isFullScreen: false], onDismiss: navigation.sheetClosed) { sheet($0) }
        .fullScreenCover(item: $navigation[isFullScreen: true], onDismiss: navigation.sheetClosed) { sheet($0) }
        .environment(navigation)
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active { navigation.receiveSharedPictures() }
        }
        .saveFailureAlert(isPresented: $navigation.isShowingSaveFailure)
        .cameraProblemAlert(isPresented: $navigation.isShowingCameraProblem)
        // Any file: apps that do not know the type of a group file may have saved it as something else.
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.peopleFaceGroup, .data]) { result in
            if case .success(let url) = result { navigation.receive(url) }
        }
    }

    @ViewBuilder private func screen(_ route: Route) -> some View {
        switch route {
        case .group(let id): GroupView(database: database, groupId: id)
        case .family(let id): FamilyView(database: database, familyId: id)
        case .person(let id): PersonView(database: database, personId: id)
        case .quiz(let id, let name): QuizView(database: database, groupId: id, groupName: name)
        }
    }

    @ViewBuilder private func sheet(_ sheet: Navigation.Sheet) -> some View {
        switch sheet {
        case .settings:
            SettingsView(database: database, navigation: navigation)
        case .receivedGroup(let group):
            ReceivedGroupView(database: database, received: group, navigation: navigation)
                .id(group.id)
        case .sharedPictures(let set):
            SharedPicturesView(database: database, pictures: set, navigation: navigation)
        case .newGroup:
            NameNotesForm(title: "New group", nameHint: "Where they are from (school, club…)") { name, notes in
                let id = try await database.addGroup(name: name, notes: notes)
                navigation.path = [.group(id)]
            }
        case .editGroup(let group):
            NameNotesForm(
                title: "Edit group", nameHint: "Where they are from (school, club…)",
                oldName: group.name, oldNotes: group.notes
            ) { name, notes in
                try await database.updateGroup(group.id, name: name, notes: notes)
            }
        case .editFamily(let family):
            NameNotesForm(
                title: "Edit family", nameHint: "Family name (optional)",
                oldName: family.name, oldNotes: family.notes, isNameRequired: false
            ) { name, notes in
                try await database.updateFamily(family.id, name: name, notes: notes)
            }
        case .editPerson(let person):
            PersonForm(database: database, person: person)
        case .addPeople(let target):
            AddPeopleView(database: database, navigation: navigation, target: target)
        case .tags(let groupId):
            TagsSheet(database: database, groupId: groupId)
        case .chooseTag(let familyId):
            ChooseTagView(database: database, familyId: familyId)
        case .shareGroup(let group, let peopleCount):
            ShareGroupView(database: database, group: group, peopleCount: peopleCount)
        case .photo(let photo, let personId, let isThumbnail):
            PhotoView(database: database, photo: photo, personId: personId, isThumbnail: isThumbnail)
        case .photos(let source, let use):
            PhotoPicker(source: source, use: use, navigation: navigation)
        case .crop(let request):
            CropView(database: database, request: request)
        }
    }

    private var newGroupButton: some View {
        Button("New group", systemImage: "plus") { navigation.sheet = .newGroup }
    }

    private var addSharedGroupButton: some View {
        Button("Add shared group", systemImage: "square.and.arrow.down") { isChoosingFile = true }
    }

    @ViewBuilder private func list(_ groups: [GroupWithCounts]) -> some View {
        if groups.isEmpty {
            MessageView(title: "No groups yet", systemImage: "person.3") {
                Text("Create a group for each place you meet people: your kid's school, a club, work…")
                Text("To bring your groups from another phone, open Settings and import its database.")
                newGroupButton
                    .buttonStyle(.borderedProminent)
                    .padding(.top)
                addSharedGroupButton
                    .buttonStyle(.bordered)
            }
        } else {
            List(groups) { item in
                NavigationLink(value: Route.group(item.id)) { GroupRow(item: item) }
            }
            .listStyle(.plain)
            .peopleSearchable(database)
        }
    }
}

/// A group with its picture, and how many families and people it has.
struct GroupRow: View {
    let item: GroupWithCounts

    var body: some View {
        HStack(spacing: 16) {
            GroupIcon(icon: item.group.icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.group.name)
                Text(verbatim: groupCounts(families: item.familyCount, people: item.personCount))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The picture of a group, or a symbol if it has none. The name is always beside it, so VoiceOver skips it.
struct GroupIcon: View {
    let icon: Data?
    @ScaledMetric private var size: CGFloat

    init(icon: Data?, baseSize: CGFloat = 40) {
        self.icon = icon
        _size = ScaledMetric(wrappedValue: baseSize)
    }

    var body: some View {
        Group {
            if let icon, let image = UIImage(data: icon) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.3.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size / 5))
        .accessibilityHidden(true)
    }
}
