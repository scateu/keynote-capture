import AppKit

enum CaptureTextStyle {
    case plain, rich, terminal

    var fontName: String { self == .rich ? "Helvetica" : "Menlo-Regular" }
}

struct CaptureColor: Hashable {
    let rgb: UInt32

    var hex: String { String(format: "%06X", rgb) }

    init(rgb: UInt32) { self.rgb = rgb }

    var contrastingText: Self {
        func linear(_ bit: Int) -> Double {
            let component = Double((rgb >> bit) & 255) / 255
            return component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
        return Self(rgb: luminance < 0.179 ? 0xFFFFFF : 0x000000)
    }

    init?(_ color: NSColor) {
        guard let rgba = color.usingColorSpace(.sRGB), rgba.alphaComponent > 0 else { return nil }
        func byte(_ component: CGFloat) -> UInt32 { UInt32((max(0, min(1, component)) * 255).rounded()) }
        rgb = byte(rgba.redComponent) << 16 | byte(rgba.greenComponent) << 8 | byte(rgba.blueComponent)
    }

    init?(css value: String) {
        let color = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if color.hasPrefix("#") {
            let digits = String(color.dropFirst())
            guard let hex = UInt32(digits, radix: 16) else { return nil }
            switch digits.count {
            case 3: rgb = (hex >> 8) * 0x110000 | ((hex >> 4) & 15) * 0x1100 | (hex & 15) * 0x11
            case 4 where hex & 15 != 0:
                rgb = (hex >> 12) * 0x110000 | ((hex >> 8) & 15) * 0x1100 | ((hex >> 4) & 15) * 0x11
            case 6: rgb = hex
            case 8 where hex & 255 != 0: rgb = hex >> 8
            default: return nil
            }
        } else if let open = color.firstIndex(of: "("), color.last == ")" {
            let function = color[..<open]
            let parts = color[color.index(after: open)..<color.index(before: color.endIndex)]
                .split { $0.isWhitespace || $0 == "," || $0 == "/" }
            guard (3...4).contains(parts.count) else { return nil }
            func number(_ value: Substring, percent: Double) -> Double? {
                let result = value.hasSuffix("%") ? Double(value.dropLast()).map { $0 * percent / 100 } : Double(value)
                guard let result, result.isFinite else { return nil }
                return result
            }
            if parts.count == 4, !(number(parts[3], percent: 1).map { $0 > 0 } ?? false) { return nil }
            let channels: [Double]
            switch function {
            case "rgb", "rgba":
                channels = parts.prefix(3).compactMap { number($0, percent: 255) }
            case "hsl", "hsla":
                var hue = parts[0]
                let units: [(String, Double)] = [("turn", 360), ("grad", 0.9), ("deg", 1), ("rad", 180 / .pi)]
                let unit = units.first { hue.hasSuffix($0.0) }
                if let unit { hue = hue.dropLast(unit.0.count) }
                guard let h = Double(hue), h.isFinite, let s = number(parts[1], percent: 1),
                      let l = number(parts[2], percent: 1) else { return nil }
                let degrees = (h * (unit?.1 ?? 1)).truncatingRemainder(dividingBy: 360)
                guard degrees.isFinite else { return nil }
                let lightness = min(1, max(0, l))
                let amplitude = min(1, max(0, s)) * min(lightness, 1 - lightness)
                channels = [0.0, 8, 4].map { channel in
                    let k = (channel + (degrees + 360) / 30).truncatingRemainder(dividingBy: 12)
                    return (lightness - amplitude * max(-1, min(1, k - 3, 9 - k))) * 255
                }
            default: return nil
            }
            guard channels.count == 3 else { return nil }
            rgb = channels.reduce(0) { ($0 << 8) | UInt32(max(0, min(255, $1)).rounded()) }
        } else if let named = Self.namedColors[color] {
            rgb = named
        } else {
            return nil
        }
    }

    // CSS named colors. Clipboard markup commonly uses RGB or hex, but legacy
    // <font> tags and hand-authored selections can use these names.
    private static let namedColors: [String: UInt32] = {
        let pairs = """
        aliceblue:F0F8FF antiquewhite:FAEBD7 aqua:00FFFF aquamarine:7FFFD4 azure:F0FFFF beige:F5F5DC bisque:FFE4C4 black:000000
        blanchedalmond:FFEBCD blue:0000FF blueviolet:8A2BE2 brown:A52A2A burlywood:DEB887 cadetblue:5F9EA0 chartreuse:7FFF00
        chocolate:D2691E coral:FF7F50 cornflowerblue:6495ED cornsilk:FFF8DC crimson:DC143C cyan:00FFFF darkblue:00008B
        darkcyan:008B8B darkgoldenrod:B8860B darkgray:A9A9A9 darkgreen:006400 darkgrey:A9A9A9 darkkhaki:BDB76B darkmagenta:8B008B
        darkolivegreen:556B2F darkorange:FF8C00 darkorchid:9932CC darkred:8B0000 darksalmon:E9967A darkseagreen:8FBC8F
        darkslateblue:483D8B darkslategray:2F4F4F darkslategrey:2F4F4F darkturquoise:00CED1 darkviolet:9400D3
        deeppink:FF1493 deepskyblue:00BFFF dimgray:696969 dimgrey:696969 dodgerblue:1E90FF firebrick:B22222 floralwhite:FFFAF0
        forestgreen:228B22 fuchsia:FF00FF gainsboro:DCDCDC ghostwhite:F8F8FF gold:FFD700 goldenrod:DAA520 gray:808080
        green:008000 greenyellow:ADFF2F grey:808080 honeydew:F0FFF0 hotpink:FF69B4 indianred:CD5C5C indigo:4B0082 ivory:FFFFF0
        khaki:F0E68C lavender:E6E6FA lavenderblush:FFF0F5 lawngreen:7CFC00 lemonchiffon:FFFACD lightblue:ADD8E6 lightcoral:F08080
        lightcyan:E0FFFF lightgoldenrodyellow:FAFAD2 lightgray:D3D3D3 lightgreen:90EE90 lightgrey:D3D3D3 lightpink:FFB6C1 lightsalmon:FFA07A
        lightseagreen:20B2AA lightskyblue:87CEFA lightslategray:778899 lightslategrey:778899 lightsteelblue:B0C4DE lightyellow:FFFFE0
        lime:00FF00 limegreen:32CD32 linen:FAF0E6 magenta:FF00FF maroon:800000 mediumaquamarine:66CDAA mediumblue:0000CD
        mediumorchid:BA55D3 mediumpurple:9370DB mediumseagreen:3CB371 mediumslateblue:7B68EE mediumspringgreen:00FA9A
        mediumturquoise:48D1CC mediumvioletred:C71585 midnightblue:191970 mintcream:F5FFFA mistyrose:FFE4E1 moccasin:FFE4B5
        navajowhite:FFDEAD navy:000080 oldlace:FDF5E6 olive:808000 olivedrab:6B8E23 orange:FFA500 orangered:FF4500 orchid:DA70D6
        palegoldenrod:EEE8AA palegreen:98FB98 paleturquoise:AFEEEE palevioletred:DB7093 papayawhip:FFEFD5 peachpuff:FFDAB9
        peru:CD853F pink:FFC0CB plum:DDA0DD powderblue:B0E0E6 purple:800080 rebeccapurple:663399 red:FF0000 rosybrown:BC8F8F
        royalblue:4169E1 saddlebrown:8B4513 salmon:FA8072 sandybrown:F4A460 seagreen:2E8B57 seashell:FFF5EE sienna:A0522D
        silver:C0C0C0 skyblue:87CEEB slateblue:6A5ACD slategray:708090 slategrey:708090 snow:FFFAFA springgreen:00FF7F
        steelblue:4682B4 tan:D2B48C teal:008080 thistle:D8BFD8 tomato:FF6347 turquoise:40E0D0 violet:EE82EE wheat:F5DEB3
        white:FFFFFF whitesmoke:F5F5F5 yellow:FFFF00 yellowgreen:9ACD32
        """
        return Dictionary(uniqueKeysWithValues: pairs.split(whereSeparator: \.isWhitespace).map { pair in
            let fields = pair.split(separator: ":")
            return (String(fields[0]), UInt32(fields[1], radix: 16)!)
        })
    }()
}

struct CaptureColorRun: Equatable {
    var range: NSRange // UTF-16, as used by NSString and NSAttributedString.
    let color: CaptureColor
}

struct CapturedText {
    let string: String
    var style: CaptureTextStyle = .plain
    var colors: [CaptureColorRun] = []
    var backgroundRuns: [CaptureColorRun] = []
    var background: CaptureColor?
    var boldRanges: [NSRange] = [] // UTF-16, like the color ranges.

    func trimmed() -> Self? {
        let text = string as NSString
        let visible = CharacterSet.whitespacesAndNewlines.inverted
        let first = text.rangeOfCharacter(from: visible)
        guard first.location != NSNotFound else { return nil }
        if style == .terminal { return self } // Leading spaces and blank lines are part of the code.
        let last = text.rangeOfCharacter(from: visible, options: .backwards)
        let kept = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
        func rebased(_ original: NSRange) -> NSRange? {
            let range = NSIntersectionRange(original, kept)
            guard range.length > 0 else { return nil }
            return NSRange(location: range.location - kept.location, length: range.length)
        }
        return Self(string: text.substring(with: kept), style: style, colors: colors.compactMap { run in
            rebased(run.range).map { CaptureColorRun(range: $0, color: run.color) }
        }, boldRanges: boldRanges.compactMap(rebased))
    }

    var terminalBackground: CaptureColor? {
        if let background { return background }
        // Terminal can encode its pane background as an attribute on every run
        // rather than a document color. Don't turn a small ANSI highlight into
        // the background of the entire box.
        let coverage = backgroundRuns.reduce(into: [CaptureColor: Int]()) { $0[$1.color, default: 0] += $1.range.length }
        guard let dominant = coverage.max(by: { $0.value < $1.value }), dominant.value > string.utf16.count / 2 else { return nil }
        return dominant.key
    }

    static func fromRTF(_ data: Data, style: CaptureTextStyle = .rich) -> Self? {
        var attributes: NSDictionary?
        guard let decoded = NSAttributedString(rtf: data, documentAttributes: &attributes) else { return nil }
        let result = NSMutableAttributedString(attributedString: decoded)
        // Mutate the attributed buffer so colors stay attached to the text after
        // normalizing line endings and removing unsupported controls or attachments.
        let replacements = [("\r\n", "\n"), ("\r", "\n"), ("\u{2029}", "\n"), ("\u{FFFC}", ""), ("\u{FFFE}", ""), ("\u{FFFF}", "")]
            + (0..<32).filter { $0 != 9 && $0 != 10 }.map { (String(Unicode.Scalar($0)!), "") }
        for (source, replacement) in replacements {
            result.mutableString.replaceOccurrences(of: source, with: replacement, options: [], range: NSRange(location: 0, length: result.length))
        }
        func runs(for key: NSAttributedString.Key) -> [CaptureColorRun] {
            var runs: [CaptureColorRun] = []
            result.enumerateAttribute(key, in: NSRange(location: 0, length: result.length)) { value, range, _ in
                if let color = (value as? NSColor).flatMap(CaptureColor.init) {
                    runs.append(CaptureColorRun(range: range, color: color))
                }
            }
            return runs
        }
        var boldRanges: [NSRange] = []
        result.enumerateAttribute(.font, in: NSRange(location: 0, length: result.length)) { value, range, _ in
            guard let font = value as? NSFont, font.fontDescriptor.symbolicTraits.contains(.bold) else { return }
            if let last = boldRanges.indices.last, NSMaxRange(boldRanges[last]) == range.location {
                boldRanges[last].length += range.length
            } else {
                boldRanges.append(range)
            }
        }
        let backdrop = (attributes?[NSAttributedString.DocumentAttributeKey.backgroundColor] as? NSColor).flatMap(CaptureColor.init)
        return Self(string: result.string, style: style, colors: runs(for: .foregroundColor),
                    backgroundRuns: style == .terminal ? runs(for: .backgroundColor) : [],
                    background: style == .terminal ? backdrop : nil, boldRanges: boldRanges).trimmed()
    }
}
