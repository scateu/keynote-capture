import AppKit

enum TestFailure: Error, CustomStringConvertible {
    case failed(String)

    var description: String {
        guard case .failed(let message) = self else { return "" }
        return message
    }
}

@main
enum CaptureTests {
    static func main() {
        do {
            let args = CommandLine.arguments
            guard args.count == 2 || args.count == 4 else { throw TestFailure.failed("Expected the path to Capture.scpt.") }
            let captureURL = URL(fileURLWithPath: args[1])
            try testClipboard()
            try testLayout()
            let script = try KeynoteScript(url: captureURL)
            try expect(try script.call("probe").stringValue == "ready", "Could not invoke compiled script from Swift.")
            print("PASS: clipboard, layout, and compiled AppleScript bridge")
            if args.count == 4 {
                try testKeynote(captureURL: captureURL, fixtureURL: URL(fileURLWithPath: args[2]), applicationID: args[3])
                print("PASS: Keynote verified formatting, optional presenter notes, text snapshots, and pinned destinations")
            }
        } catch {
            fputs("FAIL: \((error as? TestFailure)?.description ?? error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw TestFailure.failed(message) }
    }

    private static func imageFixture() -> CGImage {
        let context = CGContext(data: nil, width: 30, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.15, green: 0.4, blue: 0.95, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 30, height: 60))
        return context.makeImage()!
    }

    private static let terminalExample = "    git status 🧪\n        error: failed"

    private static func terminalRTF() throws -> Data {
        let pane = NSColor(srgbRed: 27.0 / 255, green: 29.0 / 255, blue: 35.0 / 255, alpha: 1)
        let code = NSMutableAttributedString(string: terminalExample, attributes: [
            .backgroundColor: pane, .foregroundColor: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
            .font: NSFont.monospacedSystemFont(ofSize: 30, weight: .regular)
        ])
        let command = (terminalExample as NSString).range(of: "git")
        code.addAttribute(.foregroundColor, value: NSColor(srgbRed: 0, green: 1, blue: 1, alpha: 1), range: command)
        let error = (terminalExample as NSString).range(of: "error:")
        code.addAttribute(.foregroundColor, value: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1), range: error)
        code.addAttribute(.backgroundColor, value: NSColor(srgbRed: 1, green: 1, blue: 0, alpha: 1), range: error)
        return try code.data(from: NSRange(location: 0, length: code.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    private static func testClipboard() throws {
        let html = """
        <html><head><title>Omit this</title><style>p { color: red }</style></head><body>
        <h1>Alpha &amp; 世界</h1><p>Hello <strong>rich</strong> text.<br>Next line.</p>
        <script>omit()</script><div hidden>Don't include me</div>
        <ul><li>First</li><li>Second</li></ul><table><tr><td>A</td><td>B</td></tr></table>
        </body></html>
        """
        let expected = "Alpha & 世界\n\nHello rich text.\nNext line.\n\n• First\n• Second\n\nA B"
        try expect(HTMLText.extract(Data(html.utf8))?.string == expected, "HTML did not preserve readable structure.")
        let fragment = "Version:1.0\n<body>Ignore<!--StartFragment--><p>selected&nbsp;text</p><!--EndFragment-->Ignore</body>"
        try expect(HTMLText.extract(Data(fragment.utf8))?.string == "selected text", "Clipboard fragment markers were ignored.")
        let pre = "<p>Before</p><pre>  alpha\n  beta</pre><ol><li>one<li>two</ol>"
        try expect(HTMLText.extract(Data(pre.utf8))?.string == "Before\n\n  alpha\n  beta\n\n1. one\n2. two", "HTML pre and ordered list were not simplified correctly.")
        try expect(Clipboard.clean("\r\n你好\rcoffee ☕️\r\n") == "你好\ncoffee ☕️", "Text cleaning damaged Unicode or line endings.")

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        func write(_ items: [NSPasteboardItem]) throws {
            pasteboard.clearContents()
            try expect(pasteboard.writeObjects(items), "Could not write test pasteboard.")
        }
        @discardableResult
        func assertText(_ expected: String, style expectedStyle: CaptureTextStyle = .plain) throws -> CapturedText {
            guard case .text(let text) = Clipboard.read(pasteboard) else { throw TestFailure.failed("Expected text from the clipboard.") }
            try expect(text.string == expected && text.style == expectedStyle, "Unexpected clipboard text or style: \(text.string)")
            return text
        }

        try expect(Clipboard.read(pasteboard) == nil, "An empty pasteboard should not produce a capture.")
        let plain = NSPasteboardItem()
        plain.setString("  ideas\r\nnext line  ", forType: .string)
        try write([plain]); try assertText("ideas\nnext line")

        let rich = NSPasteboardItem()
        rich.setData(Data(html.utf8), forType: .html)
        rich.setString("inferior fallback", forType: .string)
        try write([rich]); try assertText(expected, style: .rich)

        let colorful = NSPasteboardItem()
        colorful.setString("<div style='color:#e13'>😀<b>Red</b><font color='navy'>Blue</font></div><p style='color:rgb(0 128 255)'>Sky</p>", forType: .html)
        try write([colorful])
        let htmlColors = try assertText("😀RedBlue\n\nSky", style: .rich)
        try expect(htmlColors.colors.map(\.color.hex) == ["EE1133", "000080", "0080FF"], "HTML did not keep inherited and inline colors.")
        try expect(htmlColors.colors.map { (htmlColors.string as NSString).substring(with: $0.range) } == ["😀Red", "Blue", "Sky"], "HTML color ranges broke around Unicode or paragraph boundaries.")

        let rtf = NSPasteboardItem()
        let styled = NSMutableAttributedString(string: "Red\n", attributes: [
            .foregroundColor: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1), .font: NSFont.monospacedSystemFont(ofSize: 48, weight: .bold)
        ])
        styled.append(NSAttributedString(string: "Blue", attributes: [
            .foregroundColor: NSColor(srgbRed: 0, green: 128.0 / 255, blue: 1, alpha: 1), .font: NSFont.systemFont(ofSize: 12)
        ]))
        let rtfData = try styled.data(from: NSRange(location: 0, length: styled.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        rtf.setData(rtfData, forType: .rtf)
        rtf.setString("Red\nBlue", forType: .string)
        try write([rtf])
        let rtfColors = try assertText("Red\nBlue", style: .rich)
        try expect(rtfColors.colors.map(\.color.hex) == ["FF0000", "0080FF"], "RTF colors were lost: \(rtfColors.colors.map(\.color.hex)).")

        var source = ClipboardSourceHistory(changeCount: 1, frontmostBundleID: "com.apple.Terminal")
        source.observe(changeCount: 2, frontmostBundleID: "com.apple.Safari")
        try expect(source.likelyTerminal, "Switching apps lost the source of a Terminal copy.")
        source.observe(changeCount: 2, frontmostBundleID: "com.apple.finder")
        try expect(source.likelyTerminal, "An unchanged clipboard should keep its source.")
        source.observe(changeCount: 3, frontmostBundleID: "com.apple.finder")
        try expect(!source.likelyTerminal, "A new non-Terminal copy should reset the source.")

        let terminal = NSPasteboardItem()
        let terminalData = try terminalRTF()
        terminal.setData(terminalData, forType: .rtf)
        terminal.setString("<p>Prefer Terminal's RTF</p>", forType: .html)
        terminal.setString("com.apple.Terminal", forType: Clipboard.sourceType)
        try write([terminal])
        let code = try assertText(terminalExample, style: .terminal)
        try expect(code.terminalBackground?.hex == "1B1D23", "Terminal's pane background was lost.")
        try expect(code.colors.contains { $0.color.hex == "00FFFF" } && code.highlights.contains { $0.color.hex == "FFFF00" }, "Terminal lost foreground or ANSI highlight colors.")

        let forced = NSPasteboardItem()
        forced.setString("    indented code", forType: .string)
        forced.setString("com.apple.TextEdit", forType: Clipboard.sourceType)
        try write([forced])
        guard case .text(let manual) = Clipboard.read(pasteboard, forceTerminal: true) else {
            throw TestFailure.failed("Manual Terminal capture did not read text.")
        }
        try expect(manual.style == .terminal && manual.string == "    indented code", "Manual Terminal mode did not preserve the indentation.")
        guard case .text(let overridden) = Clipboard.read(pasteboard, likelyTerminal: true) else {
            throw TestFailure.failed("An explicit clipboard source did not read text.")
        }
        try expect(overridden.style == .plain, "A known non-Terminal source should take precedence over the heuristic.")

        let noHTMLText = NSPasteboardItem()
        noHTMLText.setData(Data("<script>omit()</script>".utf8), forType: .html)
        noHTMLText.setString("fallback", forType: .string)
        try write([noHTMLText]); try assertText("fallback")

        let image = imageFixture()
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
        let picture = NSPasteboardItem()
        picture.setData(png, forType: .png)
        let competingText = NSPasteboardItem()
        competingText.setString("An actual image should take priority", forType: .string)
        try write([competingText, picture])
        guard case .image(let clipped) = Clipboard.read(pasteboard) else { throw TestFailure.failed("Image did not win over text.") }
        try expect(clipped.width == 30 && clipped.height == 60, "Clipboard image size changed.")
        try expect(pasteboard.string(forType: .string) == "An actual image should take priority", "Reading changed the clipboard.")

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("keynote-capture-test-\(UUID()).png")
        try png.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let fileItem = NSPasteboardItem()
        fileItem.setString(file.absoluteString, forType: .fileURL)
        try write([fileItem])
        guard case .image(let fileImage) = Clipboard.read(pasteboard) else { throw TestFailure.failed("A copied local image file was not read.") }
        try expect(fileImage.width == 30 && fileImage.height == 60, "Local image file dimensions changed.")
    }

    private static func testLayout() throws {
        let wide = SlideLayout.image(pixelWidth: 2000, pixelHeight: 1000, slideWidth: 1920, slideHeight: 1080)
        try expect(abs(wide.width - 2 * wide.height) <= 1, "Landscape image ratio changed.")
        try expect(abs(2 * wide.x + wide.width - 1920) <= 1 && abs(2 * wide.y + wide.height - 1080) <= 1, "Image was not centered.")
        let tall = SlideLayout.image(pixelWidth: 250, pixelHeight: 1800, slideWidth: 1024, slideHeight: 768)
        try expect(tall.x > 0 && tall.y > 0 && tall.width < 1024 && tall.height < 768, "Portrait image overflowed.")
        let short = SlideLayout.text("第一行\nA quick note", slideWidth: 1920, slideHeight: 1080)
        try expect(short.preview == "第一行\nA quick note" && short.notes.isEmpty, "Short text should fit without notes.")
        try expect(short.fontName == "Menlo-Regular", "Plain text should be measured in Menlo.")
        let html = SlideLayout.text("A web excerpt", style: .rich, slideWidth: 1920, slideHeight: 1080)
        try expect(html.fontName == "Helvetica", "Rich text should be laid out in Helvetica.")
        let terminal = SlideLayout.text(terminalExample, style: .terminal, slideWidth: 1920, slideHeight: 1080)
        try expect(terminal.fontName == "Menlo-Regular", "Terminal text should be laid out in Menlo.")
        let longText = String(repeating: "Line of an idea 💡 which should not be lost.\n", count: 1150)
        let long = SlideLayout.text(longText, slideWidth: 1024, slideHeight: 768)
        try expect(long.notes == longText && long.preview.hasSuffix("Full capture in presenter notes."), "Oversized text was not preserved.")
        let previewOnly = SlideLayout.text(longText, slideWidth: 1024, slideHeight: 768, keepFullCaptureInNotes: false)
        try expect(previewOnly.notes.isEmpty && previewOnly.preview.hasSuffix("Text shortened to fit this slide."),
                   "A preview without notes should explain that the clip was shortened.")
        try expect(long.preview.hasPrefix("Line of an idea 💡"), "The long clip should still have a slide preview.")
        try expect(long.preview.utf16.count > long.sourceLength, "Overflow text must not inherit a clipboard color.")
        let gapProbe = TextSlideTemplate.ColoredPreview(text: "😀☕️AB", colors: [
            CaptureColorRun(range: NSRange(location: 4, length: 1), color: CaptureColor(rgb: 0xFF0000))
        ], fontSize: 24)
        try expect(gapProbe.uncoloredRanges == [1...3, 5...5], "Keynote color gaps did not use Unicode-scalar indexing.")

        let timestamp = SlideLayout.timestamp(Date(timeIntervalSince1970: 0), slideWidth: 1920, slideHeight: 1080,
                                              timeZone: TimeZone(secondsFromGMT: 8 * 3600)!)
        try expect(timestamp.text == "1970-01-01 08:00:00", "Timestamp did not use the requested local time.")
        let imageWithFooter = SlideLayout.image(pixelWidth: 250, pixelHeight: 1800, slideWidth: 1920, slideHeight: 1080,
                                                footerHeight: timestamp.footerHeight)
        try expect(imageWithFooter.y + imageWithFooter.height <= 1080 - timestamp.footerHeight, "Image overlapped the timestamp footer.")
        let shortSlide = SlideLayout.text("A quick note", slideWidth: 1440, slideHeight: 320, footerHeight: timestamp.footerHeight)
        try expect(shortSlide.frame.y + shortSlide.frame.height <= 320 - timestamp.footerHeight, "Text overlapped the timestamp footer.")
    }

    private static func testKeynote(captureURL: URL, fixtureURL: URL, applicationID: String) throws {
        func step<T>(_ label: String, _ work: () throws -> T) throws -> T {
            do { return try work() }
            catch { throw TestFailure.failed("\(label): \((error as? TestFailure)?.description ?? error.localizedDescription)") }
        }
        let fixture = try KeynoteScript(url: fixtureURL)
        let app = NSAppleEventDescriptor(string: applicationID)
        let created = try step("Create disposable deck") { try fixture.call("createfixture", [app]) }
        guard let id = created.atIndex(1), let idValue = id.stringValue, !idValue.isEmpty,
              let count = created.atIndex(2)?.int32Value, let layouts = created.atIndex(3) else {
            throw TestFailure.failed("Could not create an isolated Keynote test deck.")
        }
        defer { _ = try? fixture.call("discardfixture", [app, id]) }
        let capture = KeynoteCapture(scriptURL: captureURL)
        let idea = "Idea: \"two\" \\ 世界 ☕️\n    An indented second line\n\nThe last line"
        let markup = "<p>😀 Tidy <span style='color: red; font-size: 95px; font-family: Georgia'>Red&amp;&lt;bright&gt;</span> text</p><p><span style='font-size: 9px; font-family: Menlo; color:#0080ff'>Blue</span> tail</p>"
        guard let rich = HTMLText.extract(Data(markup.utf8)) else { throw TestFailure.failed("Could not parse the rich-text fixture.") }
        let text = try step("Append text") { try capture.append(.text(idea), applicationID: applicationID, expectedDeckID: idValue) }
        try expect(text.slide == Int(count) + 1 && !text.includesPresenterNotes, "Text receipt was wrong.")
        let captureDate = Date(timeIntervalSince1970: 1_700_000_000)
        let expectedTimestamp = SlideLayout.timestamp(captureDate, slideWidth: 1920, slideHeight: 1080).text
        let long = String(repeating: "Full text goes in notes.\n", count: 120) + "Final sentinel."
        let notes = try step("Append timestamped long text") {
            try capture.append(.text(long), applicationID: applicationID, expectedDeckID: idValue, timestamp: captureDate)
        }
        try expect(notes.slide == Int(count) + 2 && notes.includesPresenterNotes && notes.textWasShortened, "Notes receipt was wrong.")
        let image = try step("Append timestamped image") {
            try capture.append(.image(imageFixture()), applicationID: applicationID, expectedDeckID: idValue, timestamp: captureDate)
        }
        try expect(image.slide == Int(count) + 3, "Image receipt was wrong.")
        let web = try step("Append tidy rich text") {
            try capture.append(.text(rich), applicationID: applicationID, expectedDeckID: idValue)
        }
        try expect(web.slide == Int(count) + 4, "Rich-text receipt was wrong.")
        guard let terminal = try CapturedText.fromRTF(terminalRTF(), style: .terminal) else { throw TestFailure.failed("Could not decode Terminal RTF.") }
        let code = try step("Append editable Terminal text") {
            try capture.append(.text(terminal), applicationID: applicationID, expectedDeckID: idValue, preserveTerminalHighlights: false)
        }
        try expect(code.slide == Int(count) + 5, "Terminal text receipt was wrong.")
        let liveCode = try fixture.call("textboxtext", [app, id, NSAppleEventDescriptor(int32: Int32(code.slide))])
        try expect(liveCode.stringValue == terminalExample, "Keynote did not keep the literal Terminal indentation.")
        let snapshot = try step("Append a Terminal snapshot with inline highlights") {
            try capture.append(.text(terminal), applicationID: applicationID, expectedDeckID: idValue)
        }
        try expect(snapshot.slide == Int(count) + 6 && snapshot.includesPresenterNotes, "Terminal snapshot did not include the original text in notes.")
        let result = try step("Inspect disposable deck") {
            try fixture.call("verifyfixture", [app, id, NSAppleEventDescriptor(int32: count), layouts, NSAppleEventDescriptor(string: idea),
                                               NSAppleEventDescriptor(string: expectedTimestamp), NSAppleEventDescriptor(string: rich.string),
                                               NSAppleEventDescriptor(string: terminal.string)])
        }
        try expect(result.stringValue == "verified", result.stringValue ?? "Keynote did not confirm slide contents.")
        try step("Verify saved text styles") {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("keynote-export-test-\(UUID())", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: folder) }
            let file = folder.appendingPathComponent("Result.pptx")
            _ = try fixture.call("exportfixture", [app, id, NSAppleEventDescriptor(string: file.path)])
            try verifyParagraphSpacing(try paragraphs(in: file, slide: text.slide), expected: idea)
            let coloredParagraphs = try paragraphs(in: file, slide: web.slide)
            try verifyParagraphSpacing(coloredParagraphs, expected: rich.string)
            try verifyRichStyles(coloredParagraphs)
            try verifyParagraphSpacing(try paragraphs(in: file, slide: code.slide), expected: terminalExample, normalizeExportedIndentation: true)
            try verifyTerminalStyles(try slideXML(in: file, slide: code.slide))
            let pdf = folder.appendingPathComponent("Result.pdf")
            _ = try fixture.call("exportpdf", [app, id, NSAppleEventDescriptor(string: pdf.path)])
            try expect(containsYellow(in: pdf, slide: snapshot.slide), "The Terminal snapshot did not render the inline highlight.")
        }
        let snapshotWithoutNotes = try step("Disable presenter notes for previews and snapshots") {
            let preview = try capture.append(.text(long), applicationID: applicationID, expectedDeckID: idValue, keepFullCaptureInNotes: false)
            try expect(preview.slide == snapshot.slide + 1 && !preview.includesPresenterNotes && preview.textWasShortened,
                       "The preview-only capture reported the wrong result.")
            let previewIndex = NSAppleEventDescriptor(int32: Int32(preview.slide))
            let previewText = try fixture.call("textboxtext", [app, id, previewIndex]).stringValue
            try expect(previewText?.hasSuffix("Text shortened to fit this slide.") == true,
                       "Keynote did not show the preview-only warning.")
            let previewDetails = try fixture.call("notesandimages", [app, id, previewIndex])
            try expect(previewDetails.atIndex(1)?.stringValue == "", "Keynote saved notes for the preview despite the preference.")

            let image = try capture.append(.text(terminal), applicationID: applicationID, expectedDeckID: idValue, keepFullCaptureInNotes: false)
            try expect(image.slide == preview.slide + 1 && !image.includesPresenterNotes, "The Terminal snapshot reported notes despite the preference.")
            let imageDetails = try fixture.call("notesandimages", [app, id, NSAppleEventDescriptor(int32: Int32(image.slide))])
            try expect(imageDetails.atIndex(1)?.stringValue == "" && imageDetails.atIndex(2)?.int32Value == 1,
                       "Keynote did not save a Terminal snapshot without notes.")
            return image
        }
        let spellingFree = try step("Render captured text as an image without spelling checks") {
            let original = "An exact capture of a mispellt word."
            let image = try capture.append(.text(original), applicationID: applicationID, expectedDeckID: idValue, pasteTextAsImage: true)
            try expect(image.slide == snapshotWithoutNotes.slide + 1 && image.includesPresenterNotes && !image.textWasShortened,
                       "Image mode did not preserve the original text in notes.")
            let details = try fixture.call("notesandimages", [app, id, NSAppleEventDescriptor(int32: Int32(image.slide))])
            try expect(details.atIndex(1)?.stringValue == original && details.atIndex(2)?.int32Value == 1 && details.atIndex(3)?.int32Value == 1,
                       "Image mode left spell-checkable text on the slide or did not save the original in presenter notes.")
            return image
        }
        try step("Keep the destination pinned when another deck opens") {
            let before = try capture.destinations(applicationID: applicationID)
            guard let pinned = before.first(where: { $0.documentID == idValue }) else {
                throw TestFailure.failed("The destination list did not include the open test deck.")
            }
            let newDeck = try fixture.call("createfixture", [app])
            guard let otherID = newDeck.atIndex(1), let otherIDValue = otherID.stringValue,
                  let otherCount = newDeck.atIndex(2)?.int32Value else {
                throw TestFailure.failed("Could not create the second test deck.")
            }
            defer { _ = try? fixture.call("discardfixture", [app, otherID]) }
            let after = try capture.destinations(applicationID: applicationID)
            try expect(after.contains { $0.identifies(pinned) } && after.contains { $0.documentID == otherIDValue },
                       "The destination list did not refresh after a second deck opened.")
            let pinnedCapture = try capture.append(.text("Keep the first deck pinned."), destination: pinned)
            try expect(pinnedCapture.slide == spellingFree.slide + 1, "The pinned capture was not appended to the first deck.")
            try expect(try fixture.call("countslides", [app, otherID]).int32Value == otherCount, "The newly opened deck was changed.")
            _ = try fixture.call("discardfixture", [app, id])
            do {
                _ = try capture.append(.text("Never redirect this capture."), destination: pinned)
                throw TestFailure.failed("A closed pin should stop the capture.")
            } catch CaptureFailure.pinnedPresentationUnavailable { }
            try expect(try fixture.call("countslides", [app, otherID]).int32Value == otherCount, "Capture redirected to another deck when the pin closed.")
        }
    }

    private static func slideXML(in file: URL, slide: Int) throws -> XMLDocument {
        let unzip = Process()
        let output = Pipe()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-p", file.path, "ppt/slides/slide\(slide).xml"]
        unzip.standardOutput = output
        try unzip.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        unzip.waitUntilExit()
        try expect(unzip.terminationStatus == 0, "Could not read the exported slide.")
        return try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever])
    }

    private static func paragraphs(in file: URL, slide: Int) throws -> [XMLNode] {
        let xml = try slideXML(in: file, slide: slide)
        // Detached copies keep the nodes usable after the document is released.
        return try xml.nodes(forXPath: "//*[local-name()='txBody']/*[local-name()='p']").compactMap { $0.copy() as? XMLNode }
    }

    private static func verifyParagraphSpacing(_ paragraphs: [XMLNode], expected: String, normalizeExportedIndentation: Bool = false) throws {
        let lines = try paragraphs.map { paragraph in
            try paragraph.nodes(forXPath: ".//*[local-name()='t']").compactMap(\.stringValue).joined()
        }
        // Keynote's PowerPoint exporter can encode leading spaces as paragraph
        // indentation rather than run text. The live Keynote check covers those.
        func normalize(_ line: String) -> String {
            normalizeExportedIndentation ? String(line.drop(while: { $0 == " " || $0 == "\t" })) : line
        }
        try expect(lines.map(normalize) == expected.components(separatedBy: "\n").map(normalize), "Exported paragraphs differed for \(expected.debugDescription): \(lines).")
        for paragraph in paragraphs {
            let before = try paragraph.nodes(forXPath: "./*[local-name()='pPr']/*[local-name()='spcBef']/*[local-name()='spcPts']/@val")
            try expect(before.first?.stringValue == "0", "A saved paragraph did not have an explicit 0 pt before-spacing value.")
        }
    }

    private static func verifyRichStyles(_ paragraphs: [XMLNode]) throws {
        var colors: [String: String] = [:]
        var sizes = Set<String>()
        for paragraph in paragraphs {
            let defaults = try paragraph.nodes(forXPath: "./*[local-name()='pPr']/*[local-name()='defRPr']").first
            let runs = try paragraph.nodes(forXPath: "./*[local-name()='r']")
            for run in runs {
                guard let text = try run.nodes(forXPath: "./*[local-name()='t']").first?.stringValue else { continue }
                let style = try run.nodes(forXPath: "./*[local-name()='rPr']").first
                func value(_ path: String) throws -> String? {
                    try style?.nodes(forXPath: path).first?.stringValue ?? defaults?.nodes(forXPath: path).first?.stringValue
                }
                if let size = try value("./@sz") { sizes.insert(size) }
                if let color = try value("./*[local-name()='solidFill']/*[local-name()='srgbClr']/@val") { colors[text] = color }
            }
        }
        try expect(sizes.count == 1, "Expected one saved font size for the rich capture, found \(sizes).")
        try expect(colors["Red&<bright>"] == "FF0000" && colors["Blue"] == "0080FF", "Saved colors changed: \(colors).")
    }

    private static func verifyTerminalStyles(_ slide: XMLDocument) throws {
        let background = try slide.nodes(forXPath: "//*[local-name()='spPr']/*[local-name()='solidFill']/*[local-name()='srgbClr']/@val").first?.stringValue
        let foreground = try slide.nodes(forXPath: "//*[local-name()='txBody']//*[local-name()='solidFill']/*[local-name()='srgbClr']/@val").compactMap(\.stringValue)
        try expect(background == "1B1D23", "Keynote changed the Terminal background: \(background ?? "none").")
        try expect(foreground.contains("00FFFF") && foreground.contains("FF0000"), "Keynote changed the Terminal foreground colors: \(foreground).")
    }

    private static func containsYellow(in pdf: URL, slide: Int) -> Bool {
        guard let page = CGPDFDocument(pdf as CFURL)?.page(at: slide) else { return false }
        let box = page.getBoxRect(.mediaBox)
        let width = Int(ceil(box.width)), height = Int(ceil(box.height))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let raw = bitmap.data else { return false }
        bitmap.translateBy(x: -box.minX, y: -box.minY)
        bitmap.drawPDFPage(page)
        let pixels = raw.assumingMemoryBound(to: UInt8.self)
        var matches = 0
        for index in stride(from: 0, to: width * height * 4, by: 4) {
            if pixels[index] > 245, pixels[index + 1] > 245, pixels[index + 2] < 20 {
                matches += 1
                if matches >= 20 { return true }
            }
        }
        return false
    }
}
