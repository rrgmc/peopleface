import SwiftUI

/// The system share sheet for a file. It can save the file to Files or send it, and it gets only the address
/// of the file, so the content is never loaded into memory.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    /// Called once the sheet is done, with whether the file was saved or sent.
    let onFinish: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in onFinish(completed) }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
