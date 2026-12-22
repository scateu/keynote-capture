import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let timestampPreference = "appendTimestamp"
    private let keynoter = KeynoteCapture()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let feedback = FeedbackPanel()
    private var hotKey: HotKey?
    private var quickNote: QuickNote?
    private var capturing = false
    private lazy var captureItem = action("Capture Clipboard", #selector(captureClipboard))
    private lazy var timestampItem = action("Add Capture Timestamp", #selector(toggleTimestamp))
    private let lastCapture = NSMenuItem(title: "No captures yet", action: nil, keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        let button = statusItem.button
        button?.image = symbol("rectangle.stack.badge.plus", description: "Keynote Capture")
        button?.setAccessibilityLabel("Keynote Capture")
        menu.addItem(captureItem)
        menu.addItem(action("Quick Note…", #selector(showQuickNote)))
        menu.addItem(.separator())
        timestampItem.state = timestampsEnabled ? .on : .off
        menu.addItem(timestampItem)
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
            menu.insertItem(NSMenuItem(title: "Shortcut unavailable — use this menu", action: nil, keyEquivalent: ""), at: 2)
            button?.toolTip = "Keynote Capture"
        }
    }

    func applicationWillTerminate(_ notification: Notification) { hotKey?.unregister() }

    @objc private func captureClipboard() {
        guard !capturing else { return }
        guard let payload = Clipboard.read(.general) else {
            reportFailure(CaptureFailure.emptyClipboard)
            return
        }
        _ = capture(payload)
    }

    @objc private func showQuickNote() {
        if quickNote == nil {
            quickNote = QuickNote { [weak self] text in self?.capture(.text(text)) ?? false }
        }
        quickNote?.show()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private var timestampsEnabled: Bool { UserDefaults.standard.bool(forKey: Self.timestampPreference) }

    @objc private func toggleTimestamp() {
        let enabled = !timestampsEnabled
        UserDefaults.standard.set(enabled, forKey: Self.timestampPreference)
        timestampItem.state = enabled ? .on : .off
    }

    private func capture(_ payload: CapturePayload) -> Bool {
        guard !capturing else { return false }
        capturing = true
        defer { capturing = false }
        do {
            let receipt = try keynoter.append(payload, timestamp: timestampsEnabled ? Date() : nil)
            let target = "\(receipt.presentation) · Slide \(receipt.slide)"
            lastCapture.title = "Last: \(target)"
            feedback.show(title: "Slide appended", detail: receipt.includesPresenterNotes ? "\(target) · Full text in notes" : target, success: true)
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
