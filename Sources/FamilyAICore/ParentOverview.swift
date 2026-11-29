import Foundation

/// Eltern-Übersicht: Kennzahlen aus der Datenbank (ohne Chatinhalte) und der Text für den KI-Wochenbericht.
public enum ParentOverview {
    public struct Day: Codable, Sendable, Equatable { public var date: String; public var messages: Int; public var chats: Int }
    public struct ChatRow: Codable, Sendable, Equatable { public var id: String; public var title: String; public var updatedAt: Double; public var messages: Int }
    public struct Overview: Codable, Sendable {
        public var days: Int
        public var perDay: [Day]
        public var chats: Int
        public var questions: Int
        public var activeDays: Int
        public var cost: Double
        public var models: [String: Int]
        public var recent: [ChatRow]
    }

    /// `days` Tage bis heute (lokale Zeit); fehlende Tage werden mit 0 aufgefüllt.
    public static func overview(store: Store, userId: String, days: Int, now: Date = Date()) async throws -> Overview {
        let days = min(90, max(1, days))
        var cal = Calendar.current
        cal.timeZone = TimeZone.current
        let startOfToday = cal.startOfDay(for: now)
        let start = cal.date(byAdding: .day, value: -(days - 1), to: startOfToday)!
        let since = start.timeIntervalSince1970

        let perDayRows = try await store.db.query("""
            SELECT date(m.created_at, 'unixepoch', 'localtime') AS d, COUNT(*) AS n, COUNT(DISTINCT m.chat_id) AS c
            FROM messages m JOIN chats c ON c.id = m.chat_id
            WHERE c.user_id = ? AND m.role = 'user' AND m.created_at >= ? GROUP BY d
            """, [.text(userId), .double(since)])
        var byDate: [String: (Int, Int)] = [:]
        for r in perDayRows { byDate[r["d"]?.string ?? ""] = (Int(r["n"]?.int ?? 0), Int(r["c"]?.int ?? 0)) }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = cal.timeZone; f.locale = Locale(identifier: "en_US_POSIX")
        var perDay: [Day] = []
        for i in 0..<days {
            let d = f.string(from: cal.date(byAdding: .day, value: i, to: start)!)
            perDay.append(Day(date: d, messages: byDate[d]?.0 ?? 0, chats: byDate[d]?.1 ?? 0))
        }

        let totals = try await store.db.queryOne("""
            SELECT COUNT(DISTINCT m.chat_id) AS c, COUNT(*) AS n FROM messages m JOIN chats c ON c.id = m.chat_id
            WHERE c.user_id = ? AND m.role = 'user' AND m.created_at >= ?
            """, [.text(userId), .double(since)])
        let modelRows = try await store.db.query("""
            SELECT json_extract(m.meta, '$.model') AS model, COUNT(*) AS n, COALESCE(SUM(json_extract(m.meta, '$.cost')), 0) AS cost
            FROM messages m JOIN chats c ON c.id = m.chat_id
            WHERE c.user_id = ? AND m.role = 'assistant' AND m.created_at >= ? GROUP BY model
            """, [.text(userId), .double(since)])
        var models: [String: Int] = [:], cost = 0.0
        for r in modelRows { models[r["model"]?.string ?? "?"] = Int(r["n"]?.int ?? 0); cost += r["cost"]?.double ?? 0 }
        let recentRows = try await store.db.query("""
            SELECT c.id, c.title, c.updated_at, COUNT(m.id) AS n FROM chats c JOIN messages m ON m.chat_id = c.id
            WHERE c.user_id = ? AND m.created_at >= ? GROUP BY c.id ORDER BY c.updated_at DESC LIMIT 30
            """, [.text(userId), .double(since)])
        let recent = recentRows.map { ChatRow(id: $0["id"]?.string ?? "", title: $0["title"]?.string ?? "", updatedAt: $0["updated_at"]?.double ?? 0, messages: Int($0["n"]?.int ?? 0)) }
        return Overview(days: days, perDay: perDay, chats: Int(totals?["c"]?.int ?? 0), questions: Int(totals?["n"]?.int ?? 0),
                        activeDays: perDay.filter { $0.messages > 0 }.count, cost: cost, models: models, recent: recent)
    }

    /// Text der Chats der letzten Tage für den Bericht (gekürzt, nur Vorname).
    public static func transcript(store: Store, userId: String, firstName: String, days: Int, maxChars: Int = 60_000) async throws -> String {
        let since = Date().addingTimeInterval(-Double(min(90, max(1, days))) * 86_400).timeIntervalSince1970
        let chats = try await store.chats(userId: userId).filter { $0.updatedAt >= since }.prefix(25)
        let df = DateFormatter(); df.dateFormat = "dd.MM."; df.locale = Locale(identifier: "de_DE")
        var out = ""
        for chat in chats {
            let msgs = try await store.messages(chatId: chat.id).filter { $0.createdAt >= since }
            guard !msgs.isEmpty else { continue }
            out += "### Chat „\(chat.title)“ (\(df.string(from: Date(timeIntervalSince1970: chat.updatedAt))))\n"
            for m in msgs {
                let clean = m.content.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                guard !clean.isEmpty else { continue }
                out += m.role == "user" ? "\(firstName): \(clean.prefix(500))\n" : "KI: \(clean.prefix(300))\n"
            }
            out += "\n"
            if out.count > maxChars { out += "[… weitere Chats weggelassen]\n"; break }
        }
        return out
    }

    public static func reportPrompt(firstName: String, days: Int) -> String {
        """
        Du schreibst für die Eltern eine kurze Zusammenfassung, wie \(firstName) in den letzten \(days) Tagen mit der Familien-KI gelernt und gearbeitet hat. \
        Grundlage sind die Chatauszüge unten. Schreibe knappes, sachliches Deutsch in Markdown mit genau diesen Überschriften:
        ## Themen
        ## Was gut lief
        ## Wo es hakte
        ## Tipps für zu Hause
        ## Auffälliges
        Regeln: Erfinde nichts, was nicht im Text steht. War wenig los, sag das ehrlich. Unter „Auffälliges“ nennst du nur, was Eltern wirklich wissen sollten (z. B. Sorgen, Ängste, Streit, Mobbing, Gesundheit, \
        unpassende Inhalte) – neutral, ohne private Sätze wörtlich zu zitieren – und sonst „Nichts Auffälliges“. Nenne das Kind beim Vornamen. Höchstens 250 Wörter.
        """
    }
}
