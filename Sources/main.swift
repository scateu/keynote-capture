import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let timestampPreference = "appendTimestamp"
    private static let foregroundPreference = "bringKeynoteToFrontAfterCapture"
    private let keynoter = KeynoteCapture()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let destinationMenu = NSMenu(title: "Destination")
    private let destinationItem = NSMenuItem(title: "Destination: Front Presentation", action: nil, keyEquivalent: "")
    private let feedback = FeedbackPanel()
    private lazy var shortcuts = GlobalShortcuts { [weak self] command in self?.perform(command) }
    private var shortcutSettings: ShortcutSettings?
    private var quickNote: QuickNote?
    private var clipboardSource: ClipboardSourceHistory?
    private var pinnedDestination: KeynoteCapture.Destination? {
        didSet { destinationItem.title = "Destination: \(pinnedDestination?.name ?? "Front Presentation")" }
    }
    private var capturing = false
    private var commands: [ShortcutCommand: NSMenuItem] = [:]
    private let lastCapture = NSMenuItem(title: "No captures yet", action: nil, keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        observeClipboard(frontmost: NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(frontmostApplicationChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        let button = statusItem.button
        button?.image = symbol("rectangle.stack.badge.plus", description: "Keynote Capture")
        button?.setAccessibilityLabel("Keynote Capture")
        menu.addItem(command(.capture, #selector(captureClipboard)))
        menu.addItem(command(.monoText, #selector(captureTerminalText)))
        menu.addItem(command(.quickNote, #selector(showQuickNote)))
        menu.addItem(command(.bringKeynote, #selector(bringKeynoteToFront)))
        menu.addItem(.separator())
        destinationMenu.delegate = self
        destinationItem.submenu = destinationMenu
        destinationMenu.addItem(command(.useFrontPresentation, #selector(useFrontPresentation)))
        menu.addItem(destinationItem)
        let timestampItem = command(.timestamp, #selector(toggleTimestamp))
        timestampItem.state = timestampsEnabled ? .on : .off
        menu.addItem(timestampItem)
        let foregroundItem = command(.activateAfterCapture, #selector(toggleForeground))
        foregroundItem.state = foregroundEnabled ? .on : .off
        menu.addItem(foregroundItem)
        menu.addItem(command(.settings, #selector(showShortcutSettings)))
        menu.addItem(.separator())
        menu.addItem(lastCapture)
        menu.addItem(.separator())
        menu.addItem(command(.quit, #selector(quit)))
        statusItem.menu = menu
        shortcuts.resume()
        refreshShortcutLabels()
    }

    func applicationWillTerminate(_ notification: Notification) {
        shortcuts.suspend()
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
        guard !capturing else {
            feedback.show(title: "Capture in progress", detail: "Wait for the current capture to finish, then try again.", success: false)
            return
        }
        observeClipboard(frontmost: NSWorkspace.shared.frontmostApplication)
        guard let payload = Clipboard.read(.general, likelyTerminal: clipboardSource?.likelyTerminal == true, forceTerminal: forceTerminal) else {
            reportFailure(CaptureFailure.emptyClipboard)
            return
        }
        capturing = true
        defer { capturing = false }
        do {
            let receipt = try keynoter.append(payload, timestamp: timestampsEnabled ? Date() : nil, destination: pinnedDestination)
            reportSuccess(receipt, bringForward: foregroundEnabled)
        } catch {
            reportFailure(error)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === destinationMenu, let automatic = commands[.useFrontPresentation] else { return }
        menu.removeAllItems()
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
            for (title, presentation) in zip(KeynoteCapture.Destination.menuTitles(for: open), open) {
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
            quickNote = QuickNote(listDestinations: { [keynoter] in try keynoter.destinations() },
                                  menuBarDestination: { [weak self] in self?.pinnedDestination }) { [weak self] text, selection, complete in
                guard let self else { complete(.failed("The helper is closing.")); return }
                self.submitQuickNote(text, selection: selection, complete: complete)
            }
        }
        quickNote?.show()
    }

    @objc private func showShortcutSettings() {
        if shortcutSettings == nil {
            shortcutSettings = ShortcutSettings(shortcuts: shortcuts) { [weak self] in self?.refreshShortcutLabels() }
        }
        shortcutSettings?.show()
    }

    @objc private func bringKeynoteToFront() {
        keynoter.bringToFront(preferredApplicationID: pinnedDestination?.applicationID) { [weak self] error in
            self?.feedback.show(title: "Couldn’t bring Keynote to front", detail: error.localizedDescription, success: false)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private var timestampsEnabled: Bool { UserDefaults.standard.bool(forKey: Self.timestampPreference) }
    private var foregroundEnabled: Bool { UserDefaults.standard.bool(forKey: Self.foregroundPreference) }

    @objc private func toggleTimestamp() {
        let enabled = !timestampsEnabled
        UserDefaults.standard.set(enabled, forKey: Self.timestampPreference)
        commands[.timestamp]?.state = enabled ? .on : .off
    }

    @objc private func toggleForeground() {
        let enabled = !foregroundEnabled
        UserDefaults.standard.set(enabled, forKey: Self.foregroundPreference)
        commands[.activateAfterCapture]?.state = enabled ? .on : .off
    }

    private func submitQuickNote(_ text: String, selection: QuickNoteDestination?, complete: @escaping (QuickNoteJob.Outcome) -> Void) {
        guard !capturing else {
            let reason = "Another capture is in progress."
            complete(.failed(reason))
            reportQuickNoteFailure(reason)
            return
        }
        capturing = true
        let bringForward = foregroundEnabled
        let request = QuickNoteJob.Request(text: text, selection: selection, menuBarPin: pinnedDestination,
                                           timestamp: timestampsEnabled ? Date() : nil)
        QuickNoteJob.submit(request) { [weak self] outcome in
            complete(outcome)
            guard let self else { return }
            self.capturing = false
            switch outcome {
            case .saved(let receipt, _): self.reportSuccess(receipt, bringForward: bringForward, corner: .topLeft)
            case .failed(let reason): self.reportQuickNoteFailure(reason)
            }
        }
    }

    private func reportSuccess(_ receipt: KeynoteCapture.Receipt, bringForward: Bool, corner: FeedbackPanel.Corner = .topRight) {
        let target = "\(receipt.presentation) · Slide \(receipt.slide)"
        lastCapture.title = "Last: \(target)"
        feedback.show(title: "Slide appended", detail: target, success: true, corner: corner)
        if bringForward {
            keynoter.bringToFront(preferredApplicationID: receipt.applicationID, requirePreferred: true) { [weak self] error in
                self?.feedback.show(title: "Slide appended, but Keynote couldn’t come forward",
                                    detail: error.localizedDescription, success: false, corner: corner)
            }
        }
    }

    private func reportQuickNoteFailure(_ reason: String) {
        lastCapture.title = "Last capture failed"
        feedback.show(title: "Note wasn’t confirmed — draft kept", detail: reason, success: false, corner: .topLeft)
    }

    private func reportFailure(_ error: Error) {
        lastCapture.title = "Last capture failed"
        feedback.show(title: "Didn’t capture a slide", detail: error.localizedDescription, success: false)
    }

    private func command(_ command: ShortcutCommand, _ selector: Selector) -> NSMenuItem {
        let item = action(command.title, selector)
        commands[command] = item
        return item
    }

    private func perform(_ command: ShortcutCommand) {
        if let shortcut = shortcuts.shortcut(for: command), quickNote?.handleGlobalShortcut(shortcut) == true { return }
        guard let item = commands[command], let selector = item.action else { return }
        NSApp.sendAction(selector, to: self, from: item)
    }

    private func refreshShortcutLabels() {
        for (command, item) in commands {
            let shortcut = shortcuts.isActive(command) ? shortcuts.shortcut(for: command) : nil
            item.keyEquivalent = shortcut?.key ?? ""
            item.keyEquivalentModifierMask = shortcut?.modifiers ?? []
        }
        let captureKey = shortcuts.isActive(.capture) ? shortcuts.shortcut(for: .capture)?.display : nil
        statusItem.button?.toolTip = captureKey.map { "Keynote Capture — \($0)" } ?? "Keynote Capture"
    }

    private func action(_ title: String, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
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

if CommandLine.arguments == [CommandLine.arguments[0], QuickNoteJob.workerArgument] {
    do { try QuickNoteJob.runWorker(); exit(0) }
    catch { exit(1) }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
