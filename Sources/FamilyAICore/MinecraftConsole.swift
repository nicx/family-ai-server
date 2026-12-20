import Foundation

/// Konsolenbefehle an Minecraft-Server, die als Docker-Container auf demselben Rechner wie dieser Server laufen
/// (itzg-Image: `mc-send-to-console` schreibt in die Konsolen-Pipe, auch für LuckPerms-Befehle, die über RCON scheitern).
/// Die Server werden selbst gefunden (Docker-Container mit dem Image itzg/minecraft-server bzw. itzg/mc-proxy, auch
/// gestoppte) – nichts muss eingetragen werden. Nur für Personen mit `Profile.minecraftConsole`, und jeder Befehl wird
/// vorher am Computer der Person bestätigt (Runner-Werkzeug `minecraft_confirm`).
enum MinecraftConsole {
    struct Server { let name: String; let running: Bool }

    /// Findet die Minecraft-Container (auch gestoppte; lazymc stoppt Server, solange niemand online ist).
    static func servers() async -> [Server]? {
        await Task.detached { () -> [Server]? in
            guard let r = docker(["ps", "-a", "--format", "{{.Names}}\t{{.Image}}\t{{.State}}"]), r.status == 0 else { return nil }
            return parse(r.output)
        }.value
    }

    /// Liest die Ausgabe von `docker ps -a` (Name, Image, Zustand getrennt durch Tabulator).
    static func parse(_ out: String) -> [Server] {
        out.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 3, f[1].hasPrefix("itzg/minecraft-server") || f[1].hasPrefix("itzg/mc-proxy"),
                  f[0].allSatisfy({ $0.isLetter || $0.isNumber || "_.-".contains($0) }) else { return nil }
            return Server(name: f[0], running: f[2] == "running")
        }.sorted { $0.name < $1.name }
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
        if r.status != 0 {
            // Ohne Konsolen-Pipe (CREATE_CONSOLE_IN_PIPE) bleibt RCON; dort scheitern allerdings LuckPerms-Befehle.
            let parts = command.split(separator: " ").map(String.init)
            let rc = docker(["exec", container, "rcon-cli"] + parts)
            guard let rc, rc.status == 0 else {
                let why = (rc?.output ?? r.output).trimmingCharacters(in: .whitespacesAndNewlines)
                return (false, "Der Befehl ging nicht durch: \(String(why.prefix(300)))")
            }
            let out = rc.output.trimmingCharacters(in: .whitespacesAndNewlines)
            return (true, "Befehl über RCON gesendet (dieser Server hat keine Konsolen-Pipe; LuckPerms-Befehle gehen so nicht). Antwort:\n" + (out.isEmpty ? "(leer)" : String(out.prefix(3000))))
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
