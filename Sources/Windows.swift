import AppKit

final class FeedbackPanel {
    private var panel: NSPanel?
    private var dismiss: DispatchWorkItem?

    func show(title: String, detail: String, success: Bool) {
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
            hud.setFrameOrigin(NSPoint(x: visible.maxX - width - 16, y: visible.maxY - height - 12))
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
    enum CaptureResult { case failed, captured(restoreFocus: Bool) }

    private let window: NSPanel
    private let editor = NSTextView()
    private let submit = NSButton(title: "Append Slide", target: nil, action: nil)
    private let capture: (String) -> CaptureResult
    private var previousApp: NSRunningApplication?
    private var restoreFocusOnClose = true

    init(capture: @escaping (String) -> CaptureResult) {
        self.capture = capture
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 488, height: 278),
                         styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
        super.init()
        window.title = "Quick Note · Keynote Capture"
        window.minSize = NSSize(width: 390, height: 230)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.delegate = self
        window.center()

        let hint = NSTextField(labelWithString: "Append an idea to the end of the front presentation.")
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: 12)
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

        let keyboardHint = NSTextField(labelWithString: "⌘↩ to append · Esc to close")
        keyboardHint.textColor = .secondaryLabelColor
        keyboardHint.font = .systemFont(ofSize: 11)
        submit.bezelStyle = .rounded
        submit.keyEquivalent = "\r"
        submit.keyEquivalentModifierMask = [.command]
        submit.toolTip = "Append Slide (Command–Return)"
        submit.target = self
        submit.action = #selector(appendNote)
        submit.isEnabled = false

        let content = NSView()
        window.contentView = content
        for view in [hint, scroll, keyboardHint, submit] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            hint.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            hint.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            scroll.leadingAnchor.constraint(equalTo: hint.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 10),
            scroll.bottomAnchor.constraint(equalTo: submit.topAnchor, constant: -12),
            keyboardHint.leadingAnchor.constraint(equalTo: hint.leadingAnchor),
            keyboardHint.centerYAnchor.constraint(equalTo: submit.centerYAnchor),
            submit.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            submit.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
        ])
    }

    func show() {
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = front
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(editor)
    }

    func textDidChange(_ notification: Notification) { submit.isEnabled = Clipboard.clean(editor.string) != nil }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            window.performClose(nil)
            return true
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        if restoreFocusOnClose, NSApp.isActive {
            if #available(macOS 14.0, *), let previousApp {
                NSApp.yieldActivation(to: previousApp)
                previousApp.activate(from: .current, options: [])
            } else {
                previousApp?.activate(options: [.activateIgnoringOtherApps])
            }
        }
        previousApp = nil
        restoreFocusOnClose = true
    }

    @objc private func appendNote() {
        guard let text = Clipboard.clean(editor.string), case .captured(let restoreFocus) = capture(text) else { return }
        restoreFocusOnClose = restoreFocus
        editor.string = ""
        submit.isEnabled = false
        window.performClose(nil)
    }
}
