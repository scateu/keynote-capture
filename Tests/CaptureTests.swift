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
                print("PASS: Keynote appended blank-layout slides with text, presenter notes, and an image; timestamps are optional and in the bottom-right")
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

    private static func testClipboard() throws {
        let html = """
        <html><head><title>Omit this</title><style>p { color: red }</style></head><body>
        <h1>Alpha &amp; 世界</h1><p>Hello <strong>rich</strong> text.<br>Next line.</p>
        <script>omit()</script><div hidden>Don't include me</div>
        <ul><li>First</li><li>Second</li></ul><table><tr><td>A</td><td>B</td></tr></table>
        </body></html>
        """
        let expected = "Alpha & 世界\n\nHello rich text.\nNext line.\n\n• First\n• Second\n\nA B"
        try expect(HTMLText.simplify(Data(html.utf8)) == expected, "HTML did not preserve readable structure: \(HTMLText.simplify(Data(html.utf8)))")
        let fragment = "Version:1.0\n<body>Ignore<!--StartFragment--><p>selected&nbsp;text</p><!--EndFragment-->Ignore</body>"
        try expect(HTMLText.simplify(Data(fragment.utf8)) == "selected text", "Clipboard fragment markers were ignored.")
        let pre = "<p>Before</p><pre>  alpha\n  beta</pre><ol><li>one<li>two</ol>"
        try expect(HTMLText.simplify(Data(pre.utf8)) == "Before\n\n  alpha\n  beta\n\n1. one\n2. two", "HTML pre and ordered list were not simplified correctly.")
        try expect(Clipboard.clean("\r\n你好\rcoffee ☕️\r\n") == "你好\ncoffee ☕️", "Text cleaning damaged Unicode or line endings.")

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        func write(_ items: [NSPasteboardItem]) throws {
            pasteboard.clearContents()
            try expect(pasteboard.writeObjects(items), "Could not write test pasteboard.")
        }
        func assertText(_ expected: String) throws {
            guard case .text(let text) = Clipboard.read(pasteboard) else { throw TestFailure.failed("Expected text from the clipboard.") }
            try expect(text == expected, "Unexpected clipboard text: \(text)")
        }

        try expect(Clipboard.read(pasteboard) == nil, "An empty pasteboard should not produce a capture.")
        let plain = NSPasteboardItem()
        plain.setString("  ideas\r\nnext line  ", forType: .string)
        try write([plain]); try assertText("ideas\nnext line")

        let rich = NSPasteboardItem()
        rich.setData(Data(html.utf8), forType: .html)
        rich.setString("inferior fallback", forType: .string)
        try write([rich]); try assertText(expected)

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
        let longText = String(repeating: "Line of an idea 💡 which should not be lost.\n", count: 1150)
        let long = SlideLayout.text(longText, slideWidth: 1024, slideHeight: 768)
        try expect(long.notes == longText && long.preview.hasSuffix("Full capture in presenter notes."), "Oversized text was not preserved.")
        try expect(long.preview.hasPrefix("Line of an idea 💡"), "The long clip should still have a slide preview.")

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
            catch { throw TestFailure.failed("\(label): \(error.localizedDescription)") }
        }
        let fixture = try KeynoteScript(url: fixtureURL)
        let app = NSAppleEventDescriptor(string: applicationID)
        let created = try step("Create disposable deck") { try fixture.call("createfixture", [app]) }
        guard let id = created.atIndex(1), let idValue = id.stringValue, !idValue.isEmpty,
              let count = created.atIndex(2)?.int32Value else {
            throw TestFailure.failed("Could not create an isolated Keynote test deck.")
        }
        defer { _ = try? fixture.call("discardfixture", [app, id]) }
        let capture = KeynoteCapture(scriptURL: captureURL)
        let idea = "Idea: \"two\" \\ 世界 ☕️"
        let text = try step("Append text") { try capture.append(.text(idea), applicationID: applicationID, expectedDeckID: idValue) }
        try expect(text.slide == Int(count) + 1 && !text.includesPresenterNotes, "Text receipt was wrong.")
        let captureDate = Date(timeIntervalSince1970: 1_700_000_000)
        let expectedTimestamp = SlideLayout.timestamp(captureDate, slideWidth: 1920, slideHeight: 1080).text
        let long = String(repeating: "Full text goes in notes.\n", count: 120) + "Final sentinel."
        let notes = try step("Append timestamped long text") {
            try capture.append(.text(long), applicationID: applicationID, expectedDeckID: idValue, timestamp: captureDate)
        }
        try expect(notes.slide == Int(count) + 2 && notes.includesPresenterNotes, "Notes receipt was wrong.")
        let image = try step("Append timestamped image") {
            try capture.append(.image(imageFixture()), applicationID: applicationID, expectedDeckID: idValue, timestamp: captureDate)
        }
        try expect(image.slide == Int(count) + 3, "Image receipt was wrong.")
        let result = try step("Inspect disposable deck") {
            try fixture.call("verifyfixture", [app, id, NSAppleEventDescriptor(int32: count), NSAppleEventDescriptor(string: idea),
                                               NSAppleEventDescriptor(string: expectedTimestamp)])
        }
        try expect(result.stringValue == "verified", result.stringValue ?? "Keynote did not confirm slide contents.")
    }
}
