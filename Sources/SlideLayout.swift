import AppKit

struct SlideLayout {
    let x: Int
    let y: Int
    let width: Int
    let height: Int

    struct Text {
        let frame: SlideLayout
        let content: String
        let fontSize: Int
        let fontName: String
    }

    struct Timestamp {
        static let fontName = "HelveticaNeue"
        let text: String
        let width: Int
        let fontSize: Int
        let marginRight: Int
        let marginBottom: Int

        // Allow for the line height and Keynote's text inset, not just the type size.
        var footerHeight: Int { marginBottom + fontSize * 2 + 12 }
    }

    static func timestamp(_ date: Date, slideWidth: Int, slideHeight: Int, timeZone: TimeZone = .autoupdatingCurrent) -> Timestamp {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let text = formatter.string(from: date)
        let size = max(8, min(slideHeight / 56, slideWidth / 30))
        let font = NSFont(name: Timestamp.fontName, size: CGFloat(size)) ?? .systemFont(ofSize: CGFloat(size))
        let textWidth = Int(ceil((text as NSString).size(withAttributes: [.font: font]).width))
        let right = max(1, slideWidth / 36)
        return Timestamp(text: text, width: min(slideWidth - right, textWidth + 16), fontSize: size,
                         marginRight: right, marginBottom: max(1, slideHeight / 48))
    }

    private static func contentArea(slideWidth: Int, slideHeight: Int, footerHeight: Int) -> SlideLayout {
        let x = slideWidth / 32, y = slideHeight / 28
        return SlideLayout(x: x, y: y, width: max(1, slideWidth - 2 * x),
                           height: max(1, slideHeight - y - max(y, footerHeight)))
    }

    static func image(pixelWidth: Int, pixelHeight: Int, slideWidth: Int, slideHeight: Int, footerHeight: Int = 0) -> SlideLayout {
        let area = contentArea(slideWidth: slideWidth, slideHeight: slideHeight, footerHeight: footerHeight)
        let scale = min(Double(area.width) / Double(pixelWidth), Double(area.height) / Double(pixelHeight))
        let w = max(1, min(area.width, Int((Double(pixelWidth) * scale).rounded())))
        let h = max(1, min(area.height, Int((Double(pixelHeight) * scale).rounded())))
        return SlideLayout(x: area.x + (area.width - w) / 2, y: area.y + (area.height - h) / 2, width: w, height: h)
    }

    static func text(_ text: String, style: CaptureTextStyle = .plain, slideWidth: Int, slideHeight: Int,
                     footerHeight: Int = 0, boldRanges: [NSRange] = []) -> Text {
        let frame = contentArea(slideWidth: slideWidth, slideHeight: slideHeight, footerHeight: footerHeight)
        let largest = max(8, Int(min(Double(slideWidth) / 30, Double(slideHeight) / 16).rounded()))
        // Keep the floor readable on a standard widescreen slide and scale it down on smaller slides.
        let smallest = min(25, max(8, largest * 2 / 5))
        // Leave room for Keynote's text inset and small line-height differences.
        let measuringWidth = max(1, frame.width - largest)
        let measuringHeight = max(1, frame.height - largest)
        func result(at size: Int) -> Text {
            Text(frame: frame, content: text, fontSize: size, fontName: style.fontName)
        }
        func fits(at size: Int) -> Bool {
            let font = NSFont(name: style.fontName, size: CGFloat(size)) ?? .systemFont(ofSize: CGFloat(size))
            let styled = NSMutableAttributedString(string: text, attributes: [.font: font])
            if !boldRanges.isEmpty {
                let bold = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
                for range in boldRanges { styled.addAttribute(.font, value: bold, range: range) }
            }
            let rect = styled.boundingRect(
                with: NSSize(width: CGFloat(measuringWidth), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            guard ceil(rect.height) <= CGFloat(measuringHeight) && ceil(rect.width) <= CGFloat(measuringWidth) else { return false }
            if style == .terminal {
                // Prefer reducing the font over wrapping code or log lines. At the floor Keynote can still wrap them.
                let unwrapped = styled.boundingRect(with: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
                                                     options: [.usesLineFragmentOrigin, .usesFontLeading])
                return ceil(unwrapped.width) <= CGFloat(measuringWidth)
            }
            return true
        }

        // Bound measurement work, not the capture. If it doesn't fit, Keynote
        // still gets the entire string and can let the editable box overflow.
        if text.utf16.count <= 6000 {
            var low = smallest, high = largest, best = smallest
            while low <= high {
                let size = low + (high - low) / 2
                if fits(at: size) {
                    best = size
                    low = size + 1
                } else {
                    high = size - 1
                }
            }
            return result(at: best)
        }
        return result(at: smallest)
    }
}
