import PeopleFaceCore
import SwiftUI

/// The first screen: all groups. All other screens open on top of it.
struct GroupListView: View {
    let database: AppDatabase
    @Bindable var navigation: Navigation

    @State private var isChoosingFile = false

    var body: some View {
        NavigationStack(path: $navigation.path) {
            ObservedContent(values: { database.groups() }) { list($0) }
                .navigationTitle(Text(verbatim: "PeopleFace"))
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("Settings", systemImage: "gearshape") { navigation.sheet = .settings }
                        Menu("More options", systemImage: "ellipsis") { addSharedGroupButton }
                    }
                }
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .group(let id): GroupView(database: database, groupId: id)
                    case .family(let id): FamilyView(database: database, familyId: id)
                    case .person(let id): PersonView(database: database, personId: id)
                    }
                }
        }
        .environment(navigation)
        .sheet(item: $navigation.sheet, onDismiss: navigation.showNextReceivedGroup) { sheet in
            switch sheet {
            case .settings:
                SettingsView(database: database, navigation: navigation)
            case .receivedGroup(let group):
                ReceivedGroupView(database: database, received: group, navigation: navigation)
                    .id(group.id)
            }
        }
        // Any file: apps that do not know the type of a group file may have saved it as something else.
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.peopleFaceGroup, .data]) { result in
            if case .success(let url) = result { navigation.receive(url) }
        }
    }

    private var addSharedGroupButton: some View {
        Button("Add shared group", systemImage: "square.and.arrow.down") { isChoosingFile = true }
    }

    @ViewBuilder private func list(_ groups: [GroupWithCounts]) -> some View {
        if groups.isEmpty {
            MessageView(title: "No groups yet", systemImage: "person.3") {
                Text("Groups are the places where you meet people: your kid's school, a club, work…")
                Text("To bring your groups from another phone, open Settings and import its database.")
                addSharedGroupButton
                    .buttonStyle(.bordered)
                    .padding(.top)
            }
        } else {
            List(groups) { item in
                NavigationLink(value: Route.group(item.id)) { GroupRow(item: item) }
            }
            .listStyle(.plain)
        }
    }
}

private struct GroupRow: View {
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
