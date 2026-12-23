import AppKit

final class FeedbackPanel {
    enum Corner { case topLeft, topRight }

    private var panel: NSPanel?
    private var dismiss: DispatchWorkItem?

    func show(title: String, detail: String, success: Bool, corner: Corner = .topRight) {
        dismiss?.cancel()
        panel?.orderOut(nil)
        let width: CGFloat = 338
        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 14
        background.layer?.masksToBounds = true

        let mark = NSImageView(image: symbol(success ? "checkmark.circle.fill" : "exclamationmark.circle.fill", description: title) ?? NSImage())
        mark.contentTintColor = success ? .systemGreen : .systemOrange
        mark.symbolConfiguration = .init(pointSize: 21, weight: .semibold)
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        let caption = NSTextField(wrappingLabelWithString: detail)
        caption.font = .systemFont(ofSize: 12)
        caption.textColor = .secondaryLabelColor
        caption.maximumNumberOfLines = 3
        caption.lineBreakMode = .byTruncatingTail
        caption.preferredMaxLayoutWidth = width - 64

        let labels = NSStackView(views: [heading, caption])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 3
        let row = NSStackView(views: [mark, labels])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 11
        row.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -14),
            row.topAnchor.constraint(equalTo: background.topAnchor, constant: 12),
            row.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -12),
            mark.widthAnchor.constraint(equalToConstant: 24),
            background.widthAnchor.constraint(equalToConstant: width),
        ])
        let height = max(62, background.fittingSize.height)
        let frame = NSRect(x: 0, y: 0, width: width, height: height)
        let hud = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hud.contentView = background
        hud.isOpaque = false
        hud.backgroundColor = .clear
        hud.hasShadow = true
        hud.level = .statusBar
        hud.ignoresMouseEvents = true
        hud.hidesOnDeactivate = false
        hud.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let left = corner == .topLeft ? visible.minX + 16 : visible.maxX - width - 16
            hud.setFrameOrigin(NSPoint(x: left, y: visible.maxY - height - 12))
        }
        panel = hud
        hud.orderFrontRegardless()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: "\(title). \(detail)", .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
        let task = DispatchWorkItem { [weak hud] in hud?.orderOut(nil) }
        dismiss = task
        DispatchQueue.main.asyncAfter(deadline: .now() + (success ? 3.2 : 8), execute: task)
    }
}

final class QuickNote: NSObject, NSWindowDelegate, NSTextViewDelegate {
    typealias Capture = (String, QuickNoteDestination?, @escaping (QuickNoteJob.Outcome) -> Void) -> Void

    private typealias Destination = KeynoteCapture.Destination
    private let window: NSPanel
    private let editor = NSTextView()
    private let submit = NSButton(title: "Append Slide", target: nil, action: nil)
    private let destinationPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let destinationStatus = NSTextField(labelWithString: "")
    private let listDestinations: () throws -> [Destination]
    private let menuBarDestination: () -> Destination?
    private let capture: Capture
    private var preference: QuickNoteDestinationPreference
    private var selection: QuickNoteDestination?
    private var open: [Destination] = []
    private var listError: Error?
    private var previousApp: NSRunningApplication?
    private var saving = false
    private var restoredDraft = false

    init(listDestinations: @escaping () throws -> [KeynoteCapture.Destination],
         menuBarDestination: @escaping () -> KeynoteCapture.Destination?,
         preference: QuickNoteDestinationPreference = .init(),
         capture: @escaping Capture) {
        self.listDestinations = listDestinations
        self.menuBarDestination = menuBarDestination
        self.preference = preference
        self.capture = capture
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 488, height: 302),
                         styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
        super.init()
        window.title = "Quick Note · Keynote Capture"
        window.minSize = NSSize(width: 390, height: 254)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.delegate = self
        window.center()

        let destinationLabel = NSTextField(labelWithString: "Destination:")
        destinationLabel.setContentHuggingPriority(.required, for: .horizontal)
        destinationPicker.setContentHuggingPriority(.defaultLow, for: .horizontal)
        destinationPicker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        destinationPicker.lineBreakMode = .byTruncatingTail
        destinationPicker.setAccessibilityLabel("Destination presentation")
        destinationPicker.autoenablesItems = false
        destinationPicker.target = self
        destinationPicker.action = #selector(destinationChanged)
        NotificationCenter.default.addObserver(self, selector: #selector(destinationMenuWillOpen),
                                               name: NSPopUpButton.willPopUpNotification, object: destinationPicker)
        destinationStatus.font = .systemFont(ofSize: 12)
        destinationStatus.lineBreakMode = .byTruncatingTail
        let scroll = NSScrollView()
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        editor.isRichText = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isGrammarCheckingEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.allowsUndo = true
        editor.font = .systemFont(ofSize: 15)
        editor.textContainerInset = NSSize(width: 7, height: 7)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.delegate = self
        editor.setAccessibilityLabel("Slide text")
        scroll.documentView = editor

        let appendShortcut = KeyboardShortcut.appendQuickNote
        let keyboardHint = NSTextField(labelWithString: "\(appendShortcut.display) to append · Esc to close")
        keyboardHint.textColor = .secondaryLabelColor
        keyboardHint.font = .systemFont(ofSize: 11)
        submit.bezelStyle = .rounded
        submit.keyEquivalent = appendShortcut.key
        submit.keyEquivalentModifierMask = appendShortcut.modifiers
        submit.toolTip = "Append Slide (\(appendShortcut.display))"
        submit.target = self
        submit.action = #selector(appendNote)
        submit.isEnabled = false

        let content = NSView()
        window.contentView = content
        for view in [destinationLabel, destinationPicker, destinationStatus, scroll, keyboardHint, submit] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            destinationLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            destinationLabel.centerYAnchor.constraint(equalTo: destinationPicker.centerYAnchor),
            destinationPicker.leadingAnchor.constraint(equalTo: destinationLabel.trailingAnchor, constant: 8),
            destinationPicker.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            destinationPicker.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            destinationStatus.leadingAnchor.constraint(equalTo: destinationLabel.leadingAnchor),
            destinationStatus.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            destinationStatus.topAnchor.constraint(equalTo: destinationPicker.bottomAnchor, constant: 5),
            scroll.leadingAnchor.constraint(equalTo: destinationLabel.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: destinationStatus.bottomAnchor, constant: 10),
            scroll.bottomAnchor.constraint(equalTo: submit.topAnchor, constant: -12),
            keyboardHint.leadingAnchor.constraint(equalTo: destinationLabel.leadingAnchor),
            keyboardHint.centerYAnchor.constraint(equalTo: submit.centerYAnchor),
            submit.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            submit.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
        ])
    }

    func show() {
        if !saving {
            if !window.isVisible && editor.string.isEmpty { selection = preference.remembered }
            refreshDestinations()
        }
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = front
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(editor)
    }

    @objc private func destinationMenuWillOpen(_ notification: Notification) {
        if !saving { refreshDestinations() }
    }

    private func refreshDestinations() {
        do {
            open = try listDestinations()
            listError = nil
        } catch {
            open = []
            listError = error
        }

        rebuildDestinationPicker()
    }

    private func rebuildDestinationPicker() {
        destinationPicker.removeAllItems()
        let menuBarName = menuBarDestination()?.name ?? "Front Presentation"
        destinationPicker.addItem(withTitle: "Use Menu Bar Destination (\(menuBarName))")
        destinationPicker.lastItem?.toolTip = "Follow the current Destination in the menu bar."
        let matched = selection?.resolve(in: open)
        var selectedItem = destinationPicker.lastItem
        if let selection, matched == nil {
            let title = "\(selection.name) (\(listError == nil ? "not open" : "unavailable"))"
            destinationPicker.addItem(withTitle: title)
            selectedItem = destinationPicker.lastItem
        }
        // Use menu items directly so a real deck can have the same title as a control row.
        for (title, deck) in zip(Destination.menuTitles(for: open), open) {
            let row = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            row.representedObject = deck
            row.toolTip = deck.path
            destinationPicker.menu?.addItem(row)
            if matched?.identifies(deck) == true { selectedItem = row }
        }
        destinationPicker.select(selectedItem)
        updateDestinationStatus()
    }

    @objc private func destinationChanged() {
        if let deck = destinationPicker.selectedItem?.representedObject as? Destination {
            selection = QuickNoteDestination(deck)
        } else if destinationPicker.indexOfSelectedItem == 0 {
            selection = nil
        }
        updateDestinationStatus()
    }

    private func updateDestinationStatus() {
        let message: String?
        if saving {
            message = "Saving the note to Keynote…"
        } else if listError != nil {
            message = "Couldn’t list Keynote presentations. Reopen the dropdown to retry."
        } else if let selection, selection.resolve(in: open) == nil {
            message = "Reopen the selected presentation or choose another destination."
        } else if selection == nil, let pin = menuBarDestination(), !open.contains(where: pin.identifies) {
            message = "The menu bar’s pinned presentation isn’t open. Choose another destination."
        } else if open.isEmpty {
            message = "Open a presentation in Keynote, then reopen the dropdown."
        } else {
            message = nil
        }
        destinationStatus.stringValue = message ?? (restoredDraft ? "Draft restored. Edit it or try appending again." : "Append an idea as a new slide.")
        destinationStatus.textColor = message == nil ? .secondaryLabelColor : .labelColor
        destinationStatus.toolTip = listError?.localizedDescription ?? message
        updateSubmit()
    }

    private func updateSubmit() {
        let hasDestination: Bool
        if let selection {
            hasDestination = selection.resolve(in: open) != nil
        } else if listError != nil {
            // Let the normal capture path explain an Automation error if listing failed.
            hasDestination = true
        } else if let pin = menuBarDestination() {
            hasDestination = open.contains(where: pin.identifies)
        } else {
            hasDestination = !open.isEmpty
        }
        submit.isEnabled = !saving && hasDestination && Clipboard.clean(editor.string) != nil
    }

    func textDidChange(_ notification: Notification) { updateSubmit() }

    func handleGlobalShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        guard window.isKeyWindow, shortcut.matches(.appendQuickNote) else { return false }
        // A customized global binding must not steal Append Slide while this editor has focus.
        appendNote()
        return true
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            window.performClose(nil)
            return true
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        if NSApp.isActive {
            if #available(macOS 14.0, *), let previousApp {
                NSApp.yieldActivation(to: previousApp)
                previousApp.activate(from: .current, options: [])
            } else {
                previousApp?.activate(options: [.activateIgnoringOtherApps])
            }
        }
        previousApp = nil
    }

    @objc private func appendNote() {
        guard !saving, submit.isEnabled, let text = Clipboard.clean(editor.string) else { return }
        // Retain the raw draft and selection until Keynote confirms the append.
        saving = true
        editor.isEditable = false
        destinationPicker.isEnabled = false
        updateDestinationStatus()
        window.performClose(nil)
        capture(text, selection) { [weak self] outcome in
            guard let self else { return }
            self.saving = false
            self.editor.isEditable = true
            self.destinationPicker.isEnabled = true
            switch outcome {
            case .saved(_, let selection):
                self.preference.remember(selection)
                self.selection = selection
                self.restoredDraft = false
                self.editor.string = ""
                self.rebuildDestinationPicker()
            case .failed:
                self.restoredDraft = true
                self.updateDestinationStatus()
            }
        }
    }

    deinit { NotificationCenter.default.removeObserver(self) }
}
