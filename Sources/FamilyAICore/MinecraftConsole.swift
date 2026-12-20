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

    /// Weckt einen schlafenden Server und wartet, bis er bereit ist (höchstens ~3 Minuten). lazymc startet ihn, sobald sich jemand
    /// einloggen will; dafür schickt der Server einen Login-Versuch an den lazymc-Port (Label `lazymc.port`, nur auf 127.0.0.1
    /// veröffentlicht). Ein einfaches `docker start` bringt nichts: lazymc legt manuell gestartete Server sofort wieder schlafen.
    /// Der Login-Versuch selbst wird vom Server abgewiesen (kein Spieler, nichts in der Welt).
    static func wake(container: String) async -> (ok: Bool, output: String) {
        await Task.detached { wakeSync(container: container) }.value
    }

    private static func wakeSync(container: String) -> (ok: Bool, output: String) {
        do {
            func state() -> (running: Bool, healthy: Bool) {
                let r = docker(["inspect", "--format", "{{.State.Running}} {{if .State.Health}}{{.State.Health.Status}}{{end}}", container])
                let t = (r?.output ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return (t.hasPrefix("true"), t.hasSuffix("healthy") && !t.hasSuffix("unhealthy") || (t == "true"))
            }
            if state().running && state().healthy { return (true, "läuft schon") }
            if !state().running {
                let lbl = docker(["inspect", "--format", "{{index .Config.Labels \"lazymc.port\"}}", container])?.output.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if let port = UInt16(lbl), let nc = ExternalTool.find("nc") {
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: nc)
                    p.arguments = ["-w", "5", "127.0.0.1", String(port)]
                    let inp = Pipe()
                    p.standardInput = inp
                    p.standardOutput = FileHandle.nullDevice
                    p.standardError = FileHandle.nullDevice
                    guard (try? p.run()) != nil else { return (false, "Der Server konnte nicht geweckt werden (nc nicht startbar).") }
                    let who = whitelistedPlayer(container: container)
                    inp.fileHandleForWriting.write(loginAttempt(port: port, name: who.name, uuid: who.uuid))
                    Thread.sleep(forTimeInterval: 3)
                    try? inp.fileHandleForWriting.close()
                    if p.isRunning { p.terminate() }
                } else if docker(["start", container])?.status != 0 {
                    return (false, "Der Server schläft und ließ sich nicht wecken (kein lazymc-Port, `docker start` schlug fehl).")
                }
            }
            for i in 0..<45 {   // 45 × 4 s
                Thread.sleep(forTimeInterval: 4)
                let st = state()
                if st.running && st.healthy { return (true, "geweckt") }
                if i == 5 && !st.running {
                    return (false, "lazymc hat den Server nicht gestartet (der Login-Versuch wurde abgewiesen). Ein Spieler muss ihn per Beitritt wecken.")
                }
            }
            return (false, "Der Server wurde angestoßen, ist nach 3 Minuten aber noch nicht bereit. Später noch einmal versuchen.")
        }
    }

    /// Name und UUID für den Login-Versuch: lazymc lässt bei aktiver Whitelist nur dort eingetragene Namen starten, deshalb der erste
    /// Eintrag aus der whitelist.json des Servers (liegt im Datenordner, den Docker nach /data einbindet); sonst „lumi_wake“.
    /// lazymc prüft nur den Namen; der Server selbst weist den Versuch ab (kein echter Spieler, keine Anmeldung bei Mojang).
    static func whitelistedPlayer(container: String) -> (name: String, uuid: [UInt8]) {
        let fallback = (name: "lumi_wake", uuid: [UInt8](repeating: 0x4c, count: 16))
        guard let src = docker(["inspect", "--format", "{{range .Mounts}}{{if eq .Destination \"/data\"}}{{.Source}}{{end}}{{end}}", container])?.output
                .trimmingCharacters(in: .whitespacesAndNewlines), !src.isEmpty,
              let data = FileManager.default.contents(atPath: src + "/whitelist.json"),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let first = list.first, let name = first["name"] as? String, let id = first["uuid"] as? String else { return fallback }
        let hex = id.replacingOccurrences(of: "-", with: "")
        guard hex.count == 32, !name.isEmpty, name.count <= 16 else { return fallback }
        var bytes: [UInt8] = []
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            guard let b = UInt8(hex[i..<j], radix: 16) else { return fallback }
            bytes.append(b); i = j
        }
        return (name, bytes)
    }

    /// Handshake (Zustand „Login“) + Login-Start – genug, damit lazymc den Server startet.
    static func loginAttempt(port: UInt16, name: String = "lumi_wake", uuid: [UInt8] = [UInt8](repeating: 0x4c, count: 16)) -> Data {
        func varint(_ n: Int) -> [UInt8] {
            var n = n, out: [UInt8] = []
            repeat { var b = UInt8(n & 0x7f); n >>= 7; if n != 0 { b |= 0x80 }; out.append(b) } while n != 0
            return out
        }
        func string(_ s: String) -> [UInt8] { varint(s.utf8.count) + Array(s.utf8) }
        func packet(_ body: [UInt8]) -> [UInt8] { varint(body.count) + body }
        let handshake = packet(varint(0) + varint(767) + string("127.0.0.1") + [UInt8(port >> 8), UInt8(port & 0xff)] + varint(2))
        let login = packet(varint(0) + string(name) + uuid)
        return Data(handshake + login)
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
