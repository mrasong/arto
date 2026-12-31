import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController {
    private static var sharedInstance: SettingsWindowController?

    static func show(uploadManager: UploadManager) {
        if let existing = sharedInstance {
            existing.window?.title = uploadManager.l10n.settingsWindowTitle
            existing.bringToFront()
            return
        }

        let controller = SettingsWindowController(uploadManager: uploadManager)
        sharedInstance = controller
        controller.bringToFront()
    }

    static func updateTitle(language: AppLanguage) {
        sharedInstance?.window?.title = L10n(language: language).settingsWindowTitle
    }

    private init(uploadManager: UploadManager) {
        let hostingController = NSHostingController(rootView: SettingsView(uploadManager: uploadManager))
        let window = NSWindow(contentViewController: hostingController)
        window.title = uploadManager.l10n.settingsWindowTitle
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 500, height: 620))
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
