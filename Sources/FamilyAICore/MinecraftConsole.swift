import Foundation

/// Konsolenbefehle an Minecraft-Server, die als Docker-Container auf demselben Rechner wie dieser Server laufen
/// (itzg-Image: `mc-send-to-console` schreibt in die Konsolen-Pipe, auch für LuckPerms-Befehle, die über RCON scheitern).
/// Nur Container aus `GlobalSettings.minecraftContainers`, nur für Personen mit `Profile.minecraftConsole`, und jeder
/// Befehl wird vorher am Computer der Person bestätigt (Runner-Werkzeug `minecraft_confirm`).
enum MinecraftConsole {
    /// Erlaubte Container-Namen aus der Einstellung.
    static func containers(_ setting: String) -> [String] {
        setting.split(whereSeparator: { ",; \n\t".contains($0) }).map(String.init)
            .filter { !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || "_.-".contains($0) } }
    }

    /// Bereinigt einen Befehl (ohne führenden Schrägstrich); nil, wenn er nicht gesendet werden darf.
    static func clean(_ raw: String) -> String? {
        var c = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while c.hasPrefix("/") { c.removeFirst() }
        guard !c.isEmpty, c.count <= 400, !c.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else { return nil }
        return c
    }

    /// Sendet den Befehl und liefert die neuen Logzeilen der folgenden Sekunden (ohne Shell: Argumente gehen einzeln an Docker).
    static func send(container: String, command: String) async -> (ok: Bool, output: String) {
        await Task.detached { sendSync(container: container, command: command) }.value
    }

    private static func docker(_ args: [String], timeout: TimeInterval = 20) -> (status: Int32, output: String)? {
        guard let exe = ExternalTool.find("docker") else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    private static func sendSync(container: String, command: String) -> (ok: Bool, output: String) {
        let fmt = ISO8601DateFormatter()
        let since = fmt.string(from: Date().addingTimeInterval(-1))
        guard let r = docker(["exec", container, "mc-send-to-console", command]) else {
            return (false, "Docker ist auf dem Server nicht erreichbar.")
        }
        guard r.status == 0 else {
            let why = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
            let asleep = why.contains("is not running") || why.contains("No such container")
            return (false, "Der Befehl ging nicht durch" + (asleep ? " – der Server läuft gerade nicht (er schläft, solange niemand online ist; ein Spieler muss ihn per Beitritt wecken)." : ": \(String(why.prefix(300)))"))
        }
        Thread.sleep(forTimeInterval: 2.5)
        let logs = docker(["logs", "--since", since, container])?.output ?? ""
        let ansi = try? NSRegularExpression(pattern: "\u{1B}\\[[0-9;]*[A-Za-z]")
        let lines = logs.split(separator: "\n").map { line -> String in
            let s = String(line)
            return ansi?.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "") ?? s
        }.suffix(40).joined(separator: "\n")
        let out = lines.isEmpty ? "(Keine Ausgabe in der Konsole – viele Befehle antworten nur im Spiel oder gar nicht.)" : String(lines.suffix(3000))
        return (true, "Befehl gesendet. Konsolenausgabe der letzten Sekunden (kann auch Meldungen anderer Quellen enthalten):\n" + out)
    }
}
