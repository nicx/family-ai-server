import Foundation

// MARK: - HTML

enum HtmlWriter {
    static func runs(_ rs: [Markdown.Run]) -> String {
        rs.map { r in
            var t = xmlEscape(r.text)
            if r.code { t = "<code>\(t)</code>" }
            if r.bold { t = "<strong>\(t)</strong>" }
            if r.italic { t = "<em>\(t)</em>" }
            return t
        }.joined()
    }

    static func build(title: String, blocks: [Markdown.Block]) -> String {
        var body = ""
        var i = 0
        while i < blocks.count {
            switch blocks[i] {
            case .heading(let n, let rs): body += "<h\(n)>\(runs(rs))</h\(n)>\n"
            case .paragraph(let rs): body += "<p>\(runs(rs))</p>\n"
            case .bullet, .numbered:
                // aufeinanderfolgende Listenpunkte gleicher Art zu einer Liste zusammenfassen
                var isNum = false
                if case .numbered = blocks[i] { isNum = true }
                let tag = isNum ? "ol" : "ul"
                body += "<\(tag)>\n"
                var j = i
                while j < blocks.count {
                    if case .bullet(let rs, let lvl) = blocks[j], !isNum {
                        body += "<li style=\"margin-left:\(Double(lvl) * 1.5)em\">\(runs(rs))</li>\n"
                    } else if case .numbered(let rs, _, let lvl) = blocks[j], isNum {
                        body += "<li style=\"margin-left:\(Double(lvl) * 1.5)em\">\(runs(rs))</li>\n"
                    } else { break }
                    j += 1
                }
                body += "</\(tag)>\n"
                i = j - 1
            case .table(let rows):
                body += "<table>\n"
                for (ri, row) in rows.enumerated() {
                    body += "<tr>" + row.map { c in
                        let cell = runs(Markdown.inline(c))
                        return ri == 0 ? "<th>\(cell)</th>" : "<td>\(cell)</td>"
                    }.joined() + "</tr>\n"
                }
                body += "</table>\n"
            case .rule: body += "<hr>\n"
            case .pageBreak: body += "<div style=\"page-break-after:always\"></div>\n"
            }
            i += 1
        }
        return """
        <!DOCTYPE html>
        <html lang="de"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(xmlEscape(title))</title>
        <style>
        body{font-family:-apple-system,"Segoe UI",Calibri,Arial,sans-serif;line-height:1.5;max-width:46rem;margin:2rem auto;padding:0 1rem;color:#222}
        h1,h2{color:#4b2fa8}h3{color:#333}
        table{border-collapse:collapse;margin:1rem 0}th,td{border:1px solid #bbb;padding:.35rem .7rem;text-align:left}th{background:#e6e1fa}
        code{background:#eee;padding:.1rem .3rem;border-radius:3px;font-family:Consolas,monospace}
        </style></head><body>
        \(body)</body></html>
        """
    }
}

// MARK: - ICS (Kalender)

enum IcsWriter {
    struct Stamp { var y: Int, m: Int, d: Int, hh: Int?, mm: Int? }

    static func parseDate(_ raw: String) -> Stamp? {
        let s = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "T", with: " ")
        let parts = s.split(separator: " ", maxSplits: 1).map(String.init)
        guard let datePart = parts.first else { return nil }
        var y = 0, m = 0, d = 0
        if datePart.contains("-") {
            let c = datePart.split(separator: "-").compactMap { Int($0) }
            guard c.count == 3 else { return nil }
            (y, m, d) = (c[0], c[1], c[2])
        } else if datePart.contains(".") {
            let c = datePart.split(separator: ".").compactMap { Int($0) }
            guard c.count >= 2 else { return nil }
            d = c[0]; m = c[1]; y = c.count > 2 ? (c[2] < 100 ? 2000 + c[2] : c[2]) : Calendar(identifier: .gregorian).component(.year, from: Date())
        } else { return nil }
        guard (1...12).contains(m), (1...31).contains(d), y > 1900 else { return nil }
        var st = Stamp(y: y, m: m, d: d, hh: nil, mm: nil)
        if parts.count > 1 {
            let t = parts[1].replacingOccurrences(of: "Uhr", with: "").trimmingCharacters(in: .whitespaces)
            let c = t.split(whereSeparator: { ":.".contains($0) }).compactMap { Int($0) }
            if c.count >= 1, (0...23).contains(c[0]) { st.hh = c[0]; st.mm = c.count > 1 ? c[1] : 0 }
        }
        return st
    }

    static func addDays(_ s: Stamp, _ n: Int) -> Stamp {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let date = cal.date(from: DateComponents(year: s.y, month: s.m, day: s.d))!
        let r = cal.date(byAdding: .day, value: n, to: date)!
        let c = cal.dateComponents([.year, .month, .day], from: r)
        return Stamp(y: c.year!, m: c.month!, d: c.day!, hh: s.hh, mm: s.mm)
    }

    static func addMinutes(_ s: Stamp, _ n: Int) -> Stamp {
        let total = (s.hh ?? 0) * 60 + (s.mm ?? 0) + n
        let days = Int((Double(total) / 1440).rounded(.down))
        let rest = total - days * 1440
        var r = addDays(s, days)
        r.hh = rest / 60; r.mm = rest % 60
        return r
    }

    static func fmt(_ s: Stamp, allDay: Bool) -> String {
        let d = String(format: "%04d%02d%02d", s.y, s.m, s.d)
        return allDay ? d : d + String(format: "T%02d%02d00", s.hh ?? 0, s.mm ?? 0)
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\n", with: "\\n")
    }

    /// Zeilen auf höchstens 75 Byte falten (RFC 5545).
    static func fold(_ line: String) -> String {
        var out = "", cur = 0
        for ch in line {
            let n = String(ch).utf8.count
            if cur + n > 74 { out += "\r\n "; cur = 1 }
            out.append(ch); cur += n
        }
        return out
    }

    static func build(title: String, blocks: [Markdown.Block]) -> String? {
        var rows: [[String]] = []
        for b in blocks { if case .table(let t) = b { rows = t; break } }
        guard rows.count >= 2 else { return nil }
        let head = rows[0].map { $0.lowercased() }
        func col(_ names: [String]) -> Int? { head.firstIndex { h in names.contains { h.contains($0) } } }
        let cTitle = col(["titel", "title", "betreff", "ereignis", "termin", "was"]) ?? 0
        let cStart = col(["beginn", "start", "von", "datum", "wann", "date"]) ?? 1
        let cEnd = col(["ende", "end", "bis"])
        let cPlace = col(["ort", "location", "wo "]) ?? col(["wo"])
        let cDesc = col(["beschreibung", "description", "notiz", "details"])
        let cRepeat = col(["wiederhol", "repeat", "rhythmus"])
        var cal = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Family AI Server//DE", "CALSCALE:GREGORIAN", "METHOD:PUBLISH"]
        if !title.isEmpty { cal.append("X-WR-CALNAME:\(esc(title))") }
        let nowStamp = { () -> String in
            let f = DateFormatter(); f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"; f.timeZone = TimeZone(identifier: "UTC"); f.locale = Locale(identifier: "en_US_POSIX")
            return f.string(from: Date())
        }()
        var count = 0
        for (i, row) in rows.dropFirst().enumerated() {
            func cell(_ c: Int?) -> String { guard let c, c < row.count else { return "" }; return Markdown.plain(Markdown.inline(row[c])) }
            let summary = cell(cTitle)
            guard !summary.isEmpty, let start = parseDate(cell(cStart)) else { continue }
            let allDay = start.hh == nil
            var end = parseDate(cell(cEnd))
            if allDay {
                // DTEND ist bei ganztägigen Terminen exklusiv
                let last = end ?? start
                end = addDays(last, 1)
            } else if let e = end, e.hh == nil {
                end = Stamp(y: e.y, m: e.m, d: e.d, hh: start.hh, mm: start.mm)      // nur Datum → gleiche Uhrzeit
            } else if let e = end, e.y == start.y, e.m == start.m, e.d == start.d, (e.hh ?? 0) * 60 + (e.mm ?? 0) <= (start.hh ?? 0) * 60 + (start.mm ?? 0) {
                end = addMinutes(start, 60)
            } else if end == nil {
                end = addMinutes(start, 60)
            }
            cal.append("BEGIN:VEVENT")
            cal.append("UID:fas-\(i)-\(abs(summary.hashValue % 1_000_000))-\(fmt(start, allDay: allDay))@family-ai-server")
            cal.append("DTSTAMP:\(nowStamp)")
            cal.append(allDay ? "DTSTART;VALUE=DATE:\(fmt(start, allDay: true))" : "DTSTART:\(fmt(start, allDay: false))")
            if let end { cal.append(allDay ? "DTEND;VALUE=DATE:\(fmt(end, allDay: true))" : "DTEND:\(fmt(end, allDay: false))") }
            cal.append("SUMMARY:\(esc(summary))")
            if !cell(cPlace).isEmpty { cal.append("LOCATION:\(esc(cell(cPlace)))") }
            if !cell(cDesc).isEmpty { cal.append("DESCRIPTION:\(esc(cell(cDesc)))") }
            let rep = cell(cRepeat).lowercased()
            let freq = rep.contains("täglich") || rep.contains("daily") ? "DAILY" : rep.contains("wöchentlich") || rep.contains("weekly") ? "WEEKLY"
                : rep.contains("monatlich") || rep.contains("monthly") ? "MONTHLY" : rep.contains("jährlich") || rep.contains("yearly") ? "YEARLY" : nil
            if let freq { cal.append("RRULE:FREQ=\(freq)") }
            cal.append("END:VEVENT")
            count += 1
        }
        guard count > 0 else { return nil }
        cal.append("END:VCALENDAR")
        return cal.map(fold).joined(separator: "\r\n") + "\r\n"
    }
}

// MARK: - Diagramme (SVG)

enum ChartWriter {
    static let palette = ["#7c5cff", "#2e9e6b", "#e0a100", "#d9534f", "#3a86c8", "#8a8a99", "#c0509a", "#4b2fa8"]

    static func num(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e12 { return String(Int(v)) }
        var s = String(format: "%.2f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s.replacingOccurrences(of: ".", with: ",")
    }

    static func niceMax(_ v: Double) -> Double {
        guard v > 0 else { return 1 }
        let mag = pow(10, floor(log10(v)))
        let n = v / mag
        let step = n <= 1 ? 1.0 : n <= 2 ? 2.0 : n <= 2.5 ? 2.5 : n <= 5 ? 5.0 : 10.0
        return step * mag
    }

    /// Erste Zeile optional „Diagramm: balken|linie|kreis“; Daten = Markdown-Tabelle (1. Spalte Beschriftung, weitere Spalten Reihen).
    static func build(title: String, blocks: [Markdown.Block], raw: String) -> String? {
        var rows: [[String]] = []
        for b in blocks { if case .table(let t) = b { rows = t; break } }
        guard rows.count >= 2, rows[0].count >= 2 else { return nil }
        let first = raw.split(separator: "\n", maxSplits: 1).first.map { $0.lowercased() } ?? ""
        let kind = first.contains("kreis") || first.contains("pie") || first.contains("torte") ? "pie"
            : first.contains("linie") || first.contains("line") || first.contains("kurve") ? "line" : "bar"
        let names = Array(rows[0].dropFirst()).map { Markdown.plain(Markdown.inline($0)) }
        let cats = rows.dropFirst().map { Markdown.plain(Markdown.inline($0.first ?? "")) }
        var series: [[Double]] = names.indices.map { si in
            rows.dropFirst().map { r in si + 1 < r.count ? (XlsxWriter.number(r[si + 1]) ?? 0) : 0 }
        }
        if kind == "pie" { series = [series[0]] }
        let W = 760.0, H = 460.0
        var svg = ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \##(Int(W)) \##(Int(H))" width="\##(Int(W))" height="\##(Int(H))" font-family="Helvetica, Arial, sans-serif">"##
        svg += ##"<rect width="100%" height="100%" fill="#ffffff"/>"##
        if !title.isEmpty { svg += ##"<text x="\##(W / 2)" y="30" text-anchor="middle" font-size="20" font-weight="bold" fill="#4b2fa8">\##(xmlEscape(title))</text>"## }
        if kind == "pie" {
            let vals = series[0].map { max($0, 0) }
            let total = vals.reduce(0, +)
            guard total > 0 else { return nil }
            let cx = 260.0, cy = 250.0, r = 150.0
            var a0 = -Double.pi / 2
            for (i, v) in vals.enumerated() {
                let a1 = a0 + v / total * 2 * Double.pi
                let color = palette[i % palette.count]
                if v / total > 0.9999 {
                    svg += ##"<circle cx="\##(cx)" cy="\##(cy)" r="\##(r)" fill="\##(color)"/>"##
                } else if v > 0 {
                    let x0 = cx + r * cos(a0), y0 = cy + r * sin(a0), x1 = cx + r * cos(a1), y1 = cy + r * sin(a1)
                    let large = a1 - a0 > Double.pi ? 1 : 0
                    svg += ##"<path d="M\##(cx),\##(cy) L\##(f(x0)),\##(f(y0)) A\##(r),\##(r) 0 \##(large) 1 \##(f(x1)),\##(f(y1)) Z" fill="\##(color)" stroke="#fff" stroke-width="2"/>"##
                    if v / total >= 0.05 {
                        let am = (a0 + a1) / 2
                        svg += ##"<text x="\##(f(cx + r * 0.62 * cos(am)))" y="\##(f(cy + r * 0.62 * sin(am) + 5))" text-anchor="middle" font-size="14" font-weight="bold" fill="#fff">\##(Int((v / total * 100).rounded())) %</text>"##
                    }
                }
                a0 = a1
            }
            for (i, c) in cats.enumerated() where i < vals.count {
                let y = 110.0 + Double(i) * 26
                svg += ##"<rect x="470" y="\##(y - 12)" width="16" height="16" rx="3" fill="\##(palette[i % palette.count])"/><text x="494" y="\##(y + 1)" font-size="14" fill="#222">\##(xmlEscape(String(c.prefix(26)))) (\##(num(vals[i])))</text>"##
            }
            return svg + "</svg>\n"
        }
        // Balken / Linie
        let left = 64.0, right = 24.0, topM = title.isEmpty ? 24.0 : 56.0
        let bottom = (series.count > 1 ? 92.0 : 64.0) + (cats.count > 8 ? 28.0 : 0)
        let pw = W - left - right, ph = H - topM - bottom
        let maxV = niceMax(series.flatMap { $0 }.max() ?? 1)
        let minV = min(0, series.flatMap { $0 }.min() ?? 0)
        let span = maxV - (minV < 0 ? niceMax(-minV) * -1 : 0)
        let lo = minV < 0 ? -niceMax(-minV) : 0.0
        func yy(_ v: Double) -> Double { topM + ph - (v - lo) / (maxV - lo) * ph }
        _ = span
        for t in 0...5 {
            let v = lo + (maxV - lo) * Double(t) / 5
            let y = yy(v)
            svg += ##"<line x1="\##(left)" y1="\##(f(y))" x2="\##(W - right)" y2="\##(f(y))" stroke="#e3e3ea"/><text x="\##(left - 8)" y="\##(f(y + 4))" text-anchor="end" font-size="12" fill="#666">\##(num(v))</text>"##
        }
        svg += ##"<line x1="\##(left)" y1="\##(f(yy(0)))" x2="\##(W - right)" y2="\##(f(yy(0)))" stroke="#999"/>"##
        let n = Double(cats.count)
        let slot = pw / n
        let rotate = cats.count > 8
        for (ci, c) in cats.enumerated() {
            let cxm = left + slot * (Double(ci) + 0.5)
            if rotate {
                svg += ##"<text transform="translate(\##(f(cxm)),\##(f(topM + ph + 14))) rotate(40)" font-size="12" fill="#444">\##(xmlEscape(String(c.prefix(16))))</text>"##
            } else {
                svg += ##"<text x="\##(f(cxm))" y="\##(f(topM + ph + 18))" text-anchor="middle" font-size="13" fill="#444">\##(xmlEscape(String(c.prefix(18))))</text>"##
            }
        }
        if kind == "bar" {
            let groupW = slot * 0.74, barW = groupW / Double(series.count)
            for (si, s) in series.enumerated() {
                for (ci, v) in s.enumerated() where ci < cats.count {
                    let x = left + slot * Double(ci) + (slot - groupW) / 2 + barW * Double(si)
                    let y0 = yy(max(v, 0)), y1 = yy(min(v, 0))
                    svg += ##"<rect x="\##(f(x))" y="\##(f(y0))" width="\##(f(barW - 2))" height="\##(f(max(y1 - y0, 0.5)))" rx="2" fill="\##(palette[si % palette.count])"/>"##
                    if cats.count * series.count <= 16 {
                        svg += ##"<text x="\##(f(x + (barW - 2) / 2))" y="\##(f(y0 - 4))" text-anchor="middle" font-size="11" fill="#333">\##(num(v))</text>"##
                    }
                }
            }
        } else {
            for (si, s) in series.enumerated() {
                let color = palette[si % palette.count]
                let pts = s.enumerated().filter { $0.offset < cats.count }.map { "\(f(left + slot * (Double($0.offset) + 0.5))),\(f(yy($0.element)))" }
                svg += ##"<polyline points="\##(pts.joined(separator: " "))" fill="none" stroke="\##(color)" stroke-width="3" stroke-linejoin="round"/>"##
                for (ci, v) in s.enumerated() where ci < cats.count {
                    svg += ##"<circle cx="\##(f(left + slot * (Double(ci) + 0.5)))" cy="\##(f(yy(v)))" r="4.5" fill="\##(color)"/>"##
                }
            }
        }
        if series.count > 1 {
            var x = left
            for (si, nme) in names.enumerated() {
                let label = String(nme.prefix(20))
                svg += ##"<rect x="\##(f(x))" y="\##(H - 26)" width="14" height="14" rx="3" fill="\##(palette[si % palette.count])"/><text x="\##(f(x + 20))" y="\##(H - 14)" font-size="13" fill="#222">\##(xmlEscape(label))</text>"##
                x += 40 + Double(label.count) * 7
            }
        }
        return svg + "</svg>\n"
    }

    static func f(_ d: Double) -> String { String(format: "%.1f", d) }
}
