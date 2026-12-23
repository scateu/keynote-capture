import Foundation

/// Keynote's AppleScript API cannot set paragraph spacing, and setting RGB via
/// AppleScript shifts sRGB colors. Import a slide with explicit styles instead.
enum TextSlideTemplate {
    struct StyledPreview {
        let text: String
        let colors: [CaptureColorRun]
        let fontSize: Int
        var fontName = CaptureTextStyle.rich.fontName
        var background: CaptureColor?
        var boldRanges: [NSRange] = []

        /// Keynote's character specifiers are one-based Unicode scalar indexes.
        /// Recolor only the gaps so theme text remains legible without changing
        /// any explicitly colored run from the clipboard.
        var uncoloredRanges: [ClosedRange<Int>] {
            guard background == nil else { return [] }
            var ranges: [ClosedRange<Int>] = []
            var offset = 0
            var foreground = RunCursor(runs: colors.map { ($0.range, $0.color) })
            var start: Int?
            for (index, scalar) in text.unicodeScalars.enumerated() {
                let color = foreground.style(at: offset).value
                let position = index + 1
                if color != nil {
                    if let first = start { ranges.append(first...(position - 1)); start = nil }
                } else if start == nil {
                    start = position
                }
                offset += scalar.utf16.count
            }
            if let start { ranges.append(start...text.unicodeScalars.count) }
            return ranges
        }
    }

    private struct RunCursor<Value> {
        let runs: [(range: NSRange, value: Value)]
        private var index = 0

        init(runs: [(range: NSRange, value: Value)]) { self.runs = runs }

        mutating func style(at position: Int) -> (value: Value?, end: Int) {
            while index < runs.count, NSMaxRange(runs[index].range) <= position { index += 1 }
            guard index < runs.count else { return (nil, .max) }
            let next = runs[index]
            if position < next.range.location { return (nil, next.range.location) }
            return (next.value, NSMaxRange(next.range))
        }
    }

    private static let presentation = "http://schemas.openxmlformats.org/presentationml/2006/main"
    private static let drawing = "http://schemas.openxmlformats.org/drawingml/2006/main"
    private static let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let package = "http://schemas.openxmlformats.org/package/2006"
    private static let namespaces = "xmlns:p=\"\(presentation)\" xmlns:a=\"\(drawing)\" xmlns:r=\"\(office)\""
    private static let contentTypes = "application/vnd.openxmlformats-officedocument."

    static func write(in directory: URL, slideWidth: Int, slideHeight: Int, styledPreview: StyledPreview? = nil) throws -> URL {
        let packageRoot = directory.appendingPathComponent("Package", isDirectory: true)
        for (path, xml) in parts(slideWidth: slideWidth, slideHeight: slideHeight, styledPreview: styledPreview) {
            let file = packageRoot.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(xml.utf8).write(to: file)
        }

        let template = directory.appendingPathComponent("Capture Formatting.pptx")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = packageRoot
        zip.arguments = ["-q", "-r", template.path, "[Content_Types].xml", "_rels", "ppt"]
        zip.standardOutput = FileHandle.nullDevice
        zip.standardError = FileHandle.nullDevice
        try zip.run()
        zip.waitUntilExit()
        guard zip.terminationStatus == 0 else {
            throw CaptureFailure.automation("Couldn’t build the formatted text slide.")
        }
        return template
    }

    private static func relationships(_ targets: [(kind: String, path: String)]) -> String {
        let entries = targets.enumerated().map { index, target in
            "<Relationship Id=\"rId\(index + 1)\" Type=\"\(office)/\(target.kind)\" Target=\"\(target.path)\"/>"
        }.joined()
        return "<Relationships xmlns=\"\(package)/relationships\">\(entries)</Relationships>"
    }

    private static func parts(slideWidth: Int, slideHeight: Int, styledPreview: StyledPreview?) -> [String: String] {
        let declarations = [
            ("presentation.xml", "presentation.main"), ("slides/slide1.xml", "slide"),
            ("slideMasters/master1.xml", "slideMaster"), ("slideLayouts/layout1.xml", "slideLayout")
        ].map { path, type in
            "<Override PartName=\"/ppt/\(path)\" ContentType=\"\(contentTypes)presentationml.\(type)+xml\"/>"
        }.joined()
        let types = """
        <Types xmlns="\(package)/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          \(declarations)
          <Override PartName="/ppt/theme/theme1.xml" ContentType="\(contentTypes)theme+xml"/>
        </Types>
        """
        let deck = """
        <p:presentation \(namespaces)>
          <p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>
          <p:sldIdLst><p:sldId id="256" r:id="rId2"/></p:sldIdLst>
          <p:sldSz cx="\(slideWidth * 12700)" cy="\(slideHeight * 12700)"/>
          <p:notesSz cx="6858000" cy="9144000"/>
        </p:presentation>
        """
        let group = """
        <p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>
        <p:grpSpPr/>
        """
        let master = """
        <p:sldMaster \(namespaces)>
          <p:cSld><p:spTree>\(group)</p:spTree></p:cSld>
          <p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2"
            accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>
          <p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>
        </p:sldMaster>
        """
        let blank = """
        <p:sldLayout \(namespaces) type="blank" matchingName="Blank">
          <p:cSld name="Blank"><p:spTree>\(group)</p:spTree></p:cSld>
          <p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>
        </p:sldLayout>
        """
        let paragraphs = paragraphXML(styledPreview)
        let background = styledPreview?.background.map(solidFill) ?? "<a:noFill/>"
        let slide = """
        <p:sld \(namespaces)>
          <p:cSld><p:spTree>\(group)
            <p:sp>
              <p:nvSpPr><p:cNvPr id="2" name="Text"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>
              <p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="\(slideWidth * 10000)" cy="1270000"/></a:xfrm>
                <a:prstGeom prst="rect"><a:avLst/></a:prstGeom>\(background)<a:ln><a:noFill/></a:ln>
              </p:spPr>
              <p:txBody><a:bodyPr wrap="square" anchor="t"><a:spAutoFit/></a:bodyPr><a:lstStyle/>
                \(paragraphs)
              </p:txBody>
            </p:sp>
          </p:spTree></p:cSld>
          <p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>
        </p:sld>
        """
        return [
            "[Content_Types].xml": types,
            "_rels/.rels": relationships([("officeDocument", "ppt/presentation.xml")]),
            "ppt/presentation.xml": deck,
            "ppt/_rels/presentation.xml.rels": relationships([("slideMaster", "slideMasters/master1.xml"), ("slide", "slides/slide1.xml")]),
            "ppt/slideMasters/master1.xml": master,
            "ppt/slideMasters/_rels/master1.xml.rels": relationships([("slideLayout", "../slideLayouts/layout1.xml"), ("theme", "../theme/theme1.xml")]),
            "ppt/slideLayouts/layout1.xml": blank,
            "ppt/slideLayouts/_rels/layout1.xml.rels": relationships([("slideMaster", "../slideMasters/master1.xml")]),
            "ppt/slides/slide1.xml": slide,
            "ppt/slides/_rels/slide1.xml.rels": relationships([("slideLayout", "../slideLayouts/layout1.xml")]),
            "ppt/theme/theme1.xml": theme,
        ]
    }

    private static func solidFill(_ color: CaptureColor) -> String {
        "<a:solidFill><a:srgbClr val=\"\(color.hex)\"/></a:solidFill>"
    }

    private static func paragraphXML(_ preview: StyledPreview?) -> String {
        // For unstyled content, seed the spacing but leave the capture out of
        // the temporary file. Keynote fills in the actual text after the move.
        let text = preview?.text ?? "Text\nText"
        let typeface = preview?.fontName ?? "Menlo"
        let size = (preview?.fontSize ?? 18) * 100
        let latin = "<a:latin typeface=\"\(typeface)\"/>"
        let spacing = "<a:spcBef><a:spcPts val=\"0\"/></a:spcBef><a:spcAft><a:spcPts val=\"0\"/></a:spcAft>"
        var offset = 0
        var foreground = RunCursor(runs: (preview?.colors ?? []).map { ($0.range, $0.color) })
        var weight = RunCursor(runs: (preview?.boldRanges ?? []).map { ($0, true) })
        return text.components(separatedBy: "\n").map { line in
            let line = line as NSString
            let end = offset + line.length
            var content = ""
            var position = offset
            while position < end {
                let color = foreground.style(at: position)
                let bold = weight.style(at: position)
                let stop = min(end, color.end, bold.end)
                let part = line.substring(with: NSRange(location: position - offset, length: stop - position))
                let escaped = part.replacingOccurrences(of: "&", with: "&amp;")
                    .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
                let ink = color.value ?? preview?.background?.contrastingText
                let fill = ink.map(solidFill) ?? ""
                let boldAttribute = bold.value == true ? " b=\"1\"" : ""
                content += "<a:r><a:rPr sz=\"\(size)\"\(boldAttribute)>\(fill)\(latin)</a:rPr><a:t xml:space=\"preserve\">\(escaped)</a:t></a:r>"
                position = stop
            }
            offset = end + 1
            return "<a:p><a:pPr>\(spacing)<a:defRPr sz=\"\(size)\">\(latin)</a:defRPr></a:pPr>\(content)<a:endParaRPr sz=\"\(size)\">\(latin)</a:endParaRPr></a:p>"
        }.joined()
    }

    private static var theme: String {
        let palette = [
            ("dk1", "000000"), ("lt1", "FFFFFF"), ("dk2", "222222"), ("lt2", "EEEEEE"),
            ("accent1", "0066CC"), ("accent2", "BB2222"), ("accent3", "337733"), ("accent4", "663399"),
            ("accent5", "338888"), ("accent6", "CC6600"), ("hlink", "0000FF"), ("folHlink", "990099")
        ].map { name, rgb in "<a:\(name)><a:srgbClr val=\"\(rgb)\"/></a:\(name)>" }.joined()
        let fonts = "<a:latin typeface=\"Menlo\"/><a:ea typeface=\"\"/><a:cs typeface=\"\"/>"
        let fill = "<a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill>"
        let fills = String(repeating: fill, count: 3)
        return """
        <a:theme xmlns:a="\(drawing)" name="Plain Text">
          <a:themeElements>
            <a:clrScheme name="Plain Text">\(palette)</a:clrScheme>
            <a:fontScheme name="Plain Text"><a:majorFont>\(fonts)</a:majorFont><a:minorFont>\(fonts)</a:minorFont></a:fontScheme>
            <a:fmtScheme name="Plain Text">
              <a:fillStyleLst>\(fills)</a:fillStyleLst>
              <a:lnStyleLst>\(String(repeating: "<a:ln w=\"12700\">\(fill)</a:ln>", count: 3))</a:lnStyleLst>
              <a:effectStyleLst>\(String(repeating: "<a:effectStyle><a:effectLst/></a:effectStyle>", count: 3))</a:effectStyleLst>
              <a:bgFillStyleLst>\(fills)</a:bgFillStyleLst>
            </a:fmtScheme>
          </a:themeElements>
        </a:theme>
        """
    }
}
