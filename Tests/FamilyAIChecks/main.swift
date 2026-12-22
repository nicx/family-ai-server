import Foundation

// Self-contained checks (XCTest and Swift Testing macros are unavailable with the
// Command Line Tools). Run: swift run FamilyAIChecks
nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var checks = 0
func check(_ ok: Bool, _ msg: String = "", line: Int = #line) {
    checks += 1
    if !ok { failures += 1; print("FEHLER Zeile \(line): \(msg)") }
}
func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T, _ msg: String = "", line: Int = #line) { check(a == b, "\(a) != \(b) \(msg)", line: line) }
func XCTAssertNotEqual<T: Equatable>(_ a: T, _ b: T, line: Int = #line) { check(a != b, "\(a) == \(b)", line: line) }
func XCTAssertGreaterThan<T: Comparable>(_ a: T, _ b: T, line: Int = #line) { check(a > b, "\(a) <= \(b)", line: line) }
func XCTAssertNil<T>(_ a: T?, line: Int = #line) { check(a == nil, "nicht nil", line: line) }
func XCTAssertNotNil<T>(_ a: T?, line: Int = #line) { check(a != nil, "nil", line: line) }
@testable import FamilyAICore

struct FamilyAICoreTests {
    func testBudgetStatus() {
        let iso = ISO8601DateFormatter()
        let now = iso.date(from: "2026-11-24T16:30:00Z")!  // Dienstag
        var k = OpenRouter.KeyStatus(limit: 10, remaining: 6.3, usage: 3.7, reset: "monthly", label: nil)
        XCTAssertEqual(Int((k.fraction! * 100).rounded(.down)), 37)
        XCTAssertEqual(iso.string(from: k.nextReset(after: now)!), "2026-12-01T00:00:00Z")
        k.reset = "weekly"
        XCTAssertEqual(iso.string(from: k.nextReset(after: now)!), "2026-11-30T00:00:00Z")  // Montag
        k.reset = "daily"
        XCTAssertEqual(iso.string(from: k.nextReset(after: now)!), "2026-11-25T00:00:00Z")
        k.reset = nil
        XCTAssertNil(k.nextReset(after: now))
        XCTAssertNil(OpenRouter.KeyStatus(limit: nil, remaining: nil, usage: 5, reset: nil, label: nil).fraction)
        XCTAssertEqual(OpenRouter.KeyStatus(limit: 5, remaining: -1, usage: 6, reset: nil, label: nil).fraction!, 1.0)
    }
    static func runAll() async {
        let t = FamilyAICoreTests()
        t.testChunking(); t.testCosine(); t.testPrivateAddresses(); t.testPasswords(); t.testSpeakable(); t.testUsernames(); t.testDataURL(); t.testDownscaledJPEG(); t.testCompactionSplit(); t.testAffordable()
        t.testMailCurlConfig(); t.testSettingsDefaults(); t.testZdrFilter(); t.testRequestShape(); t.testCacheHints(); t.testCodeModel(); t.testAccountLevel(); t.testPrivacy(); t.testDocuments(); t.testEncryptedKeyStore(); t.testTrustedProxies(); t.testSetupCode(); t.testBudgetStatus()
        do { try await t.testStoreRoundtrip() } catch { check(false, "Store: \(error)") }
        do { try await t.testCompactionFlow() } catch { check(false, "Komprimierung: \(error)") }
        await t.testRunnerHubRoundtrip()
        t.testRunnerDescribeNewTools()
        t.testDocumentFactory(); t.testDocumentFactoryExtra(); t.testCalculator(); t.testWebFetchGuards(); t.testLearningMode(); t.testRunnerFileTools(); t.testMinecraftConsole()
        await t.testRunnerApprovalInChat()
        await t.testStreaming()
        await t.testWebFetchLive()
        await t.testMinecraftWakeLive()
        print("\(checks) Prüfungen, \(failures) Fehler")
        exit(failures == 0 ? 0 : 1)
    }

    func testChunking() {
        let text = (0..<200).map { "Satz Nummer \($0) mit etwas Inhalt." }.joined(separator: " ")
        let chunks = Documents.chunk(text, size: 500, overlap: 50)
        XCTAssertGreaterThan(chunks.count, 5)
        check(chunks.allSatisfy { $0.count <= 520 })
        XCTAssertEqual(Documents.chunk("kurz"), ["kurz"])
        XCTAssertEqual(Documents.chunk(""), [])
    }

    func testCosine() {
        check(abs(Documents.cosine([1, 0], [1, 0]) - 1) < 1e-6)
        check(abs(Documents.cosine([1, 0], [0, 1])) < 1e-6)
        XCTAssertEqual(Documents.cosine([1], [1, 2]), -1)
    }

    func testPrivateAddresses() {
        for ip in ["192.168.1.10", "10.1.2.3", "172.20.0.1", "127.0.0.1", "100.100.1.1", "::1", "fd00::1"] {
            check(Net.isPrivate(ip))
        }
        for ip in ["8.8.8.8", "172.32.0.1", "2a00:1450::1", ""] {
            check(!(Net.isPrivate(ip)))
        }
    }

    func testPasswords() {
        let hash = Auth.hashPassword("geheim123")
        check(Auth.verifyPassword("geheim123", hash: hash))
        check(!(Auth.verifyPassword("falsch", hash: hash)))
        check(!(Auth.verifyPassword("x", hash: "")))
        XCTAssertNotNil(Auth.passwordProblem("kurz"))
        XCTAssertNil(Auth.passwordProblem("lang genug"))
        XCTAssertNotEqual(Auth.randomToken(), Auth.randomToken())
    }

    func testSpeakable() {
        XCTAssertEqual(FamilyServer.speakable("**Hallo** [Welt](https://x.de)\n```\ncode\n```"), "Hallo Welt")
    }

    func testUsernames() {
        check(FamilyServer.validUsername("max.m"))
        check(!(FamilyServer.validUsername("a")))
        check(!(FamilyServer.validUsername("max m")))
    }

    func testStoreRoundtrip() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("family-ai-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try await Store(dataDir: dir)
        var profile = Profile.defaults(for: .child)
        profile.parentalView = true
        let u = try await store.createUser(username: "Kind", displayName: "Kind", role: .child, passwordHash: "h", profile: profile)
        XCTAssertEqual(try await store.userWithHash(username: "kind")?.0.id, u.id, "usernames are case-insensitive")
        // Lernmaterial: Abschriften der Fotos stehen im Systemtext, mehrfach geschickte Fotos zählen einmal, Fehlendes wird gemeldet
        let f1 = try await store.saveFile(userId: u.id, name: "IMG_1.jpeg", mime: "image/jpeg", kind: "image", data: Data([1]), text: "Titel: Buch S. 35 – Hieroglyphen\nSchreiber")
        let f1b = try await store.saveFile(userId: u.id, name: "IMG_1.jpeg", mime: "image/jpeg", kind: "image", data: Data([2]))
        let f2 = try await store.saveFile(userId: u.id, name: "IMG_2.jpeg", mime: "image/jpeg", kind: "image", data: Data([3]))
        func att(_ f: Store.FileRecord) -> Attachment { Attachment(fileId: f.id, name: f.name, mime: f.mime, kind: "image") }
        func m(_ i: Int, _ a: [Attachment]) -> Message { Message(id: "q\(i)", chatId: "c", role: "user", content: "x", attachments: a, meta: MessageMeta(), createdAt: Double(i)) }
        let mat = await ImageTranscripts.section(store: store, history: [m(0, [att(f1), att(f2)]), m(1, [att(f1b)])])
        check(mat.contains("### IMG_1.jpeg (file_id \(f1.id))") && mat.contains("Hieroglyphen"), "older transcript is used when the re-sent photo has none yet")
        check(mat.contains("NOCH NICHT ABGESCHRIEBEN") && mat.contains("IMG_2.jpeg"), "photos without transcript are reported as pending")
        XCTAssertEqual(ImageTranscripts.groups([m(0, [att(f1), att(f2)]), m(1, [att(f1b)])]).map(\.name), ["IMG_1.jpeg", "IMG_2.jpeg"], "same file name is grouped")
        let chat = try await store.createChat(userId: u.id, title: "T", model: "m", mode: "chat", deviceId: nil)
        try await store.addMessage(Message(id: newID(), chatId: chat.id, role: "user", content: "Hallo Welt",
                                           attachments: [], meta: MessageMeta(), createdAt: now()))
        XCTAssertEqual(try await store.messages(chatId: chat.id).count, 1)
        XCTAssertEqual(try await store.chats(userId: u.id, search: "Welt").count, 1)
        XCTAssertEqual(try await store.chats(userId: u.id, search: "nichts").count, 0)
        // Eltern-Übersicht: Kennzahlen aus der Datenbank (ohne Inhalte)
        var am = MessageMeta(model: "anthropic/claude-haiku-5.5"); am.cost = 0.02
        try await store.addMessage(Message(id: newID(), chatId: chat.id, role: "assistant", content: "Antwort", attachments: [], meta: am, createdAt: now()))
        let ov = try await ParentOverview.overview(store: store, userId: u.id, days: 7)
        check(ov.chats == 1 && ov.questions == 1 && ov.activeDays == 1 && ov.perDay.count == 7 && ov.perDay.last?.messages == 1, "Übersicht: \(ov)")
        check(ov.models["anthropic/claude-haiku-5.5"] == 1 && abs(ov.cost - 0.02) < 1e-9 && ov.recent.first?.messages == 2, "Übersicht: Modelle/Kosten/Chats")
        let other = try await ParentOverview.overview(store: store, userId: "gibt-es-nicht", days: 30)
        check(other.questions == 0 && other.perDay.count == 30 && other.activeDays == 0, "Übersicht: leer")
        let tr = try await ParentOverview.transcript(store: store, userId: u.id, firstName: "Kind", days: 7)
        check(tr.contains("Kind: Hallo Welt") && tr.contains("KI: Antwort"), "Transkript: \(tr)")
        check(ParentOverview.reportPrompt(firstName: "Leo", days: 7).contains("Leo") && ParentOverview.reportPrompt(firstName: "Leo", days: 7).contains("## Auffälliges"), "Berichts-Prompt")
        let m = try await store.addMemory(userId: u.id, content: "mag Fahrräder")
        XCTAssertEqual(try await store.memories(userId: u.id).first?.id, m.id)
        try await store.deleteUser(id: u.id)
        XCTAssertEqual(try await store.chats(userId: u.id).count, 0, "cascade delete")
        var s = try await store.settings()
        s.aiName = "Nova"
        try await store.saveSettings(s)
        XCTAssertEqual(try await store.settings().aiName, "Nova")
    }

    func testRunnerHubRoundtrip() async {
        let hub = RunnerHub()
        async let result = hub.execute(deviceId: "d1", tool: "read_file", args: ["path": "a.txt"], chatTitle: nil, timeout: 5)
        let job = await hub.poll(deviceId: "d1", timeout: 5)
        XCTAssertEqual(job?.tool, "read_file")
        let accepted = await hub.complete(deviceId: "d1", jobId: job!.id, result: .init(ok: true, output: "inhalt"))
        check(accepted)
        let r = await result
        XCTAssertEqual(r.output, "inhalt")
        let foreign = await hub.complete(deviceId: "d2", jobId: "x", result: .init(ok: true, output: ""))
        check(!(foreign))
        // Offline at once: connection dropped (task cancelled) or runner says goodbye.
        let lost = Task { await hub.poll(deviceId: "d9", timeout: 30) }
        try? await Task.sleep(nanoseconds: 200_000_000)
        check(await hub.isOnline("d9"), "waiting poll counts as online")
        lost.cancel(); _ = await lost.value
        try? await Task.sleep(nanoseconds: 200_000_000)
        check(!(await hub.isOnline("d9")), "dropped connection = offline at once")
        let bye = Task { await hub.poll(deviceId: "d8", timeout: 30) }
        try? await Task.sleep(nanoseconds: 200_000_000)
        await hub.goOffline(deviceId: "d8"); _ = await bye.value
        check(!(await hub.isOnline("d8")), "goodbye = offline at once")
        let again = Task { await hub.poll(deviceId: "d8", timeout: 30) }
        try? await Task.sleep(nanoseconds: 200_000_000)
        check(await hub.isOnline("d8"), "back online after reconnect")
        again.cancel(); _ = await again.value
        // Poll that runs out normally (longer than the 6 s window): the gap before the next poll must not look offline.
        _ = await hub.poll(deviceId: "d7", timeout: 6.5)
        check(await hub.isOnline("d7"), "no offline gap after a poll timed out")
    }

    func testRunnerDescribeNewTools() {
        func d(_ tool: String, _ a: [String: String]) -> (title: String, text: String) {
            let json = try! JSONSerialization.data(withJSONObject: ["id": "j", "tool": tool, "args": a])
            return RunnerHub.describe(try! JSONDecoder().decode(RunnerHub.Job.self, from: json))
        }
        check(d("move_file", ["from": "a.txt", "to": "b/a.txt"]).text == "a.txt → b/a.txt", "move_file card text")
        check(d("delete_file", ["path": "x.txt"]).title == "Datei löschen", "delete_file card title")
        check(d("make_dir", ["path": "neu"]).title == "Ordner anlegen", "make_dir card title")
        check(d("search_files", ["name": "*.py"]).text == "*.py", "search_files card text")
    }

    func testRunnerApprovalInChat() async {
        actor Cards { var ids: [String] = []; func add(_ id: String) { ids.append(id) }; var count: Int { ids.count } }
        let cards = Cards()
        let hub = RunnerHub()
        async let result = hub.execute(deviceId: "a", tool: "run_command", args: ["command": "ls"], chatTitle: nil, timeout: 10,
                                       onAsk: { job in await cards.add(job.id) })
        let job = await hub.poll(deviceId: "a", timeout: 5)!
        let first = await hub.ask(deviceId: "a", jobId: job.id, wait: 0.2)
        XCTAssertEqual(first, "pending")
        let again = await hub.ask(deviceId: "a", jobId: job.id, wait: 0.2)
        XCTAssertEqual(again, "pending")
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(await cards.count, 1, "card is shown exactly once")
        let open = await hub.openApprovals()
        XCTAssertEqual(open.count, 1, "asked job is listed for other windows")
        XCTAssertEqual(open.first?.deviceId, "a")
        let stranger = await hub.ask(deviceId: "b", jobId: job.id, wait: 0.1)
        XCTAssertEqual(stranger, "deny")
        Task { try? await Task.sleep(nanoseconds: 200_000_000); _ = await hub.decide(jobId: job.id, allow: true) }
        let allowed = await hub.ask(deviceId: "a", jobId: job.id, wait: 5)
        XCTAssertEqual(allowed, "allow")
        let twice = await hub.decide(jobId: job.id, allow: false)
        check(!twice, "decision cannot be changed")
        let decided = await hub.openApprovals()
        check(decided.isEmpty, "answered job is no longer open")
        _ = await hub.complete(deviceId: "a", jobId: job.id, result: .init(ok: true, output: "x"))
        _ = await result
        let gone = await hub.ask(deviceId: "a", jobId: job.id, wait: 0.1)
        XCTAssertEqual(gone, "deny", "finished job = no approval")
    }

    func testMailCurlConfig() {
        let plain = Mailer.curlConfig(.init(host: "relay.local", port: 25), sender: "a@x", recipient: "b@y", messageFile: "/tmp/m")
        check(plain.contains("url = \"smtp://relay.local:25\""), "plain url")
        check(!plain.contains("ssl-reqd") && !plain.contains("user ="), "plain has no TLS/auth")
        let start = Mailer.curlConfig(.init(host: "mail.x", port: 587, security: .starttls, user: "u", password: #"p"a\b"#),
                                      sender: "a@x", recipient: "b@y", messageFile: "/tmp/m")
        check(start.contains("ssl-reqd"), "starttls requires TLS")
        check(start.contains(#"user = "u:p\"a\\b""#), "password quoted for curl config")
        let tls = Mailer.curlConfig(.init(host: "mail.x", port: 465, security: .tls), sender: "a@x", recipient: "b@y", messageFile: "/tmp/m")
        check(tls.contains("smtps://mail.x:465"), "implicit TLS uses smtps")
        let msg = Mailer.message(sender: "a@x", recipient: "b@y", subject: "Grüße", body: "Zeile 1\nZeile 2")
        check(msg.contains("Subject: =?UTF-8?B?"), "encoded subject")
        check(msg.contains("Zeile 1\r\nZeile 2\r\n"), "CRLF body")
    }

    func testPrivacy() {
        check(ChatEngine.firstName("Erika Mustermann") == "Erika", "first name only")
        check(ChatEngine.firstName("  Alex   von Beispiel ") == "Alex", "first name ignores extra spaces")
        check(ChatEngine.firstName("Robin") == "Robin" && ChatEngine.firstName("") == "", "single / empty name")
        let id = "7C1F2D9A-1111-2222-3333-444455556666"
        let p = ChatEngine.pseudonym(id)
        check(p == ChatEngine.pseudonym(id) && p != ChatEngine.pseudonym(id + "x"), "pseudonym stable and distinct")
        check(p.hasPrefix("u_") && p.count == 18 && !p.contains("7C1F") && !p.lowercased().contains("7c1f2d9a"), "pseudonym hides the id")
    }

    func testDocuments() {
        let xml = "<w:document><w:body><w:p><w:r><w:t>Hallo &amp; Welt</w:t></w:r></w:p><w:p><w:r><w:t>Zeile</w:t></w:r><w:tab/><w:r><w:t>zwei</w:t></w:r></w:p></w:body></w:document>"
        check(Documents.xmlText(xml) == "Hallo & Welt\nZeile\tzwei", "xmlText: paragraphs, tabs and entities")
        check(Documents.xmlText("<text:p>Eins</text:p><text:p>a<text:s/>b</text:p>") == "Eins\na b", "xmlText: OpenDocument")
        check(Documents.extractText(data: Data("Notiz".utf8), name: "n.txt", mime: "text/plain") == "Notiz", "plain text passes through")
        // Minimal hand-written PDF (viewers rebuild the missing xref table).
        let pdf = "%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n"
            + "3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 100]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>endobj\n"
            + "4 0 obj<</Length 44>>stream\nBT /F1 12 Tf 20 50 Td (Hallo PDF) Tj ET\nendstream endobj\n"
            + "5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>endobj\ntrailer<</Root 1 0 R/Size 6>>\n%%EOF\n"
        let pdfText = Documents.extractText(data: Data(pdf.utf8), name: "a.pdf", mime: "application/pdf") ?? ""
        check(pdfText.contains("Hallo PDF"), "PDF text extracted: \(pdfText)")
        // DOCX = ZIP with word/document.xml (built with the system zip tool).
        if let zip = ExternalTool.find("zip") {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("family-ai-docx-\(newID())")
            try? FileManager.default.createDirectory(at: dir.appendingPathComponent("word"), withIntermediateDirectories: true)
            try? Data(xml.utf8).write(to: dir.appendingPathComponent("word/document.xml"))
            let out = dir.appendingPathComponent("t.docx")
            let z = Process(); z.executableURL = URL(fileURLWithPath: zip); z.currentDirectoryURL = dir
            z.arguments = ["-q", "-r", out.path, "word"]; z.standardOutput = FileHandle.nullDevice
            if (try? z.run()) != nil { z.waitUntilExit() }
            if let d = try? Data(contentsOf: out) {
                let t = Documents.extractText(data: d, name: "t.docx", mime: "application/vnd.openxmlformats-officedocument.wordprocessingml.document") ?? ""
                check(t.contains("Hallo & Welt"), "DOCX text extracted: \(t)")
            }
            try? FileManager.default.removeItem(at: dir)
        }
        check(Documents.extractText(data: Data(), name: "x.bin", mime: "application/octet-stream") == nil, "unknown type rejected")
    }

    /// Streams from a tiny local fake of the OpenRouter SSE endpoint (python3), on macOS and Linux alike.
    func testStreaming() async {
        guard let py = ExternalTool.find("python3") else { print("python3 fehlt – Streaming-Prüfung übersprungen"); return }
        let script = """
        import http.server, json, time
        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def do_POST(self):
                n = int(self.headers.get('Content-Length', 0)); self.rfile.read(n)
                if self.headers.get('Authorization') == 'Bearer bad':
                    b = json.dumps({"error": {"message": "kaputt"}}).encode()
                    self.send_response(401); self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b); return
                self.send_response(200); self.send_header('Content-Type', 'text/event-stream'); self.end_headers()
                for t in ["Hal", "lo ", "Welt"]:
                    self.wfile.write(('data: ' + json.dumps({"choices": [{"delta": {"content": t}}]}) + '\\r\\n\\r\\n').encode()); self.wfile.flush(); time.sleep(0.05)
                self.wfile.write(('data: ' + json.dumps({"choices": [{"delta": {}, "finish_reason": "stop"}], "usage": {"prompt_tokens": 3, "completion_tokens": 4}}) + '\\n\\n').encode())
                self.wfile.write(b'data: [DONE]\\n\\n'); self.wfile.flush()
        http.server.ThreadingHTTPServer(('127.0.0.1', 18391), H).serve_forever()
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: py)
        p.arguments = ["-c", script]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { check(false, "Fake-Server startet nicht"); return }
        defer { p.terminate() }
        try? await Task.sleep(nanoseconds: 800_000_000)
        let or = OpenRouter(baseURL: URL(string: "http://127.0.0.1:18391/api/v1")!)
        var text = "", finish: String?, usage: Usage?
        do {
            for try await ev in or.streamChat(key: "good", body: ["model": "x", "messages": []]) {
                switch ev {
                case .text(let t): text += t
                case .finished(_, let f, let u): finish = f; usage = u
                default: break
                }
            }
        } catch { check(false, "Streaming: \(error)") }
        XCTAssertEqual(text, "Hallo Welt", "SSE text assembled")
        XCTAssertEqual(finish ?? "", "stop")
        XCTAssertEqual(usage?.completionTokens ?? 0, 4)
        do {
            for try await _ in or.streamChat(key: "bad", body: ["model": "x", "messages": []]) {}
            check(false, "Fehlerstatus muss werfen")
        } catch let e as OpenRouterError {
            check(e.status == 401 && e.message.contains("kaputt"), "error status and message: \(e.status) \(e.message)")
        } catch { check(false, "falscher Fehlertyp: \(error)") }
    }

    func testEncryptedKeyStore() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("family-ai-ks-\(newID())")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("keys.enc")
        let master = "ein-ausreichend-langer-master-key-123"
        guard let ks = try? EncryptedKeyStore(url: url, masterKey: master) else { check(false, "init"); return }
        check(ks.get("u1") == nil && !ks.isLocked, "empty store is not locked")
        check(ks.set("sk-or-geheim-1", for: "u1") && ks.set("sk-or-geheim-2", for: "u2"), "set")
        check(ks.get("u1") == "sk-or-geheim-1" && ks.get("u2") == "sk-or-geheim-2", "roundtrip")
        let raw = (try? Data(contentsOf: url)) ?? Data()
        check(!raw.isEmpty && String(decoding: raw, as: UTF8.self).range(of: "geheim") == nil, "file holds no plaintext")
        check(((try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions]) as? Int) == 0o600, "mode 0600")
        // A new instance with the same master key reads it.
        let again = try? EncryptedKeyStore(url: url, masterKey: master)
        check(again?.get("u2") == "sk-or-geheim-2", "persisted")
        // Wrong master key: locked, no reads, and the file stays untouched.
        let wrong = try? EncryptedKeyStore(url: url, masterKey: "ein-ganz-anderer-master-key-456")
        check(wrong?.isLocked == true && wrong?.get("u1") == nil, "wrong key is locked")
        check(wrong?.set("x", for: "u3") == false && wrong?.delete("u1") == false, "locked store refuses writes")
        check((try? Data(contentsOf: url)) == raw, "file untouched by the wrong key")
        check(again?.get("u1") == "sk-or-geheim-1", "right key still works afterwards")
        check(ks.delete("u1") && ks.get("u1") == nil && ks.get("u2") == "sk-or-geheim-2", "delete")
        check(ks.set("", for: "u2") && ks.get("u2") == nil, "empty value deletes")
        // Tampering is detected.
        var bad = (try? Data(contentsOf: url)) ?? Data()
        if !bad.isEmpty { bad[bad.count - 1] ^= 0xFF; try? bad.write(to: url) }
        check((try? EncryptedKeyStore(url: url, masterKey: master))?.isLocked == true, "tampered file is rejected")
        // Master key rules.
        check((try? EncryptedKeyStore(url: url, masterKey: "kurz")) == nil, "short master key rejected")
        let keyFile = dir.appendingPathComponent("master")
        try? "  \(master)\n".write(to: keyFile, atomically: true, encoding: .utf8)
        check(EncryptedKeyStore.masterKey(environment: ["FAMILY_AI_MASTER_KEY_FILE": keyFile.path]) == master, "master key from secret file")
        check(EncryptedKeyStore.masterKey(environment: ["FAMILY_AI_MASTER_KEY": master]) == master, "master key from environment")
        check(EncryptedKeyStore.masterKey(environment: [:]) == nil, "no master key")
    }

    func testTrustedProxies() {
        let net = IPRange.list("172.29.0.0/16, 10.9.8.7 fd12::/16")!
        check(net.count == 3 && IPRange.list("172.29.0.0/99") == nil && IPRange.list("kein-ip") == nil, "list parsing")
        check(net[0].contains("172.29.5.9") && net[0].contains("::ffff:172.29.0.2") && !net[0].contains("172.30.0.1"), "CIDR /16")
        check(net[1].contains("10.9.8.7") && !net[1].contains("10.9.8.8"), "single address")
        check(net[2].contains("fd12:aaaa::1") && !net[2].contains("fd13::1") && !net[2].contains("172.29.0.1"), "IPv6 and family mismatch")
        check(IPRange("10.0.0.0/13")!.contains("10.7.255.255") && !IPRange("10.0.0.0/13")!.contains("10.8.0.0"), "non-byte prefix")
        // Without trusted proxies only the local machine counts (as before).
        check(Net.clientIP(peer: "203.0.113.5", forwardedFor: "10.0.0.1", trusted: []) == "203.0.113.5", "direct client cannot spoof")
        check(Net.clientIP(peer: "127.0.0.1", forwardedFor: "198.51.100.4", trusted: []) == "198.51.100.4", "local proxy still trusted")
        // Docker: the proxy container is in the trusted range, the client's address comes from the header.
        check(Net.clientIP(peer: "172.29.0.2", forwardedFor: "198.51.100.4", trusted: net) == "198.51.100.4", "proxy container trusted")
        check(Net.clientIP(peer: "172.29.0.2", forwardedFor: "198.51.100.4", trusted: []) == "172.29.0.2", "proxy not trusted without the setting")
        check(Net.clientIP(peer: "172.29.0.2", forwardedFor: "10.0.0.5, 198.51.100.4", trusted: net) == "198.51.100.4", "spoofed left entries ignored")
        check(Net.clientIP(peer: "172.29.0.2", forwardedFor: "198.51.100.4, 172.29.0.7", trusted: net) == "198.51.100.4", "chain of proxies")
        check(Net.clientIP(peer: "172.29.0.2", forwardedFor: nil, trusted: net) == "172.29.0.2", "no header")
        check(!Net.isPrivate(Net.clientIP(peer: "172.29.0.2", forwardedFor: "198.51.100.4", trusted: net)), "outside client is not private")
    }

    func testSetupCode() {
        let c = Auth.newSetupCode()
        check(c.count == 9 && c.dropFirst(4).first == "-" && c != Auth.newSetupCode(), "format and randomness: \(c)")
        check(Auth.setupCodeMatches(c, c) && Auth.setupCodeMatches(c.lowercased().replacingOccurrences(of: "-", with: " "), c), "case and separator insensitive")
        check(!Auth.setupCodeMatches("AAAA-AAAA", "AAAA-AAAB") && !Auth.setupCodeMatches("", c) && !Auth.setupCodeMatches(c + "X", c), "mismatches")
    }

    func testZdrFilter() {
        func m(_ id: String) -> ModelInfo {
            ModelInfo(id: id, name: id, contextLength: nil, inputModalities: ["text"], outputModalities: ["text"],
                      supportsTools: false, promptPrice: nil, completionPrice: nil, voices: [])
        }
        let all = [m("a/with-zdr"), m("b/without")]
        check(ModelCatalog.zdrOnly(all, zdr: ["a/with-zdr"]).map(\.id) == ["a/with-zdr"], "models without ZDR provider are hidden")
        check(ModelCatalog.zdrOnly(all, zdr: []).count == 2, "unknown ZDR list hides nothing")
    }

    func testRequestShape() {
        let body: [String: Any] = ["model": "m/x", "max_tokens": 10, "stream": true, "messages": [
            ["role": "system", "content": "geheimer Text"],
            ["role": "user", "content": [["type": "text", "text": "hallo"], ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,AAAA"]]]],
            ["role": "assistant", "content": NSNull(), "tool_calls": [["id": "1"], ["id": "2"]]],
            ["role": "tool", "tool_call_id": "1", "content": "ok"]]]
        let s = OpenRouter.requestShape(body)
        check(s.contains("Nachrichten 4, Bilder 1") && s.contains("tool_calls 2") && s.contains("tool_call_id") && s.contains("ohne Inhalt"), "request shape lists roles, images, tool calls")
        check(!s.contains("geheimer") && !s.contains("hallo"), "request shape contains no chat content")
    }

    func testCacheHints() {
        let a = ChatEngine.cacheHints(model: "anthropic/claude-sonnet-5.5", chatId: "chat-1")
        let b = ChatEngine.cacheHints(model: "openai/gpt-6.2-sol", chatId: "chat-1")
        check(a["cache_control"] != nil && b["cache_control"] == nil, "cache breakpoint only for Anthropic")
        let sid = a["session_id"] as? String ?? ""
        check(sid == b["session_id"] as? String && !sid.contains("chat-1"), "session id stable per chat and pseudonymous")
        let order = (a["provider"] as? [String: Any])?["order"] as? [String]
        check(order == ["amazon-bedrock", "google-vertex"] && b["provider"] == nil, "fixed provider order only for Anthropic")
        let u = OpenRouter.parseUsage(["prompt_tokens": 100, "prompt_tokens_details": ["cached_tokens": 90, "cache_write_tokens": 8]])
        check(u.cachedTokens == 90 && u.cacheWriteTokens == 8, "cache hits are read from usage")
    }

    func testCodeModel() {
        var s = GlobalSettings(); var p = Profile()
        check(FamilyServer.codeModelId(p, s).isEmpty, "no coding model by default")
        s.codeModel = "a/family"
        check(FamilyServer.codeModelId(p, s) == "a/family", "family coding model applies")
        p.codeModel = "b/own"
        check(FamilyServer.codeModelId(p, s) == "b/own", "own coding model wins")
        let back = try? JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(p))
        check(back?.codeModel == "b/own", "own coding model is stored")
    }

    func testAccountLevel() {
        check(BudgetMonitor.accountLevel(remaining: 12, warnBelow: 3, rejected: false) == 0, "enough credit")
        check(BudgetMonitor.accountLevel(remaining: 2.9, warnBelow: 3, rejected: false) == 1, "low credit warns")
        check(BudgetMonitor.accountLevel(remaining: 0.3, warnBelow: 3, rejected: false) == 2, "nearly empty")
        check(BudgetMonitor.accountLevel(remaining: 0.51, warnBelow: 3, rejected: true) == 2, "rejected while low = used up")
        check(BudgetMonitor.accountLevel(remaining: 17, warnBelow: 3, rejected: true) == 0, "rejection with enough credit is not the account")
        func key(_ rest: Double, _ rejected: Bool = false) -> Int { BudgetMonitor.keyLevel(limit: 30, remaining: rest, threshold: 0.8, rejected: rejected) }
        check(key(10) == 0 && key(5) == 1, "Budget: unter der Schwelle nichts, darüber Warnung")
        check(key(0) == 2 && key(-0.2) == 2, "Budget aufgebraucht")
        check(key(0.3) == 2, "praktisch leer = aufgebraucht")
        check(key(3, true) == 2, "abgelehnt über der Schwelle = aufgebraucht")
        check(key(20, true) == 0, "Ablehnung mit viel Rest liegt nicht am Schlüssel")
    }

    func testSettingsDefaults() {
        let s = GlobalSettings()
        check(!s.defaultModel.isEmpty && !s.escalationModel.isEmpty, "default and escalation model set")
        // Defaults must work with "no retention" (ZDR): Gemini image/embedding models are rejected by it.
        check(s.imageModel == "microsoft/mai-image-2.7-flash" && s.embedModel == "openai/text-embedding-3-large"
              && s.ttsModel == "microsoft/mai-voice-2.1-flash" && s.sttModel == "openai/whisper-large-v3-turbo", "ZDR-capable default models")
        // Older settings (incl. the removed "catalog" key) decode with the defaults.
        let old = try! JSONDecoder().decode(GlobalSettings.self, from: Data(#"{"aiName":"Nova","catalog":[]}"#.utf8))
        check(old.aiName == "Nova" && old.smtpSecurity == "none" && old.defaultModel == s.defaultModel, "old settings decode")
    }

    static let sampleMarkdown = """
    # Physik KA 1 – Lernzettel

    Das ist ein **wichtiger** Absatz mit *Kursiv* und `Code`. Umlaute: ä ö ü Ä Ö Ü ß € – „Zitat“.

    ## Begriffe

    - Beobachtung
      - Unterpunkt mit **Fett**
    - Hypothese

    1. Erster Schritt
    2. Zweiter Schritt

    1. Neue Liste
    2. Noch ein Punkt

    | Größe | Zeichen | Einheit |
    |---|---|---|
    | Frequenz | f | Hz |
    | Zeit | t | s |
    | Wert | 3,5 | =B2*2 |

    ---

    ## Zweite Folie

    Ein Satz.
    """

    func testDocumentFactory() {
        for fmt in DocumentFactory.formats where fmt != "ics" && fmt != "svg" {   // ics/svg brauchen eigene Tabellen (testDocumentFactoryExtra)
            do {
                let out = try DocumentFactory.make(format: fmt, title: "Test", content: Self.sampleMarkdown)
                check(out.data.count > 20, "\(fmt) nicht leer")
                if ["docx", "xlsx", "pptx"].contains(fmt) {
                    check(out.data.prefix(4) == Data([0x50, 0x4B, 0x03, 0x04]), "\(fmt) ist ein ZIP")
                    check(out.data.suffix(22).prefix(4) == Data([0x50, 0x4B, 0x05, 0x06]), "\(fmt) hat ein ZIP-Ende")
                }
                if fmt == "xlsx" || fmt == "pptx" {
                    // Rückweg: hochgeladene Excel-/PowerPoint-Dateien müssen als Text lesbar sein (nutzt `unzip`)
                    let back = Documents.extractText(data: out.data, name: "x.\(fmt)", mime: out.mime) ?? ""
                    if fmt == "xlsx" { check(back.contains("Frequenz") && back.contains("| Wert | 3.5 | =B2*2 |") && back.contains("## Begriffe"), "xlsx lesbar: \(back)") }
                    else { check(back.contains("## Folie 1") && back.contains("Physik KA 1") && back.contains("Beobachtung"), "pptx lesbar: \(back)") }
                }
                if fmt == "pdf" {
                    check(String(decoding: out.data.prefix(8), as: UTF8.self).hasPrefix("%PDF-1.4"), "pdf Kopf")
                    check(String(decoding: out.data.suffix(8), as: UTF8.self).contains("%%EOF"), "pdf Ende")
                }
                if let dir = ProcessInfo.processInfo.environment["FAMILY_AI_DOC_OUT"] {
                    try? out.data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("test.\(out.ext)"))
                    if fmt == "pptx", let o2 = try? DocumentFactory.make(format: "pptx", title: "T", content: "## Wichtige Begriffe\n\n- Beobachtung: etwas **genau** ansehen\n  - Unterpunkt\n- Hypothese\n1. Eins\n2. Zwei\n\n| A | B |\n|---|---|\n| 1 | 2 |\n") {
                        try? o2.data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("slide2.pptx"))
                    }
                }
            } catch { check(false, "\(fmt): \(error)") }
        }
        check((try? DocumentFactory.make(format: "exe", title: "", content: "x")) == nil, "unbekanntes Format wird abgelehnt")
        check((try? DocumentFactory.make(format: "docx", title: "", content: "  ")) == nil, "leerer Inhalt wird abgelehnt")
        check(!DocumentFactory.fileName("../../etc/passwd", title: "", ext: "docx").contains("/"), "kein Pfad im Dateinamen")
        XCTAssertEqual(Markdown.plain(Markdown.inline("2*3 und **fett**")), "2*3 und fett")
        XCTAssertEqual(Markdown.plain(Markdown.inline("a *b* c")), "a b c")
        check(!DocumentFactory.fileName("a/b\\c:d", title: "", ext: "pdf").contains("/"), "keine Pfadtrenner im Dateinamen")
        XCTAssertEqual(DocumentFactory.fileName("Plan.docx", title: "", ext: "docx"), "Plan.docx")
        XCTAssertEqual(DocumentFactory.nextVersionName(of: "Lernzettel.docx"), "Lernzettel (2)")
        XCTAssertEqual(DocumentFactory.nextVersionName(of: "Lernzettel (2).docx"), "Lernzettel (3)")
        XCTAssertEqual(DocumentFactory.nextVersionName(of: "KA (Physik).pdf"), "KA (Physik) (2)")
        XCTAssertEqual(ZipWriter.crc32(Data("123456789".utf8)), 0xCBF43926)
        XCTAssertEqual(XlsxWriter.col(0), "A"); XCTAssertEqual(XlsxWriter.col(26), "AA")
        XCTAssertEqual(XlsxWriter.number("3,5"), 3.5); XCTAssertEqual(XlsxWriter.number("1.250,75"), 1250.75)
        XCTAssertNil(XlsxWriter.number("0123")); XCTAssertNil(XlsxWriter.number("abc"))
    }

    static let chartMarkdown = "Diagramm: balken\n\n| Fach | Alex | Erika |\n|---|---|---|\n| Mathe | 2,5 | 1,7 |\n| Deutsch | 3 | 2 |\n| Physik | 1,5 | 3,5 |\n"
    static let icsMarkdown = "| Titel | Beginn | Ende | Ort | Wiederholung |\n|---|---|---|---|---|\n| Physik KA 1 | 2026-12-03 | | Schule | |\n| Training, Halle 2 | 05.12.2026 17:30 | 05.12.2026 19:00 | Sporthalle | wöchentlich |\n"

    func testDocumentFactoryExtra() {
        do {
            let svg = try DocumentFactory.make(format: "svg", title: "Noten", content: Self.chartMarkdown)
            let t = String(decoding: svg.data, as: UTF8.self)
            check(t.hasPrefix("<svg") && t.contains("Mathe") && t.contains("2,5") && t.hasSuffix("</svg>\n"), "svg Balken")
            for kind in ["linie", "kreis"] {
                let o = try DocumentFactory.make(format: "svg", title: "", content: Self.chartMarkdown.replacingOccurrences(of: "balken", with: kind))
                check(String(decoding: o.data, as: UTF8.self).contains("<svg"), "svg \(kind)")
            }
            let ics = String(decoding: try DocumentFactory.make(format: "ics", title: "Schule", content: Self.icsMarkdown).data, as: UTF8.self)
            check(ics.contains("BEGIN:VCALENDAR") && ics.contains("DTSTART;VALUE=DATE:20261203") && ics.contains("DTEND;VALUE=DATE:20261204"), "ics ganztägig, Ende exklusiv")
            check(ics.contains("DTSTART:20261205T173000") && ics.contains("DTEND:20261205T190000") && ics.contains("RRULE:FREQ=WEEKLY"), "ics mit Uhrzeit und Wiederholung")
            check(ics.contains("SUMMARY:Training\\, Halle 2") && ics.contains("\r\n"), "ics Maskierung und CRLF")
            let html = String(decoding: try DocumentFactory.make(format: "html", title: "T", content: Self.sampleMarkdown).data, as: UTF8.self)
            check(html.contains("<h1>") && html.contains("<table>") && html.contains("<ol>") && html.contains("<ul>") && html.contains("<strong>wichtiger</strong>"), "html")
            check(!html.contains("<script"), "html ohne Skript")
            if let dir = ProcessInfo.processInfo.environment["FAMILY_AI_DOC_OUT"] {
                try? svg.data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("test.svg"))
                try? Data(ics.utf8).write(to: URL(fileURLWithPath: dir).appendingPathComponent("test.ics"))
                try? Data(html.utf8).write(to: URL(fileURLWithPath: dir).appendingPathComponent("test.html"))
            }
        } catch { check(false, "Extra-Formate: \(error)") }
        check((try? DocumentFactory.make(format: "ics", title: "", content: "nur Text")) == nil, "ics ohne Tabelle wird abgelehnt")
        check((try? DocumentFactory.make(format: "svg", title: "", content: "nur Text")) == nil, "svg ohne Tabelle wird abgelehnt")
        let esc = HtmlWriter.build(title: "<b>", blocks: Markdown.parse("<script>alert(1)</script>"))
        check(!esc.contains("<script>") && esc.contains("&lt;script&gt;"), "html maskiert Eingaben")
    }

    func testCalculator() {
        func calc(_ e: String, deg: Bool = true) -> String { (try? Calculator.run(e, degrees: deg)) ?? "FEHLER" }
        XCTAssertEqual(calc("2+3*4"), "2+3*4 = 14")
        XCTAssertEqual(calc("(2+3)*4"), "(2+3)*4 = 20")
        XCTAssertEqual(calc("2^3^2"), "2^3^2 = 512")
        XCTAssertEqual(calc("-2^2"), "-2^2 = -4")
        XCTAssertEqual(calc("2**10"), "2**10 = 1024")
        XCTAssertEqual(calc("sqrt(16)+5!"), "sqrt(16)+5! = 124")
        XCTAssertEqual(calc("sin(30)"), "sin(30) = 0,5")
        XCTAssertEqual(calc("sin(pi/6)", deg: false), "sin(pi/6) = 0,5")
        XCTAssertEqual(calc("0.1+0.2"), "0.1+0.2 = 0,3")
        XCTAssertEqual(calc("mean(2,3,5,8)"), "mean(2,3,5,8) = 4,5")
        XCTAssertEqual(calc("median(5,1,9,3)"), "median(5,1,9,3) = 4")
        check(calc("stdev(2,4,4,4,5,5,7,9)").hasSuffix("= 2,1380899353"), "stdev: \(calc("stdev(2,4,4,4,5,5,7,9)"))")
        XCTAssertEqual(calc("round(3.14159, 2)"), "round(3.14159, 2) = 3,14")
        XCTAssertEqual(calc("m = 2.5; v = 3; 0.5*m*v^2"), "m = 2,5\nv = 3\n0.5*m*v^2 = 11,25\nErgebnis: 11,25")
        XCTAssertEqual(calc("2(3+4)"), "2(3+4) = 14")
        XCTAssertEqual(calc("10 % 3"), "10 % 3 = 1")
        XCTAssertEqual(calc("1/0"), "FEHLER")
        XCTAssertEqual(calc("sqrt(-1)"), "FEHLER")
        XCTAssertEqual(calc("200!"), "FEHLER")
        XCTAssertEqual(calc("10^1000"), "FEHLER")
        XCTAssertEqual(calc("system('ls')"), "FEHLER")
        XCTAssertEqual(calc("foo(1)"), "FEHLER")
        XCTAssertEqual(calc("2+"), "FEHLER")
        XCTAssertEqual(calc("((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((1))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))"), "FEHLER")
    }

    func testWebFetchGuards() {
        for ip in ["127.0.0.1", "10.0.0.5", "192.168.2.1", "169.254.169.254", "0.0.0.0", "100.64.1.1", "172.16.5.5", "::1", "fe80::1", "fd00::1", "::ffff:192.168.1.1", "224.0.0.1", "ff02::1"] {
            check(WebFetch.isForbidden(ip: ip), "\(ip) muss gesperrt sein")
        }
        for ip in ["8.8.8.8", "93.184.216.34", "2606:2800:220:1:248:1893:25c8:1946"] { check(!WebFetch.isForbidden(ip: ip), "\(ip) ist öffentlich") }
        for bad in ["file:///etc/passwd", "ftp://example.org/x", "javascript:alert(1)", "http://user:pw@example.org/", "http://example.org:22/", "", "nicht-url"] {
            check((try? WebFetch.validate(bad)) == nil, "\(bad) muss abgelehnt werden")
        }
        check((try? WebFetch.validate("https://example.org/seite?x=1")) != nil, "normale Adresse ok")
        let (title, text) = WebFetch.htmlToText("<html><head><title>Hallo &amp; Welt</title><style>p{}</style></head><body><nav>Menü</nav><h1>Überschrift</h1><p>Ein <b>Absatz</b> mit &auml;&#246;.</p><script>evil()</script><ul><li>eins</li><li>zwei</li></ul></body></html>")
        XCTAssertEqual(title, "Hallo & Welt")
        check(text.contains("## Überschrift") && text.contains("Ein Absatz mit äö.") && text.contains("- eins") && !text.contains("evil") && !text.contains("Menü"), "htmlToText: \(text)")
    }

    func testLearningMode() {
        var p = Profile()
        check(p.learning(role: .child) && !p.learning(role: .parent), "Standard: Kinder an, Eltern aus")
        p.learningMode = false; check(!p.learning(role: .child), "explizit aus")
        p.learningMode = true; check(p.learning(role: .admin), "explizit an")
        let old = try! JSONDecoder().decode(Profile.self, from: Data(#"{"images":true}"#.utf8))
        check(old.learningMode == nil && old.learning(role: .child), "alte Profile: Rollen-Standard")
        let enc = try! JSONEncoder().encode(p)
        check(try! JSONDecoder().decode(Profile.self, from: enc).learningMode == true, "Roundtrip")
    }

    /// Echter Abruf, nur mit FAMILY_AI_NET_TEST=1 (braucht Internet).
    func testWebFetchLive() async {
        guard ProcessInfo.processInfo.environment["FAMILY_AI_NET_TEST"] == "1" else { return }
        do {
            let p = try await WebFetch.fetch("http://example.com/")      // leitet ggf. auf https weiter
            check(p.text.contains("Example Domain") || p.title.contains("Example"), "Live-Abruf: \(p.title) \(p.text.prefix(80))")
        } catch { check(false, "Live-Abruf: \(error)") }
        for bad in ["http://localhost/", "http://127.0.0.1:8080/", "http://192.168.2.1/", "http://[::1]/", "http://169.254.169.254/latest/meta-data/"] {
            do { _ = try await WebFetch.fetch(bad); check(false, "\(bad) wurde NICHT blockiert") } catch { check(true) }
        }
    }

    func testRunnerFileTools() {
        XCTAssertEqual(ChatEngine.binaryKind("bild.PNG"), "image")
        XCTAssertEqual(ChatEngine.binaryKind("a/b/Bericht.docx"), "document")
        XCTAssertNil(ChatEngine.binaryKind("main.java"))
        XCTAssertEqual(ChatEngine.mime(for: "plugin.jar"), "application/java-archive")
        XCTAssertEqual(ChatEngine.mime(for: "x.unbekannt"), "application/octet-stream")
        for tool in ["edit_file", "copy_file", "request_access", "minecraft_confirm", "start_command", "command_output", "stop_command", "read_binary"] {
            let d = RunnerHub.describe(RunnerHub.Job(id: "1", tool: tool, args: ["path": "a", "command": "gradle build", "id": "p1", "old_text": "x", "new_text": "y", "from": "a", "to": "b"], chatTitle: nil))
            check(!d.title.isEmpty && d.title != "Dateien auflisten", "describe \(tool)")
        }
        let r = RunnerHub.JobResult(ok: true, output: "x")
        check(r.data == nil, "JobResult ohne Daten")
    }

    /// Nur mit FAMILY_AI_MC_WAKE=<Container>: weckt den Server wirklich (Live-Test, startet ihn für ~20 Min.) und sendet `list`.
    func testMinecraftWakeLive() async {
        guard let name = ProcessInfo.processInfo.environment["FAMILY_AI_MC_WAKE"] else { return }
        let found = await MinecraftConsole.servers()
        check(found?.contains(where: { $0.name == name }) == true, "Server gefunden: \(name)")
        let w = await MinecraftConsole.wake(container: name)
        check(w.ok, "geweckt: \(w.output)")
        let r = await MinecraftConsole.send(container: name, command: "list")
        check(r.ok && r.output.contains("players online"), "list: \(r.output)")
        print("wake: \(w.output)\nlist: \(r.output)")
    }

    func testMinecraftConsole() {
        let ps = "mc-b\titzg/minecraft-server:java21\trunning\nmc-a\titzg/minecraft-server\texited\nmc-p\titzg/mc-proxy:java25\trunning\nmc-rcon\titzg/rcon\trunning\nbad name\titzg/minecraft-server\trunning\n"
        XCTAssertEqual(MinecraftConsole.parse(ps).map(\.name), ["mc-a", "mc-b", "mc-p"])
        XCTAssertEqual(MinecraftConsole.parse(ps).filter(\.running).count, 2)
        XCTAssertEqual(MinecraftConsole.parse("").count, 0)
        XCTAssertEqual(MinecraftConsole.clean("/lp group owner info"), "lp group owner info")
        XCTAssertEqual(MinecraftConsole.clean("  //say hi "), "say hi")
        XCTAssertNil(MinecraftConsole.clean(""))
        XCTAssertNil(MinecraftConsole.clean("say a\nstop"))
        XCTAssertNil(MinecraftConsole.clean(String(repeating: "a", count: 401)))
        var u = Profile()
        check(!u.minecraftConsole, "Konsole standardmäßig aus")
        u.minecraftConsole = true
        let json = try? JSONEncoder().encode(u)
        let back = json.flatMap { try? JSONDecoder().decode(Profile.self, from: $0) }
        check(back?.minecraftConsole == true, "Profil-Schalter bleibt erhalten")
        check((try? JSONDecoder().decode(Profile.self, from: Data("{}".utf8)))?.minecraftConsole == false, "alte Profile: aus")
        var kid = Profile()
        kid.learningMode = true
        let user = User(id: "u", username: "u", displayName: "U", role: .child, profile: kid, createdAt: 0, disabled: false)
        check(ChatEngine.usesTranscripts(user: user, mode: "chat"), "Lernmodus: Abschriften im Chat")
        check(!ChatEngine.usesTranscripts(user: user, mode: "code"), "keine Abschriften beim Programmieren")
    }

    func testDownscaledJPEG() {
        #if canImport(ImageIO)
        // Echtes Handyfoto (12 MP) aus dem Datenordner, falls vorhanden; sonst nur der Kleinbild-Fall
        let small = Data(repeating: 1, count: 1000)
        check(AudioConvert.downscaledJPEG(small) == nil, "kleines Bild bleibt unverändert")
        let photo = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/Family AI Server/data/files/a52d999f-5065-484a-b381-73b59d618030")
        if let d = try? Data(contentsOf: photo), let out = AudioConvert.downscaledJPEG(d) {
            check(out.count < 1_000_000 && out.count < d.count / 3, "Foto auf unter 1 MB verkleinert (\(d.count) → \(out.count))")
            check(out.prefix(2) == Data([0xFF, 0xD8]), "Ergebnis ist JPEG")
        }
        #endif
    }

    func testCompactionSplit() {
        func msg(_ i: Int, _ role: String, _ n: Int, _ att: [Attachment] = []) -> Message {
            Message(id: "m\(i)", chatId: "c", role: role, content: String(repeating: "x", count: n), attachments: att, meta: MessageMeta(), createdAt: Double(i))
        }
        // Gedächtnis-Stand bleibt je Chat stehen, solange der Prompt-Cache warm ist
        let m1 = Store.Memory(id: "1", content: "a", createdAt: 1), m2 = Store.Memory(id: "2", content: "b", createdAt: 2)
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let snap = (memories: [m1], used: t0)
        check(MemorySnapshots.pick(snapshot: snap, latest: [m1, m2], now: t0.addingTimeInterval(200)).count == 1, "new memory waits while cache is warm")
        check(MemorySnapshots.pick(snapshot: snap, latest: [m1, m2], now: t0.addingTimeInterval(600)).count == 2, "new memory appears once cache is cold")
        check(MemorySnapshots.pick(snapshot: snap, latest: [m2], now: t0.addingTimeInterval(10)).map(\.id) == ["2"], "deleted memory disappears immediately")
        check(MemorySnapshots.pick(snapshot: nil, latest: [m1], now: t0).count == 1, "first request uses the current memory")
        // Whisper-Erfindungen bei Stille/Pausen
        check(FamilyServer.cleanTranscript("Vielen Dank.", tailSilent: false) == "", "lone hallucination is dropped")
        check(FamilyServer.cleanTranscript("Das ist mein Satz. Vielen Dank.", tailSilent: false) == "Das ist mein Satz. Vielen Dank.", "real thanks kept without tail silence")
        check(FamilyServer.cleanTranscript("Das ist mein Satz. Vielen Dank.", tailSilent: true) == "Das ist mein Satz.", "trailing hallucination cut after a pause")
        check(FamilyServer.cleanTranscript("Erster Satz. Zweiter Satz! Vielen Dank. Danke.", tailSilent: true) == "Erster Satz. Zweiter Satz!", "several trailing hallucinations cut")
        check(FamilyServer.cleanTranscript("Ich sage vielen Dank an Oma.", tailSilent: true) == "Ich sage vielen Dank an Oma.", "normal text stays")
        // Lernmodus kürzt viel später, aber nie über 40 % des Kontextfensters
        check(ChatCompaction.trigger(learning: false, contextLength: 1_000_000) == 50_000, "normal chats compact at 50k")
        check(ChatCompaction.trigger(learning: true, contextLength: 1_000_000) == 400_000, "learning chats compact late")
        check(ChatCompaction.trigger(learning: true, contextLength: 200_000) == 80_000, "learning trigger is capped by the context window")
        // Verlaufssuche: Treffer mit Nummer, Lesen mit Nachbarn
        func txt(_ i: Int, _ role: String, _ c: String) -> Message { Message(id: "h\(i)", chatId: "c", role: role, content: c, attachments: [], meta: MessageMeta(), createdAt: 1_700_000_000 + Double(i * 60)) }
        let hist = [txt(0, "user", "Wir lernen Zeitrechnung"), txt(1, "assistant", "Christlich, jüdisch und islamisch sind die drei Zeitrechnungen."), txt(2, "user", "Was ist ein Pharao?"), txt(3, "assistant", "Der Herrscher Ägyptens."), txt(4, "user", "danke")]
        let found = ChatEngine.searchHistory(hist, query: "jüdisch Zeitrechnung")
        check(found.contains("Nr. 2 ·") && found.contains("jüdisch") && found.contains("2 Treffer"), "history search finds messages by keywords")
        check(ChatEngine.searchHistory(hist, query: "xyzabc").contains("Keine Nachricht"), "history search reports no hits")
        let around = ChatEngine.searchHistory(hist, query: "", nr: 3)
        check(around.contains("Nr. 1 ·") && around.contains("Nr. 5 ·") && around.contains("Herrscher"), "message_nr returns neighbours")
        // Dateiverzeichnis: genaue ids, bei gleichem Namen die neueste, Reihenfolge des ersten Auftretens
        let idx = ChatCompaction.fileIndex([
            msg(0, "user", 5, [Attachment(fileId: "id-a1", name: "IMG_1.jpeg", mime: "image/jpeg", kind: "image"), Attachment(fileId: "id-b", name: "IMG_2.jpeg", mime: "image/jpeg", kind: "image")]),
            msg(1, "user", 5, [Attachment(fileId: "id-a2", name: "IMG_1.jpeg", mime: "image/jpeg", kind: "image"), Attachment(fileId: "id-d", name: "Zettel.pdf", mime: "application/pdf", kind: "document")])])
        check(idx == "- IMG_1.jpeg → file_id id-a2 (view_image)\n- IMG_2.jpeg → file_id id-b (view_image)\n- Zettel.pdf → file_id id-d (read_document)", "file index keeps exact ids, newest per name")
        // kurzer Chat: nie zusammenfassen
        let short = (0..<20).map { msg($0, $0 % 2 == 0 ? "user" : "assistant", 300) }
        check(ChatCompaction.split(live: short, summaryTokens: 0) == nil, "kurzer Chat bleibt unverändert")
        // langer Chat: 60 Nachrichten à ~3000 Zeichen = ~60.000 Token
        let long = (0..<60).map { msg($0, $0 % 2 == 0 ? "user" : "assistant", 3000) }
        guard let cut = ChatCompaction.split(live: long, summaryTokens: 0) else { check(false, "langer Chat wird zusammengefasst"); return }
        check(long[cut].role == "user", "wörtlicher Teil beginnt mit Nutzernachricht")
        check(long.count - cut >= ChatCompaction.minRecentMessages, "mindestens \(ChatCompaction.minRecentMessages) jüngste Nachrichten bleiben")
        check(long[cut...].map(ChatCompaction.tokens).reduce(0, +) >= ChatCompaction.keepRecentTokens, "mindestens 15.000 Token jüngster Verlauf bleiben")
        check(cut > 0 && cut < long.count, "Schnitt liegt im Verlauf")
        // Verweise statt Dateiinhalt
        let t = ChatCompaction.transcript([msg(1, "user", 5, [Attachment(fileId: "F1", name: "a.pdf", mime: "application/pdf", kind: "document")])])
        check(t.contains("F1") && t.contains("read_document"), "Datei steht als Verweis mit file_id im Text")
        // Nur ein Teil auf einmal bei riesigem Verlauf
        let huge = (0..<400).map { msg($0, $0 % 2 == 0 ? "user" : "assistant", 3000) }
        if let c2 = ChatCompaction.split(live: huge, summaryTokens: 0) {
            check(huge[..<c2].map(ChatCompaction.tokens).reduce(0, +) <= ChatCompaction.maxHeadTokens, "höchstens 120.000 Token auf einmal")
        } else { check(false, "riesiger Chat wird zusammengefasst") }
    }

    /// Nur mit Mock-OpenRouter: FAMILY_AI_COMPACTION_MOCK=http://127.0.0.1:18320
    func testCompactionFlow() async throws {
        guard let mock = ProcessInfo.processInfo.environment["FAMILY_AI_COMPACTION_MOCK"], let url = URL(string: mock) else { return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("family-ai-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try await Store(dataDir: dir)
        let u = try await store.createUser(username: "K", displayName: "K", role: .child, passwordHash: "h", profile: Profile.defaults(for: .child))
        let chat = try await store.createChat(userId: u.id, title: "T", model: "m", mode: "chat", deviceId: nil)
        var history: [Message] = []
        for i in 0..<60 {
            let m = Message(id: "msg\(i)", chatId: chat.id, role: i % 2 == 0 ? "user" : "assistant",
                            content: "Nachricht \(i): " + String(repeating: "x", count: 3000), attachments: [], meta: MessageMeta(), createdAt: Double(1000 + i))
            try await store.addMessage(m); history.append(m)
        }
        let router = OpenRouter(baseURL: url)
        // 1) kaputte Zusammenfassung (zu kurz) → Verlauf bleibt unverändert, nichts gespeichert
        var r = await ChatCompaction.prepare(store: store, router: router, key: "k", chat: chat, history: history, model: "bad", userPseudonym: "p", emit: { _ in })
        check(r.summary == nil && r.live.count == 60 && !r.created, "zu kurze Zusammenfassung wird verworfen")
        check(try await store.chatSummary(chatId: chat.id) == nil, "verworfene Zusammenfassung nicht gespeichert")
        // 2) Fehlversuch sperrt weitere Versuche für einige Nachrichten
        r = await ChatCompaction.prepare(store: store, router: router, key: "k", chat: chat, history: history, model: "ok", userPseudonym: "p", emit: { _ in })
        check(!r.created, "nach Fehlversuch kurz Pause")
        // 3) nach genug neuen Nachrichten klappt es
        let extra = (60..<68).map { Message(id: "msg\($0)", chatId: chat.id, role: $0 % 2 == 0 ? "user" : "assistant",
                                           content: String(repeating: "y", count: 3000), attachments: [], meta: MessageMeta(), createdAt: Double(1000 + $0)) }
        for m in extra { try await store.addMessage(m) }
        history += extra
        r = await ChatCompaction.prepare(store: store, router: router, key: "k", chat: chat, history: history, model: "ok", userPseudonym: "p", emit: { _ in })
        check(r.created && r.summary != nil && r.live.count < history.count && r.live.first?.role == "user" && r.cost == 0.01, "Zusammenfassung erstellt")
        check(r.live.last?.id == "msg67", "jüngste Nachricht bleibt wörtlich")
        check(history.count - r.live.count > 0 && r.live.first.map { f in history.contains { $0.id == f.id } } == true, "wörtlicher Teil stammt aus dem Verlauf")
        // 4) gespeicherte Zusammenfassung wird wiederverwendet, ohne neuen Aufruf
        let r2 = await ChatCompaction.prepare(store: store, router: router, key: "k", chat: chat, history: history, model: "ok", userPseudonym: "p", emit: { _ in })
        check(r2.summary == r.summary && !r2.created && r2.live.count == r.live.count, "vorhandene Zusammenfassung wiederverwendet")
        // 5) Verlauf zurückgesetzt (Nachricht, bis zu der zusammengefasst wurde, ist weg) → Zusammenfassung verfällt
        let shortened = Array(history.prefix(10))
        let r3 = await ChatCompaction.prepare(store: store, router: router, key: "k", chat: chat, history: shortened, model: "ok", userPseudonym: "p", emit: { _ in })
        check(r3.summary == nil && r3.live.count == 10, "Zusammenfassung verfällt bei geändertem Verlauf")
    }

    func testAffordable() {
        check(OpenRouter.affordableTokens("This request requires more credits. You requested up to 65536 tokens, but can only afford 54797. To increase") == 54797, "bezahlbare Tokens erkannt")
        check(OpenRouter.affordableTokens("anderer Fehler") == nil, "ohne Hinweis nil")
    }

    func testDataURL() {
        let (d, mime) = ChatEngine.decodeDataURL("data:image/png;base64,aGFsbG8=")!
        XCTAssertEqual(String(data: d, encoding: .utf8), "hallo")
        XCTAssertEqual(mime, "image/png")
    }
}


await FamilyAICoreTests.runAll()
