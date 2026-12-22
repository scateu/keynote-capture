import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let timestampPreference = "appendTimestamp"
    private static let terminalHighlightsPreference = "preserveTerminalHighlights"
    private static let presenterNotesPreference = "keepFullCaptureInPresenterNotes"
    private static let textImagePreference = "pasteTextAsImage"
    private let keynoter = KeynoteCapture()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let destinationMenu = NSMenu(title: "Destination")
    private let destinationItem = NSMenuItem(title: "Destination: Front Presentation", action: nil, keyEquivalent: "")
    private let feedback = FeedbackPanel()
    private var hotKey: HotKey?
    private var quickNote: QuickNote?
    private var clipboardSource: ClipboardSourceHistory?
    private var pinnedDestination: KeynoteCapture.Destination? {
        didSet { destinationItem.title = "Destination: \(pinnedDestination?.name ?? "Front Presentation")" }
    }
    private var capturing = false
    private lazy var captureItem = action("Capture Clipboard", #selector(captureClipboard))
    private lazy var timestampItem = action("Add Capture Timestamp", #selector(toggleTimestamp))
    private lazy var terminalHighlightsItem = action("Preserve Inline Terminal Highlights", #selector(toggleTerminalHighlights))
    private lazy var presenterNotesItem = action("Full Capture in Presenter Notes", #selector(togglePresenterNotes))
    private lazy var textImageItem = action("Paste Text as Image (No Spelling Underlines)", #selector(toggleTextImage))
    private let lastCapture = NSMenuItem(title: "No captures yet", action: nil, keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [Self.terminalHighlightsPreference: true, Self.presenterNotesPreference: true])
        installEditMenu()
        observeClipboard(frontmost: NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(frontmostApplicationChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        let button = statusItem.button
        button?.image = symbol("rectangle.stack.badge.plus", description: "Keynote Capture")
        button?.setAccessibilityLabel("Keynote Capture")
        menu.addItem(captureItem)
        menu.addItem(action("Capture Clipboard as Terminal Text", #selector(captureTerminalText)))
        menu.addItem(action("Quick Note…", #selector(showQuickNote)))
        menu.addItem(.separator())
        destinationMenu.delegate = self
        destinationItem.submenu = destinationMenu
        menu.addItem(destinationItem)
        timestampItem.state = timestampsEnabled ? .on : .off
        menu.addItem(timestampItem)
        terminalHighlightsItem.state = terminalHighlightsEnabled ? .on : .off
        terminalHighlightsItem.toolTip = "Use a Menlo image for inline backgrounds that Keynote drops."
        menu.addItem(terminalHighlightsItem)
        presenterNotesItem.state = presenterNotesEnabled ? .on : .off
        presenterNotesItem.toolTip = "Keep the original text when a capture is shortened or rendered as an image."
        menu.addItem(presenterNotesItem)
        textImageItem.state = textImageEnabled ? .on : .off
        textImageItem.toolTip = "Text is rendered as an image and won’t be editable on the slide."
        menu.addItem(textImageItem)
        menu.addItem(.separator())
        menu.addItem(lastCapture)
        menu.addItem(.separator())
        menu.addItem(action("Quit Keynote Capture", #selector(quit), key: "q"))
        statusItem.menu = menu

        let shortcut = HotKey { [weak self] in self?.captureClipboard() }
        hotKey = shortcut
        if shortcut.register() == noErr {
            captureItem.keyEquivalent = "k"
            captureItem.keyEquivalentModifierMask = [.control, .option, .command]
            button?.toolTip = "Keynote Capture — \(HotKey.shortcut)"
        } else {
            menu.insertItem(NSMenuItem(title: "Shortcut unavailable — use this menu", action: nil, keyEquivalent: ""), at: 3)
            button?.toolTip = "Keynote Capture"
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKey?.unregister()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func frontmostApplicationChanged(_ notification: Notification) {
        observeClipboard(frontmost: notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
    }

    private func observeClipboard(frontmost: NSRunningApplication?) {
        let count = NSPasteboard.general.changeCount
        if clipboardSource == nil {
            clipboardSource = ClipboardSourceHistory(changeCount: count, frontmostBundleID: frontmost?.bundleIdentifier)
        } else {
            clipboardSource?.observe(changeCount: count, frontmostBundleID: frontmost?.bundleIdentifier)
        }
    }

    @objc private func captureClipboard() { captureFromClipboard(forceTerminal: false) }

    @objc private func captureTerminalText() { captureFromClipboard(forceTerminal: true) }

    private func captureFromClipboard(forceTerminal: Bool) {
        guard !capturing else { return }
        observeClipboard(frontmost: NSWorkspace.shared.frontmostApplication)
        guard let payload = Clipboard.read(.general, likelyTerminal: clipboardSource?.likelyTerminal == true, forceTerminal: forceTerminal) else {
            reportFailure(CaptureFailure.emptyClipboard)
            return
        }
        _ = capture(payload)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === destinationMenu else { return }
        menu.removeAllItems()
        let automatic = action("Use Front Presentation", #selector(useFrontPresentation))
        automatic.state = pinnedDestination == nil ? .on : .off
        menu.addItem(automatic)
        menu.addItem(.separator())
        do {
            let open = try keynoter.destinations()
            if let pinnedDestination {
                if let current = open.first(where: { pinnedDestination.identifies($0) }) {
                    self.pinnedDestination = current
                } else {
                    let closed = NSMenuItem(title: "Pinned: \(pinnedDestination.name) (not open)", action: nil, keyEquivalent: "")
                    closed.state = .on
                    menu.addItem(closed)
                }
            }
            if open.isEmpty {
                menu.addItem(NSMenuItem(title: "No open Keynote presentations", action: nil, keyEquivalent: ""))
            }
            let byName = Dictionary(grouping: open, by: \.name)
            for (index, presentation) in open.enumerated() {
                let folder = presentation.path.map { URL(fileURLWithPath: $0).deletingLastPathComponent().lastPathComponent }
                let duplicate = (byName[presentation.name]?.count ?? 0) > 1
                let title = duplicate ? "\(presentation.name) — \(folder ?? "Open presentation") (\(index + 1))" : presentation.name
                let item = action(title, #selector(pinPresentation(_:)))
                item.representedObject = presentation
                item.toolTip = presentation.path
                item.state = pinnedDestination?.identifies(presentation) == true ? .on : .off
                menu.addItem(item)
            }
        } catch {
            let message = error.localizedDescription
            let item = NSMenuItem(title: message.count > 65 ? "Couldn’t list Keynote presentations" : message, action: nil, keyEquivalent: "")
            item.toolTip = message
            menu.addItem(item)
        }
    }

    @objc private func useFrontPresentation() { pinnedDestination = nil }

    @objc private func pinPresentation(_ sender: NSMenuItem) {
        guard let destination = sender.representedObject as? KeynoteCapture.Destination else { return }
        pinnedDestination = destination
    }

    @objc private func showQuickNote() {
        if quickNote == nil {
            quickNote = QuickNote { [weak self] text in self?.capture(.text(text)) ?? false }
        }
        quickNote?.show()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private var timestampsEnabled: Bool { UserDefaults.standard.bool(forKey: Self.timestampPreference) }
    private var terminalHighlightsEnabled: Bool { UserDefaults.standard.bool(forKey: Self.terminalHighlightsPreference) }
    private var presenterNotesEnabled: Bool { UserDefaults.standard.bool(forKey: Self.presenterNotesPreference) }
    private var textImageEnabled: Bool { UserDefaults.standard.bool(forKey: Self.textImagePreference) }

    @objc private func toggleTimestamp() {
        let enabled = !timestampsEnabled
        UserDefaults.standard.set(enabled, forKey: Self.timestampPreference)
        timestampItem.state = enabled ? .on : .off
    }

    @objc private func toggleTerminalHighlights() {
        let enabled = !terminalHighlightsEnabled
        UserDefaults.standard.set(enabled, forKey: Self.terminalHighlightsPreference)
        terminalHighlightsItem.state = enabled ? .on : .off
    }

    @objc private func togglePresenterNotes() {
        let enabled = !presenterNotesEnabled
        UserDefaults.standard.set(enabled, forKey: Self.presenterNotesPreference)
        presenterNotesItem.state = enabled ? .on : .off
    }

    @objc private func toggleTextImage() {
        let enabled = !textImageEnabled
        UserDefaults.standard.set(enabled, forKey: Self.textImagePreference)
        textImageItem.state = enabled ? .on : .off
    }

    private func capture(_ payload: CapturePayload) -> Bool {
        guard !capturing else { return false }
        capturing = true
        defer { capturing = false }
        do {
            let receipt = try keynoter.append(payload, timestamp: timestampsEnabled ? Date() : nil, destination: pinnedDestination,
                                             preserveTerminalHighlights: terminalHighlightsEnabled, keepFullCaptureInNotes: presenterNotesEnabled,
                                             pasteTextAsImage: textImageEnabled)
            let target = "\(receipt.presentation) · Slide \(receipt.slide)"
            lastCapture.title = "Last: \(target)"
            var detail = target
            if receipt.includesPresenterNotes {
                detail += " · Full text in notes"
            } else if receipt.textWasShortened {
                detail += " · Text shortened to fit"
            }
            feedback.show(title: "Slide appended", detail: detail, success: true)
            return true
        } catch {
            reportFailure(error)
            return false
        }
    }

    private func reportFailure(_ error: Error) {
        lastCapture.title = "Last capture failed"
        feedback.show(title: "Didn’t capture a slide", detail: error.localizedDescription, success: false)
    }

    private func action(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        return item
    }

    private func installEditMenu() {
        let main = NSMenu()
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        NSApp.mainMenu = main
    }
}

func symbol(_ name: String, description: String) -> NSImage? {
    let image = NSImage(systemSymbolName: name, accessibilityDescription: description)
    image?.isTemplate = true
    return image
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
