import AppKit
import Darwin
import Dispatch

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var uploadManager: UploadManager?
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NotificationHelper.requestAuthorizationIfNeeded()

        let manager = UploadManager()
        self.uploadManager = manager
        configureMainMenu(l10n: manager.l10n)
        self.statusBarController = StatusBarController(
            uploadManager: manager,
            openSettings: { [weak manager] in
                guard let manager else { return }
                SettingsWindowController.show(uploadManager: manager)
            },
            openAbout: { [weak manager] in
                guard let manager else { return }
                AboutWindowController.show(uploadManager: manager)
            }
        )
    }

    @objc private func handleOpenAbout() {
        guard let uploadManager else { return }
        AboutWindowController.show(uploadManager: uploadManager)
    }

    private func configureMainMenu(l10n: L10n) {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        let aboutItem = NSMenuItem(
            title: l10n.menuAbout,
            action: #selector(handleOpenAbout),
            keyEquivalent: ""
        )
        aboutItem.target = self
        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: l10n.menuQuit,
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = NSApp
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Edit menu — required so TextField / SecureField respond to Cmd+C/V/X/A/Z
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Window menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }
}

@main
enum ArtoMain {
    @MainActor
    static func main() {
        let cliArgs = ArtoCLI.filterLaunchArguments(CommandLine.arguments)
        if !cliArgs.isEmpty {
            Task { @MainActor in
                let exitCode = await ArtoCLI.run(arguments: cliArgs)
                Darwin.exit(exitCode)
            }
            dispatchMain()
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
