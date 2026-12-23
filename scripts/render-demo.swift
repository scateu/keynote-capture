import AppKit
import ImageIO
import UniformTypeIdentifiers

// An illustrated walkthrough, not a recording. All UI and artwork is drawn here.
private let width = 1000, height = 560
private let navy = 0x121A2C, ink = 0x182238, muted = 0x52617A
private let paper = 0xF8FAFF, white = 0xFFFFFF, ruler = 0xDBE3F0
private let lavender = 0xBCB3FF, violet = 0x5543CF, mint = 0x9EF0CD
private let terminal = 0x182234

private func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255,
            green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

private struct Canvas {
    let cg: CGContext

    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
             _ hex: Int, radius: CGFloat = 0, alpha: CGFloat = 1) {
        cg.setFillColor(color(hex, alpha).cgColor)
        cg.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
                          cornerWidth: radius, cornerHeight: radius, transform: nil))
        cg.fillPath()
    }

    func line(_ points: [CGPoint], _ hex: Int, weight: CGFloat = 1, alpha: CGFloat = 1) {
        cg.setStrokeColor(color(hex, alpha).cgColor)
        cg.setLineWidth(weight)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        cg.addLines(between: points)
        cg.strokePath()
    }

    func shape(_ points: [CGPoint], _ hex: Int) {
        cg.setFillColor(color(hex).cgColor)
        cg.addLines(between: points)
        cg.closePath()
        cg.fillPath()
    }

    func label(_ string: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ hex: Int,
               font: NSFont? = nil, weight: NSFont.Weight = .regular, tracking: CGFloat = 0,
               right: Bool = false) {
        let text = NSAttributedString(string: string, attributes: [
            .font: font ?? NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color(hex), .kern: tracking,
        ])
        text.draw(at: CGPoint(x: right ? x - text.size().width : x, y: y))
    }

    func check(_ x: CGFloat, _ y: CGFloat, _ hex: Int) {
        line([CGPoint(x: x, y: y + 4), CGPoint(x: x + 4, y: y + 8), CGPoint(x: x + 11, y: y)],
             hex, weight: 2)
    }

    func layer(x: CGFloat, y: CGFloat, scale: CGFloat = 1, draw: () -> Void) {
        cg.saveGState()
        cg.translateBy(x: x, y: y)
        cg.scaleBy(x: scale, y: scale)
        draw()
        cg.restoreGState()
    }
}

private func mono(_ size: CGFloat) -> NSFont {
    NSFont(name: "Menlo-Regular", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
}

private func helvetica(_ size: CGFloat) -> NSFont {
    NSFont(name: "Helvetica", size: size) ?? .systemFont(ofSize: size)
}

private enum Scene: Int, CaseIterable {
    case setup, image, plain, rich, terminal, note

    var title: String {
        switch self {
        case .setup: "Pick a home for your ideas."
        case .image: "Save the image, not just the link."
        case .plain: "Keep every line."
        case .rich: "Keep the color. Lose the clutter."
        case .terminal: "Keep code in its original colors."
        case .note: "Type an idea without copying first."
        }
    }

    var detail: String {
        switch self {
        case .setup: "Pin a deck so new windows won’t steal captures. Turn on timestamps if you like."
        case .image: "Clipboard images and screenshots stay centered, without stretching."
        case .plain: "Editable Menlo · 0 pt before paragraphs · no shortening"
        case .rich: "Editable Helvetica · one size · 0 pt before paragraphs · keeps color and bold"
        case .terminal: "Editable Menlo keeps syntax colors, indentation, and the dark pane background."
        case .note: "Open Quick Note with ⌃⌥⌘Space. Press ⌘↩ to append the full, editable note."
        }
    }

    var source: String {
        switch self {
        case .setup: "Keynote Capture"
        case .image: "Clipboard · Image"
        case .plain: "Clipboard · Plain Text"
        case .rich: "Clipboard · Rich Text / HTML"
        case .terminal: "Clipboard · Terminal.app"
        case .note: "Quick Note · Keynote Capture"
        }
    }

    var shortcut: String {
        switch self {
        case .terminal: "⌃⌥⇧⌘V"
        case .note: "⌘↩"
        default: "⌃⌥⌘V"
        }
    }
}

private enum Moment {
    case ready, pinned, timestamp, send(CGFloat), arrived(CGFloat), hold

    var hasPin: Bool { if case .ready = self { return false }; return true }
    var timestampOn: Bool { if case .timestamp = self { return true }; return false }
    var landed: Bool {
        switch self { case .arrived, .hold: true; default: false }
    }
    var sending: Bool { if case .send = self { return true }; return false }
}

private let plainLines = ["Ideas for the next talk:", "  Open with a real example.", "  End with one question."]
private let noteLines = ["What if the opening slide", "was a single question?"]
private let richLines = [("Field notes", 0x5444BE), ("•  Start with a question.", 0x146D5A),
                         ("•  End with one next step.", 0x9D3E3C)]
private let codeLines = [
    [("func", 0xFDB0D8), (" greet(", 0xEDF3FF), ("_ name", 0xB5DEFF), (": String) {", 0xEDF3FF)],
    [("    print", 0x9AECC5), ("(", 0xEDF3FF), ("\"Hello, ", 0xFFD18A), ("\\(name)", 0xB5DEFF), ("!\"", 0xFFD18A), (")", 0xEDF3FF)],
    [("}", 0xEDF3FF)],
]

private func scenery(_ c: Canvas, x: CGFloat, y: CGFloat, w: CGFloat) {
    c.layer(x: x, y: y, scale: w / 320) {
        // Original artwork: a geometric alpine scene in a 2:1 crop.
        c.box(0, 0, 320, 160, 0x283C6C)
        c.box(0, 47, 320, 48, 0x6D6CA6)
        c.box(0, 95, 320, 65, 0xC188AA)
        c.box(218, 27, 52, 52, 0xF8BD9E, radius: 26)
        for (sx, sy) in [(25, 23), (59, 50), (149, 21), (182, 41), (292, 23)] {
            c.box(CGFloat(sx), CGFloat(sy), 2, 2, 0xF3DAE4, radius: 1)
        }
        func terrain(_ points: [(Int, Int)], _ hex: Int) {
            c.shape(points.map { CGPoint(x: $0.0, y: $0.1) }, hex)
        }
        terrain([(0, 107), (76, 39), (103, 65), (116, 57), (181, 116), (237, 75),
                 (251, 85), (276, 69), (320, 107), (320, 160), (0, 160)], 0x464D85)
        terrain([(41, 70), (76, 39), (103, 65), (116, 57), (137, 76), (114, 71),
                 (102, 78), (76, 58), (63, 70), (56, 66)], 0xD5C7E6)
        terrain([(0, 133), (45, 114), (103, 127), (159, 99), (230, 121), (272, 108),
                 (320, 118), (320, 160), (0, 160)], 0x223A62)
        terrain([(0, 151), (57, 145), (120, 151), (159, 144), (218, 150), (282, 130),
                 (320, 138), (320, 160), (0, 160)], 0x162B4D)
        for (sx, sy, length) in [(64, 139, 18), (96, 143, 24), (194, 133, 26), (222, 139, 12)] {
            c.box(CGFloat(sx), CGFloat(sy), CGFloat(length), 1, 0xAD92BD, alpha: 0.8)
        }
    }
}

private func code(_ c: Canvas, x: CGFloat, y: CGFloat, size: CGFloat) {
    let font = mono(size)
    let step = ("M" as NSString).size(withAttributes: [.font: font]).width
    for (index, row) in codeLines.enumerated() {
        var left = x
        for (token, tint) in row {
            c.label(token, left, y + CGFloat(index) * (size + 8), size, tint, font: font)
            left += CGFloat(token.count) * step
        }
    }
}

private func window(_ c: Canvas, x: CGFloat, title: String, detail: String = "") {
    c.box(x, 169, 420, 284, 0x080D19, radius: 15)
    c.box(x, 164, 420, 284, ruler, radius: 14)
    c.box(x + 1, 165, 418, 282, paper, radius: 13)
    for (offset, tint) in [0xEA8193, 0xEDBD72, 0x79C7A8].enumerated() {
        c.box(x + 15 + CGFloat(offset) * 14, 180, 8, 8, tint, radius: 4)
    }
    c.label(title, x + 63, 176, 14, ink, weight: .semibold)
    c.label(detail, x + 405, 177, 12, muted, right: true)
    c.box(x + 1, 202, 418, 1, ruler)
}

private func setupMenu(_ c: Canvas, moment: Moment) {
    c.box(67, 220, 382, 209, 0xE8ECF7, radius: 10)
    c.box(68, 219, 380, 207, white, radius: 9)
    c.label("Capture Clipboard", 99, 228, 15, ink)
    c.label("⌃⌥⌘V", 431, 228, 14, muted, right: true)
    c.label("Capture Clipboard as Mono Text", 99, 250, 15, ink)
    c.label("⌃⌥⇧⌘V", 431, 250, 14, muted, right: true)
    c.label("Quick Note…", 99, 272, 15, ink)
    c.label("⌃⌥⌘Space", 431, 272, 14, muted, right: true)
    c.label("Bring Keynote to Front", 99, 294, 15, ink)
    c.label("⌃⌥⌘K", 431, 294, 14, muted, right: true)
    c.box(83, 317, 349, 1, ruler)
    c.box(76, 321, 364, 26, 0xECE9FF, radius: 5)
    c.label("Destination", 99, 324, 15, violet, weight: .semibold)
    if moment.timestampOn {
        c.label("Idea Inbox  ›", 428, 325, 14, violet, right: true)
        c.label("Add Capture Timestamp", 99, 351, 15, ink)
        c.check(81, 356, violet)
        c.label("Bring Keynote to Front After Capture", 99, 373, 15, ink)
        c.label("Keyboard Shortcuts…", 99, 395, 15, ink)
    } else {
        c.label("⌄", 428, 321, 18, violet, right: true)
        c.box(94, 352, 1, 66, ruler)
        c.label("Use Front Presentation", 122, 351, 14, ink)
        c.box(103, 374, 337, 23, 0xF4F2FF, radius: 5)
        c.label("Idea Inbox", 122, 375, 14, violet, weight: .semibold)
        c.label("Weekly Review", 122, 399, 14, ink)
        if moment.hasPin {
            c.check(107, 381, violet)
            c.label("PINNED", 428, 379, 10, violet, weight: .semibold, tracking: 1, right: true)
        } else {
            c.check(107, 357, violet)
        }
    }
}

private func sourceWindow(_ c: Canvas, scene: Scene, moment: Moment) {
    window(c, x: 50, title: scene.source)
    switch scene {
    case .setup:
        setupMenu(c, moment: moment)
    case .image:
        scenery(c, x: 100, y: 222, w: 320)
        c.label("BLUE HOUR  /  FIELD STUDY", 100, 399, 12, muted, weight: .semibold, tracking: 1.4)
    case .plain:
        c.box(69, 221, 382, 164, white, radius: 8)
        c.label(plainLines[0], 88, 241, 18, ink, font: mono(18))
        c.label(plainLines[1], 88, 286, 18, ink, font: mono(18))
        c.label(plainLines[2], 88, 312, 18, ink, font: mono(18))
    case .rich:
        c.box(69, 221, 382, 164, white, radius: 8)
        c.label("FIELD JOURNAL   /   ISSUE 04", 88, 233, 11, muted, weight: .semibold, tracking: 1.3)
        c.label(richLines[0].0, 88, 253, 34, richLines[0].1, font: NSFont(name: "Georgia-Bold", size: 34))
        for index in 1...2 {
            let (text, tint) = richLines[index]
            c.label(text, 91, 300 + CGFloat(index - 1) * 28, 19, tint, font: NSFont(name: "Georgia", size: 19))
        }
    case .terminal:
        c.box(69, 221, 382, 153, terminal, radius: 8)
        c.label("$ cat greeting.swift", 87, 235, 14, 0xB3C2D9, font: mono(14))
        code(c, x: 87, y: 264, size: 19)
        c.label("Menu override: Capture Clipboard as Mono Text", 70, 389, 13, muted)
    case .note:
        c.label("Write an idea directly into the capture window.", 71, 219, 14, muted)
        c.box(70, 247, 380, 120, 0xC6BDFE, radius: 8)
        c.box(72, 249, 376, 116, white, radius: 6)
        for index in noteLines.indices {
            c.label(noteLines[index], 88, 263 + CGFloat(index) * 29, 20, ink)
        }
        if !moment.landed { c.box(295, 294, 2, 22, violet) }
        c.label("⌘↩ to append · Esc to close", 71, 401, 13, muted)
        c.box(327, 390, 123, 34, moment.sending ? 0x3927AB : violet, radius: 7)
        c.label("Append Slide", 345, 398, 14, white, weight: .semibold)
    }
    if scene == .plain || scene == .rich {
        c.label(scene == .plain ? "PLAIN TEXT" : "WEB SELECTION", 71, 403, 12, muted, weight: .semibold, tracking: 1.5)
    }
}

private func slide(_ c: Canvas, scene: Scene, x: CGFloat, y: CGFloat, scale: CGFloat) {
    // Draw in a fixed 314 × 177 slide coordinate system.
    c.layer(x: x, y: y, scale: scale) {
        c.box(0, 0, 314, 177, scene == .terminal ? terminal : white)
        switch scene {
        case .setup: // Existing slide, not a capture.
            c.box(0, 0, 314, 177, 0xEDEAFF)
            c.box(23, 34, 23, 3, violet, radius: 1.5)
            c.label("WORKING DECK", 23, 47, 10, violet, weight: .bold, tracking: 1.6)
            c.label("Idea Inbox", 23, 68, 34, ink, weight: .bold)
            c.label("A place to put the good stuff.", 24, 114, 13, muted)
        case .image:
            scenery(c, x: 21, y: 20, w: 272)
        case .plain:
            c.label(plainLines[0], 18, 20, 14, ink, font: mono(14))
            c.label(plainLines[1], 18, 63, 14, ink, font: mono(14))
            c.label(plainLines[2], 18, 85, 14, ink, font: mono(14))
        case .rich:
            for (index, line) in richLines.enumerated() {
                let font = helvetica(17)
                let face = index == 0 ? NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) : font
                c.label(line.0, 18, 20 + CGFloat(index) * 24, 17, line.1, font: face)
            }
        case .terminal:
            code(c, x: 18, y: 20, size: 16)
        case .note:
            for index in noteLines.indices {
                c.label(noteLines[index], 18, 20 + CGFloat(index) * 24, 16, ink, font: mono(16))
            }
        }
        if scene != .setup {
            c.label("2026-12-22 14:32:\(10 + scene.rawValue * 4)", 300, 157, 10,
                    scene == .terminal ? 0xCDD9EE : muted, font: mono(10), right: true)
        }
    }
}

private func destinationWindow(_ c: Canvas, scene: Scene, moment: Moment) {
    let pinned = scene != .setup || moment.hasPin
    window(c, x: 530, title: "Idea Inbox — Keynote", detail: pinned ? "Pinned" : "Front presentation")
    let last = max(0, scene.rawValue - (moment.landed ? 0 : 1))
    let current = Scene(rawValue: last) ?? .setup
    c.box(531, 203, 418, 228, 0xE9EEF8)
    c.box(531, 203, 76, 228, 0xF2F5FC)
    c.box(607, 203, 1, 228, ruler)
    for index in 0...last {
        guard let item = Scene(rawValue: index) else { continue }
        let y = 215 + CGFloat(index) * 34
        if index == last { c.box(537, y - 3, 64, 32, 0xDDD7FF, radius: 5) }
        c.label("\(index + 1)", 540, y + 5, 10, muted, font: mono(10))
        slide(c, scene: item, x: 552, y: y, scale: 0.142)
    }

    var scale: CGFloat = 1
    if case let .arrived(progress) = moment { scale = 0.94 + progress * 0.06 }
    let left = 778 - 157 * scale, top = 317 - 88.5 * scale
    c.box(left - 1, top - 1, 314 * scale + 2, 177 * scale + 2, 0xCFD8EA)
    c.box(left, top + 3, 314 * scale, 177 * scale, 0xD5DFF0)
    slide(c, scene: current, x: left, y: top, scale: scale)

    if moment.landed {
        c.check(545, 435, 0x1A7659)
        c.label("Slide \(last + 1) appended", 564, 432, 12, 0x186C53, weight: .semibold)
        c.label("Blank layout", 934, 432, 12, muted, right: true)
    } else {
        c.label("\(last + 1) slide\(last == 0 ? "" : "s")", 545, 432, 12, muted)
        if scene == .setup && moment.timestampOn {
            c.label("Timestamps on", 934, 432, 12, violet, weight: .semibold, right: true)
        }
    }
}

private func render(_ scene: Scene, _ moment: Moment) -> CGImage? {
    guard let cg = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                             bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    cg.translateBy(x: 0, y: CGFloat(height))
    cg.scaleBy(x: 1, y: -1)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    defer { NSGraphicsContext.restoreGraphicsState() }
    let c = Canvas(cg: cg)
    c.box(0, 0, CGFloat(width), CGFloat(height), navy)
    c.box(0, 0, CGFloat(width), 4, lavender)
    c.box(50, 30, 22, 17, 0x5648C2, radius: 4)
    c.box(53, 34, 22, 17, lavender, radius: 4)
    c.line([CGPoint(x: 60, y: 42.5), CGPoint(x: 68, y: 42.5)], navy, weight: 1.6)
    c.line([CGPoint(x: 64, y: 38.5), CGPoint(x: 64, y: 46.5)], navy, weight: 1.6)
    c.label("KEYNOTE CAPTURE", 86, 33, 13, 0xD9D4FF, weight: .bold, tracking: 2.2)
    c.label("ILLUSTRATED DEMO", 950, 34, 12, 0xAAB7D0, weight: .semibold, tracking: 1.8, right: true)
    c.label("From clipboard to Keynote.", 48, 64, 44, white, weight: .bold)

    c.label("01   SOURCE", 51, 137, 12, 0xABB8D1, weight: .semibold, tracking: 2)
    c.label("02   DESTINATION", 531, 137, 12, 0xABB8D1, weight: .semibold, tracking: 2)
    if scene != .setup {
        c.box(851, 125, 99, 29, moment.sending ? lavender : 0x283552, radius: 7)
        c.label(scene.shortcut, scene == .note ? 885 : 871, 129, 17,
                moment.sending ? navy : white, weight: .semibold)
    }
    sourceWindow(c, scene: scene, moment: moment)
    destinationWindow(c, scene: scene, moment: moment)

    c.box(480, 296, 40, 40, moment.landed ? 0x214538 : 0x283552, radius: 20)
    if moment.landed {
        c.check(494, 312, mint)
    } else {
        c.line([CGPoint(x: 491, y: 316), CGPoint(x: 508, y: 316)], lavender, weight: 2)
        c.line([CGPoint(x: 502, y: 310), CGPoint(x: 508, y: 316), CGPoint(x: 502, y: 322)], lavender, weight: 2)
    }
    if case let .send(progress) = moment {
        let x = 470 + 59 * progress
        c.box(x - 6, 309, 12, 12, lavender, radius: 6)
        c.box(x - 2, 313, 4, 4, white, radius: 2)
    }

    c.label(String(format: "%02d / 06", scene.rawValue + 1), 50, 481, 15, lavender, font: mono(15))
    for index in Scene.allCases.indices {
        c.box(51 + 16 * CGFloat(index), 511, 11, 3, index <= scene.rawValue ? lavender : 0x394764, radius: 1.5)
    }
    c.label(scene.title, 177, 470, 27, white, weight: .semibold)
    c.label(scene.detail, 178, 509, 16, 0xCFDAEF)
    return cg.makeImage()
}

// GIF delays are in seconds. Long holds keep the captions readable without
// duplicating identical frames; only the transfer and slide arrival animate.
private var timeline: [(Scene, Moment, Double)] = [(.setup, .ready, 1.7), (.setup, .pinned, 1.6), (.setup, .timestamp, 2.4)]
for scene in Scene.allCases.dropFirst() {
    timeline.append((scene, .ready, scene == .terminal ? 2.0 : 1.6))
    for index in 0...5 { timeline.append((scene, .send(CGFloat(index) / 5), 0.07)) }
    for index in 0...2 { timeline.append((scene, .arrived(CGFloat(index) / 3), 0.08)) }
    timeline.append((scene, .hold, scene == .note ? 4.0 : 2.9))
}

guard CommandLine.arguments.count == 2 else {
    fatalError("Usage: render-demo path/to/demo.gif")
}
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
guard let gif = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, timeline.count, nil) else {
    fatalError("Could not create GIF destination at \(output.path)")
}
CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
for (scene, moment, delay) in timeline {
    try autoreleasepool {
        guard let frame = render(scene, moment) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(gif, frame, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
    }
}
guard CGImageDestinationFinalize(gif) else { fatalError("Could not finish GIF at \(output.path)") }
