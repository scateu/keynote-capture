import AppKit

final class ShortcutSettings: NSObject, NSWindowDelegate {
    private struct Row {
        let record: NSButton
        let clear: NSButton
    }

    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 475),
                                styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let shortcuts: GlobalShortcuts
    private let didChange: () -> Void
    private let instructions = NSTextField(wrappingLabelWithString: "")
    private var rows: [ShortcutCommand: Row] = [:]
    private var recording: ShortcutCommand?
    private var monitor: Any?

    init(shortcuts: GlobalShortcuts, didChange: @escaping () -> Void) {
        self.shortcuts = shortcuts
        self.didChange = didChange
        super.init()
        panel.title = "Keyboard Shortcuts · Keynote Capture"
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.center()

        instructions.font = .systemFont(ofSize: 13)
        instructions.maximumNumberOfLines = 2

        let commands = ShortcutCommand.allCases
        let grid = NSGridView(views: commands.enumerated().map { index, command in
            let label = NSTextField(labelWithString: command.title)
            let record = NSButton(title: "Record…", target: self, action: #selector(startRecording(_:)))
            record.tag = index
            record.setAccessibilityLabel("Shortcut for \(command.title)")
            record.widthAnchor.constraint(equalToConstant: 120).isActive = true
            let clear = NSButton(title: "Clear", target: self, action: #selector(clearShortcut(_:)))
            clear.tag = index
            clear.setAccessibilityLabel("Clear shortcut for \(command.title)")
            rows[command] = Row(record: record, clear: clear)
            return [label, record, clear]
        })
        grid.rowSpacing = 9
        grid.columnSpacing = 12
        grid.yPlacement = .center
        grid.column(at: 0).width = 271

        let restore = NSButton(title: "Restore Defaults", target: self, action: #selector(restoreDefaults))
        let done = NSButton(title: "Done", target: self, action: #selector(close))
        let content = NSView()
        panel.contentView = content
        for view in [instructions, grid, restore, done] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            instructions.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            instructions.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            instructions.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            instructions.heightAnchor.constraint(equalToConstant: 38),
            grid.leadingAnchor.constraint(equalTo: instructions.leadingAnchor),
            grid.topAnchor.constraint(equalTo: instructions.bottomAnchor, constant: 5),
            done.topAnchor.constraint(greaterThanOrEqualTo: grid.bottomAnchor, constant: 12),
            done.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -17),
            done.trailingAnchor.constraint(equalTo: instructions.trailingAnchor),
            restore.leadingAnchor.constraint(equalTo: instructions.leadingAnchor),
            restore.centerYAnchor.constraint(equalTo: done.centerYAnchor),
        ])
        refresh()
    }

    func show() {
        if !panel.isVisible { shortcuts.resume(); didChange(); refresh() }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func windowDidResignKey(_ notification: Notification) { finishRecording() }
    func windowWillClose(_ notification: Notification) { finishRecording() }

    @objc private func close() { panel.performClose(nil) }

    @objc private func startRecording(_ sender: NSButton) {
        let command = ShortcutCommand.allCases[sender.tag]
        let sameRow = recording == command
        finishRecording()
        guard !sameRow else { return }
        recording = command
        shortcuts.suspend()
        didChange()
        refresh(message: "Press a key with at least two modifiers for \(command.title), or press Esc to cancel.")
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow, let command = self.recording else { return event }
            if event.isARepeat { return nil }
            if event.characters == "\u{1b}" && event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
                self.finishRecording()
            } else if let shortcut = KeyboardShortcut(event: event) {
                self.finishRecording(assigning: shortcut, to: command)
            } else {
                self.refresh(message: "Use a key with at least two modifiers, or press Esc to cancel.", isError: true)
            }
            return nil
        }
    }

    private func finishRecording(assigning shortcut: KeyboardShortcut? = nil, to command: ShortcutCommand? = nil) {
        guard recording != nil else { return }
        recording = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        shortcuts.resume()
        let message: String?
        if let shortcut, let command { message = shortcuts.assign(shortcut, to: command) }
        else { message = nil }
        didChange()
        refresh(message: message, isError: message != nil)
    }

    @objc private func clearShortcut(_ sender: NSButton) {
        finishRecording()
        shortcuts.clear(ShortcutCommand.allCases[sender.tag])
        didChange()
        refresh()
    }

    @objc private func restoreDefaults() {
        finishRecording()
        shortcuts.restoreDefaults()
        didChange()
        refresh()
    }

    private func refresh(message: String? = nil, isError: Bool = false) {
        var unavailable: [String] = []
        for (command, row) in rows {
            let shortcut = shortcuts.shortcut(for: command)
            row.record.title = recording == command ? "Press keys…" : shortcut?.display ?? "Record…"
            row.clear.isEnabled = shortcut != nil
            if recording == nil, let shortcut, !shortcuts.isActive(command) { unavailable.append(shortcut.display) }
        }
        instructions.textColor = isError ? .systemRed : .secondaryLabelColor
        instructions.stringValue = message ?? (unavailable.isEmpty
            ? "Click a shortcut to change it. Shortcuts work even when another app is active. Changes save automatically."
            : "Unavailable: \(unavailable.sorted().joined(separator: ", ")). Choose another shortcut or use the menu.")
    }

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
}
