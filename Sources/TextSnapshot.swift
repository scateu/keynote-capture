import AppKit

/// Render text that needs inline backgrounds or should not be spell-checked by Keynote.
enum TextSnapshot {
    static func render(_ layout: SlideLayout.Text, colors: [CaptureColorRun], highlights: [CaptureColorRun],
                       background: CaptureColor?) throws -> (image: CGImage, frame: SlideLayout) {
        func color(_ value: CaptureColor) -> NSColor {
            NSColor(srgbRed: CGFloat((value.rgb >> 16) & 255) / 255,
                    green: CGFloat((value.rgb >> 8) & 255) / 255, blue: CGFloat(value.rgb & 255) / 255, alpha: 1)
        }
        let pane = background ?? CaptureColor(rgb: 0xFFFFFF)
        let size = CGFloat(layout.fontSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.paragraphSpacing = 0
        paragraph.paragraphSpacingBefore = 0
        paragraph.defaultTabInterval = size * 4.8
        let text = NSMutableAttributedString(string: layout.preview, attributes: [
            .font: NSFont(name: layout.fontName, size: size) ?? (layout.fontName == CaptureTextStyle.plain.fontName
                ? .monospacedSystemFont(ofSize: size, weight: .regular) : .systemFont(ofSize: size)),
            .foregroundColor: color(pane.contrastingText), .paragraphStyle: paragraph,
        ])
        for highlight in highlights {
            text.addAttributes([.backgroundColor: color(highlight.color), .foregroundColor: color(highlight.color.contrastingText)], range: highlight.range)
        }
        for run in colors { text.addAttribute(.foregroundColor, value: color(run.color), range: run.range) }

        let frame = layout.frame
        let padding = min(12.0, size / 2, max(0, CGFloat(min(frame.width, frame.height) - 1) / 2))
        let width = CGFloat(frame.width)
        let measure = NSSize(width: max(1, width - 2 * padding), height: .greatestFiniteMagnitude)
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let measured = text.boundingRect(with: measure, options: options)
        let height = min(CGFloat(frame.height), max(1, ceil(measured.height + 2 * padding + 1)))
        let scale = min(2, 4096 / max(width, height))
        let pixelWidth = max(1, Int(ceil(width * scale)))
        let pixelHeight = max(1, Int(ceil(height * scale)))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw CaptureFailure.couldNotPrepareImage
        }
        canvas.setFillColor(color(pane).cgColor)
        canvas.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        canvas.translateBy(x: 0, y: CGFloat(pixelHeight))
        canvas.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: true)
        text.draw(with: CGRect(x: padding, y: padding, width: measure.width, height: max(1, height - 2 * padding)), options: options)
        NSGraphicsContext.restoreGraphicsState()
        guard let image = canvas.makeImage() else { throw CaptureFailure.couldNotPrepareImage }
        return (image, SlideLayout(x: frame.x, y: frame.y, width: frame.width, height: Int(height)))
    }
}
