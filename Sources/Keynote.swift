import AppKit
import Carbon
import ImageIO
import UniformTypeIdentifiers

enum CaptureFailure: LocalizedError {
    case emptyClipboard
    case keynoteNotRunning
    case noPresentation
    case pinnedPresentationUnavailable(String)
    case permissionDenied
    case couldNotPrepareImage
    case invalidResponse
    case automation(String)

    var errorDescription: String? {
        switch self {
        case .emptyClipboard: return "Copy an image or some text first."
        case .keynoteNotRunning, .noPresentation: return "Open a presentation in Keynote and try again."
        case .pinnedPresentationUnavailable(let name): return "“\(name)” is no longer open. Reopen it or choose another Destination. No slide was added."
        case .permissionDenied: return "Allow Keynote Capture to control Keynote in System Settings → Privacy & Security → Automation."
        case .couldNotPrepareImage: return "The clipboard image could not be prepared for Keynote."
        case .invalidResponse: return "Keynote didn’t confirm the capture. Check the last slide before retrying."
        case .automation(let message): return message
        }
    }
}

final class KeynoteScript {
    private let script: NSAppleScript

    init(url: URL?) throws {
        var details: NSDictionary?
        guard let url, let script = NSAppleScript(contentsOf: url, error: &details) else {
            throw CaptureFailure.automation("The built-in Keynote script could not be loaded.")
        }
        self.script = script
    }

    /// Arguments are Apple event descriptors, never interpolated into executable source.
    func call(_ handler: String, _ values: [NSAppleEventDescriptor] = []) throws -> NSAppleEventDescriptor {
        let arguments = NSAppleEventDescriptor.list()
        for (index, value) in values.enumerated() { arguments.insert(value, at: index + 1) }
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kASAppleScriptSuite), eventID: AEEventID(kASSubroutineEvent),
            targetDescriptor: .null(), returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
        )
        event.setParam(NSAppleEventDescriptor(string: handler), forKeyword: AEKeyword(keyASSubroutineName))
        event.setParam(arguments, forKeyword: AEKeyword(keyDirectObject))
        var details: NSDictionary?
        let result = script.executeAppleEvent(event, error: &details)
        if let details {
            let code = (details[NSAppleScript.errorNumber] as? NSNumber)?.intValue
            if code == -1743 { throw CaptureFailure.permissionDenied }
            if code == -600 { throw CaptureFailure.keynoteNotRunning }
            if code == -1712 {
                throw CaptureFailure.automation("Keynote didn’t respond in time. Check the last slide before retrying.")
            }
            let message = details[NSAppleScript.errorMessage] as? String
            throw CaptureFailure.automation(message ?? "Keynote could not append the slide.")
        }
        return result
    }
}

final class KeynoteCapture {
    struct Destination: Codable {
        let applicationID: String
        let documentID: String
        let name: String
        let path: String?

        func identifies(_ other: Self) -> Bool {
            applicationID == other.applicationID && documentID == other.documentID
        }

        static func menuTitles(for open: [Self]) -> [String] {
            let byName = Dictionary(grouping: open, by: \.name)
            return open.enumerated().map { index, presentation in
                guard (byName[presentation.name]?.count ?? 0) > 1 else { return presentation.name }
                let folder = presentation.path.map { URL(fileURLWithPath: $0).deletingLastPathComponent().lastPathComponent }
                return "\(presentation.name) — \(folder ?? "Open presentation") (\(index + 1))"
            }
        }
    }

    struct Receipt: Codable {
        let applicationID: String
        let presentation: String
        let slide: Int
    }

    private static let bundleIDs = ["com.apple.Keynote", "com.apple.iWork.Keynote"]
    private let scriptURL: URL?
    private var loadedScript: KeynoteScript?

    init(scriptURL: URL? = Bundle.main.url(forResource: "Capture", withExtension: "scpt")) {
        self.scriptURL = scriptURL
    }

    private func script() throws -> KeynoteScript {
        let script = try loadedScript ?? KeynoteScript(url: scriptURL)
        loadedScript = script
        return script
    }

    private func runningKeynotes() -> [String] {
        let workspace = NSWorkspace.shared
        let candidates = ([workspace.frontmostApplication].compactMap { $0 } + workspace.runningApplications)
        var seen: Set<String> = []
        return candidates.compactMap { app in
            guard let id = app.bundleIdentifier, Self.bundleIDs.contains(id), !app.isTerminated, seen.insert(id).inserted else { return nil }
            return id
        }
    }

    /// Foregrounding is separate from appending: failure here never rolls back a slide.
    func bringToFront(preferredApplicationID: String? = nil, requirePreferred: Bool = false,
                      onFailure: @escaping (Error) -> Void) {
        let workspace = NSWorkspace.shared
        let running = runningKeynotes()
        let priority = preferredApplicationID.map { [$0] } ?? []
        let ids = requirePreferred ? priority.filter { running.contains($0) }
            : priority.filter { running.contains($0) } + running + Self.bundleIDs
        let url = ids.lazy.compactMap { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.bundleURL
                ?? workspace.urlForApplication(withBundleIdentifier: id)
        }.first
        guard let url else {
            let message = requirePreferred ? "The Keynote app used for this capture is no longer running." : "Keynote isn’t installed."
            onFailure(CaptureFailure.automation(message))
            return
        }
        // Launch Services can foreground an already-running app even when the helper is in the background.
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.addsToRecentItems = false
        workspace.openApplication(at: url, configuration: config) { _, error in
            if let error { DispatchQueue.main.async { onFailure(error) } }
        }
    }

    func destinations() throws -> [Destination] {
        var open: [Destination] = []
        var firstError: Error?
        for applicationID in runningKeynotes() {
            do { open += try destinations(applicationID: applicationID) }
            catch { if firstError == nil { firstError = error } }
        }
        if open.isEmpty, let firstError { throw firstError }
        return open
    }

    func destinations(applicationID: String) throws -> [Destination] {
        let rows = try script().call("destinations", [NSAppleEventDescriptor(string: applicationID)])
        guard rows.descriptorType == typeAEList else { throw CaptureFailure.invalidResponse }
        return (0..<rows.numberOfItems).compactMap { index in
            guard let row = rows.atIndex(index + 1), let id = row.atIndex(1)?.stringValue, !id.isEmpty,
                  let name = row.atIndex(2)?.stringValue else { return nil }
            let path = row.atIndex(3)?.stringValue
            return Destination(applicationID: applicationID, documentID: id, name: name, path: path?.isEmpty == false ? path : nil)
        }
    }

    func append(_ payload: CapturePayload, timestamp: Date? = nil, destination: Destination? = nil) throws -> Receipt {
        let running = runningKeynotes()
        if let destination {
            guard running.contains(destination.applicationID) else { throw CaptureFailure.pinnedPresentationUnavailable(destination.name) }
            return try append(payload, applicationID: destination.applicationID, timestamp: timestamp, destination: destination)
        }
        guard let appID = running.first else {
            throw CaptureFailure.keynoteNotRunning
        }
        return try append(payload, applicationID: appID, timestamp: timestamp)
    }

    func append(_ payload: CapturePayload, applicationID: String, expectedDeckID: String? = nil, timestamp: Date? = nil,
                destination: Destination? = nil) throws -> Receipt {
        let script = try script()
        let app = NSAppleEventDescriptor(string: applicationID)
        let deck = try script.call("deckinfo", [app, NSAppleEventDescriptor(string: destination?.documentID ?? "")])
        if deck.descriptorType == typeAEList && deck.numberOfItems == 0 {
            if let destination { throw CaptureFailure.pinnedPresentationUnavailable(destination.name) }
            throw CaptureFailure.noPresentation
        }
        guard deck.numberOfItems == 4,
              let id = deck.atIndex(1)?.stringValue, !id.isEmpty,
              let name = deck.atIndex(2)?.stringValue,
              let width = deck.atIndex(3)?.int32Value, width > 0,
              let height = deck.atIndex(4)?.int32Value, height > 0 else { throw CaptureFailure.invalidResponse }
        if let expectedDeckID, id != expectedDeckID {
            throw CaptureFailure.automation("The front presentation changed before the capture. No slide was added.")
        }
        let stamp = timestamp.map { SlideLayout.timestamp($0, slideWidth: Int(width), slideHeight: Int(height)) }
        let footerHeight = stamp?.footerHeight ?? 0

        var tempDirectory: URL?
        defer { if let tempDirectory { try? FileManager.default.removeItem(at: tempDirectory) } }
        func prepareTempDirectory() throws -> URL {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("keynote-capture-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            tempDirectory = directory
            return directory
        }
        var size = 0
        var fontName = ""
        let formatting = NSAppleEventDescriptor.list()
        let frame: SlideLayout
        let kind: String
        let contents: String
        switch payload {
        case .image(let image):
            let file = try prepareTempDirectory().appendingPathComponent("Capture.png")
            guard let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                throw CaptureFailure.couldNotPrepareImage
            }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw CaptureFailure.couldNotPrepareImage }
            kind = "image"
            contents = file.path
            frame = .image(pixelWidth: image.width, pixelHeight: image.height, slideWidth: Int(width), slideHeight: Int(height), footerHeight: footerHeight)
        case .text(let text):
            let layout = SlideLayout.text(text.string, style: text.style, slideWidth: Int(width), slideHeight: Int(height),
                                          footerHeight: footerHeight, boldRanges: text.boldRanges)
            let colors = text.colors
            let background = text.style == .terminal ? text.terminalBackground : nil
            kind = "text"
            contents = layout.content
            size = layout.fontSize
            fontName = layout.fontName
            frame = layout.frame
            let hasStyles = !colors.isEmpty || background != nil || !text.boldRanges.isEmpty
            let preview: TextSlideTemplate.StyledPreview? = hasStyles ? .init(
                text: layout.content, colors: colors, fontSize: size, fontName: fontName, background: background, boldRanges: text.boldRanges
            ) : nil
            let styledSlide = try TextSlideTemplate.write(in: prepareTempDirectory(), slideWidth: Int(width), slideHeight: Int(height), styledPreview: preview)
            let defaultColorRanges = NSAppleEventDescriptor.list()
            for (index, range) in (preview?.uncoloredRanges ?? []).enumerated() {
                let span = NSAppleEventDescriptor.list()
                span.insert(NSAppleEventDescriptor(int32: Int32(clamping: range.lowerBound)), at: 1)
                span.insert(NSAppleEventDescriptor(int32: Int32(clamping: range.upperBound)), at: 2)
                defaultColorRanges.insert(span, at: index + 1)
            }
            formatting.insert(NSAppleEventDescriptor(string: styledSlide.path), at: 1)
            formatting.insert(NSAppleEventDescriptor(boolean: preview != nil), at: 2)
            formatting.insert(defaultColorRanges, at: 3)
        }

        let timestampSpec = NSAppleEventDescriptor.list()
        if let stamp {
            timestampSpec.insert(NSAppleEventDescriptor(string: stamp.text), at: 1)
            for (index, value) in [stamp.width, stamp.fontSize, stamp.marginRight, stamp.marginBottom].enumerated() {
                timestampSpec.insert(NSAppleEventDescriptor(int32: Int32(clamping: value)), at: index + 2)
            }
            timestampSpec.insert(NSAppleEventDescriptor(string: SlideLayout.Timestamp.fontName), at: 6)
        }
        let arguments = [app] + [id, kind, contents].map(NSAppleEventDescriptor.init(string:))
            + [frame.x, frame.y, frame.width, frame.height, size].map { NSAppleEventDescriptor(int32: Int32(clamping: $0)) }
            + [NSAppleEventDescriptor(string: fontName), timestampSpec, formatting]
        let result = try script.call("appendcapture", arguments)
        guard result.int32Value > 0 else { throw CaptureFailure.invalidResponse }
        return Receipt(applicationID: applicationID, presentation: name, slide: Int(result.int32Value))
    }
}
