<p align="center"><img src="docs/icon.png" width="120" alt="Family AI Server icon"></p>

<h1 align="center">Family AI Server</h1>

<p align="center"><b>A private AI assistant for the whole family – running on a Mac at home.</b><br>
One shared web app, one OpenRouter key per person, parental view for children, voice chat, and optional coding help on your own computer.</p>

<p align="center"><i>Deutsch: <a href="README.de.md">README.de.md</a></i></p>

A simple, private AI for the whole family: one Mac runs the server, everyone uses the same modern web app – on the iPhone as an app on the home screen, on a Mac or Windows PC in the browser. Models come from [OpenRouter](https://openrouter.ai). The AI is called **Lumi** by default and can be renamed per family.

<p align="center"><img src="docs/screenshots/chat.png" width="760" alt="Chat in the browser"></p>

<p align="center">
  <img src="docs/screenshots/mobile-home.png" width="230" alt="Home screen on the phone">
  <img src="docs/screenshots/mobile-chat.png" width="230" alt="Chat on the phone">
  <img src="docs/screenshots/voice.png" width="230" alt="Voice chat">
</p>

<p align="center"><img src="docs/screenshots/admin.png" width="560" alt="Admin area: people"></p>

## Why this project

Established self-hosted chat front ends such as [Open WebUI](https://github.com/open-webui/open-webui) and [LibreChat](https://github.com/danny-avila/LibreChat) are powerful, but for a family they are overloaded and not intuitive enough for children. Family AI Server does less on purpose: one clear chat, one account per person, safe defaults for kids, and the controls parents actually need.

## Features

- **One account per person** – roles admin, parent, child; only the admin creates accounts.
- **Chat** with streaming, Markdown, code, history and search; rename or delete chats via right-click (long-press on touch).
- **Models, simply managed** – a family default model, an optional model for coding and a family escalation model (coding and escalation can be set per person), plus extra models per person on top. People with only the default model get no model picker at all (ideal for children); admins see every model.
- **“Stronger answer” button** – re-answers one question with a stronger model (family-wide setting, per person: family default, off, or a specific model) without changing the chat model.
- **Create images**, **understand images & files** (photo of a worksheet, PDF, Word, Excel, PowerPoint, text).
- **Create documents** (Word, Excel, PowerPoint, PDF, CSV, HTML, calendar, charts) on the server, with preview and download; **read links**, a built-in **calculator**, and an optional **learning mode** (tutor style: hints, quizzes, flashcards; on for children by default).
- **Voice**: dictation, read-aloud and hands-free voice chat.
- **Web search** with sources, **memory** per person, **search your documents**.
- **Costs under control**: one OpenRouter key per person with a limit; adults see their own usage as a small ring in the sidebar (percent only, no amounts); children see neither costs nor the ring, only the block when the limit is reached and the server mails at 80 % / 100 % (SMTP with STARTTLS/TLS and login, or a local relay).
- **Parental view** per child (chats and memory, read-only), with an **overview** (questions, chats, active days, cost, models per day – no chat content) and an on-demand AI **weekly report**; whether the child sees a notice is configurable.
- **Coding on your own computer** (Family AI Runner): the AI reads and writes files in *one* folder and runs commands there. Every command and every file write is confirmed (popup on the computer, optionally in the chat). Runs as a small menu-bar app (macOS) or taskbar app (Windows); the AI can also save pictures from the chat into the folder.
- **Privacy by design**: only what an answer needs leaves the server – first name only, a pseudonymous ID, “no retention” (ZDR) requested in every request (model lists only offer models that have such a provider), web search at the model provider where it has one (for Claude: through the search service Exa). [What is sent, and the OpenRouter settings to make as family admin →](docs/privacy.md)
- **Secure by default**: HTTPS via a reverse proxy, passkeys, lockout after failed logins, CSRF protection, strict Content Security Policy, admin area optionally restricted to the home network.

## Requirements

- A Mac (macOS 14+) as server that runs all the time – or any Linux host with Docker (server, NAS, Raspberry Pi 5), see [Docker](docs/docker.md).
- One [OpenRouter](https://openrouter.ai) key per person (ideally with a limit and guardrail).
- For access from outside: VPN (recommended) or a reverse proxy with HTTPS.

## Installation

> **Step-by-step guide for both variants (Mac and Docker): [docs/installation.md](docs/installation.md)**

1. Build the app (needs macOS with the Swift toolchain / Command Line Tools and Go): `./Scripts/make-app.sh`, then move `dist/Family AI Server.app` to `/Applications`. Pre-built downloads are not offered yet.
2. On first launch: right-click → *Open* (the app is self-signed, not notarized by Apple). On newer macOS versions: *System Settings → Privacy & Security → Open Anyway*.
3. A star appears in the menu bar. *Open Family AI Server* → create the first account (becomes admin), enter your OpenRouter key.
4. Under *Admin*, create people and set keys, models and features.
5. iPhone: open the address in Safari → Share → *Add to Home Screen*.

### Docker (Linux, NAS, server)

Instead of the Mac app there is a Docker image for `amd64` and `arm64`: `docker compose up -d` with the supplied `docker-compose.yml`. The OpenRouter keys are stored encrypted with a master key kept outside the data volume, and the first admin is created with a one-time code from the log. [Docker guide →](docs/docker.md)

### Reachability & HTTPS

Family AI Server listens on port **8097** (all networks, configurable). For passkeys and the iPhone app, it should be reachable via **HTTPS**, e.g. with [Caddy](https://caddyserver.com):

```
ai.example.org {
    reverse_proxy 127.0.0.1:8097
}
```

Enter the public address (`https://ai.example.org`) under *Admin → Family & AI* – passkeys need it. Exposing it to the internet is possible, but a VPN remains the safer choice.

### OpenRouter settings (privacy)

The app already requests *Zero Data Retention* in every request and sends only the first name. To **enforce** it for all keys, set this once in OpenRouter (details and reasons: [docs/privacy.md](docs/privacy.md)):

1. *Settings → Privacy*: disable providers that may train on inputs; enable ZDR for the provider groups you use.
2. *Default workspace → Guardrails*: enable ZDR for Anthropic, OpenAI, Google, xAI and "Other"; free training off.
3. One key per person with a monthly limit.
4. Pick ZDR-capable models for embeddings, images, read-aloud and dictation (the privacy page lists tested ones) and test each function once.

If your keys use guardrails with model lists, also allow the models for images, read-aloud, dictation and documents (embeddings) – they are configurable under *Admin → Family & AI*. Without an embedding model, document search falls back to keyword search.

### Backups

The menu bar app backs up the data folder daily at 3 a.m. (14 copies kept, folder configurable). Network drives under `/Volumes` are only written to while they are mounted; otherwise the backup is skipped and retried within the hour.

**Restore:** quit the app, then `./Scripts/restore-backup.sh "<backup folder>"`. It checks the backup first and keeps the old data folder next to it (`data.before-restore-…`). The OpenRouter keys live in the macOS Keychain and are **not** part of the backup – after restoring on another Mac, enter them again under *Admin → People*.

## Family AI Runner (coding)

1. The admin enables *Coding on own computer* for the person.
2. The person adds their computer under *Settings → Computers* and gets a key.
3. Download the runner app from the same page and start it: a taskbar icon on Windows, a menu-bar icon on macOS (Linux: a single terminal program). No terminal needed: connection status as an icon, address/key/folder entered in a window, "start at login", "ask before writing files" and "show log" in the menu/settings window. On first start it asks for the server address, the key and the workspace folder and remembers them. macOS: unzip, drag to Applications, start it; at the "not opened" block go once to System Settings → Privacy & Security → "Open Anyway" (the app is not notarized by Apple).
   - **The runner apps are deliberately not code-signed or notarized.** Apple and Microsoft only trust apps signed with a paid developer certificate, and this project stays free of such costs. So expect a one-time warning: on Windows SmartScreen (*More info → Run anyway*), on macOS *Privacy & Security → Open Anyway*. The source is open and you can build the apps yourself (`Scripts/build-runner.sh`); each download has a checksum in `SHA256SUMS`.
   - **The runner updates itself.** Every few hours (and via *Check for updates* in the menu) it asks your server whether a newer build is available, downloads it, verifies the SHA-256 checksum from `SHA256SUMS`, swaps itself and restarts — never in the middle of a job. So after updating the server you do not have to reinstall the runner apps. It trusts your server exactly as it already does for running commands. Switch it off in the settings (*Update automatically*); on macOS the update lives next to `config.json` and the signed app bundle stays untouched.
   - **Documents without extra software:** the AI can create Word (docx), Excel (xlsx), PowerPoint (pptx), PDF, CSV, HTML, calendar files (ics), charts (svg), text and Markdown on the *server* — nothing has to be installed on your computer. In chat they appear as a download with a preview; in coding mode they are also saved into the workspace folder (the runner asks like for any file).
   - **More runner tools:** change one spot in a file (`edit_file`) instead of rewriting it, copy files, read PDF, Word, Excel, PowerPoint and images from the workspace, send a finished file (e.g. a built `.jar`) from the computer to the chat as a download, long builds (up to 15 minutes) and background commands (servers, watchers) that you can read and stop. Under Windows the AI is told that commands run in `cmd.exe`, not PowerShell.
   - **Look at a web page (`screenshot_page`):** the AI can render an HTML file from the workspace (or a page on the computer's own `localhost`) in a hidden browser and look at the result as an image: layout, colors and spacing of a website it is building. Needs Edge, Chrome, Brave or Chromium on that computer (Windows has Edge anyway) and a model that can see images. Only local pages, never other hosts; the page's JavaScript runs, so the runner asks like for a write unless *Automatic* or *write without asking* is on.
   - **Auto mode (optional):** in the runner settings, *Automatic* lets the AI write inside the workspace and run a short list of build commands (`java`, `javac`, `mvn`, `gradle`, read-only `git`, …) without asking each time. Deleting and every other command still ask. It is a convenience, not a sandbox: build tools can run code the AI has just written, so switch it on only on a computer where that is fine.
   - **Long chats and photos:** big phone photos are shrunk before they are sent (the original stays untouched), and only the three newest pictures of a chat go along in full; the AI can look at an older one again with `view_image`. Very long chats (from about 50,000 tokens) are summarised automatically: the older part is replaced, for the model only, by structured notes (tasks word for word, results, what a learner tried, files with their ids, code), the latest messages stay verbatim, and nothing is deleted – the whole chat stays visible. A summary that looks incomplete is discarded and the chat simply continues as before. Not configurable.
   - **Reading links, calculating, learning mode:** the AI can read a web page or PDF you give it (public addresses only, internal ones are blocked), calculates exactly with a built-in calculator instead of guessing (formulas, trigonometry, mean, median, standard deviation), and you can upload Excel and PowerPoint files. *Learning mode* (on for children by default, switchable per person) turns Lumi into a tutor: hints instead of ready answers, quizzes one question at a time, flashcards as CSV.
4. In any chat, click the `</>` button at the top to code on the computer (with several computers you pick one). Click it again to stop. In the chat list, `</>` with a green dot means the runner is connected.

The runner only makes outgoing connections and opens no port. It signs off when closed (Ctrl+C, closing the window) and reconnects by itself within seconds after a server restart. The AI may list and read files inside the workspace folder; nothing outside it is reachable through the file tools. **Every command and every file write** (including saving a picture from the chat into the folder) has to be confirmed in a dialog on the computer. Optional, set in the runner app on that computer (never by the server): "approval in the chat instead of a popup" – then Allow / Deny buttons appear in the chat. Options: `--allow-writes` (write files without asking), `--setup` (set up again), `--allow-all` (ask for nothing – not recommended).

Commands can technically reach the whole computer – that is why each one is confirmed. For children, a separate Windows account is a good idea.

## Development

```
swift build
swift run FamilyAIChecks                      # self-checks
swift run FamilyAIServer --serve --port 8197 --data /tmp/family-ai --keys-file /tmp/family-ai-keys.json
(cd Runner && go test ./...)              # runner tests (Go)
CODESIGN_IDENTITY="My certificate" ./Scripts/make-app.sh   # builds dist/Family AI Server.app incl. runner downloads
```

Layout: `Sources/FamilyAICore` (server: Hummingbird, SQLite, OpenRouter client, chat engine with tools), `Sources/FamilyAIServer` (menu bar app), `Web/` (web app without a build step, plain JavaScript), `Runner/` (Family AI Runner in Go).

## License

MIT – see [LICENSE](LICENSE). Dependencies: Hummingbird, swift-http-types (Apache-2.0), webauthn-swift (Apache-2.0), swift-cbor (MIT). The runner uses only the Go standard library (BSD-3-Clause).
