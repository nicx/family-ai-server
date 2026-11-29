import Foundation

// MARK: - XLSX

enum XlsxWriter {
    struct Sheet { var name: String; var rows: [[String]] }

    static func build(title: String, blocks: [Markdown.Block], raw: String) -> Data {
        var sheets: [Sheet] = []
        var pendingName: String?
        var loose: [[String]] = []
        for b in blocks {
            switch b {
            case .heading(_, let rs): pendingName = Markdown.plain(rs)
            case .table(let t):
                sheets.append(Sheet(name: pendingName ?? "Tabelle \(sheets.count + 1)", rows: t)); pendingName = nil
            case .paragraph(let rs): loose.append([Markdown.plain(rs)])
            case .bullet(let rs, _): loose.append([Markdown.plain(rs)])
            case .numbered(let rs, _, _): loose.append([Markdown.plain(rs)])
            default: break
            }
        }
        if sheets.isEmpty { sheets = [Sheet(name: title.isEmpty ? "Tabelle1" : title, rows: loose.isEmpty ? [[raw]] : loose)] }
        var used = Set<String>()
        sheets = sheets.map { s in
            var base = s.name.unicodeScalars.filter { !"[]:*?/\\".unicodeScalars.contains($0) }.map(String.init).joined()
            base = String(base.trimmingCharacters(in: CharacterSet(charactersIn: "' ")).prefix(28))
            if base.isEmpty { base = "Tabelle" }
            var n = base, i = 2
            while used.contains(n.lowercased()) { n = "\(base) \(i)"; i += 1 }
            used.insert(n.lowercased())
            return Sheet(name: n, rows: Array(s.rows.prefix(5000)))
        }

        var zip = ZipWriter()
        var ct = #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>"#
        for i in 1...sheets.count {
            ct += #"<Override PartName="/xl/worksheets/sheet\#(i).xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>"#
        }
        zip.add("[Content_Types].xml", xmlHead + ct + "</Types>")
        zip.add("_rels/.rels", xmlHead + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>"#)
        var wb = xmlHead + #"<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>"#
        var rels = xmlHead + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"#
        for (i, s) in sheets.enumerated() {
            wb += #"<sheet name="\#(xmlEscape(s.name))" sheetId="\#(i + 1)" r:id="rId\#(i + 1)"/>"#
            rels += #"<Relationship Id="rId\#(i + 1)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet\#(i + 1).xml"/>"#
        }
        wb += #"</sheets><calcPr calcId="191029" fullCalcOnLoad="1"/></workbook>"#
        rels += #"<Relationship Id="rId\#(sheets.count + 1)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>"#
        zip.add("xl/workbook.xml", wb)
        zip.add("xl/_rels/workbook.xml.rels", rels)
        zip.add("xl/styles.xml", styles)
        for (i, s) in sheets.enumerated() { zip.add("xl/worksheets/sheet\(i + 1).xml", sheetXml(s)) }
        return zip.finish()
    }

    static func col(_ i: Int) -> String {
        var n = i + 1, s = ""
        while n > 0 { let r = (n - 1) % 26; s = String(UnicodeScalar(UInt8(65 + r))) + s; n = (n - 1) / 26 }
        return s
    }

    /// "3,5", "-2", "1.250,75" → Zahl; sonst nil.
    static func number(_ t: String) -> Double? {
        let s = t.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, s.count <= 18, s.first!.isNumber || s.first == "-" else { return nil }
        guard s.allSatisfy({ $0.isNumber || ",.-".contains($0) }) else { return nil }
        if s.contains(","), s.contains(".") {
            return Double(s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "."))
        }
        if s.contains(",") { return s.filter { $0 == "," }.count == 1 ? Double(s.replacingOccurrences(of: ",", with: ".")) : nil }
        if s.first == "0", s.count > 1, s.dropFirst().first?.isNumber == true { return nil }   // Postleitzahl, Telefonnummer
        return Double(s)
    }

    static func sheetXml(_ s: Sheet) -> String {
        let cols = max(s.rows.map(\.count).max() ?? 1, 1)
        var widths = [Int](repeating: 8, count: cols)
        for r in s.rows { for (i, c) in r.enumerated() { widths[i] = max(widths[i], min(c.count + 2, 60)) } }
        var x = xmlHead + #"<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetViews><sheetView workbookViewId="0">"#
        x += #"<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><sheetFormatPr defaultRowHeight="15"/><cols>"#
        for (i, w) in widths.enumerated() { x += #"<col min="\#(i + 1)" max="\#(i + 1)" width="\#(w)" customWidth="1"/>"# }
        x += "</cols><sheetData>"
        for (ri, row) in s.rows.enumerated() {
            x += #"<row r="\#(ri + 1)">"#
            for (ci, raw) in row.enumerated() {
                let text = raw.hasPrefix("=") ? raw : Markdown.plain(Markdown.inline(raw))
                let ref = "\(col(ci))\(ri + 1)"
                let style = ri == 0 ? #" s="1""# : ""
                if text.isEmpty { continue }
                if ri > 0, text.hasPrefix("=") {
                    x += #"<c r="\#(ref)"\#(style)><f>\#(xmlEscape(String(text.dropFirst())))</f></c>"#
                } else if ri > 0, let n = number(text) {
                    x += #"<c r="\#(ref)"\#(style)><v>\#(n)</v></c>"#
                } else {
                    x += #"<c r="\#(ref)"\#(style) t="inlineStr"><is><t xml:space="preserve">\#(xmlEscape(text))</t></is></c>"#
                }
            }
            x += "</row>"
        }
        return x + "</sheetData></worksheet>"
    }

    static let styles = xmlHead + #"""
    <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FFE6E1FA"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>
    """#
}

// MARK: - PDF

enum PdfWriter {
    // Breiten der Standardschrift Helvetica (Zeichen 32…126, Einheiten pro 1000)
    static let wRegular: [Int] = [278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278,
                                  556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584, 584, 556,
                                  1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778,
                                  667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556,
                                  333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556,
                                  556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584]
    static let wBold: [Int] = [278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278, 278,
                               556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 333, 333, 584, 584, 584, 611,
                               975, 722, 722, 722, 722, 667, 611, 778, 722, 278, 556, 722, 611, 833, 722, 778,
                               667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 333, 278, 333, 584, 556,
                               333, 556, 611, 556, 611, 556, 333, 611, 611, 278, 278, 556, 278, 889, 611, 611,
                               611, 611, 389, 556, 333, 611, 556, 778, 556, 556, 500, 389, 280, 389, 584]

    /// Unicode → WinAnsi-Byte (Standard-PDF-Schriften). Unbekanntes wird zu „?“.
    static func winAnsi(_ ch: Character) -> UInt8 {
        guard let u = ch.unicodeScalars.first else { return 63 }
        let v = u.value
        if v >= 32 && v <= 126 { return UInt8(v) }
        if v >= 160 && v <= 255 { return UInt8(v) }
        switch v {
        case 0x20AC: return 0x80
        case 0x201A: return 0x82
        case 0x201E: return 0x84
        case 0x2026: return 0x85
        case 0x2018: return 0x91
        case 0x2019: return 0x92
        case 0x201C: return 0x93
        case 0x201D: return 0x94
        case 0x2022, 0x25CF: return 0x95
        case 0x2013: return 0x96
        case 0x2014: return 0x97
        case 0x2122: return 0x99
        case 0x2192, 0x2248, 0x2264, 0x2265: return 0x3D   // grob: → ≈ ≤ ≥ werden zu „=“ (kein Glyph in WinAnsi)
        case 9, 10, 13: return 32
        default: return 63
        }
    }

    static func baseWidth(_ ch: Character, bold: Bool, mono: Bool) -> Double {
        if mono { return 600 }
        let b = winAnsi(ch)
        if b >= 32 && b <= 126 { return Double((bold ? wBold : wRegular)[Int(b) - 32]) }
        // Akzentbuchstaben wie ihr Grundbuchstabe
        switch ch {
        case "ä", "à", "á", "â", "ã", "å": return Double(bold ? 556 : 556)
        case "ö", "ò", "ó", "ô", "õ", "ü", "ù", "ú", "û", "ß": return bold ? 611 : 556
        case "é", "è", "ê", "ë": return 556
        case "Ä", "À", "Á", "Â", "Ã", "Å": return 667 + (bold ? 55 : 0)
        case "Ö", "Ü", "Ó", "Ò", "Ô", "Ú", "Ù": return 722 + (bold ? 56 : 0)
        case "•": return 350
        case "–": return 556
        case "—": return 1000
        case "€": return 556
        default: return 556
        }
    }

    struct Word { var text: String; var bold: Bool; var italic: Bool; var mono: Bool; var width: Double }

    static func words(_ runs: [Markdown.Run], boldAll: Bool = false) -> [Word] {
        var out: [Word] = []
        for r in runs {
            var cur = ""
            func push(_ s: String, space: Bool) {
                let w = s.reduce(0.0) { $0 + baseWidth($1, bold: r.bold || boldAll, mono: r.code) }
                out.append(Word(text: s, bold: r.bold || boldAll, italic: r.italic, mono: r.code, width: w))
                _ = space
            }
            for ch in r.text {
                if ch == " " {
                    if !cur.isEmpty { push(cur, space: true); cur = "" }
                    out.append(Word(text: " ", bold: r.bold || boldAll, italic: r.italic, mono: r.code, width: baseWidth(" ", bold: r.bold || boldAll, mono: r.code)))
                } else { cur.append(ch) }
            }
            if !cur.isEmpty { push(cur, space: false) }
        }
        return out
    }

    /// Bricht Wörter auf Zeilen der Breite `maxW` (in Punkt bei Schriftgröße `size`).
    static func wrap(_ ws: [Word], size: Double, maxW: Double) -> [[Word]] {
        var lines: [[Word]] = [[]]
        var x = 0.0
        for w in ws {
            let wid = w.width * size / 1000
            if w.text == " " {
                if x > 0 { lines[lines.count - 1].append(w); x += wid }
                continue
            }
            if x + wid > maxW, x > 0 {
                while let l = lines[lines.count - 1].last, l.text == " " { lines[lines.count - 1].removeLast() }
                lines.append([]); x = 0
            }
            if wid > maxW {
                // sehr langes Wort: zeichenweise umbrechen
                var piece = "", pw = 0.0
                for ch in w.text {
                    let cw = baseWidth(ch, bold: w.bold, mono: w.mono) * size / 1000
                    if pw + cw > maxW, !piece.isEmpty {
                        lines[lines.count - 1].append(Word(text: piece, bold: w.bold, italic: w.italic, mono: w.mono, width: pw * 1000 / size))
                        lines.append([]); piece = ""; pw = 0
                    }
                    piece.append(ch); pw += cw
                }
                if !piece.isEmpty { lines[lines.count - 1].append(Word(text: piece, bold: w.bold, italic: w.italic, mono: w.mono, width: pw * 1000 / size)); x = pw }
                continue
            }
            lines[lines.count - 1].append(w); x += wid
        }
        return lines.filter { !$0.isEmpty }
    }

    static func fontName(_ w: Word) -> String {
        if w.mono { return "F5" }
        return w.bold ? (w.italic ? "F4" : "F2") : (w.italic ? "F3" : "F1")
    }

    final class Page { var ops = ""; }

    static func build(title: String, blocks: [Markdown.Block]) -> Data {
        let pageW = 595.0, pageH = 842.0, mx = 56.0, top = 60.0, bottom = 60.0
        let contentW = pageW - 2 * mx
        var pages: [Page] = [Page()]
        var y = pageH - top
        var page: Page { pages[pages.count - 1] }

        func newPage() { pages.append(Page()); y = pageH - top }
        func ensure(_ h: Double) { if y - h < bottom { newPage() } }

        func esc(_ s: String) -> String {
            var o = ""
            for ch in s {
                let b = winAnsi(ch)
                switch b {
                case 40: o += "\\("
                case 41: o += "\\)"
                case 92: o += "\\\\"
                case 32...126: o += String(UnicodeScalar(b))
                default: o += "\\" + String(b, radix: 8).leftPad(3)
                }
            }
            return o
        }

        func drawLine(_ words: [Word], x: Double, baseline: Double, size: Double, color: (Double, Double, Double) = (0, 0, 0), into pg: Page) {
            var cx = x
            pg.ops += "BT \(color.0) \(color.1) \(color.2) rg\n"
            var lastFont = ""
            for w in words {
                let f = fontName(w)
                if f != lastFont { pg.ops += "/\(f) \(size) Tf\n"; lastFont = f }
                pg.ops += "1 0 0 1 \(fmt(cx)) \(fmt(baseline)) Tm (\(esc(w.text))) Tj\n"
                cx += w.width * size / 1000
            }
            pg.ops += "ET\n"
        }

        func paragraph(_ runs: [Markdown.Run], size: Double, indent: Double = 0, bullet: String? = nil, boldAll: Bool = false,
                       color: (Double, Double, Double) = (0, 0, 0), spaceAfter: Double = 5) {
            let lead = size * 1.32
            let lines = wrap(words(runs, boldAll: boldAll), size: size, maxW: contentW - indent)
            for (i, l) in lines.enumerated() {
                ensure(lead)
                y -= lead
                if i == 0, let b = bullet {
                    drawLine([Word(text: b, bold: false, italic: false, mono: false, width: 600)], x: mx + indent - 14, baseline: y, size: size, color: color, into: page)
                }
                drawLine(l, x: mx + indent, baseline: y, size: size, color: color, into: page)
            }
            y -= spaceAfter
        }

        func table(_ rows: [[String]]) {
            let cols = max(rows.map(\.count).max() ?? 1, 1)
            let pad = 4.0, size = 9.5
            y -= 6
            // Spaltenbreiten nach Textlänge, mindestens 12 %
            var weights = [Double](repeating: 1, count: cols)
            for r in rows { for (i, c) in r.enumerated() { weights[i] = max(weights[i], Double(min(c.count, 40))) } }
            let total = weights.reduce(0, +)
            var widths = weights.map { max($0 / total, 0.12) }
            let s = widths.reduce(0, +); widths = widths.map { $0 / s * contentW }
            for (ri, row) in rows.enumerated() {
                var cellLines: [[[Word]]] = []
                var maxLines = 1
                for ci in 0..<cols {
                    let t = ci < row.count ? row[ci] : ""
                    let l = wrap(words(Markdown.inline(t), boldAll: ri == 0), size: size, maxW: widths[ci] - 2 * pad)
                    cellLines.append(l); maxLines = max(maxLines, l.count)
                }
                let lead = size * 1.3
                let h = Double(maxLines) * lead + 2 * pad
                ensure(h)
                let top = y
                var x = mx
                for ci in 0..<cols {
                    if ri == 0 { page.ops += "0.90 0.88 0.98 rg \(fmt(x)) \(fmt(top - h)) \(fmt(widths[ci])) \(fmt(h)) re f\n" }
                    page.ops += "0.55 G 0.5 w \(fmt(x)) \(fmt(top - h)) \(fmt(widths[ci])) \(fmt(h)) re S\n"
                    for (li, l) in cellLines[ci].enumerated() {
                        drawLine(l, x: x + pad, baseline: top - pad - lead * Double(li + 1) + (lead - size) * 0.55, size: size, into: page)
                    }
                    x += widths[ci]
                }
                y -= h
            }
            y -= 8
        }

        for b in blocks {
            switch b {
            case .heading(let n, let rs):
                let size = n == 1 ? 20.0 : (n == 2 ? 15.0 : 12.5)
                ensure(size * 2.6)
                y -= n == 1 ? 8 : 5
                paragraph(rs, size: size, boldAll: true, color: n == 3 ? (0.2, 0.2, 0.2) : (0.29, 0.18, 0.66), spaceAfter: 4)
            case .paragraph(let rs):
                paragraph(rs, size: 11)
            case .bullet(let rs, let level):
                paragraph(rs, size: 11, indent: 18 + Double(level) * 16, bullet: "•", spaceAfter: 2.5)
            case .numbered(let rs, let number, let level):
                paragraph(rs, size: 11, indent: 20 + Double(level) * 16, bullet: "\(number).", spaceAfter: 2.5)
            case .table(let rows):
                table(rows)
            case .rule:
                ensure(10); y -= 4
                page.ops += "0.6 G 0.7 w \(fmt(mx)) \(fmt(y)) m \(fmt(mx + contentW)) \(fmt(y)) l S\n"
                y -= 8
            case .pageBreak:
                newPage()
            }
        }

        // Objekte schreiben
        var objs: [Data] = []     // Index = Objektnummer - 1
        func add(_ s: String) -> Int { objs.append(Data(s.utf8)); return objs.count }
        _ = add("")  // 1 Katalog (später)
        _ = add("")  // 2 Seitenbaum (später)
        let fonts = ["F1": "Helvetica", "F2": "Helvetica-Bold", "F3": "Helvetica-Oblique", "F4": "Helvetica-BoldOblique", "F5": "Courier"]
        var fontIds: [String: Int] = [:]
        for k in fonts.keys.sorted() {
            fontIds[k] = add("<< /Type /Font /Subtype /Type1 /BaseFont /\(fonts[k]!) /Encoding /WinAnsiEncoding >>")
        }
        let fontRes = fonts.keys.sorted().map { "/\($0) \(fontIds[$0]!) 0 R" }.joined(separator: " ")
        var pageIds: [Int] = []
        for (i, pg) in pages.enumerated() {
            let footer = "BT 0.5 0.5 0.5 rg /F1 8 Tf 1 0 0 1 \(fmt(pageW / 2 - 18)) 30 Tm (Seite \(i + 1) von \(pages.count)) Tj ET\n"
            let content = pg.ops + footer
            let cid = add("<< /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream")
            let pid = add("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 \(Int(pageW)) \(Int(pageH))] /Resources << /Font << \(fontRes) >> >> /Contents \(cid) 0 R >>")
            pageIds.append(pid)
        }
        let info = add("<< /Title (\(esc(title))) /Producer (Family AI Server) >>")
        objs[0] = Data("<< /Type /Catalog /Pages 2 0 R >>".utf8)
        objs[1] = Data("<< /Type /Pages /Kids [\(pageIds.map { "\($0) 0 R" }.joined(separator: " "))] /Count \(pageIds.count) >>".utf8)

        var out = Data("%PDF-1.4\n%\u{00E2}\u{00E3}\u{00CF}\u{00D3}\n".utf8)
        var offsets: [Int] = []
        for (i, o) in objs.enumerated() {
            offsets.append(out.count)
            out.append(Data("\(i + 1) 0 obj\n".utf8)); out.append(o); out.append(Data("\nendobj\n".utf8))
        }
        let xref = out.count
        var x = "xref\n0 \(objs.count + 1)\n0000000000 65535 f \n"
        for o in offsets { x += String(format: "%010d 00000 n \n", o) }
        x += "trailer\n<< /Size \(objs.count + 1) /Root 1 0 R /Info \(info) 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        out.append(Data(x.utf8))
        return out
    }

    static func fmt(_ d: Double) -> String { String(format: "%.2f", d) }
}

extension String {
    func leftPad(_ n: Int) -> String { count >= n ? self : String(repeating: "0", count: n - count) + self }
}

// MARK: - PPTX

enum PptxWriter {
    struct Slide { var title: String; var blocks: [Markdown.Block] }

    static func build(title: String, blocks: [Markdown.Block]) -> Data {
        var slides: [Slide] = []
        for b in blocks {
            if case .heading(let n, let rs) = b, n <= 2 {
                slides.append(Slide(title: Markdown.plain(rs), blocks: []))
            } else {
                if slides.isEmpty { slides.append(Slide(title: title, blocks: [])) }
                if case .rule = b { continue }
                if case .pageBreak = b { slides.append(Slide(title: "", blocks: [])); continue }
                slides[slides.count - 1].blocks.append(b)
            }
        }
        if slides.isEmpty { slides = [Slide(title: title, blocks: [])] }

        var zip = ZipWriter()
        var ct = #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/><Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/><Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/><Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>"#
        for i in 1...slides.count { ct += #"<Override PartName="/ppt/slides/slide\#(i).xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>"# }
        zip.add("[Content_Types].xml", xmlHead + ct + "</Types>")
        zip.add("_rels/.rels", xmlHead + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/></Relationships>"#)

        var pres = xmlHead + #"<p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst><p:sldIdLst>"#
        var prels = xmlHead + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="slideMasters/slideMaster1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>"#
        for i in 1...slides.count {
            pres += #"<p:sldId id="\#(255 + i)" r:id="rId\#(i + 2)"/>"#
            prels += #"<Relationship Id="rId\#(i + 2)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide\#(i).xml"/>"#
        }
        pres += #"</p:sldIdLst><p:sldSz cx="12192000" cy="6858000"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>"#
        zip.add("ppt/presentation.xml", pres)
        zip.add("ppt/_rels/presentation.xml.rels", prels + "</Relationships>")
        zip.add("ppt/slideMasters/slideMaster1.xml", master)
        zip.add("ppt/slideMasters/_rels/slideMaster1.xml.rels", xmlHead + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/></Relationships>"#)
        zip.add("ppt/slideLayouts/slideLayout1.xml", layout)
        zip.add("ppt/slideLayouts/_rels/slideLayout1.xml.rels", xmlHead + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/></Relationships>"#)
        zip.add("ppt/theme/theme1.xml", theme)
        for (i, s) in slides.enumerated() {
            zip.add("ppt/slides/slide\(i + 1).xml", slideXml(s, first: i == 0))
            zip.add("ppt/slides/_rels/slide\(i + 1).xml.rels", xmlHead + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/></Relationships>"#)
        }
        return zip.finish()
    }

    static func paraXml(_ runs: [Markdown.Run], size: Int, bullet: String?, level: Int = 0, numbered: Bool = false, bold: Bool = false, color: String = "222222", center: Bool = false) -> String {
        var ppr = center ? #"<a:pPr algn="ctr">"# : #"<a:pPr"#
        if !center {
            if bullet != nil || numbered { ppr += #" marL="\#(285750 + level * 342900)" indent="-285750""# }
            ppr += ">"
        }
        ppr += #"<a:spcBef><a:spcPts val="600"/></a:spcBef>"#
        if numbered { ppr += #"<a:buFont typeface="+mj-lt"/><a:buAutoNum type="arabicPeriod"/>"# }
        else if let b = bullet { ppr += #"<a:buFont typeface="Arial"/><a:buChar char="\#(xmlEscape(b))"/>"# }
        else { ppr += "<a:buNone/>" }
        ppr += "</a:pPr>"
        let rs = runs.filter { !$0.text.isEmpty }.map { r in
            let b = (r.bold || bold) ? #" b="1""# : ""
            let i = r.italic ? #" i="1""# : ""
            let font = r.code ? #"<a:latin typeface="Consolas"/>"# : ""
            return #"<a:r><a:rPr lang="de-DE" sz="\#(size)"\#(b)\#(i) dirty="0"><a:solidFill><a:srgbClr val="\#(color)"/></a:solidFill>\#(font)</a:rPr><a:t>\#(xmlEscape(r.text))</a:t></a:r>"#
        }.joined()
        return "<a:p>\(ppr)\(rs.isEmpty ? #"<a:endParaRPr lang="de-DE" sz="\#(size)"/>"# : rs)</a:p>"
    }

    static func textBox(id: Int, name: String, x: Int, y: Int, w: Int, h: Int, paras: String, anchor: String = "t") -> String {
        #"<p:sp><p:nvSpPr><p:cNvPr id="\#(id)" name="\#(name)"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="\#(x)" y="\#(y)"/><a:ext cx="\#(w)" cy="\#(h)"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr><p:txBody><a:bodyPr wrap="square" lIns="91440" tIns="45720" rIns="91440" bIns="45720" rtlCol="0" anchor="\#(anchor)"><a:normAutofit/></a:bodyPr><a:lstStyle/>\#(paras)</p:txBody></p:sp>"#
    }

    static func rect(id: Int, x: Int, y: Int, w: Int, h: Int, color: String) -> String {
        #"<p:sp><p:nvSpPr><p:cNvPr id="\#(id)" name="Akzent \#(id)"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="\#(x)" y="\#(y)"/><a:ext cx="\#(w)" cy="\#(h)"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:solidFill><a:srgbClr val="\#(color)"/></a:solidFill><a:ln><a:noFill/></a:ln></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:endParaRPr lang="de-DE"/></a:p></p:txBody></p:sp>"#
    }

    static func tableFrame(id: Int, rows: [[String]], x: Int, y: Int, w: Int) -> String {
        let cols = max(rows.map(\.count).max() ?? 1, 1)
        let cw = w / cols
        let size = rows.count > 8 || cols > 5 ? 1200 : 1600
        var t = #"<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="\#(id)" name="Tabelle"/><p:cNvGraphicFramePr><a:graphicFrameLocks noGrp="1"/></p:cNvGraphicFramePr><p:nvPr/></p:nvGraphicFramePr><p:xfrm><a:off x="\#(x)" y="\#(y)"/><a:ext cx="\#(cw * cols)" cy="\#(rows.count * 400000)"/></p:xfrm><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table"><a:tbl><a:tblPr firstRow="1"/><a:tblGrid>"#
        t += String(repeating: #"<a:gridCol w="\#(cw)"/>"#, count: cols) + "</a:tblGrid>"
        for (ri, row) in rows.enumerated() {
            t += #"<a:tr h="400000">"#
            for ci in 0..<cols {
                let text = ci < row.count ? row[ci] : ""
                let fill = ri == 0 ? "E6E1FA" : (ri % 2 == 0 ? "F4F2FB" : "FFFFFF")
                let line = #"<a:lnL w="6350"><a:solidFill><a:srgbClr val="BBBBBB"/></a:solidFill></a:lnL><a:lnR w="6350"><a:solidFill><a:srgbClr val="BBBBBB"/></a:solidFill></a:lnR><a:lnT w="6350"><a:solidFill><a:srgbClr val="BBBBBB"/></a:solidFill></a:lnT><a:lnB w="6350"><a:solidFill><a:srgbClr val="BBBBBB"/></a:solidFill></a:lnB>"#
                t += "<a:tc><a:txBody><a:bodyPr/><a:lstStyle/>\(paraXml(Markdown.inline(text), size: size, bullet: nil, bold: ri == 0))</a:txBody><a:tcPr>\(line)<a:solidFill><a:srgbClr val=\"\(fill)\"/></a:solidFill></a:tcPr></a:tc>"
            }
            t += "</a:tr>"
        }
        return t + "</a:tbl></a:graphicData></a:graphic></p:graphicFrame>"
    }

    static func slideXml(_ s: Slide, first: Bool) -> String {
        var shapes = ""
        var id = 2
        let L = 609600, W = 10972800
        let bodyBlocks = s.blocks
        let titleSlide = first && bodyBlocks.allSatisfy { if case .paragraph = $0 { return true }; return false } && bodyBlocks.count <= 2
        if titleSlide {
            shapes += rect(id: id, x: 0, y: 0, w: 12192000, h: 6858000, color: "4B2FA8"); id += 1
            shapes += textBox(id: id, name: "Titel", x: L, y: 2000000, w: W, h: 1500000,
                              paras: paraXml(Markdown.inline(s.title), size: 4800, bullet: nil, bold: true, color: "FFFFFF", center: true), anchor: "b"); id += 1
            let sub = bodyBlocks.compactMap { b -> String? in if case .paragraph(let r) = b { return paraXml(r, size: 2400, bullet: nil, color: "E6E1FA", center: true) }; return nil }.joined()
            if !sub.isEmpty { shapes += textBox(id: id, name: "Untertitel", x: L, y: 3700000, w: W, h: 1400000, paras: sub); id += 1 }
        } else {
            shapes += rect(id: id, x: 0, y: 0, w: 12192000, h: 1100000, color: "4B2FA8"); id += 1
            shapes += textBox(id: id, name: "Titel", x: L, y: 150000, w: W, h: 800000,
                              paras: paraXml(Markdown.inline(s.title), size: 3200, bullet: nil, bold: true, color: "FFFFFF"), anchor: "ctr"); id += 1
            let chars = bodyBlocks.reduce(0) { n, b in
                switch b {
                case .paragraph(let r), .bullet(let r, _), .numbered(let r, _, _): return n + Markdown.plain(r).count
                case .table(let t): return n + t.joined().joined().count / 2
                default: return n
                }
            }
            let size = chars > 900 ? 1400 : (chars > 600 ? 1600 : (chars > 350 ? 2000 : 2400))
            var paras = ""
            var tables: [[[String]]] = []
            for b in bodyBlocks {
                switch b {
                case .paragraph(let r): paras += paraXml(r, size: size, bullet: nil)
                case .bullet(let r, let lvl): paras += paraXml(r, size: size - (lvl > 0 ? 200 : 0), bullet: lvl == 0 ? "•" : "–", level: lvl)
                case .numbered(let r, _, let lvl): paras += paraXml(r, size: size, bullet: nil, level: lvl, numbered: true)
                case .heading(_, let r): paras += paraXml(r, size: size + 200, bullet: nil, bold: true, color: "4B2FA8")
                case .table(let t): tables.append(t)
                default: break
                }
            }
            var yPos = 1400000
            if !paras.isEmpty {
                let h = tables.isEmpty ? 5000000 : 2400000
                shapes += textBox(id: id, name: "Inhalt", x: L, y: yPos, w: W, h: h, paras: paras); id += 1
                yPos += h + 100000
            }
            for t in tables { shapes += tableFrame(id: id, rows: t, x: L, y: yPos, w: W); id += 1; yPos += t.count * 400000 + 150000 }
        }
        return xmlHead + #"<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>"# + shapes + #"</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>"#
    }

    static let master = xmlHead + #"<p:sldMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val="FFFFFF"/></a:solidFill><a:effectLst/></p:bgPr></p:bg><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr></p:spTree></p:cSld><p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/><p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst><p:txStyles><p:titleStyle><a:lvl1pPr><a:defRPr sz="3200"/></a:lvl1pPr></p:titleStyle><p:bodyStyle><a:lvl1pPr><a:defRPr sz="2400"/></a:lvl1pPr></p:bodyStyle><p:otherStyle><a:lvl1pPr><a:defRPr sz="1800"/></a:lvl1pPr></p:otherStyle></p:txStyles></p:sldMaster>"#

    static let layout = xmlHead + #"<p:sldLayout xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" type="blank" preserve="1"><p:cSld name="Leer"><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr></p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>"#

    static let theme = xmlHead + #"<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Family AI"><a:themeElements><a:clrScheme name="Family AI"><a:dk1><a:srgbClr val="222222"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1><a:dk2><a:srgbClr val="4B2FA8"/></a:dk2><a:lt2><a:srgbClr val="F4F2FB"/></a:lt2><a:accent1><a:srgbClr val="7C5CFF"/></a:accent1><a:accent2><a:srgbClr val="4B2FA8"/></a:accent2><a:accent3><a:srgbClr val="2E9E6B"/></a:accent3><a:accent4><a:srgbClr val="E0A100"/></a:accent4><a:accent5><a:srgbClr val="D9534F"/></a:accent5><a:accent6><a:srgbClr val="3A86C8"/></a:accent6><a:hlink><a:srgbClr val="4B2FA8"/></a:hlink><a:folHlink><a:srgbClr val="7C5CFF"/></a:folHlink></a:clrScheme><a:fontScheme name="Family AI"><a:majorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont><a:minorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme><a:fmtScheme name="Family AI"><a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst><a:lnStyleLst><a:ln w="6350"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="12700"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="19050"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst><a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst><a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>"#
}
