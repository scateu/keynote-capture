import AppKit

struct SlideLayout {
    let x: Int
    let y: Int
    let width: Int
    let height: Int

    struct Text {
        let frame: SlideLayout
        let preview: String
        let notes: String
        let fontSize: Int
        let fontName: String
        let sourceLength: Int // UTF-16 units retained from the clipboard, excluding the overflow hint.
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
        let size = max(8, min(slideHeight / 44, slideWidth / 18))
        let font = NSFont(name: Timestamp.fontName, size: CGFloat(size)) ?? .systemFont(ofSize: CGFloat(size))
        let textWidth = Int(ceil((text as NSString).size(withAttributes: [.font: font]).width))
        let right = max(1, slideWidth / 36)
        return Timestamp(text: text, width: min(slideWidth - right, textWidth + 16), fontSize: size,
                         marginRight: right, marginBottom: max(1, slideHeight / 36))
    }

    static func image(pixelWidth: Int, pixelHeight: Int, slideWidth: Int, slideHeight: Int, footerHeight: Int = 0) -> SlideLayout {
        let usableHeight = max(1, slideHeight - footerHeight)
        let scale = min(Double(slideWidth) * 0.88 / Double(pixelWidth), Double(usableHeight) * 0.88 / Double(pixelHeight))
        let w = max(1, Int((Double(pixelWidth) * scale).rounded()))
        let h = max(1, Int((Double(pixelHeight) * scale).rounded()))
        return SlideLayout(x: (slideWidth - w) / 2, y: (usableHeight - h) / 2, width: w, height: h)
    }

    static func text(_ text: String, style: CaptureTextStyle = .plain, slideWidth: Int, slideHeight: Int,
                     footerHeight: Int = 0, keepFullCaptureInNotes: Bool = true) -> Text {
        let x = Int(Double(slideWidth) * 0.08)
        let y = Int(Double(slideHeight) * 0.10)
        let frame = SlideLayout(x: x, y: y, width: slideWidth - 2 * x, height: max(1, slideHeight - y - max(y, footerHeight)))
        let largest = max(8, Int(min(Double(slideWidth) / 30, Double(slideHeight) / 16).rounded()))
        let smallest = max(8, Int(Double(largest) * 0.58))
        // Leave room for Keynote's text inset and small line-height differences.
        let measuringWidth = max(1, frame.width - largest)
        let measuringHeight = max(1, frame.height - largest)
        func result(_ source: String, at size: Int, hint: String = "", notes: String = "") -> Text {
            Text(frame: frame, preview: source + hint, notes: notes, fontSize: size, fontName: style.fontName, sourceLength: source.utf16.count)
        }
        func fits(_ value: String, at size: Int) -> Bool {
            let font = NSFont(name: style.fontName, size: CGFloat(size)) ?? .systemFont(ofSize: CGFloat(size))
            let rect = (value as NSString).boundingRect(
                with: NSSize(width: CGFloat(measuringWidth), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]
            )
            return ceil(rect.height) <= CGFloat(measuringHeight) && ceil(rect.width) <= CGFloat(measuringWidth)
        }

        // Bound layout work on unusually large clips.
        let characters = Array(text.prefix(6001))
        if characters.count <= 6000 {
            for size in stride(from: largest, through: smallest, by: -max(1, (largest - smallest) / 8)) {
                if fits(text, at: size) { return result(text, at: size) }
            }
            if fits(text, at: smallest) { return result(text, at: smallest) }
        }

        let suffix = keepFullCaptureInNotes ? "…\n\nFull capture in presenter notes." : "…\n\nText shortened to fit this slide."
        func prefix(_ length: Int) -> String {
            let kept = characters.prefix(length).reversed().drop(while: \.isWhitespace)
            return String(kept.reversed())
        }
        var low = 0
        var high = min(6000, characters.count)
        while low < high {
            let middle = (low + high + 1) / 2
            let candidate = prefix(middle) + suffix
            if fits(candidate, at: smallest) { low = middle } else { high = middle - 1 }
        }
        return result(prefix(low), at: smallest, hint: suffix, notes: keepFullCaptureInNotes ? text : "")
    }
}
