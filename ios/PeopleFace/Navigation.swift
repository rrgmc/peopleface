import Foundation
import Observation
import PeopleFaceCore

/// A screen on top of the list of groups.
enum Route: Hashable {
    case group(Int64)
    case family(Int64)
    case person(Int64)
}

/// Which screens are open, and the group files waiting to be shown. A file can arrive from another app at any
/// moment: before the database is open, on any screen, or while another one is shown.
@MainActor @Observable
final class Navigation {
    enum Sheet: Identifiable {
        case settings
        case receivedGroup(ReceivedGroup)

        var id: UUID? {
            switch self {
            case .settings: nil
            case .receivedGroup(let group): group.id
            }
        }
    }

    var path: [Route] = []
    var sheet: Sheet?
    /// Set by a sheet while it does something that must not be interrupted.
    var isSheetBusy = false {
        didSet { if !isSheetBusy, case .settings = sheet { showNextReceivedGroup() } }
    }
    private var received: [ReceivedGroup] = []

    /// Takes a file from another app, or one chosen by the user, and shows it as soon as possible.
    func receive(_ url: URL) {
        received.append(ReceivedGroup(url))
        showNextReceivedGroup()
    }

    /// Received groups are shown one after another, and only close the settings. Call this when a sheet was closed
    /// too.
    func showNextReceivedGroup() {
        if received.isEmpty || isSheetBusy { return }
        switch sheet {
        case nil: sheet = .receivedGroup(received.removeFirst())
        case .settings: sheet = nil // Comes back here once it is closed.
        case .receivedGroup: break
        }
    }
}
