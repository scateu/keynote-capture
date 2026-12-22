import AppKit
import ImageIO
import UniformTypeIdentifiers
import libxml2

enum CaptureTextStyle: Equatable {
    case plain, simplifiedRichText

    var fontName: String { self == .plain ? "Menlo-Regular" : "HelveticaNeue" }
}

enum CapturePayload {
    case text(String, style: CaptureTextStyle = .plain)
    case image(CGImage)
}

enum Clipboard {
    private static let maxImageBytes = 80 * 1024 * 1024
    private static let maxRichTextBytes = 4 * 1024 * 1024
    private static let maxImageDimension = 4096

    static func read(_ pasteboard: NSPasteboard) -> CapturePayload? {
        let items = pasteboard.pasteboardItems ?? []
        for item in items {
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

        for item in items {
            if let html = item.data(forType: .html), html.count <= maxRichTextBytes,
               let text = clean(HTMLText.simplify(html)) {
                return .text(text, style: .simplifiedRichText)
            }
            if let value = item.string(forType: .string), let text = clean(value) { return .text(text) }
            if let rtf = item.data(forType: .rtf), rtf.count <= maxRichTextBytes,
               let value = NSAttributedString(rtf: rtf, documentAttributes: nil)?.string,
               let text = clean(value) {
                return .text(text, style: .simplifiedRichText)
            }
            if let url = item.string(forType: .URL), let text = clean(url) { return .text(text) }
        }
        return pasteboard.string(forType: .string).flatMap(clean).map { .text($0) }
    }

    static func clean(_ value: String) -> String? {
        let text = value.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{0000}", with: "")
            .replacingOccurrences(of: "\u{FFFC}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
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
    static func simplify(_ data: Data) -> String {
        guard !data.isEmpty else { return "" }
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
        guard let document else { return "" }
        defer { xmlFreeDoc(document) }
        var renderer = Renderer()
        renderer.visit(xmlDocGetRootElement(document))
        return renderer.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct Renderer {
        private static let ignored: Set<String> = ["head", "script", "style", "template", "noscript", "svg", "iframe", "object"]
        private static let paragraphs: Set<String> = ["p", "blockquote", "pre", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "table"]
        private static let lines: Set<String> = ["div", "section", "article", "main", "header", "footer", "aside", "dl", "dt", "dd", "tr", "hr", "figcaption"]

        var output = ""
        private var pendingBreaks = 0
        private var pendingSpace = false
        private var lists: [Int?] = []

        mutating func visit(_ node: xmlNodePtr?, preformatted: Bool = false) {
            guard let node else { return }
            let value = node.pointee
            if value.type == XML_TEXT_NODE || value.type == XML_CDATA_SECTION_NODE {
                if let text = value.content { append(String(cString: text), preformatted: preformatted) }
                return
            }
            guard value.type == XML_ELEMENT_NODE, let name = value.name else { return }
            let tag = String(cString: name).lowercased()
            guard !Self.ignored.contains(tag), xmlHasProp(node, "hidden") == nil else { return }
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
                output += String(repeating: "  ", count: max(0, lists.count - 1))
                if let index = lists.indices.last, let number = lists[index] {
                    output += "\(number). "
                    lists[index] = number + 1
                } else {
                    output += "• "
                }
            }
            if (tag == "th" || tag == "td"), value.prev != nil, pendingBreaks == 0 { pendingSpace = true }

            var child = value.children
            while let current = child {
                visit(current, preformatted: preformatted || tag == "pre")
                child = current.pointee.next
            }

            if tag == "ul" || tag == "ol" { lists.removeLast() }
            if tag == "li" { lineBreak(1) }
            if breaks > 0 { lineBreak(breaks) }
        }

        private mutating func append(_ text: String, preformatted: Bool) {
            if preformatted {
                flushWhitespace()
                output += text
                return
            }
            for character in text {
                if character.isWhitespace {
                    pendingSpace = true
                } else {
                    flushWhitespace()
                    output.append(character)
                }
            }
        }

        private mutating func lineBreak(_ count: Int) {
            pendingBreaks = max(count, pendingBreaks)
            pendingSpace = false
        }

        private mutating func flushWhitespace() {
            if !output.isEmpty {
                if pendingBreaks > 0 {
                    while output.last == " " || output.last == "\t" { output.removeLast() }
                    let existing = output.reversed().prefix(while: { $0 == "\n" }).count
                    output += String(repeating: "\n", count: max(0, pendingBreaks - existing))
                } else if pendingSpace, let last = output.last, !last.isWhitespace {
                    output += " "
                }
            }
            pendingBreaks = 0
            pendingSpace = false
        }
    }
}
