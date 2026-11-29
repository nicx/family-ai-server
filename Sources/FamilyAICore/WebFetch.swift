import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Liest eine Webseite für das Werkzeug `fetch_url`. Schutz vor Zugriffen aufs Heimnetz:
/// jede Adresse (auch nach Weiterleitungen) wird aufgelöst und gegen private Bereiche geprüft, und curl wird mit
/// `--resolve` auf genau diese geprüfte Adresse festgenagelt (kein DNS-Rebinding zwischen Prüfung und Abruf).
public enum WebFetch {
    public struct Page: Sendable {
        public var url: String
        public var title: String
        public var text: String
        public var truncated: Bool
    }

    public enum FetchError: Error, CustomStringConvertible {
        case bad(String)
        public var description: String { if case .bad(let m) = self { return m }; return "Fehler" }
    }

    static let allowedPorts: Set<Int> = [80, 443, 8080, 8443]
    static let maxBytes = 3_000_000
    public static let pageChars = 15_000

    /// Adressen, die nie abgerufen werden dürfen (zusätzlich zu `Net.isPrivate`).
    static func isForbidden(ip: String) -> Bool {
        var s = ip.lowercased()
        if s.hasPrefix("::ffff:") { s = String(s.dropFirst(7)) }          // IPv4-in-IPv6
        if s == "::" || s == "0.0.0.0" || s.isEmpty { return true }
        if Net.isPrivate(s) { return true }
        let p = s.split(separator: ".").compactMap { Int($0) }
        if p.count == 4 {
            if p[0] == 0 || p[0] >= 224 { return true }                    // "dieses Netz", Multicast, reserviert
            if p[0] == 192 && p[1] == 0 && p[2] == 0 { return true }
            if p[0] == 198 && (p[1] == 18 || p[1] == 19) { return true }   // Benchmark-Netz
        } else if s.contains(":") {
            if s.hasPrefix("ff") || s.hasPrefix("fe8") || s.hasPrefix("fe9") || s.hasPrefix("fea") || s.hasPrefix("feb") { return true }
        }
        return false
    }

    /// Prüft die Adresse und liefert (Host, Port, Schema).
    static func validate(_ raw: String) throws -> (url: URL, host: String, port: Int) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 2000, let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty else {
            throw FetchError.bad("Ungültige Adresse (nur http und https).")
        }
        guard url.user == nil, url.password == nil else { throw FetchError.bad("Adressen mit Benutzername/Passwort sind nicht erlaubt.") }
        let port = url.port ?? (scheme == "https" ? 443 : 80)
        guard allowedPorts.contains(port) else { throw FetchError.bad("Dieser Port ist nicht erlaubt.") }
        return (url, host, port)
    }

    /// Alle IP-Adressen eines Hosts (IPv4 zuerst).
    static func resolve(_ host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        #if canImport(Darwin)
        hints.ai_socktype = SOCK_STREAM
        #else
        hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        #endif
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &res) == 0, let first = res else { return [] }
        defer { freeaddrinfo(res) }
        var v4: [String] = [], v6: [String] = []
        var p: UnsafeMutablePointer<addrinfo>? = first
        while let ai = p {
            var buf = [CChar](repeating: 0, count: 64)
            if let sa = ai.pointee.ai_addr,
               getnameinfo(sa, ai.pointee.ai_addrlen, &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: buf)
                if ai.pointee.ai_family == AF_INET { v4.append(ip) } else { v6.append(ip) }
            }
            p = ai.pointee.ai_next
        }
        return v4 + v6
    }

    public static func fetch(_ raw: String, offset: Int = 0) async throws -> Page {
        var current = raw
        for _ in 0..<5 {
            let (url, host, port) = try validate(current)
            // Literal-IP oder aufgelöst: alle Adressen müssen erlaubt sein, die erste wird festgenagelt
            let literal = host.contains(":") || host.split(separator: ".").allSatisfy({ Int($0) != nil })
            let ips = literal ? [host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))] : resolve(host)
            guard !ips.isEmpty else { throw FetchError.bad("Die Adresse „\(host)“ konnte nicht aufgelöst werden.") }
            if let bad = ips.first(where: { isForbidden(ip: $0) }) {
                _ = bad
                throw FetchError.bad("Diese Adresse ist nicht erlaubt (interne oder reservierte Adresse).")
            }
            let outFile = FileManager.default.temporaryDirectory.appendingPathComponent("family-ai-fetch-\(newID())")
            defer { try? FileManager.default.removeItem(at: outFile) }
            var args = ["-sS", "--max-time", "20", "--connect-timeout", "8", "--max-filesize", String(maxBytes),
                        "--proto", "=http,https", "-A", "Mozilla/5.0 (compatible; FamilyAIServer)",
                        "-H", "Accept: text/html,text/plain,application/pdf;q=0.9,*/*;q=0.5", "--compressed",
                        "-o", outFile.path, "-w", "%{http_code}\n%{content_type}\n%{redirect_url}"]
            if !literal {
                let pin = ips.first!.contains(":") ? "[\(ips.first!)]" : ips.first!
                args += ["--resolve", "\(host):\(port):\(pin)"]
            }
            args.append(url.absoluteString)
            guard let r = await Task.detached(operation: { ExternalTool.run("curl", args) }).value else {
                throw FetchError.bad("Der Abruf ist auf diesem Server nicht möglich (curl fehlt).")
            }
            guard r.status == 0 else {
                switch r.status {
                case 28: throw FetchError.bad("Zeitüberschreitung beim Laden der Seite.")
                case 63: throw FetchError.bad("Die Seite ist zu groß (über 3 MB).")
                case 6, 7: throw FetchError.bad("Die Seite ist nicht erreichbar.")
                default: throw FetchError.bad("Die Seite konnte nicht geladen werden (Fehler \(r.status)).")
                }
            }
            let info = String(decoding: r.output, as: UTF8.self).components(separatedBy: "\n")
            let code = Int(info.first ?? "") ?? 0
            let ctype = info.count > 1 ? info[1].lowercased() : ""
            let redirect = info.count > 2 ? info[2].trimmingCharacters(in: .whitespaces) : ""
            if (300...399).contains(code), !redirect.isEmpty { current = redirect; continue }
            guard (200...299).contains(code) else { throw FetchError.bad("Die Seite antwortet mit Fehler \(code).") }
            guard let data = try? Data(contentsOf: outFile), !data.isEmpty else { throw FetchError.bad("Die Seite ist leer.") }
            var title = "", text = ""
            if ctype.contains("application/pdf") {
                guard let t = Documents.pdfText(data) else { throw FetchError.bad("Das PDF konnte nicht gelesen werden.") }
                text = t
            } else if ctype.contains("html") || ctype.isEmpty || ctype.contains("xml") {
                let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
                (title, text) = htmlToText(html)
            } else if ctype.hasPrefix("text/") || ctype.contains("json") {
                text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            } else {
                throw FetchError.bad("Dieser Dateityp (\(ctype)) kann nicht gelesen werden.")
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw FetchError.bad("Auf der Seite wurde kein Text gefunden (vielleicht braucht sie JavaScript).") }
            let start = min(max(offset, 0), text.count)
            let slice = String(text.dropFirst(start).prefix(pageChars))
            return Page(url: url.absoluteString, title: title, text: slice, truncated: start + slice.count < text.count)
        }
        throw FetchError.bad("Zu viele Weiterleitungen.")
    }

    // MARK: HTML → Text

    static func htmlToText(_ html: String) -> (title: String, text: String) {
        var s = html
        func strip(_ pattern: String, with repl: String = " ") {
            s = s.replacingOccurrences(of: "(?s)" + pattern, with: repl, options: [.regularExpression, .caseInsensitive])
        }
        var title = ""
        if let r = s.range(of: "(?s)<title[^>]*>(.*?)</title>", options: [.regularExpression, .caseInsensitive]) {
            title = decode(String(s[r]).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        strip("<!--.*?-->")
        for tag in ["script", "style", "noscript", "svg", "head", "template", "iframe", "form", "nav", "footer", "aside"] {
            strip("<\(tag)\\b[^>]*>.*?</\(tag)>")
        }
        strip("<h([1-6])[^>]*>", with: "\n\n## ")
        strip("</h[1-6]>", with: "\n")
        strip("<li[^>]*>", with: "\n- ")
        strip("</?(p|div|section|article|tr|table|ul|ol|br|blockquote|pre|main|header|figure)[^>]*>", with: "\n")
        strip("</t[dh]>", with: " | ")
        strip("<[^>]+>", with: "")
        s = decode(s)
        // Leerzeichen und Zeilenumbrüche vereinheitlichen
        let lines = s.components(separatedBy: "\n").map {
            $0.replacingOccurrences(of: "[ \\t\\u{00A0}]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        }
        var out: [String] = []
        for l in lines { if l.isEmpty { if out.last != "" { out.append("") } } else { out.append(l) } }
        return (title, out.joined(separator: "\n"))
    }

    static func decode(_ s: String) -> String {
        var o = s
        for (e, c) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&auml;", "ä"), ("&ouml;", "ö"),
                       ("&uuml;", "ü"), ("&Auml;", "Ä"), ("&Ouml;", "Ö"), ("&Uuml;", "Ü"), ("&szlig;", "ß"), ("&euro;", "€"),
                       ("&ndash;", "–"), ("&mdash;", "—"), ("&hellip;", "…"), ("&laquo;", "«"), ("&raquo;", "»"), ("&amp;", "&")] {
            o = o.replacingOccurrences(of: e, with: c)
        }
        // numerische Entitäten
        if let re = try? NSRegularExpression(pattern: "&#(x?[0-9a-fA-F]+);") {
            let ns = o as NSString
            var result = "", last = 0
            for m in re.matches(in: o, range: NSRange(location: 0, length: ns.length)) {
                result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                let code = ns.substring(with: m.range(at: 1))
                let v = code.hasPrefix("x") || code.hasPrefix("X") ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
                if let v, let u = Unicode.Scalar(v) { result.unicodeScalars.append(u) }
                last = m.range.location + m.range.length
            }
            result += ns.substring(from: last)
            o = result
        }
        return o
    }
}
