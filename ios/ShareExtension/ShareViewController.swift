import PictureInbox
import SwiftUI
import UIKit

/// What the share sheet opens: copies the shared pictures to the app.
@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private var sharing: PictureSharing?

    override func viewDidLoad() {
        super.viewDidLoad()
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let sharing = PictureSharing(
            inbox: .inAppGroup(), attachments: items.flatMap { $0.attachments ?? [] })
        self.sharing = sharing

        let view = UIHostingController(rootView: ShareView(sharing: sharing) { [weak self] in self?.close() })
        addChild(view)
        view.view.frame = self.view.bounds
        view.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(view.view)
        view.didMove(toParent: self)

        // Pulling the sheet down would stop the copying without a word. There is a Cancel button for that.
        isModalInPresentation = true
        Task {
            await sharing.copy()
            isModalInPresentation = false
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        sharing?.cancel()
    }

    private func close() {
        sharing?.cancel()
        if case .copied = sharing?.state {
            extensionContext?.completeRequest(returningItems: nil)
        } else {
            extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        }
    }
}
