// The share extension: shared text, or a shared page's title or address, becomes the front of a
// draft in the capture form.

import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        Task { await show() }
    }

    private func show() async {
        let front = await sharedText() ?? ""
        let decks = (try? Drafts.decks()) ?? []
        let form = CaptureForm(front: front, decks: decks, save: { [weak self] text, deck in
            do {
                try Drafts.save(text, in: deck)
                self?.extensionContext?.completeRequest(returningItems: nil)
                return true
            } catch {
                self?.fail(error)
                return false
            }
        }, cancel: { [weak self] in
            self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        })
        let host = UIHostingController(rootView: form)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    /// Plain text first; for a shared page its title, else its address.
    private func sharedText() async -> String? {
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let providers = items.flatMap { $0.attachments ?? [] }
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
            && !provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String,
               !text.isEmpty {
                return text
            }
        }
        if let title = items.lazy.compactMap({ $0.attributedContentText?.string }).first(where: { !$0.isEmpty }) {
            return title
        }
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
                return url.absoluteString
            }
        }
        return nil
    }

    private func fail(_ error: Error) {
        let alert = UIAlertController(title: "Couldn't save the draft",
                                      message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}
