<p align="center"><img src="docs/icon.png" width="120" alt="Icon von Family AI Server"></p>

<h1 align="center">Family AI Server</h1>

<p align="center"><b>Eine private KI für die ganze Familie – läuft auf einem Mac zu Hause.</b><br>
Eine gemeinsame Web-App, ein OpenRouter-Schlüssel pro Person, Eltern-Einsicht für Kinder, Sprachchat und optional Programmierhilfe auf dem eigenen Computer.</p>

<p align="center"><i>English: <a href="README.md">README.md</a></i></p>

Family AI Server ist eine schlanke Familien-KI: Ein Mac im Haus betreibt den Server, alle in der Familie nutzen dieselbe moderne Web-App – auf dem iPhone als App auf dem Home-Bildschirm, am Mac oder Windows-PC im Browser. Die Modelle kommen über [OpenRouter](https://openrouter.ai). Die KI heißt standardmäßig **Lumi** und lässt sich pro Familie umbenennen.

<p align="center"><img src="docs/screenshots/chat.png" width="760" alt="Chat im Browser"></p>

<p align="center">
  <img src="docs/screenshots/mobile-home.png" width="230" alt="Startseite auf dem Handy">
  <img src="docs/screenshots/mobile-chat.png" width="230" alt="Chat auf dem Handy">
  <img src="docs/screenshots/voice.png" width="230" alt="Sprachchat">
</p>

<p align="center"><img src="docs/screenshots/admin.png" width="560" alt="Verwaltung: Personen"></p>

## Warum dieses Projekt

Etablierte selbst gehostete Chat-Oberflächen wie [Open WebUI](https://github.com/open-webui/open-webui) und [LibreChat](https://github.com/danny-avila/LibreChat) sind mächtig, für eine Familie aber überladen und für Kinder nicht intuitiv genug. Family AI Server macht bewusst weniger: ein klarer Chat, ein Konto pro Person, sichere Voreinstellungen für Kinder und die Einstellungen, die Eltern wirklich brauchen.

## Funktionen

- **Ein Konto pro Person** – Rollen Admin, Elternteil, Kind; Konten legt nur der Admin an.
- **Chat** mit Streaming, Markdown, Code, Verlauf und Suche; Chats per Rechtsklick (am Handy langes Drücken) umbenennen oder löschen.
- **Modelle einfach verwaltet** – ein Standardmodell, optional ein Modell fürs Programmieren und ein Eskalationsmodell der Familie (die letzten beiden auch je Person), dazu pro Person zusätzliche Modelle. Wer nur das Standardmodell hat, bekommt gar keine Modellauswahl (ideal für Kinder); Admins sehen alle Modelle.
- **Knopf „Stärker antworten“** – beantwortet eine Frage einmal mit einem stärkeren Modell (Familien-Vorgabe, pro Person: Familienstandard, aus oder ein bestimmtes Modell), ohne das Chat-Modell zu ändern.
- **Bilder erzeugen**, **Bilder & Dateien verstehen** (Foto vom Arbeitsblatt, PDF, Word, Excel, PowerPoint, Text).
- **Dokumente erstellen** (Word, Excel, PowerPoint, PDF, CSV, HTML, Kalender, Diagramme) auf dem Server, mit Vorschau und Download; **Links lesen**, ein eingebauter **Rechner** und ein optionaler **Lernmodus** (Nachhilfe-Stil: Tipps, Quiz, Karteikarten; für Kinder standardmäßig an).
- **Sprache**: Diktieren, Vorlesen und Sprachchat (freihändig).
- **Websuche** mit Quellen, **Gedächtnis** pro Person, **Dokumente** durchsuchen.
- **Kosten unter Kontrolle**: ein OpenRouter-Schlüssel pro Person mit Limit; Erwachsene sehen ihren Verbrauch als kleinen Ring in der Seitenleiste (nur Prozent, keine Beträge); Kinder sehen weder Kosten noch den Ring, nur die Sperre, wenn das Limit erreicht ist und der Server mailt bei 80 %/100 % (SMTP mit STARTTLS/TLS und Anmeldung oder lokales Relay).
- **Eltern-Einsicht** pro Kind (Chats und Gedächtnis, nur lesend), mit einer **Übersicht** (Fragen, Chats, aktive Tage, Kosten, Modelle pro Tag – ohne Chatinhalte) und einem **Wochenbericht** der KI auf Knopfdruck; ob das Kind einen Hinweis sieht, ist einstellbar.
- **Programmieren auf dem eigenen Computer** (Family AI Runner): die KI liest und schreibt Dateien in *einem* Ordner und führt dort Befehle aus. Jeder Befehl und jedes Schreiben von Dateien wird bestätigt (Popup am Computer, optional im Chat). Läuft als kleine Menüleisten-App (macOS) bzw. Taskleisten-App (Windows); die KI kann auch Bilder aus dem Chat im Ordner speichern.
- **Datenschutz von Anfang an**: nur das Nötige verlässt den Server – nur der Vorname, eine pseudonyme Kennung, „keine Speicherung“ (ZDR) in jeder Anfrage (zur Auswahl stehen nur Modelle mit solchem Anbieter), Websuche möglichst beim Modellanbieter (bei Claude über den Suchdienst Exa). [Was gesendet wird und welche OpenRouter-Einstellungen du als Familien-Admin setzen solltest →](docs/privacy.de.md)
- **Sicher by default**: HTTPS über einen Reverse Proxy, Passkeys, Sperre nach Fehlversuchen, CSRF-Schutz, strenge Content-Security-Policy, Admin-Bereich optional nur aus dem Heimnetz.

## Voraussetzungen

- Ein Mac (macOS 14+) als Server, der durchgehend läuft – oder ein beliebiger Linux-Rechner mit Docker (Server, NAS, Raspberry Pi 5), siehe [Docker](docs/docker.de.md).
- Pro Person ein [OpenRouter](https://openrouter.ai)-Schlüssel (am besten mit Limit und Guardrail).
- Für Zugriff von unterwegs: VPN (empfohlen) oder Reverse Proxy mit HTTPS.

## Installation

> **Schritt-für-Schritt-Anleitung für beide Varianten (Mac und Docker): [docs/installation.de.md](docs/installation.de.md)**

1. App bauen (macOS mit Swift-Toolchain bzw. Command Line Tools und Go): `./Scripts/make-app.sh`, danach `dist/Family AI Server.app` nach `/Programme` ziehen. Fertige Downloads gibt es noch nicht.
2. Beim ersten Öffnen: Rechtsklick → *Öffnen* (die App ist selbstsigniert, nicht von Apple notarisiert). Bei neueren macOS-Versionen ggf. *Systemeinstellungen → Datenschutz & Sicherheit → Trotzdem öffnen*.
3. In der Menüleiste erscheint ein Stern. *Family AI Server öffnen* → erstes Konto anlegen (wird Admin), OpenRouter-Schlüssel eintragen.
4. Unter *Verwaltung* Personen anlegen, Schlüssel, Modelle und Funktionen festlegen.
5. iPhone: Adresse in Safari öffnen → Teilen → *Zum Home-Bildschirm*.

### Docker (Linux, NAS, Server)

Statt der Mac-App gibt es ein Docker-Image für `amd64` und `arm64`: `docker compose up -d` mit der mitgelieferten `docker-compose.yml`. Die OpenRouter-Schlüssel liegen verschlüsselt, der Master-Schlüssel außerhalb des Datenvolumes, und das erste Admin-Konto wird mit einem Einmal-Code aus dem Protokoll angelegt. [Docker-Anleitung →](docs/docker.de.md)

### Erreichbarkeit & HTTPS

Family AI Server lauscht standardmäßig auf Port **8097** (alle Netzwerke, einstellbar). Für Passkeys und die iPhone-App sollte er über **HTTPS** erreichbar sein, z. B. mit [Caddy](https://caddyserver.com):

```
ai.example.org {
    reverse_proxy 127.0.0.1:8097
}
```

Die öffentliche Adresse (`https://ai.example.org`) unter *Verwaltung → Familie & KI* eintragen – sie wird für Passkeys gebraucht. Öffentlich ins Internet stellen ist möglich, VPN bleibt aber die sicherere Wahl.

### OpenRouter-Einstellungen (Datenschutz)

Die App verlangt in jeder Anfrage bereits *Zero Data Retention* und sendet nur den Vornamen. Um das für alle Schlüssel **zu erzwingen**, einmal in OpenRouter einstellen (Details und Begründung: [docs/privacy.de.md](docs/privacy.de.md)):

1. *Settings → Privacy*: Anbieter, die mit Eingaben trainieren dürfen, ausschalten; ZDR für die genutzten Anbietergruppen einschalten.
2. *Default-Workspace → Guardrails*: ZDR für Anthropic, OpenAI, Google, xAI und „Other“ einschalten; Free training aus.
3. Ein Schlüssel pro Person mit Monatslimit.
4. ZDR-fähige Modelle für Embeddings, Bilder, Vorlesen und Diktieren wählen (die Datenschutz-Seite nennt getestete) und jede Funktion einmal testen.

Wenn eure Schlüssel Guardrails mit Modell-Listen haben, müssen dort auch die Modelle für Bilder, Vorlesen, Diktieren und Dokumente (Embeddings) freigegeben sein – sie sind unter *Verwaltung → Familie & KI* einstellbar. Ohne Embedding-Modell funktioniert die Dokumentensuche als Stichwortsuche.

### Sicherung

Die Menüleisten-App sichert den Datenordner täglich um 3 Uhr (14 Stände, Ordner einstellbar). Netzlaufwerke unter `/Volumes` werden nur beschrieben, wenn sie eingehängt sind; sonst wird die Sicherung übersprungen und innerhalb der Stunde erneut versucht.

**Wiederherstellen:** App beenden, dann `./Scripts/restore-backup.sh "<Sicherungsordner>"`. Das Skript prüft die Sicherung zuerst und hebt den alten Datenordner daneben auf (`data.before-restore-…`). Die OpenRouter-Schlüssel liegen im macOS-Schlüsselbund und sind **nicht** Teil der Sicherung – nach einer Wiederherstellung auf einem anderen Mac in der *Verwaltung → Personen* neu eintragen.

## Family AI Runner (Programmieren)

1. Der Admin aktiviert für die Person *Programmieren auf eigenem Computer*.
2. Die Person fügt unter *Einstellungen → Computer* ihren Rechner hinzu und erhält einen Schlüssel.
3. Auf derselben Seite die Runner-App laden und starten: Taskleistensymbol unter Windows, Menüleistensymbol unter macOS (Linux: ein einzelnes Terminal-Programm). Kein Terminal nötig: Verbindungsstatus als Symbol, Adresse/Schlüssel/Ordner in einem Fenster, „Beim Anmelden starten“ und „vor dem Schreiben nachfragen“ und „Protokoll anzeigen“ im Menü bzw. in den Einstellungen. Beim ersten Start fragt sie nach Serveradresse, Schlüssel und Arbeitsordner und merkt sie sich. macOS: ZIP entpacken, nach „Programme“ ziehen, starten; bei der Sperre („nicht geöffnet“) einmal Systemeinstellungen → Datenschutz & Sicherheit → „Trotzdem öffnen“ (die App ist nicht von Apple beglaubigt).
   - **Die Runner-Apps sind bewusst weder signiert noch notarisiert.** Apple und Microsoft vertrauen nur Apps mit einem kostenpflichtigen Entwicklerzertifikat, und dieses Projekt bleibt frei von solchen Kosten. Deshalb erscheint einmalig eine Warnung: unter Windows SmartScreen (*Weitere Informationen → Trotzdem ausführen*), unter macOS *Datenschutz & Sicherheit → Trotzdem öffnen*. Der Quelltext ist offen, die Apps lassen sich selbst bauen (`Scripts/build-runner.sh`), und zu jedem Download gibt es eine Prüfsumme in `SHA256SUMS`.
   - **Der Runner aktualisiert sich selbst.** Alle paar Stunden (und über *Nach Updates suchen* im Menü) fragt er deinen Server, ob es einen neueren Stand gibt, lädt ihn, prüft die SHA-256-Prüfsumme aus `SHA256SUMS`, tauscht sich aus und startet neu – nie mitten in einem Auftrag. Nach einem Server-Update musst du die Runner-Apps also nicht neu installieren. Er vertraut deinem Server genauso, wie er ihm schon beim Ausführen von Befehlen vertraut. Abschalten in den Einstellungen (*Automatisch aktualisieren*); unter macOS liegt das Update neben `config.json`, das signierte App-Paket bleibt unverändert.
   - **Dokumente ohne Zusatzprogramme:** Die KI erzeugt Word (docx), Excel (xlsx), PowerPoint (pptx), PDF, CSV, HTML, Kalenderdateien (ics), Diagramme (svg), Text und Markdown auf dem *Server* – auf deinem Computer muss nichts installiert sein. Im Chat erscheinen sie als Download mit Vorschau; im Programmier-Modus werden sie zusätzlich im Arbeitsordner gespeichert (der Runner fragt wie bei jeder Datei nach).
   - **Mehr Runner-Werkzeuge:** eine Stelle in einer Datei ändern (`edit_file`) statt sie neu zu schreiben, Dateien kopieren, PDF, Word, Excel, PowerPoint und Bilder aus dem Arbeitsordner lesen, eine fertige Datei (z. B. eine gebaute `.jar`) vom Computer als Download in den Chat schicken, lange Builds (bis 15 Minuten) und Hintergrundbefehle (Server, Beobachter), die man lesen und beenden kann. Unter Windows weiß die KI, dass Befehle in `cmd.exe` laufen und nicht in PowerShell.
   - **Webseite anschauen (`screenshot_page`):** Die KI kann eine HTML-Datei aus dem Arbeitsordner (oder eine Seite auf dem `localhost` des Computers) unsichtbar in einem Browser darstellen und das Ergebnis als Bild ansehen: Layout, Farben und Abstände einer Webseite, die sie gerade baut. Voraussetzung: Edge, Chrome, Brave oder Chromium auf diesem Computer (unter Windows ist Edge ohnehin da) und ein Modell, das Bilder sehen kann. Nur lokale Seiten, nie fremde Hosts; das JavaScript der Seite läuft, deshalb fragt der Runner wie beim Schreiben nach, außer *Automatisch* oder *ohne Nachfrage schreiben* ist an.
   - **Auto-Modus (optional):** In den Runner-Einstellungen erlaubt *Automatisch*, im Arbeitsordner zu schreiben und eine kurze Liste von Build-Befehlen (`java`, `javac`, `mvn`, `gradle`, `git` nur lesend, …) ohne jedes Nachfragen auszuführen. Löschen und alle anderen Befehle fragen weiter. Es ist eine Bequemlichkeit, kein Sandkasten: Build-Werkzeuge können Code ausführen, den die KI gerade geschrieben hat – nur auf einem Computer einschalten, auf dem das in Ordnung ist.
   - **Lange Chats und Fotos:** Große Handyfotos werden vor dem Senden verkleinert (das Original bleibt unverändert), und nur die drei neuesten Bilder eines Chats gehen vollständig mit; ein älteres kann die KI mit `view_image` wieder ansehen. Sehr lange Chats (ab etwa 50.000 Tokens) werden automatisch zusammengefasst: Der ältere Teil wird – nur für das Modell – durch strukturierte Notizen ersetzt (Aufgaben wörtlich, Ergebnisse, was ein Lernender versucht hat, Dateien mit ihren IDs, Code), die jüngsten Nachrichten bleiben wörtlich, nichts wird gelöscht – der ganze Chat bleibt sichtbar. Wirkt eine Zusammenfassung unvollständig, wird sie verworfen und der Chat läuft wie bisher weiter. Nicht einstellbar.
   - **Links lesen, Rechnen, Lernmodus:** Die KI kann eine Webseite oder ein PDF lesen, das du ihr gibst (nur öffentliche Adressen, interne sind gesperrt), rechnet exakt mit einem eingebauten Rechner statt zu raten (Formeln, Winkelfunktionen, Mittelwert, Median, Standardabweichung), und du kannst Excel- und PowerPoint-Dateien hochladen. Der *Lernmodus* (für Kinder standardmäßig an, pro Person schaltbar; ebenso die Anzeige von Kosten und Verbrauch, die bei Kindern standardmäßig aus ist) macht Lumi zum Nachhilfelehrer: Tipps statt fertiger Lösungen, Quiz Frage für Frage, Karteikarten als CSV.
4. In einem Chat oben auf das Symbol `</>` klicken, um auf dem Computer zu programmieren (bei mehreren Computern wählt man einen aus). Ein Klick auf das Symbol beendet es wieder. In der Chatliste zeigt `</>` mit grünem Punkt, dass der Runner verbunden ist.

Der Runner baut nur ausgehende Verbindungen auf und öffnet keinen Port. Beim Beenden (Strg+C, Fenster schließen) meldet er sich ab; nach einem Neustart des Servers verbindet er sich innerhalb weniger Sekunden selbst wieder. Die KI darf Dateien im Arbeitsordner auflisten und lesen; außerhalb ist über die Datei-Werkzeuge nichts erreichbar. **Jeder Befehl und jedes Schreiben von Dateien** (auch das Speichern eines Bildes aus dem Chat im Ordner) muss am Computer per Dialog bestätigt werden. Optional (nur in der Runner-App auf dem Computer einstellbar, nie vom Server): „Freigabe im Chat statt als Popup“ – dann erscheinen Erlauben/Ablehnen im Chat. Optionen: `--allow-writes` (Dateien ohne Nachfrage schreiben), `--setup` (neu einrichten), `--allow-all` (nichts fragen – nicht empfohlen).

Befehle können technisch den ganzen Computer erreichen – deshalb wird jeder einzeln bestätigt. Für Kinder empfiehlt sich ein eigenes Windows-Konto.

## Entwicklung

```
swift build
swift run FamilyAIChecks                      # Selbstprüfungen
swift run FamilyAIServer --serve --port 8197 --data /tmp/family-ai --keys-file /tmp/family-ai-keys.json
(cd Runner && go test ./...)              # Runner-Tests (Go)
CODESIGN_IDENTITY="Mein Zertifikat" ./Scripts/make-app.sh   # baut dist/Family AI Server.app inkl. Runner-Downloads
```

Aufbau: `Sources/FamilyAICore` (Server: Hummingbird, SQLite, OpenRouter-Client, Chat-Engine mit Werkzeugen), `Sources/FamilyAIServer` (Menüleisten-App), `Web/` (Web-App ohne Build-Schritt, reines JavaScript), `Runner/` (Family AI Runner in Go).

## Lizenz

MIT – siehe [LICENSE](LICENSE). Abhängigkeiten: Hummingbird, swift-http-types (Apache-2.0), webauthn-swift (Apache-2.0), swift-cbor (MIT). Der Runner nutzt nur die Go-Standardbibliothek (BSD-3-Clause).
