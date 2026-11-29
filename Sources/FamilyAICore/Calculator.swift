import Foundation

/// Kleiner, sicherer Rechner für das Werkzeug `calculate`: Grundrechenarten, Potenzen, Funktionen, Variablen
/// und einfache Statistik. Keine Programmausführung – nur ein Ausdrucksparser.
public enum Calculator {
    public struct CalcError: Error, CustomStringConvertible {
        public let description: String
        init(_ d: String) { description = d }
    }

    enum Tok: Equatable { case num(Double), id(String), op(Character), comma, lp, rp, end }

    struct Lexer {
        let chars: [Character]
        var i = 0
        init(_ s: String) { chars = Array(s) }
        mutating func all() throws -> [Tok] {
            var out: [Tok] = []
            while i < chars.count {
                let c = chars[i]
                if c == " " || c == "\t" { i += 1; continue }
                if c.isNumber || (c == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
                    var j = i
                    var seenDot = false, seenE = false
                    while j < chars.count {
                        let d = chars[j]
                        if d.isNumber { j += 1 }
                        else if d == "." && !seenDot && !seenE { seenDot = true; j += 1 }
                        else if (d == "e" || d == "E") && !seenE && j + 1 < chars.count
                                    && (chars[j + 1].isNumber || ((chars[j + 1] == "-" || chars[j + 1] == "+") && j + 2 < chars.count && chars[j + 2].isNumber)) {
                            seenE = true; j += 2
                        } else { break }
                    }
                    guard let v = Double(String(chars[i..<j])) else { throw CalcError("Ungültige Zahl") }
                    out.append(.num(v)); i = j; continue
                }
                if c.isLetter || c == "_" || c == "π" {
                    var j = i + 1
                    while j < chars.count, chars[j].isLetter || chars[j].isNumber || chars[j] == "_" { j += 1 }
                    out.append(.id(String(chars[i..<j]).lowercased())); i = j; continue
                }
                switch c {
                case "(": out.append(.lp)
                case ")": out.append(.rp)
                case ",": out.append(.comma)
                case "+", "-", "/", "^", "%", "!", "=": out.append(.op(c))
                case "*", "×", "·", "⋅": out.append(.op("*"))
                case "÷", ":": out.append(.op("/"))
                case "−", "–": out.append(.op("-"))
                default: throw CalcError("Unerlaubtes Zeichen „\(c)“")
                }
                i += 1
                if c == "*", i < chars.count, chars[i] == "*" { out[out.count - 1] = .op("^"); i += 1 }   // ** = ^
            }
            out.append(.end)
            return out
        }
    }

    final class Parser {
        var t: [Tok]
        var p = 0
        var vars: [String: Double]
        let degrees: Bool
        var depth = 0
        init(_ toks: [Tok], vars: [String: Double], degrees: Bool) { t = toks; self.vars = vars; self.degrees = degrees }

        var cur: Tok { t[p] }
        func next() { if p < t.count - 1 { p += 1 } }

        func expression() throws -> Double {
            depth += 1; defer { depth -= 1 }
            guard depth < 120 else { throw CalcError("Ausdruck zu tief verschachtelt") }
            var v = try term()
            while case .op(let o) = cur, o == "+" || o == "-" {
                next()
                let r = try term()
                v = o == "+" ? v + r : v - r
            }
            return v
        }

        func term() throws -> Double {
            var v = try unary()
            while true {
                if case .op(let o) = cur, o == "*" || o == "/" || o == "%" {
                    next()
                    let r = try unary()
                    if o == "*" { v *= r }
                    else if r == 0 { throw CalcError("Division durch null") }
                    else { v = o == "/" ? v / r : v.truncatingRemainder(dividingBy: r) }
                } else if cur == .lp || { if case .id = cur { return true }; return false }() || { if case .num = cur { return true }; return false }() {
                    // Schreibweise 2(3+4), 2pi, 3x → Multiplikation
                    v *= try unary()
                } else { break }
            }
            return v
        }

        func unary() throws -> Double {
            if case .op(let o) = cur, o == "-" || o == "+" {
                next()
                let v = try unary()
                return o == "-" ? -v : v
            }
            return try power()
        }

        func power() throws -> Double {
            var base = try postfix()
            if case .op("^") = cur {
                next()
                let e = try unary()          // rechtsassoziativ, erlaubt 2^-1
                base = Foundation.pow(base, e)
                guard base.isFinite else { throw CalcError("Ergebnis ist nicht definiert oder zu groß") }
            }
            return base
        }

        func postfix() throws -> Double {
            var v = try primary()
            while case .op("!") = cur {
                next()
                guard v >= 0, v == v.rounded(), v <= 170 else { throw CalcError("Fakultät nur für ganze Zahlen von 0 bis 170") }
                v = v < 2 ? 1 : (2...Int(v)).reduce(1.0) { $0 * Double($1) }
            }
            if case .op("%") = cur, false { _ = v }
            return v
        }

        func args() throws -> [Double] {
            var a: [Double] = []
            guard cur == .lp else { throw CalcError("Klammer fehlt") }
            next()
            if cur == .rp { next(); return a }
            while true {
                a.append(try expression())
                if cur == .comma { next(); continue }
                if cur == .rp { next(); break }
                throw CalcError("Klammer oder Komma erwartet")
            }
            return a
        }

        func primary() throws -> Double {
            switch cur {
            case .num(let v): next(); return v
            case .lp:
                next()
                let v = try expression()
                guard cur == .rp else { throw CalcError("Schließende Klammer fehlt") }
                next(); return v
            case .id(let name):
                next()
                if cur == .lp { return try call(name, try args()) }
                if let v = vars[name] { return v }
                switch name {
                case "pi", "π": return Double.pi
                case "e": return M_E
                case "tau": return 2 * Double.pi
                default: throw CalcError("Unbekannte Variable oder Funktion „\(name)“")
                }
            default: throw CalcError("Unerwartetes Zeichen im Ausdruck")
            }
        }

        func toRad(_ x: Double) -> Double { degrees ? x * Double.pi / 180 : x }
        func fromRad(_ x: Double) -> Double { degrees ? x * 180 / Double.pi : x }

        func call(_ n: String, _ a: [Double]) throws -> Double {
            func one() throws -> Double { guard a.count == 1 else { throw CalcError("\(n) braucht genau 1 Zahl") }; return a[0] }
            func two() throws -> (Double, Double) { guard a.count == 2 else { throw CalcError("\(n) braucht genau 2 Zahlen") }; return (a[0], a[1]) }
            func some() throws -> [Double] { guard !a.isEmpty else { throw CalcError("\(n) braucht mindestens 1 Zahl") }; return a }
            let r: Double
            switch n {
            case "sqrt", "wurzel": let x = try one(); guard x >= 0 else { throw CalcError("Wurzel aus negativer Zahl") }; r = x.squareRoot()
            case "cbrt": r = Foundation.cbrt(try one())
            case "abs", "betrag": r = abs(try one())
            case "sin": r = Foundation.sin(toRad(try one()))
            case "cos": r = Foundation.cos(toRad(try one()))
            case "tan": r = Foundation.tan(toRad(try one()))
            case "asin": r = fromRad(Foundation.asin(try one()))
            case "acos": r = fromRad(Foundation.acos(try one()))
            case "atan": r = fromRad(Foundation.atan(try one()))
            case "ln": r = Foundation.log(try one())
            case "log", "lg", "log10": r = Foundation.log10(try one())
            case "log2": r = Foundation.log2(try one())
            case "exp": r = Foundation.exp(try one())
            case "floor": r = Foundation.floor(try one())
            case "ceil": r = Foundation.ceil(try one())
            case "pow": let (x, y) = try two(); r = Foundation.pow(x, y)
            case "mod": let (x, y) = try two(); guard y != 0 else { throw CalcError("Division durch null") }; r = x.truncatingRemainder(dividingBy: y)
            case "round", "runde":
                if a.count == 1 { r = a[0].rounded(.toNearestOrAwayFromZero) }
                else { let (x, d) = try two(); let f = Foundation.pow(10, d); r = (x * f).rounded(.toNearestOrAwayFromZero) / f }
            case "min": r = try some().min()!
            case "max": r = try some().max()!
            case "sum", "summe": r = try some().reduce(0, +)
            case "count", "anzahl": r = Double(try some().count)
            case "mean", "avg", "mittelwert": let v = try some(); r = v.reduce(0, +) / Double(v.count)
            case "median":
                let v = try some().sorted()
                r = v.count % 2 == 1 ? v[v.count / 2] : (v[v.count / 2 - 1] + v[v.count / 2]) / 2
            case "var", "varianz", "stdev", "stdabw", "stdevp":
                let v = try some()
                let m = v.reduce(0, +) / Double(v.count)
                let ss = v.reduce(0) { $0 + ($1 - m) * ($1 - m) }
                let population = n == "stdevp"
                guard population || v.count > 1 else { throw CalcError("Für die Standardabweichung braucht es mindestens 2 Werte") }
                let variance = ss / Double(population ? v.count : v.count - 1)
                r = n.hasPrefix("var") ? variance : variance.squareRoot()
            case "gcd", "ggt":
                let (x, y) = try two()
                var p = abs(x), q = abs(y)
                guard p == p.rounded(), q == q.rounded() else { throw CalcError("ggT nur für ganze Zahlen") }
                while q != 0 { (p, q) = (q, p.truncatingRemainder(dividingBy: q)) }
                r = p
            case "deg": r = try one() * 180 / Double.pi
            case "rad": r = try one() * Double.pi / 180
            default: throw CalcError("Unbekannte Funktion „\(n)“")
            }
            guard r.isFinite else { throw CalcError("Ergebnis ist nicht definiert oder zu groß") }
            return r
        }
    }

    /// Zahl für die Ausgabe: höchstens 12 gültige Stellen, deutsch mit Komma.
    public static func format(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e15 { return String(Int64(v)) }
        var s = String(format: "%.12g", v)
        if s.contains("e") { return s.replacingOccurrences(of: ".", with: ",") }
        if s.contains(".") { while s.hasSuffix("0") { s.removeLast() } }
        return s.replacingOccurrences(of: ".", with: ",")
    }

    /// Mehrere Anweisungen (Zeilen oder `;`), Zuweisungen `x = 5`; der letzte Wert ist das Ergebnis.
    public static func run(_ input: String, degrees: Bool = true) throws -> String {
        guard input.count <= 2000 else { throw CalcError("Ausdruck zu lang") }
        let statements = input.replacingOccurrences(of: "\n", with: ";").split(separator: ";").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !statements.isEmpty, statements.count <= 40 else { throw CalcError("Keine oder zu viele Anweisungen") }
        var vars: [String: Double] = [:]
        var lines: [String] = []
        var last = 0.0
        for st in statements {
            var toks = try { var lx = Lexer(st); return try lx.all() }()
            var target: String?
            if toks.count > 2, case .id(let name) = toks[0], toks[1] == .op("=") {
                guard !["pi", "e", "tau"].contains(name) else { throw CalcError("„\(name)“ ist reserviert") }
                target = name; toks.removeFirst(2)
            }
            let parser = Parser(toks, vars: vars, degrees: degrees)
            let v = try parser.expression()
            guard parser.cur == .end else { throw CalcError("Der Ausdruck „\(st)“ ist unvollständig oder hat überzählige Zeichen") }
            if let target { vars[target] = v; lines.append("\(target) = \(format(v))") }
            else { lines.append("\(st) = \(format(v))") }
            last = v
        }
        if lines.count > 1 { lines.append("Ergebnis: \(format(last))") }
        return lines.joined(separator: "\n")
    }
}
