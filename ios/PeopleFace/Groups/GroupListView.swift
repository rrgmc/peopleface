import PeopleFaceCore
import SwiftUI

/// The first screen: all groups.
struct GroupListView: View {
    let database: AppDatabase

    /// `nil` until the first result arrives.
    @State private var groups: [GroupWithCounts]?
    @State private var hasFailed = false
    @State private var attempt = 0
    @State private var isShowingSettings = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(Text(verbatim: "PeopleFace"))
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
                    }
                }
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsView(database: database)
        }
        .task(id: attempt) {
            do {
                for try await value in database.groups() { groups = value }
            } catch {
                hasFailed = true
            }
        }
    }

    @ViewBuilder private var content: some View {
        if hasFailed {
            MessageView(title: "Could not read your groups", systemImage: "exclamationmark.triangle") {
                Button("Try again") {
                    hasFailed = false
                    attempt += 1
                }
                .buttonStyle(.borderedProminent)
            }
        } else if let groups {
            if groups.isEmpty {
                MessageView(title: "No groups yet", systemImage: "person.3") {
                    Text("Groups are the places where you meet people: your kid's school, a club, work…")
                    Text("To bring your groups from another phone, open Settings and import its database.")
                }
            } else {
                List(groups) { GroupRow(item: $0) }
                    .listStyle(.plain)
            }
        } else {
            ProgressView()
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
                Text(verbatim: counts)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var counts: String {
        let families = String(localized: "\(item.familyCount) families")
        let people = String(localized: "\(item.personCount) people")
        return "\(families) · \(people)"
    }
}

/// The picture of a group, or a symbol if it has none. The name is always beside it, so VoiceOver skips it.
struct GroupIcon: View {
    let icon: Data?
    @ScaledMetric private var size = 40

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
