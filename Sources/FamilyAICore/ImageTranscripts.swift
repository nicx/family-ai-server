import Foundation

/// Abschriften von Fotos im Lernmodus: Jedes Foto, das eine lernende Person schickt, wird einmal von einem Modell als Text
/// abgeschrieben (Überschrift, Texte, Tabellen, Aufgaben, Handschrift) und in `files.text` abgelegt. Diese Texte stehen dann bei
/// JEDER Antwort im Systemtext (LERNMATERIAL), auch wenn die Fotos längst nicht mehr angehängt sind und der Verlauf gekürzt
/// wurde – so vergisst Lumi den Stoff nicht, und Lernblätter entstehen nur aus dem hochgeladenen Material.
enum ImageTranscripts {
    /// Gemessen an einer Buchseite (2026-12-15): Haiku 0,23 Cent, Sonnet 3,85 Cent; Sonnet ist bei abgeschnittenen Wörtern genauer. Entscheidung des Betreibers: Vollständigkeit vor Preis, also Sonnet.
    static let model = "anthropic/claude-sonnet-5.5"
    static let maxCharsPerImage = 8_000
    static let maxCharsTotal = 70_000

    static let prompt = """
    Du schreibst den Inhalt eines Fotos (Buchseite, Heftseite, Arbeitsblatt, Zettel, Tafel) vollständig und wortgetreu als Text ab, \
    damit er später ohne das Foto nachgeschlagen werden kann.
    Erste Zeile: „Titel: …“ (Art der Vorlage und Thema, zum Beispiel „Buch S. 35 – Hieroglyphen“ oder „Heft – Wir orientieren uns in der Zeit“).
    Danach alles, was zu sehen ist: Überschriften, Texte, Aufgaben und Quellen WÖRTLICH, Aufzählungen, Tabellen als Markdown-Tabelle, \
    Zeitleisten und Mindmaps als Liste (mit den Zusammenhängen), handschriftliche Einträge, Durchgestrichenes (kennzeichne es als „[durchgestrichen: …]“), \
    Abbildungen und Skizzen mit einem kurzen Satz beschrieben (Bildunterschrift wörtlich). Kein Text darf ausgelassen werden.
    Erfinde nichts dazu, ergänze nichts aus eigenem Wissen und erkläre nichts. Unleserliches schreibst du als „[unleserlich]“, \
    Abgeschnittenes als „[Seite abgeschnitten]“. Schreibe auf Deutsch, wenn der Text deutsch ist, sonst in der Sprache der Vorlage.
    Letzte Zeile, immer: „Bildwichtig: ja“, wenn Skizzen, Zeichnungen, Diagramme, Mindmaps, Zeitstrahlen, Karten, Farben oder die Anordnung auf der Seite \
    Inhalt tragen, den ein Text nur unvollständig wiedergibt; sonst „Bildwichtig: nein“.
    """

    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var running = Set<String>()
        private var failures: [String: Int] = [:]
        func begin(_ id: String) -> Bool {
            lock.lock(); defer { lock.unlock() }
            if running.contains(id) || (failures[id] ?? 0) >= 3 { return false }
            running.insert(id); return true
        }
        func end(_ id: String, failed: Bool) {
            lock.lock(); defer { lock.unlock() }
            running.remove(id); if failed { failures[id, default: 0] += 1 }
        }
        func canTry(_ id: String) -> Bool { lock.lock(); defer { lock.unlock() }; return !running.contains(id) && (failures[id] ?? 0) < 3 }
    }
    private static let gate = Gate()

    /// Bilder des ganzen Chats nach Dateiname gruppiert (ein Foto wird oft mehrfach geschickt), in der Reihenfolge des ersten Auftretens;
    /// innerhalb einer Gruppe älteste zuerst.
    static func groups(_ history: [Message]) -> [(name: String, files: [Attachment])] {
        var order: [String] = []
        var by: [String: [Attachment]] = [:]
        for m in history {
            for a in m.attachments where a.kind == "image" {
                if by[a.name] == nil { order.append(a.name) }
                if !(by[a.name] ?? []).contains(where: { $0.fileId == a.fileId }) { by[a.name, default: []].append(a) }
            }
        }
        return order.map { ($0, by[$0] ?? []) }
    }

    /// Namen der Fotos, bei denen das Bild selbst wichtig ist (Skizze, Mindmap, Zeitstrahl …) – laut Abschrift.
    static func visualNames(store: Store, history: [Message]) async -> Set<String> {
        var out = Set<String>()
        for g in groups(history) {
            for a in g.files.reversed() {
                if let t = try? await store.fileText(id: a.fileId), !t.isEmpty {
                    if t.lowercased().contains("bildwichtig: ja") { out.insert(g.name) }
                    break
                }
            }
        }
        return out
    }

    /// Schreibt ein Foto ab und legt den Text ab. Gibt true zurück, wenn es jetzt eine Abschrift gibt.
    @discardableResult
    static func transcribe(store: Store, router: OpenRouter, key: String, fileId: String, user: String) async -> Bool {
        guard gate.begin(fileId) else { return false }
        var failed = true
        defer { gate.end(fileId, failed: failed) }
        guard let rec = try? await store.file(id: fileId), rec.mime.hasPrefix("image/"),
              let raw = try? Data(contentsOf: store.filePath(id: fileId)) else { return false }
        let small = AudioConvert.downscaledJPEG(raw, maxSide: 2000)
        let bytes = small ?? raw
        let mime = small != nil ? "image/jpeg" : rec.mime
        do {
            let r = try await router.completeWithUsage(key: key, model: model, messages: [
                ["role": "system", "content": prompt],
                ["role": "user", "content": [
                    ["type": "text", "text": "Foto „\(rec.name)“. Schreibe den Inhalt ab."],
                    ["type": "image_url", "image_url": ["url": "data:\(mime);base64,\(bytes.base64EncodedString())"]]]]],
                maxTokens: 6000, user: user)
            let text = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard r.finish == "stop" || r.finish == nil, text.count >= 20 else { return false }
            try await store.setFileText(id: fileId, text: text)
            failed = false
            return true
        } catch { return false }
    }

    /// Stößt im Hintergrund die Abschrift aller Fotos an, die noch keine haben (neue Uploads und – einmalig – ältere Chats).
    static func ensure(store: Store, router: OpenRouter, key: String, history: [Message], user: String) async {
        var todo: [String] = []
        for g in groups(history) {
            var has = false
            for a in g.files where ((try? await store.fileText(id: a.fileId)) ?? nil)?.isEmpty == false { has = true; break }
            if !has, let last = g.files.last, gate.canTry(last.fileId) { todo.append(last.fileId) }
        }
        guard !todo.isEmpty else { return }
        Task.detached {
            var i = 0
            while i < todo.count {
                let batch = Array(todo[i..<min(i + 3, todo.count)]); i += 3
                await withTaskGroup(of: Void.self) { g in
                    for id in batch { g.addTask { await transcribe(store: store, router: router, key: key, fileId: id, user: user) } }
                }
            }
        }
    }

    /// Der Abschnitt LERNMATERIAL für den Systemtext (leer, wenn es keine Fotos gibt).
    static func section(store: Store, history: [Message]) async -> String {
        var entries: [(name: String, id: String, text: String?)] = []
        for g in groups(history) {
            var found: (String, String)?
            for a in g.files.reversed() {
                if let t = try? await store.fileText(id: a.fileId), !t.isEmpty { found = (a.fileId, t); break }
            }
            if let f = found { entries.append((g.name, f.0, f.1)) } else if let last = g.files.last { entries.append((g.name, last.fileId, nil)) }
        }
        guard !entries.isEmpty else { return "" }
        let pending = entries.filter { $0.text == nil }.map(\.name)
        var out = "LERNMATERIAL DER PERSON: Abschriften aller Fotos, die die Person in diesem Chat geschickt hat (automatisch aus den Bildern gelesen; nichts davon stammt von dir). Das ist die Quelle für den Stoff: Beantworte Fragen zum Stoff, stelle Fragen und erstelle Lernblätter und Zusammenfassungen NUR daraus – auch wenn die Fotos nicht mehr angehängt sind und der ältere Verlauf gekürzt wurde. Steht etwas nicht darin, sag das offen und frag nach, statt es aus allgemeinem Wissen zu ergänzen. Bei Zweifeln an einer Abschrift (unleserlich, Lücke, Tabelle) sieh dir das Foto mit view_image an."
        if !pending.isEmpty {
            out += "\n\nNOCH NICHT ABGESCHRIEBEN (werden gerade gelesen, in wenigen Minuten da): \(pending.joined(separator: ", ")). Erstelle in der Zwischenzeit KEIN Lernblatt und keine Zusammenfassung des Stoffs und sag der Person ehrlich, dass noch Seiten gelesen werden."
        }
        var used = 0
        for e in entries {
            guard let text = e.text else { continue }
            let body = text.count > maxCharsPerImage ? String(text.prefix(maxCharsPerImage)) + "\n[… gekürzt, vollständig mit read_document]" : text
            if used + body.count > maxCharsTotal {
                let title = text.split(separator: "\n").first.map(String.init) ?? ""
                out += "\n\n### \(e.name) (file_id \(e.id)) – nicht eingebunden, mit read_document lesbar\n\(title)"
            } else {
                used += body.count
                out += "\n\n### \(e.name) (file_id \(e.id))\n\(body)"
            }
        }
        return out
    }
}
