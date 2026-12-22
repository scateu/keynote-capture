import AppKit
import Carbon
import ImageIO
import UniformTypeIdentifiers

enum CaptureFailure: LocalizedError {
    case emptyClipboard
    case keynoteNotRunning
    case noPresentation
    case permissionDenied
    case couldNotPrepareImage
    case invalidResponse
    case automation(String)

    var errorDescription: String? {
        switch self {
        case .emptyClipboard: return "Copy an image or some text first."
        case .keynoteNotRunning, .noPresentation: return "Open a presentation in Keynote and try again."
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
    struct Receipt {
        let presentation: String
        let slide: Int
        let includesPresenterNotes: Bool
    }

    private static let bundleIDs: Set<String> = ["com.apple.iWork.Keynote", "com.apple.Keynote"]
    private let scriptURL: URL?
    private var loadedScript: KeynoteScript?

    init(scriptURL: URL? = Bundle.main.url(forResource: "Capture", withExtension: "scpt")) {
        self.scriptURL = scriptURL
    }

    func append(_ payload: CapturePayload, timestamp: Date? = nil) throws -> Receipt {
        let workspace = NSWorkspace.shared
        let candidates = ([workspace.frontmostApplication].compactMap { $0 } + workspace.runningApplications)
        guard let appID = candidates.first(where: { Self.bundleIDs.contains($0.bundleIdentifier ?? "") })?.bundleIdentifier else {
            throw CaptureFailure.keynoteNotRunning
        }
        return try append(payload, applicationID: appID, timestamp: timestamp)
    }

    func append(_ payload: CapturePayload, applicationID: String, expectedDeckID: String? = nil, timestamp: Date? = nil) throws -> Receipt {
        let script = try loadedScript ?? KeynoteScript(url: scriptURL)
        loadedScript = script
        let app = NSAppleEventDescriptor(string: applicationID)
        let deck = try script.call("deckinfo", [app])
        if deck.descriptorType == typeAEList && deck.numberOfItems == 0 { throw CaptureFailure.noPresentation }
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
        var notes = ""
        var size = 0
        var fontName = ""
        var styledSlide = ""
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
        case .text(let text, let style):
            let layout = SlideLayout.text(text, style: style, slideWidth: Int(width), slideHeight: Int(height), footerHeight: footerHeight)
            kind = "text"
            contents = layout.preview
            notes = layout.notes
            size = layout.fontSize
            fontName = layout.fontName
            frame = layout.frame
            if style == .plain {
                styledSlide = try PlainTextTemplate.write(in: prepareTempDirectory(), slideWidth: Int(width), slideHeight: Int(height)).path
            }
        }

        let timestampSpec = NSAppleEventDescriptor.list()
        if let stamp {
            timestampSpec.insert(NSAppleEventDescriptor(string: stamp.text), at: 1)
            for (index, value) in [stamp.width, stamp.fontSize, stamp.marginRight, stamp.marginBottom].enumerated() {
                timestampSpec.insert(NSAppleEventDescriptor(int32: Int32(clamping: value)), at: index + 2)
            }
            timestampSpec.insert(NSAppleEventDescriptor(string: SlideLayout.Timestamp.fontName), at: 6)
        }
        let arguments = [app] + [id, kind, contents, notes].map(NSAppleEventDescriptor.init(string:))
            + [frame.x, frame.y, frame.width, frame.height, size].map { NSAppleEventDescriptor(int32: Int32(clamping: $0)) }
            + [NSAppleEventDescriptor(string: fontName), timestampSpec, NSAppleEventDescriptor(string: styledSlide)]
        let result = try script.call("appendcapture", arguments)
        guard result.int32Value > 0 else { throw CaptureFailure.invalidResponse }
        return Receipt(presentation: name, slide: Int(result.int32Value), includesPresenterNotes: !notes.isEmpty)
    }
}
