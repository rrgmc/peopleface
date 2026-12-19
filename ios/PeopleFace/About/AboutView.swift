import SwiftUI

/// What the app is, its version and its licenses.
struct AboutView: View {
    private static let author = "Rangel Reale"
    private static let sourceURL = URL(string: "https://github.com/rrgmc/peopleface")!

    @ScaledMetric(relativeTo: .title) private var iconSize = 96.0

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Image(.aboutIcon)
                        .resizable()
                        .frame(width: iconSize, height: iconSize)
                        .clipShape(.rect(cornerRadius: iconSize * 0.225, style: .continuous))
                        .accessibilityHidden(true)
                    Text(verbatim: "PeopleFace")
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("Version \(version)")
                        .foregroundStyle(.secondary)
                    Text("Remember the names of the people you meet: groups, families, face photos and a quiz.")
                        .padding(.top, 8)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
            Section {
                Text("By \(Self.author)")
                Text("Open source, MIT license")
                Link(destination: Self.sourceURL) {
                    Label("Source code", systemImage: "chevron.left.forwardslash.chevron.right")
                }
            }
            Section("Open source libraries") {
                ForEach(Library.allCases, id: \.self) { library in
                    NavigationLink(library.rawValue) { LicenseView(library: library) }
                }
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}

/// The libraries in the app. Their licenses require that the app includes the copyright notice and the license text,
/// which is in `<name>-LICENSE.txt` as published with the version in use.
private enum Library: String, CaseIterable {
    case grdb = "GRDB"
    case zipFoundation = "ZIPFoundation"

    /// The text with its paragraphs, but without the line breaks inside them, so it fits any width.
    var license: String {
        guard let url = Bundle.main.url(forResource: "\(rawValue)-LICENSE", withExtension: "txt"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return "" }
        return text.trimmingCharacters(in: .newlines)
            .components(separatedBy: "\n\n")
            .map { $0.replacing("\n", with: " ") }
            .joined(separator: "\n\n")
    }
}

private struct LicenseView: View {
    let library: Library

    var body: some View {
        ScrollView {
            Text(verbatim: library.license)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(Text(verbatim: library.rawValue))
        .navigationBarTitleDisplayMode(.inline)
    }
}
