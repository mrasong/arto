import AppKit
import SwiftUI

@MainActor
final class AboutWindowController: NSWindowController {
    private static var sharedInstance: AboutWindowController?

    static func show(uploadManager: UploadManager) {
        if let existing = sharedInstance {
            existing.bringToFront()
            return
        }

        let controller = AboutWindowController(uploadManager: uploadManager)
        sharedInstance = controller
        controller.bringToFront()
    }

    static func updateTitle(language: AppLanguage) {
        // Intentionally titleless window; keep method for API compatibility.
        _ = language
    }

    private init(uploadManager: UploadManager) {
        let hostingController = NSHostingController(rootView: AboutView(uploadManager: uploadManager))
        let window = NSWindow(contentViewController: hostingController)
        window.title = ""
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.setContentSize(NSSize(width: 300, height: 230))
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func bringToFront() {
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}
