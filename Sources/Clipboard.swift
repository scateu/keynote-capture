import AppKit
import ImageIO
import UniformTypeIdentifiers
import libxml2

enum CapturePayload {
    case text(CapturedText)
    case image(CGImage)

    static func text(_ string: String) -> Self { .text(CapturedText(string: string)) }
}

/// Some apps don't publish a source identifier. Attribute a changed clipboard
/// to the app that was active before the next activation/capture. This reads
/// only change counts, never clipboard contents in the background.
struct ClipboardSourceHistory {
    static let terminalBundleID = "com.apple.Terminal"
    var changeCount: Int
    var frontmostBundleID: String?
    private(set) var likelyTerminal = false

    mutating func observe(changeCount: Int, frontmostBundleID: String?) {
        if changeCount != self.changeCount {
            likelyTerminal = self.frontmostBundleID == Self.terminalBundleID
            self.changeCount = changeCount
        }
        self.frontmostBundleID = frontmostBundleID
    }
}

enum Clipboard {
    private static let maxImageBytes = 80 * 1024 * 1024
    private static let maxRichTextBytes = 4 * 1024 * 1024
    private static let maxImageDimension = 4096
    static let sourceType = NSPasteboard.PasteboardType("org.nspasteboard.source")

    static func read(_ pasteboard: NSPasteboard, likelyTerminal: Bool = false, forceTerminal: Bool = false) -> CapturePayload? {
        let items = pasteboard.pasteboardItems ?? []
        for item in items where !forceTerminal {
            let preferred: [NSPasteboard.PasteboardType] = [.png, .tiff]
            let other = item.types.filter { !preferred.contains($0) && UTType($0.rawValue)?.conforms(to: .image) == true }
            for type in preferred + other where item.types.contains(type) {
                guard let data = item.data(forType: type), data.count <= maxImageBytes else { continue }
                if let image = decode(CGImageSourceCreateWithData(data as CFData, nil)) { return .image(image) }
            }
            if let value = item.string(forType: .fileURL), let url = URL(string: value), url.isFileURL,
               url.host == nil || url.host == "" || url.host == "localhost",
               let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentTypeKey]),
               info.isRegularFile == true, let size = info.fileSize, size <= maxImageBytes,
               info.contentType?.conforms(to: .image) == true,
               let image = decode(CGImageSourceCreateWithURL(url as CFURL, nil)) {
                return .image(image)
            }
        }

        let source = pasteboard.string(forType: sourceType)
        let terminal = forceTerminal || (source.map { $0 == ClipboardSourceHistory.terminalBundleID } ?? likelyTerminal)
        let style: CaptureTextStyle = terminal ? .terminal : .rich
        func plain(_ value: String) -> CapturePayload? {
            CapturedText(string: normalize(value), style: terminal ? .terminal : .plain).trimmed().map(CapturePayload.text)
        }
        for item in items {
            func readRTF() -> CapturedText? {
                guard let rtf = item.data(forType: .rtf), rtf.count <= maxRichTextBytes else { return nil }
                return CapturedText.fromRTF(rtf, style: style)
            }
            // Terminal's native styled copy retains pane and selection colors in RTF.
            if terminal, let text = readRTF() { return .text(text) }
            if let html = item.data(forType: .html), html.count <= maxRichTextBytes, let text = HTMLText.extract(html, style: style) {
                // Some apps put computed styles in RTF but only semantic markup in HTML.
                // Borrow a missing style only when the strings match exactly in UTF-16.
                var styled = text
                if !terminal, (text.colors.isEmpty || text.boldRanges.isEmpty), let rtf = readRTF(),
                   text.string.utf16.elementsEqual(rtf.string.utf16) {
                    if styled.colors.isEmpty { styled.colors = rtf.colors }
                    if styled.boldRanges.isEmpty { styled.boldRanges = rtf.boldRanges }
                }
                return .text(styled)
            }
            if !terminal, let text = readRTF() { return .text(text) }
            if let value = item.string(forType: .string), let text = plain(value) { return text }
            if let url = item.string(forType: .URL), let text = plain(url) { return text }
        }
        return pasteboard.string(forType: .string).flatMap(plain)
    }

    static func clean(_ value: String) -> String? {
        CapturedText(string: normalize(value)).trimmed()?.string
    }

    private static func normalize(_ value: String) -> String {
        value.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{0000}", with: "")
            .replacingOccurrences(of: "\u{FFFC}", with: "")
    }

    private static func decode(_ source: CGImageSource?) -> CGImage? {
        guard let source, CGImageSourceGetCount(source) > 0 else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxImageDimension
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}

/// Extract text without rendering HTML or loading styles, images, JavaScript, or URLs.
enum HTMLText {
    static func extract(_ data: Data, style: CaptureTextStyle = .rich) -> CapturedText? {
        guard !data.isEmpty else { return nil }
        var html = data
        let isUTF8 = String(data: data, encoding: .utf8) != nil
        if let start = data.range(of: Data("<!--StartFragment-->".utf8)),
           let end = data.range(of: Data("<!--EndFragment-->".utf8)), start.upperBound < end.lowerBound {
            html = data[start.upperBound..<end.lowerBound]
        }
        let options = HTML_PARSE_NONET.rawValue | HTML_PARSE_NOERROR.rawValue | HTML_PARSE_NOWARNING.rawValue
        let document = html.withUnsafeBytes { buffer in
            htmlReadMemory(buffer.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(buffer.count),
                           nil, isUTF8 ? "UTF-8" : nil, Int32(options))
        }
        guard let document else { return nil }
        defer { xmlFreeDoc(document) }
        var renderer = Renderer(keepsBackground: style == .terminal)
        renderer.visit(xmlDocGetRootElement(document))
        return CapturedText(string: renderer.output, style: style, colors: renderer.colors,
                            backgroundRuns: renderer.backgroundRuns, boldRanges: renderer.boldRanges).trimmed()
    }

    private struct Renderer {
        private static let ignored: Set<String> = ["head", "script", "style", "template", "noscript", "svg", "iframe", "object"]
        private static let paragraphs: Set<String> = ["p", "blockquote", "pre", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "table"]
        private static let lines: Set<String> = ["div", "section", "article", "main", "header", "footer", "aside", "dl", "dt", "dd", "tr", "hr", "figcaption"]
        private static let boldTags: Set<String> = ["b", "strong", "th", "h1", "h2", "h3", "h4", "h5", "h6"]

        var output = ""
        var colors: [CaptureColorRun] = []
        var backgroundRuns: [CaptureColorRun] = []
        var boldRanges: [NSRange] = []
        let keepsBackground: Bool
        private var outputLength = 0
        private var pendingBreaks = 0
        private var pendingSpace = false
        private var pendingColor: CaptureColor?
        private var pendingBackground: CaptureColor?
        private var pendingBold = false
        private var lists: [Int?] = []

        init(keepsBackground: Bool) { self.keepsBackground = keepsBackground }

        mutating func visit(_ node: xmlNodePtr?, preformatted: Bool = false, inheritedColor: CaptureColor? = nil,
                            inheritedBackground: CaptureColor? = nil, inheritedWeight: Int = 400) {
            guard let node else { return }
            let value = node.pointee
            if value.type == XML_TEXT_NODE || value.type == XML_CDATA_SECTION_NODE {
                if let text = value.content {
                    append(String(cString: text), preformatted: preformatted, color: inheritedColor,
                           background: inheritedBackground, bold: inheritedWeight >= 600)
                }
                return
            }
            guard value.type == XML_ELEMENT_NODE, let name = value.name else { return }
            let tag = String(cString: name).lowercased()
            guard !Self.ignored.contains(tag), xmlHasProp(node, "hidden") == nil else { return }
            let inline = attribute("style", of: node)
            let color = cssColor(inline, properties: ["color"]) ?? (tag == "font" ? attribute("color", of: node).flatMap(CaptureColor.init(css:)) : nil) ?? inheritedColor
            let background = keepsBackground ? cssColor(inline, properties: ["background-color", "background"])
                ?? attribute("bgcolor", of: node).flatMap(CaptureColor.init(css:)) ?? inheritedBackground : nil
            let weight = cssValue(inline, properties: ["font-weight"]) { value in
                switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
                case "bold": return 700
                case "normal", "initial": return 400
                case "inherit", "unset": return inheritedWeight
                case "bolder": return inheritedWeight < 350 ? 400 : inheritedWeight < 550 ? 700 : max(inheritedWeight, 900)
                case "lighter": return inheritedWeight < 550 ? min(inheritedWeight, 100) : inheritedWeight < 750 ? 400 : 700
                default:
                    return Int(value.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { (1...1000).contains($0) ? $0 : nil }
                }
            } ?? (Self.boldTags.contains(tag) ? max(700, inheritedWeight) : inheritedWeight)
            if tag == "br" {
                lineBreak(max(1, min(2, pendingBreaks + 1)))
                return
            }
            let breaks = Self.paragraphs.contains(tag) ? 2 : Self.lines.contains(tag) ? 1 : 0
            if breaks > 0 { lineBreak(breaks) }
            if tag == "ul" { lists.append(nil) }
            if tag == "ol" { lists.append(1) }
            if tag == "li" {
                lineBreak(1)
                flushWhitespace()
                emit(String(repeating: "  ", count: max(0, lists.count - 1)))
                if let index = lists.indices.last, let number = lists[index] {
                    emit("\(number). ", color: color, background: background)
                    lists[index] = number + 1
                } else {
                    emit("• ", color: color, background: background)
                }
            }
            if (tag == "th" || tag == "td"), value.prev != nil, pendingBreaks == 0 { pendingSpace = true }

            var child = value.children
            while let current = child {
                visit(current, preformatted: preformatted || tag == "pre", inheritedColor: color,
                      inheritedBackground: background, inheritedWeight: weight)
                child = current.pointee.next
            }

            if tag == "ul" || tag == "ol" { lists.removeLast() }
            if tag == "li" { lineBreak(1) }
            if breaks > 0 { lineBreak(breaks) }
        }

        private func attribute(_ name: String, of node: xmlNodePtr) -> String? {
            guard let value = xmlGetProp(node, name) else { return nil }
            defer { xmlFree(value) }
            return String(cString: value)
        }

        private func cssColor(_ css: String?, properties: Set<String>) -> CaptureColor? {
            cssValue(css, properties: properties) { CaptureColor(css: $0) }
        }

        private func cssValue<T>(_ css: String?, properties: Set<String>, parse: (String) -> T?) -> T? {
            var ordinary: T?
            if let css {
                for declaration in css.split(separator: ";").reversed() {
                    let fields = declaration.split(separator: ":", maxSplits: 1)
                    guard fields.count == 2, properties.contains(fields[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) else { continue }
                    let parts = fields[1].split(separator: "!", maxSplits: 1)
                    guard let value = parts.first.flatMap({ parse(String($0)) }) else { continue }
                    if parts.count == 2, parts[1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "important" { return value }
                    if ordinary == nil { ordinary = value }
                }
            }
            return ordinary
        }

        private mutating func append(_ text: String, preformatted: Bool, color: CaptureColor?, background: CaptureColor?, bold: Bool) {
            let clean = String(text.unicodeScalars.filter { scalar in
                let n = scalar.value
                return (n >= 32 || n == 9 || n == 10) && n != 0xFFFC && n != 0xFFFE && n != 0xFFFF
            })
            if preformatted {
                flushWhitespace()
                emit(clean, color: color, background: background, bold: bold)
                return
            }
            for character in clean {
                if character.isWhitespace {
                    pendingSpace = true
                    pendingColor = color
                    pendingBackground = background
                    pendingBold = bold
                } else {
                    flushWhitespace()
                    emit(String(character), color: color, background: background, bold: bold)
                }
            }
        }

        private mutating func emit(_ text: String, color: CaptureColor? = nil, background: CaptureColor? = nil, bold: Bool = false) {
            guard !text.isEmpty else { return }
            let length = text.utf16.count
            let start = outputLength
            func add(_ color: CaptureColor?, to runs: inout [CaptureColorRun]) {
                guard let color else { return }
                if let last = runs.indices.last, runs[last].color == color, NSMaxRange(runs[last].range) == start {
                    runs[last].range.length += length
                } else {
                    runs.append(CaptureColorRun(range: NSRange(location: start, length: length), color: color))
                }
            }
            add(color, to: &colors)
            add(background, to: &backgroundRuns)
            if bold {
                if let last = boldRanges.indices.last, NSMaxRange(boldRanges[last]) == start {
                    boldRanges[last].length += length
                } else {
                    boldRanges.append(NSRange(location: start, length: length))
                }
            }
            output += text
            outputLength += length
        }

        private mutating func lineBreak(_ count: Int) {
            pendingBreaks = max(count, pendingBreaks)
            pendingSpace = false
        }

        private mutating func flushWhitespace() {
            if !output.isEmpty {
                if pendingBreaks > 0 {
                    while output.last == " " || output.last == "\t" {
                        output.removeLast()
                        outputLength -= 1
                    }
                    let end = outputLength
                    func trim(_ runs: inout [CaptureColorRun]) {
                        while let last = runs.last, last.range.location >= end { runs.removeLast() }
                        if let last = runs.indices.last, NSMaxRange(runs[last].range) > end {
                            runs[last].range.length = end - runs[last].range.location
                        }
                    }
                    trim(&colors)
                    trim(&backgroundRuns)
                    while let last = boldRanges.last, last.location >= end { boldRanges.removeLast() }
                    if let last = boldRanges.indices.last, NSMaxRange(boldRanges[last]) > end {
                        boldRanges[last].length = end - boldRanges[last].location
                    }
                    let existing = output.reversed().prefix(while: { $0 == "\n" }).count
                    emit(String(repeating: "\n", count: max(0, pendingBreaks - existing)))
                } else if pendingSpace, let last = output.last, !last.isWhitespace {
                    emit(" ", color: pendingColor, background: pendingBackground, bold: pendingBold)
                }
            }
            pendingBreaks = 0
            pendingSpace = false
            pendingColor = nil
            pendingBackground = nil
            pendingBold = false
        }
    }
}
