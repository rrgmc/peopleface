import Foundation
import Observation
import PeopleFaceCore
import PictureInbox

/// A screen on top of the list of groups.
enum Route: Hashable {
    case group(Int64)
    case family(Int64)
    case person(Int64)
    /// With the people of one group, or of all groups without one.
    case quiz(groupId: Int64? = nil, groupName: String? = nil)
}

/// Which screens are open, and what arrived from other apps and waits to be shown: group files and shared pictures.
/// They can arrive at any moment: before the database is open, on any screen, or while another one is shown.
@MainActor @Observable
final class Navigation {
    /// What is open over the screens. Screens open sheets only through `sheet`, so what arrives never has to be
    /// shown on top of one.
    enum Sheet: Hashable, Identifiable {
        case settings
        case receivedGroup(ReceivedGroup)
        /// Asks which group the pictures are for.
        case sharedPictures(PictureSet)
        case newGroup
        case editGroup(GroupRecord)
        case editFamily(FamilyRecord)
        case editPerson(PersonRecord)
        case addPeople(PeopleForm.Target)
        case tags(groupId: Int64)
        case chooseTag(familyId: Int64)
        case shareGroup(GroupRecord, peopleCount: Int)
        case photo(PhotoThumb, personId: Int64, isThumbnail: Bool)
        case photos(PhotoSource, CropUse)
        case crop(CropRequest)

        var id: Self { self }

        /// Whether it can be closed for something that arrived. In the others, something could be lost.
        var givesWay: Bool {
            switch self {
            case .settings, .photo, .photos(.library, _), .photos(.files, _), .photos(.recent, _): true
            default: false
            }
        }

        /// Whether it covers the whole screen. Such a sheet cannot be closed with a swipe.
        var isFullScreen: Bool {
            switch self {
            case .crop, .photos(.camera, _): true
            default: false
            }
        }
    }

    var path: [Route] = []
    var sheet: Sheet?
    /// Set by a sheet that gives way to others, while it does something that must not be interrupted.
    var isSheetBusy = false {
        didSet { if !isSheetBusy, sheet?.givesWay == true { showNextArrival() } }
    }
    /// Whether to say that a change was not saved.
    var isShowingSaveFailure = false
    /// Whether to say that the app may not use the camera.
    var isShowingCameraProblem = false
    /// Whether the menus offer the recent photos. Only sheets change them.
    private(set) var hasRecentPhotos = !RecentPhotos().list().isEmpty
    /// Opens when the sheet before it is closed.
    private var nextSheet: Sheet?
    /// The sheets for what arrived, in that order.
    private var arrivals: [Sheet] = []

    /// Takes a file from another app, or one chosen by the user, and shows it as soon as possible.
    func receive(_ url: URL) {
        arrivals.append(.receivedGroup(ReceivedGroup(url)))
        showNextArrival()
    }

    /// Looks for pictures from the share extension, which cannot tell the app about them. They stay in the inbox until
    /// the user chooses a group or cancels, so nothing is lost if the app is stopped before that.
    func receiveSharedPictures() {
        guard let inbox = PictureInbox.inAppGroup() else { return }
        inbox.cleanUp()
        let found = inbox.sets().map(Sheet.sharedPictures)
        arrivals.removeAll { arrival in
            if case .sharedPictures = arrival { !found.contains(arrival) } else { false }
        }
        arrivals += found.filter { $0 != sheet && !arrivals.contains($0) }
        showNextArrival()
    }

    /// What arrived is shown one after another. It waits until a sheet that may hold something unsaved is closed.
    private func showNextArrival() {
        if arrivals.isEmpty || isSheetBusy || nextSheet != nil { return }
        guard let sheet else {
            sheet = arrivals.removeFirst()
            return
        }
        if sheet.givesWay { self.sheet = nil } // Comes back here once it is closed.
    }

    /// Opens a sheet after the one that is open now.
    func open(_ next: Sheet) {
        if sheet == nil {
            sheet = next
        } else {
            nextSheet = next
            sheet = nil // `sheetClosed` goes on.
        }
    }

    /// Call this when a sheet was closed.
    func sheetClosed() {
        hasRecentPhotos = !RecentPhotos().list().isEmpty
        if let next = nextSheet {
            nextSheet = nil
            sheet = next
        } else {
            showNextArrival()
        }
    }

    /// The open sheet, if it is of this kind. SwiftUI shows the two kinds in different ways.
    subscript(isFullScreen isFullScreen: Bool) -> Sheet? {
        get { sheet?.isFullScreen == isFullScreen ? sheet : nil }
        set { if newValue != nil || sheet?.isFullScreen == isFullScreen { sheet = newValue } }
    }

    /// Closes the screens of things that were deleted, and all screens on top of them.
    func close(_ routes: [Route]) {
        if let first = path.firstIndex(where: routes.contains) { path.removeSubrange(first...) }
    }

    /// Makes a change that was asked for on a screen, and returns whether it was saved. If not, the user is told.
    func save(_ change: () async throws -> Void) async -> Bool {
        do {
            try await change()
            return true
        } catch {
            isShowingSaveFailure = true
            return false
        }
    }
}
