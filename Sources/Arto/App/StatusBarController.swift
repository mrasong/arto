import AppKit
import SwiftUI

@MainActor
private final class StatusItemDropOverlayView: NSView {
    var onLeftClick: (() -> Void)?
    var onRightClick: (() -> Void)?
    var onDropInput: ((ClipboardImageInput) -> Void)?
    var onHighlightChanged: ((Bool) -> Void)?

    private var isDropTargeted = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL, .png, .tiff])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onRightClick?()
        } else {
            onLeftClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard canAccept(sender) else { return [] }
        setHighlighted(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard canAccept(sender) else {
            setHighlighted(false)
            return []
        }
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        setHighlighted(false)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        canAccept(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        setHighlighted(false)
        guard let input = PasteboardHelper.readDroppedImageInput(from: sender) else {
            return false
        }
        onDropInput?(input)
        return true
    }

    private func canAccept(_ sender: NSDraggingInfo) -> Bool {
        PasteboardHelper.readDroppedImageInput(from: sender) != nil
    }

    private func setHighlighted(_ highlighted: Bool) {
        guard isDropTargeted != highlighted else { return }
        isDropTargeted = highlighted
        onHighlightChanged?(highlighted)
    }
}

@MainActor
final class StatusBarController: NSObject {
    private static let idleSymbolName = "photo.on.rectangle.angled"
    private static let uploadingSymbolName = "arrow.up.circle.fill"

    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let uploadManager: UploadManager
    private let openSettings: () -> Void
    private let openAbout: () -> Void
    private var dropOverlay: StatusItemDropOverlayView?
    private var isUploading = false

    init(
        uploadManager: UploadManager,
        openSettings: @escaping () -> Void,
        openAbout: @escaping () -> Void
    ) {
        self.uploadManager = uploadManager
        self.openSettings = openSettings
        self.openAbout = openAbout
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.popover = NSPopover()

        super.init()

        configurePopover()
        configureStatusButton()

        uploadManager.onUploadStateChanged = { [weak self] uploading in
            self?.updateIcon(isUploading: uploading, isHighlighted: false)
        }
        uploadManager.onLanguageChanged = { [weak self] language in
            guard let self else { return }
            self.statusItem.button?.toolTip = L10n(language: language).statusTooltip
            SettingsWindowController.updateTitle(language: language)
            AboutWindowController.updateTitle(language: language)
        }
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 340, height: 420)
        popover.contentViewController = NSHostingController(
            rootView: PopoverView(
                uploadManager: uploadManager,
                openSettings: { [weak self] in
                    self?.closePopover()
                    self?.openSettings()
                },
                openAbout: { [weak self] in
                    self?.closePopover()
                    self?.openAbout()
                }
            )
        )
    }

    private func configureStatusButton() {
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageOnly
        button.toolTip = uploadManager.l10n.statusTooltip
        updateIcon(isUploading: false, isHighlighted: false)

        let overlay = StatusItemDropOverlayView(frame: button.bounds)
        overlay.autoresizingMask = [.width, .height]
        overlay.onLeftClick = { [weak self] in
            self?.togglePopover()
        }
        overlay.onRightClick = { [weak self] in
            self?.showContextMenu()
        }
        overlay.onHighlightChanged = { [weak self] highlighted in
            guard let self else { return }
            self.updateIcon(isUploading: self.isUploading, isHighlighted: highlighted)
        }
        overlay.onDropInput = { [weak self] input in
            self?.handleDroppedInput(input)
        }

        button.addSubview(overlay)
        self.dropOverlay = overlay
    }

    private func handleDroppedInput(_ input: ClipboardImageInput) {
        switch input {
        case .fileURLs(let urls):
            uploadManager.handleDroppedURLs(urls)
        case .imageData(let data, let ext):
            uploadManager.handleDroppedData(data, fileExtension: ext)
        }
    }

    private func updateIcon(isUploading: Bool, isHighlighted: Bool) {
        self.isUploading = isUploading
        guard let button = statusItem.button else { return }
        let symbolName = (isUploading || isHighlighted) ? Self.uploadingSymbolName : Self.idleSymbolName
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Arto")
        image?.isTemplate = true
        button.image = image
        button.isHighlighted = isHighlighted
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func closePopover() {
        if popover.isShown {
            popover.performClose(nil)
        }
    }

    private func showContextMenu() {
        closePopover()
        guard let button = statusItem.button else { return }

        let menu = NSMenu()
        let l10n = uploadManager.l10n

        let uploadItem = NSMenuItem(
            title: l10n.menuUploadClipboard,
            action: #selector(handleUploadClipboard),
            keyEquivalent: ""
        )
        uploadItem.target = self
        menu.addItem(uploadItem)

        menu.addItem(.separator())

        let aboutItem = NSMenuItem(
            title: l10n.menuAbout,
            action: #selector(handleOpenAbout),
            keyEquivalent: ""
        )
        aboutItem.target = self
        menu.addItem(aboutItem)

        let settingsItem = NSMenuItem(
            title: l10n.menuSettings,
            action: #selector(handleOpenSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: l10n.menuQuit,
            action: #selector(handleQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func handleUploadClipboard() {
        uploadManager.uploadFromClipboard()
    }

    @objc private func handleOpenAbout() {
        openAbout()
    }

    @objc private func handleOpenSettings() {
        openSettings()
    }

    @objc private func handleQuit() {
        NSApp.terminate(nil)
    }
}
