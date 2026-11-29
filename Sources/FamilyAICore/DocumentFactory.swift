import Foundation

/// Erzeugt Büro-Dokumente (docx, xlsx, pptx, pdf, csv, txt) aus einfachem Markdown – komplett in Swift,
/// ohne externe Programme, damit es auf macOS und Linux (Docker) gleich funktioniert.
public enum DocumentFactory {
    public struct Output {
        public var data: Data
        public var mime: String
        public var ext: String
    }

    public enum DocError: Error, CustomStringConvertible {
        case unsupported(String), empty, tooLarge, unusable(String)
        public var description: String {
            switch self {
            case .unsupported(let f): return "Format „\(f)“ wird nicht unterstützt. Erlaubt: docx, xlsx, pptx, pdf, csv, txt, md, html, ics, svg."
            case .empty: return "Der Inhalt ist leer."
            case .tooLarge: return "Der Inhalt ist zu groß (höchstens 300 000 Zeichen)."
            case .unusable(let m): return m
            }
        }
    }

    public static let formats = ["docx", "xlsx", "pptx", "pdf", "csv", "txt", "md", "html", "ics", "svg"]

    public static func make(format: String, title: String, content: String) throws -> Output {
        let fmt = format.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw DocError.empty }
        guard content.count <= 300_000 else { throw DocError.tooLarge }
        let blocks = Markdown.parse(content)
        switch fmt {
        case "docx": return Output(data: DocxWriter.build(title: title, blocks: blocks), mime: "application/vnd.openxmlformats-officedocument.wordprocessingml.document", ext: "docx")
        case "xlsx": return Output(data: XlsxWriter.build(title: title, blocks: blocks, raw: content), mime: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", ext: "xlsx")
        case "pptx": return Output(data: PptxWriter.build(title: title, blocks: blocks), mime: "application/vnd.openxmlformats-officedocument.presentationml.presentation", ext: "pptx")
        case "pdf": return Output(data: PdfWriter.build(title: title, blocks: blocks), mime: "application/pdf", ext: "pdf")
        case "csv": return Output(data: Data(("\u{FEFF}" + CsvWriter.build(blocks: blocks, raw: content)).utf8), mime: "text/csv", ext: "csv")
        case "html": return Output(data: Data(HtmlWriter.build(title: title, blocks: blocks).utf8), mime: "text/html", ext: "html")
        case "ics":
            guard let ics = IcsWriter.build(title: title, blocks: blocks) else {
                throw DocError.unusable("Für einen Kalender brauche ich eine Tabelle mit den Spalten Titel | Beginn | Ende (optional Ort, Beschreibung, Wiederholung); Datum als 2026-12-05 14:00 oder 05.12.2026 14:00.")
            }
            return Output(data: Data(ics.utf8), mime: "text/calendar", ext: "ics")
        case "svg":
            guard let svg = ChartWriter.build(title: title, blocks: blocks, raw: content) else {
                throw DocError.unusable("Für ein Diagramm brauche ich eine Tabelle: erste Spalte = Beschriftung, weitere Spalten = Zahlenreihen. Optional als erste Zeile „Diagramm: balken“, „linie“ oder „kreis“.")
            }
            return Output(data: Data(svg.utf8), mime: "image/svg+xml", ext: "svg")
        case "txt", "md":
            return Output(data: Data(content.utf8), mime: fmt == "md" ? "text/markdown" : "text/plain", ext: fmt)
        default: throw DocError.unsupported(format)
        }
    }

    /// „Lernzettel.docx“ → „Lernzettel (2)“, „Lernzettel (2).docx“ → „Lernzettel (3)“ (Name der nächsten Fassung, ohne Endung).
    public static func nextVersionName(of fileName: String) -> String {
        let base = (fileName as NSString).deletingPathExtension
        if let r = base.range(of: #" \((\d+)\)$"#, options: .regularExpression),
           let n = Int(base[r].filter(\.isNumber)) {
            return "\(base[..<r.lowerBound]) (\(n + 1))"
        }
        return "\(base) (2)"
    }

    /// Dateiname ohne Pfadtricks, mit passender Endung.
    public static func fileName(_ wanted: String, title: String, ext: String) -> String {
        var base = wanted.isEmpty ? title : wanted
        if let dot = base.lastIndex(of: "."), base[base.index(after: dot)...].lowercased() == ext { base = String(base[..<dot]) }
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|\0").union(.controlCharacters)
        base = base.unicodeScalars.map { bad.contains($0) ? "_" : Character($0) }.map(String.init).joined()
            .trimmingCharacters(in: CharacterSet(charactersIn: " .")).prefix(80).description
        if base.isEmpty { base = "Dokument" }
        return base + "." + ext
    }
}

// MARK: - Markdown (klein, aber für Lernzettel/Berichte/Tabellen ausreichend)

enum Markdown {
    struct Run { var text: String; var bold = false; var italic = false; var code = false }

    enum Block {
        case heading(Int, [Run])
        case paragraph([Run])
        case bullet([Run], level: Int)
        case numbered([Run], number: Int, level: Int)
        case table([[String]])           // erste Zeile = Kopf
        case rule
        case pageBreak
    }

    static func parse(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var para: [String] = []
        var table: [[String]] = []
        func flushPara() {
            if !para.isEmpty { blocks.append(.paragraph(inline(para.joined(separator: " ")))); para = [] }
        }
        func flushTable() { if !table.isEmpty { blocks.append(.table(table)); table = [] } }
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        for raw in lines {
            let line = raw.replacingOccurrences(of: "\t", with: "    ")
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("|") && t.contains("|") && t.count > 1 {
                flushPara()
                let cells = splitRow(t)
                let isSep = !cells.isEmpty && cells.allSatisfy { c in !c.isEmpty && c.allSatisfy { "-: ".contains($0) } }
                if !isSep { table.append(cells) }
                continue
            }
            flushTable()
            if t.isEmpty { flushPara(); continue }
            if t == "---" || t == "***" || t == "___" { flushPara(); blocks.append(.rule); continue }
            if t.lowercased() == "<pagebreak>" || t == "\\pagebreak" || t == "<!-- pagebreak -->" { flushPara(); blocks.append(.pageBreak); continue }
            if t.hasPrefix("#") {
                let n = t.prefix(while: { $0 == "#" }).count
                if n <= 6, t.dropFirst(n).first == " " {
                    flushPara()
                    blocks.append(.heading(min(n, 3), inline(String(t.dropFirst(n + 1)))))
                    continue
                }
            }
            let indent = line.prefix(while: { $0 == " " }).count
            let level = min(indent / 2, 3)
            if let r = t.range(of: #"^[-*•+]\s+"#, options: .regularExpression) {
                flushPara()
                blocks.append(.bullet(inline(String(t[r.upperBound...])), level: level)); continue
            }
            if let r = t.range(of: #"^\d{1,3}[.)]\s+"#, options: .regularExpression) {
                flushPara()
                let n = Int(t[..<r.upperBound].filter(\.isNumber)) ?? 1
                blocks.append(.numbered(inline(String(t[r.upperBound...])), number: n, level: level)); continue
            }
            para.append(t)
        }
        flushPara(); flushTable()
        return blocks
    }

    static func splitRow(_ t: String) -> [String] {
        var s = t
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// **fett**, *kursiv*, `code`; alles andere bleibt Text.
    static func inline(_ s: String) -> [Run] {
        var runs: [Run] = []
        var cur = ""
        var bold = false, italic = false, code = false
        func flush() { if !cur.isEmpty { runs.append(Run(text: cur, bold: bold, italic: italic, code: code)); cur = "" } }
        let c = Array(s)
        var i = 0
        while i < c.count {
            if c[i] == "`" { flush(); code.toggle(); i += 1; continue }
            if !code, c[i] == "*" {
                let dbl = i + 1 < c.count && c[i + 1] == "*"
                // Nur als Auszeichnung werten, wenn es weiter hinten eine schließende Marke gibt (sonst bleibt z. B. 2*3 stehen)
                var closes = false
                if bold && dbl || italic && !dbl { closes = true }
                else {
                    var j = i + (dbl ? 2 : 1)
                    while j < c.count {
                        if c[j] == "*" {
                            let d2 = j + 1 < c.count && c[j + 1] == "*"
                            if d2 == dbl { closes = true; break }
                            if d2 { j += 1 }
                        }
                        j += 1
                    }
                }
                if closes {
                    flush()
                    if dbl { bold.toggle(); i += 2 } else { italic.toggle(); i += 1 }
                    continue
                }
            }
            if c[i] == "\\", i + 1 < c.count, "*`_#|\\".contains(c[i + 1]) { cur.append(c[i + 1]); i += 2; continue }
            cur.append(c[i]); i += 1
        }
        flush()
        return runs.isEmpty ? [Run(text: "")] : runs
    }

    static func plain(_ runs: [Run]) -> String { runs.map(\.text).joined() }
}

// MARK: - ZIP (nur „stored“, reicht für OOXML)

struct ZipWriter {
    private var out = Data()
    private var central = Data()
    private var count = 0

    private static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }
    static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        for b in data { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFFFFFF
    }

    private func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
    private func le32(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * UInt32($0))) & 0xFF) } }

    mutating func add(_ name: String, _ text: String) { add(name, Data(text.utf8)) }

    mutating func add(_ name: String, _ data: Data) {
        let nameBytes = Array(name.utf8)
        let crc = Self.crc32(data)
        let offset = UInt32(out.count)
        var local: [UInt8] = le32(0x04034b50) + le16(20) + le16(0x0800) + le16(0) + le16(0x6000) + le16(0x5821)
        local += le32(crc) + le32(UInt32(data.count)) + le32(UInt32(data.count)) + le16(nameBytes.count) + le16(0)
        out.append(contentsOf: local); out.append(contentsOf: nameBytes); out.append(data)
        var cd: [UInt8] = le32(0x02014b50) + le16(20) + le16(20) + le16(0x0800) + le16(0) + le16(0x6000) + le16(0x5821)
        cd += le32(crc) + le32(UInt32(data.count)) + le32(UInt32(data.count)) + le16(nameBytes.count)
        cd += le16(0) + le16(0) + le16(0) + le16(0) + le32(0) + le32(offset)
        central.append(contentsOf: cd); central.append(contentsOf: nameBytes)
        count += 1
    }

    func finish() -> Data {
        var d = out
        let cdOffset = UInt32(d.count)
        d.append(central)
        var end: [UInt8] = le32(0x06054b50) + le16(0) + le16(0) + le16(count) + le16(count)
        end += le32(UInt32(central.count)) + le32(cdOffset) + le16(0)
        d.append(contentsOf: end)
        return d
    }
}

func xmlEscape(_ s: String) -> String {
    var o = ""
    o.reserveCapacity(s.count)
    for u in s.unicodeScalars {
        switch u {
        case "&": o += "&amp;"
        case "<": o += "&lt;"
        case ">": o += "&gt;"
        case "\"": o += "&quot;"
        default:
            // XML 1.0 erlaubt keine Steuerzeichen außer Tab/LF/CR
            if u.value < 0x20 && u != "\t" && u != "\n" && u != "\r" { continue }
            o.unicodeScalars.append(u)
        }
    }
    return o
}

let xmlHead = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"# + "\n"

// MARK: - CSV

enum CsvWriter {
    static func build(blocks: [Markdown.Block], raw: String) -> String {
        var rows: [[String]] = []
        for b in blocks { if case .table(let t) = b { rows += t } }
        if rows.isEmpty {
            // Kein Markdown-Tabelle: Zeilen als CSV nehmen, wie sie sind
            return raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: "\r\n") + "\r\n"
        }
        return rows.map { $0.map(field).joined(separator: ";") }.joined(separator: "\r\n") + "\r\n"
    }
    private static func field(_ s: String) -> String {
        s.contains(where: { ";\"\n\r".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
}

// MARK: - DOCX

enum DocxWriter {
    static func build(title: String, blocks: [Markdown.Block]) -> Data {
        var zip = ZipWriter()
        zip.add("[Content_Types].xml", xmlHead + """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/><Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/><Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/></Types>
        """)
        zip.add("_rels/.rels", xmlHead + """
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/></Relationships>
        """)
        zip.add("docProps/core.xml", xmlHead + """
        <cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:title>\(xmlEscape(title))</dc:title><dc:creator>Family AI Server</dc:creator></cp:coreProperties>
        """)
        zip.add("word/_rels/document.xml.rels", xmlHead + """
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/></Relationships>
        """)
        zip.add("word/styles.xml", styles)
        let (body, numberingXml) = bodyXml(blocks)
        zip.add("word/numbering.xml", numberingXml)
        zip.add("word/document.xml", xmlHead + """
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>\(body)<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="708" w:footer="708" w:gutter="0"/></w:sectPr></w:body></w:document>
        """)
        return zip.finish()
    }

    static func runs(_ rs: [Markdown.Run], extra: String = "") -> String {
        rs.filter { !$0.text.isEmpty }.map { r in
            var p = extra
            if r.bold { p += "<w:b/>" }
            if r.italic { p += "<w:i/>" }
            if r.code { p += #"<w:rFonts w:ascii="Consolas" w:hAnsi="Consolas" w:cs="Consolas"/><w:shd w:val="clear" w:color="auto" w:fill="EEEEEE"/>"# }
            return "<w:r>\(p.isEmpty ? "" : "<w:rPr>\(p)</w:rPr>")<w:t xml:space=\"preserve\">\(xmlEscape(r.text))</w:t></w:r>"
        }.joined()
    }

    static func bodyXml(_ blocks: [Markdown.Block]) -> (String, String) {
        var b = ""
        var nums: [Int] = []          // numIds für nummerierte Listen (je Liste neu starten)
        var lastWasNumbered = false
        for block in blocks {
            var isNumbered = false
            switch block {
            case .heading(let n, let rs):
                b += "<w:p><w:pPr><w:pStyle w:val=\"Heading\(n)\"/></w:pPr>\(runs(rs))</w:p>"
            case .paragraph(let rs):
                b += "<w:p>\(runs(rs))</w:p>"
            case .bullet(let rs, let level):
                b += "<w:p><w:pPr><w:pStyle w:val=\"ListParagraph\"/><w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"1\"/></w:numPr></w:pPr>\(runs(rs))</w:p>"
            case .numbered(let rs, let number, let level):
                isNumbered = true
                if nums.isEmpty || !lastWasNumbered || (number == 1 && level == 0) { nums.append(nums.count + 2) }
                b += "<w:p><w:pPr><w:pStyle w:val=\"ListParagraph\"/><w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"\(nums.last!)\"/></w:numPr></w:pPr>\(runs(rs))</w:p>"
            case .table(let rows):
                b += table(rows)
            case .rule:
                b += #"<w:p><w:pPr><w:pBdr><w:bottom w:val="single" w:sz="6" w:space="1" w:color="999999"/></w:pBdr></w:pPr></w:p>"#
            case .pageBreak:
                b += #"<w:p><w:r><w:br w:type="page"/></w:r></w:p>"#
            }
            lastWasNumbered = isNumbered
        }
        return (b, numbering(numberedLists: nums.count))
    }

    static func table(_ rows: [[String]]) -> String {
        let cols = rows.map(\.count).max() ?? 1
        var t = #"<w:tbl><w:tblPr><w:tblStyle w:val="TableGrid"/><w:tblW w:w="5000" w:type="pct"/><w:tblBorders>"#
        for side in ["top", "left", "bottom", "right", "insideH", "insideV"] {
            t += #"<w:\#(side) w:val="single" w:sz="4" w:space="0" w:color="888888"/>"#
        }
        t += "</w:tblBorders><w:tblLayout w:type=\"autofit\"/><w:tblCellMar><w:left w:w=\"100\" w:type=\"dxa\"/><w:right w:w=\"100\" w:type=\"dxa\"/></w:tblCellMar></w:tblPr><w:tblGrid>"
        t += String(repeating: "<w:gridCol w:w=\"\(9600 / max(cols, 1))\"/>", count: cols) + "</w:tblGrid>"
        for (ri, row) in rows.enumerated() {
            t += "<w:tr>" + (ri == 0 ? "<w:trPr><w:tblHeader/></w:trPr>" : "")
            for ci in 0..<cols {
                let text = ci < row.count ? row[ci] : ""
                var rs = Markdown.inline(text)
                if ri == 0 { rs = rs.map { var r = $0; r.bold = true; return r } }
                let shade = ri == 0 ? #"<w:shd w:val="clear" w:color="auto" w:fill="E6E1FA"/>"# : ""
                t += "<w:tc><w:tcPr><w:tcW w:w=\"\(9600 / max(cols, 1))\" w:type=\"dxa\"/>\(shade)</w:tcPr><w:p>\(runs(rs))</w:p></w:tc>"
            }
            t += "</w:tr>"
        }
        return t + "</w:tbl><w:p/>"
    }

    static func numbering(numberedLists: Int) -> String {
        func lvls(bullet: Bool) -> String {
            (0..<4).map { i in
                let fmt = bullet ? "bullet" : (i == 0 ? "decimal" : (i == 1 ? "lowerLetter" : "lowerRoman"))
                let text = bullet ? (i % 2 == 0 ? "•" : "–") : "%\(i + 1)."
                return "<w:lvl w:ilvl=\"\(i)\"><w:start w:val=\"1\"/><w:numFmt w:val=\"\(fmt)\"/><w:lvlText w:val=\"\(text)\"/><w:lvlJc w:val=\"left\"/><w:pPr><w:ind w:left=\"\(720 + i * 360)\" w:hanging=\"360\"/></w:pPr></w:lvl>"
            }.joined()
        }
        var x = xmlHead + #"<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">"#
        x += "<w:abstractNum w:abstractNumId=\"0\"><w:multiLevelType w:val=\"hybridMultilevel\"/>\(lvls(bullet: true))</w:abstractNum>"
        for i in 0..<max(numberedLists, 1) {
            x += "<w:abstractNum w:abstractNumId=\"\(i + 1)\"><w:multiLevelType w:val=\"hybridMultilevel\"/>\(lvls(bullet: false))</w:abstractNum>"
        }
        x += "<w:num w:numId=\"1\"><w:abstractNumId w:val=\"0\"/></w:num>"
        for i in 0..<max(numberedLists, 1) {
            x += "<w:num w:numId=\"\(i + 2)\"><w:abstractNumId w:val=\"\(i + 1)\"/></w:num>"
        }
        return x + "</w:numbering>"
    }

    static let styles: String = xmlHead + """
    <w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="Calibri" w:cs="Calibri"/><w:sz w:val="22"/><w:szCs w:val="22"/><w:lang w:val="de-DE"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="264" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style><w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="320" w:after="120"/><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:b/><w:color w:val="4B2FA8"/><w:sz w:val="36"/><w:szCs w:val="36"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="240" w:after="80"/><w:outlineLvl w:val="1"/></w:pPr><w:rPr><w:b/><w:color w:val="4B2FA8"/><w:sz w:val="28"/><w:szCs w:val="28"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="Heading3"><w:name w:val="heading 3"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="200" w:after="60"/><w:outlineLvl w:val="2"/></w:pPr><w:rPr><w:b/><w:color w:val="333333"/><w:sz w:val="24"/><w:szCs w:val="24"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="ListParagraph"><w:name w:val="List Paragraph"/><w:basedOn w:val="Normal"/><w:qFormat/><w:pPr><w:spacing w:after="60"/><w:contextualSpacing/></w:pPr></w:style><w:style w:type="table" w:default="1" w:styleId="TableNormal"><w:name w:val="Normal Table"/><w:tblPr><w:tblInd w:w="0" w:type="dxa"/><w:tblCellMar><w:top w:w="0" w:type="dxa"/><w:left w:w="108" w:type="dxa"/><w:bottom w:w="0" w:type="dxa"/><w:right w:w="108" w:type="dxa"/></w:tblCellMar></w:tblPr></w:style><w:style w:type="table" w:styleId="TableGrid"><w:name w:val="Table Grid"/><w:basedOn w:val="TableNormal"/><w:pPr><w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr></w:style></w:styles>
    """
}
