import { renderMarkdown } from "./markdown.js?v=__V__";
import { t, setLanguage } from "./i18n.js?v=__V__";

// ---------- helpers ----------
const $ = (sel, root = document) => root.querySelector(sel);
function h(tag, attrs = {}, ...children) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v == null || v === false) continue;
    if (k === "class") el.className = v;
    else if (k === "html") el.innerHTML = v;
    else if (k.startsWith("on")) el.addEventListener(k.slice(2), v);
    else if (k === "value") el.value = v;
    else if (k === "checked") el.checked = !!v;
    else el.setAttribute(k, v === true ? "" : v);
  }
  for (const c of children.flat(Infinity)) {
    if (c == null || c === false) continue;
    el.append(c instanceof Node ? c : document.createTextNode(String(c)));
  }
  return el;
}
const svg = (d) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
const I = {
  plus: svg('<path d="M12 5v14M5 12h14"/>'),
  send: svg('<path d="M12 19V5M5 12l7-7 7 7"/>'),
  stop: svg('<rect x="7" y="7" width="10" height="10" rx="1.5" fill="currentColor"/>'),
  clip: svg('<path d="M21.4 11.1l-9.2 9.2a6 6 0 01-8.5-8.5l9.2-9.2a4 4 0 015.7 5.7l-9.2 9.2a2 2 0 01-2.8-2.8l8.5-8.5"/>'),
  mic: svg('<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5 11a7 7 0 0014 0M12 18v3"/>'),
  wave: svg('<path d="M3 12h2M7 8v8M11 5v14M15 8v8M19 11v2"/>'),
  speaker: svg('<path d="M11 5L6 9H3v6h3l5 4V5z"/><path d="M15.5 8.5a5 5 0 010 7M18.5 5.5a9 9 0 010 13"/>'),
  copy: svg('<rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15V5a2 2 0 012-2h10"/>'),
  spark: svg('<path d="M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8zM19 16l.7 2 2 .7-2 .7-.7 2-.7-2-2-.7 2-.7z"/>'),
  refresh: svg('<path d="M21 12a9 9 0 11-3-6.7L21 8M21 3v5h-5"/>'),
  menu: svg('<path d="M4 6h16M4 12h16M4 18h16"/>'),
  x: svg('<path d="M18 6L6 18M6 6l12 12"/>'),
  gear: svg('<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 00.3 1.8l.1.1a2 2 0 11-2.8 2.8l-.1-.1a1.7 1.7 0 00-1.8-.3 1.7 1.7 0 00-1 1.5V21a2 2 0 11-4 0v-.1a1.7 1.7 0 00-1.1-1.5 1.7 1.7 0 00-1.8.3l-.1.1a2 2 0 11-2.8-2.8l.1-.1a1.7 1.7 0 00.3-1.8 1.7 1.7 0 00-1.5-1H3a2 2 0 110-4h.1a1.7 1.7 0 001.5-1.1 1.7 1.7 0 00-.3-1.8l-.1-.1a2 2 0 112.8-2.8l.1.1a1.7 1.7 0 001.8.3H9a1.7 1.7 0 001-1.5V3a2 2 0 114 0v.1a1.7 1.7 0 001 1.5 1.7 1.7 0 001.8-.3l.1-.1a2 2 0 112.8 2.8l-.1.1a1.7 1.7 0 00-.3 1.8V9a1.7 1.7 0 001.5 1H21a2 2 0 110 4h-.1a1.7 1.7 0 00-1.5 1z"/>'),
  shield: svg('<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/>'),
  users: svg('<path d="M17 21v-2a4 4 0 00-4-4H5a4 4 0 00-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 00-3-3.9M16 3.1a4 4 0 010 7.8"/>'),
  logout: svg('<path d="M9 21H5a2 2 0 01-2-2V5a2 2 0 012-2h4M16 17l5-5-5-5M21 12H9"/>'),
  trash: svg('<path d="M3 6h18M8 6V4h8v2M19 6l-1 14H6L5 6"/>'),
  pencil: svg('<path d="M12 20h9M16.5 3.5a2.1 2.1 0 013 3L7 19l-4 1 1-4z"/>'),
  code: svg('<path d="M7 8l-4 4 4 4M17 8l4 4-4 4M14 4l-4 16"/>'),
  download: svg('<path d="M12 4v11M7 10l5 5 5-5M5 20h14"/>'),
  file: svg('<path d="M14 2H6a2 2 0 00-2 2v16a2 2 0 002 2h12a2 2 0 002-2V8z"/><path d="M14 2v6h6"/>'),
  key: svg('<circle cx="7.5" cy="15.5" r="5.5"/><path d="M21 2l-9.6 9.6M15.5 7.5l3 3L22 7l-3-3"/>'),
};
const icon = (name) => h("span", { html: I[name], style: "display:inline-flex" });

const BUILD = "__V__";
class ApiError extends Error {}

/** An open tab or home-screen app keeps running old code after the server was updated.
 *  Reload as soon as the app comes to the foreground and the server has a newer build. */
async function checkBuild(force = false) {
  try {
    const i = await fetch("/api/info", { cache: "no-store" }).then((r) => r.json());
    if (!i.build || i.build === BUILD) return;
    const busy = document.querySelector(".voice-overlay") || els?.input?.value || S?.streaming; // never reload while an answer (or an approval) is running
    if (force || !busy) location.reload();
  } catch {}
}
document.addEventListener("visibilitychange", () => { if (document.visibilityState === "visible") checkBuild(); });
// Open approvals are fetched from the server, so every window shows them (the stream only reaches the window
// that started the answer). Cards that were answered elsewhere are marked as no longer valid.
async function showPendingApprovals() {
  if (document.hidden || !S.me || !S.chat || S.readOnly) return;
  const list = await api("GET", "approvals").catch(() => null);
  if (!list) return;
  const open = new Set(list.map((a) => a.id));
  els.inner.querySelectorAll(".approval[data-approval]:not(.done)").forEach((c) => {
    if (!open.has(c.getAttribute("data-approval"))) { c.classList.add("done"); c.replaceChildren(h("div", { class: "approval-title" }, t("approvalGone"))); }
  });
  for (const a of list) {
    if (els.inner.querySelector(`[data-approval="${a.id}"]`)) continue;
    els.inner.append(approvalCard(a));
    scrollDown(true);
  }
}
// A second window (browser tab, installed app) learns about new messages by asking the server, because the answer
// stream only reaches the window that started it. Skipped while this window streams or waits for an approval.
// The answer keeps running on the server when the window leaves the chat; this shows it until it is done.
// Ruhige Laufanzeige: Punkte immer; ein Hinweis erst, wenn es dauert (ab 20 s), Laufzeit ab 1 Min. Für alle gleich, nicht einstellbar.
function activityHint(idleSince, startedAt = idleSince) {
  if (!idleSince) return "";
  const now = Date.now() / 1000, idle = now - idleSince;
  if (idle < 20) return "";
  if (idle < 60) return t("hintLonger");
  return t("hintWorking", { ai: S.me?.aiName || "KI", n: Math.max(1, Math.floor((now - startedAt) / 60)) });
}
function setRunningIndicator(on, info = {}) {
  const cur = els.inner.querySelector(".running-indicator");
  if (!on) { cur?.remove(); return; }
  if (cur) { cur.querySelector(".run-hint").textContent = activityHint(info.since); return; }
  const el = h("div", { class: "msg assistant running-indicator" },
    h("img", { class: "ai-avatar", src: "/icon-192.png", alt: "" }),
    h("div", { class: "bubble" }, h("div", { class: "typing" }, h("span"), h("span"), h("span")),
      h("div", { class: "run-hint" }, activityHint(info.since))));
  els.inner.append(el);
  scrollDown(true);
}
function runInfo(data) { return { since: data.runningSince }; }
async function syncChat() {
  if (document.hidden || !S.me || !S.chat || S.readOnly || S.streaming) return;
  if (els.inner.querySelector(".approval:not(.done)")) return;
  const id = S.chat.id;
  const data = await api("GET", `chats/${id}`).catch(() => null);
  if (!data || S.streaming || S.chat?.id !== id) return;
  const sig = (list) => list.map((m) => m.id).join(",");
  if (sig(data.messages) !== sig(S.messages)) {
    S.messages = data.messages;
    if (data.chat.title !== S.chat.title) { S.chat.title = data.chat.title; els.title.textContent = data.chat.title; }
    renderMessages();
    loadChats();
  }
  setRunningIndicator(!!data.running, runInfo(data));
}
// Runner asks for approval in the chat (instead of a popup on the computer).
function approvalCard(ev) {
  const card = h("div", { class: "approval", "data-approval": ev.id });
  const answer = async (allow) => {
    card.querySelectorAll("button").forEach((b) => (b.disabled = true));
    card.classList.add("done");
    try {
      await api("POST", `approvals/${ev.id}`, { allow });
      card.replaceChildren(h("div", { class: "approval-title" }, t(allow ? "approvalAllowed" : "approvalDenied"), ": ", t("tool_" + ev.tool)));
    } catch (e) {
      card.replaceChildren(h("div", { class: "approval-title" }, t("approvalGone")));
    }
  };
  card.append(
    h("div", { class: "approval-title" }, t("approvalAsk", { ai: S.me?.aiName || "KI", what: t("tool_" + ev.tool) })),
    h("pre", { class: "approval-text" }, ev.text),
    h("div", { class: "row", style: "gap:8px" },
      h("button", { class: "btn primary", onclick: () => answer(true) }, t("approvalAllow")),
      h("button", { class: "btn", onclick: () => answer(false) }, t("approvalDeny"))));
  return card;
}

async function api(method, path, body, opts = {}) {
  // Extra headers are merged, never replace the CSRF header.
  const { headers: extra, raw, ...rest } = opts;
  const init = { method, credentials: "same-origin", ...rest, headers: { "X-Family-AI": "1" } };
  if (body instanceof Blob || body instanceof ArrayBuffer) { init.body = body; }
  else if (body !== undefined) { init.headers["Content-Type"] = "application/json"; init.body = JSON.stringify(body); }
  Object.assign(init.headers, extra || {});
  const res = await fetch(`/api/${path}`, init);
  if (raw) { if (!res.ok) throw new ApiError(await errText(res)); return res; }
  if (res.status === 401 && path !== "login" && path !== "me") { location.reload(); throw new ApiError("401"); }
  if (res.status === 403 && !raw) {
    // Old code after a server update (e.g. a renamed CSRF header): reload once to get the new version.
    const ct0 = res.headers.get("content-type") || "";
    const msg = ct0.includes("json") ? (await res.clone().json().catch(() => ({}))).error || "" : "";
    if (/CSRF/.test(msg)) { await checkBuild(true); }
  }
  const ct = res.headers.get("content-type") || "";
  const data = ct.includes("json") ? await res.json() : await res.text();
  if (!res.ok) throw new ApiError((data && data.error) || res.statusText);
  return data;
}
async function errText(res) { try { const j = await res.json(); return j.error || res.statusText; } catch { return res.statusText; } }

function toast(msg) {
  const el = h("div", { class: "toast" }, msg);
  document.body.append(el);
  setTimeout(() => el.remove(), 2600);
}
const store = {
  get(k, d) { try { const v = localStorage.getItem("fai." + k); return v == null ? d : JSON.parse(v); } catch { return d; } },
  set(k, v) { try { localStorage.setItem("fai." + k, JSON.stringify(v)); } catch {} },
};
const initials = (n) => (n || "?").split(/\s+/).map((p) => p[0]).join("").slice(0, 2).toUpperCase();
const budgetLevel = (p) => (p >= 100 ? "full" : p >= 80 ? "warn" : "");
function resetText(b) {
  if (!b?.resetsAt) return "";
  const ms = new Date(b.resetsAt) - Date.now();
  const hours = Math.ceil(ms / 3600000);
  if (hours < 1) return t("resetSoon");
  if (hours < 24) return t("resetHours", { n: hours });
  const days = Math.ceil(hours / 24);
  return days === 1 ? t("resetDay") : t("resetDays", { n: days });
}
// Verbrauchsanzeige: Ring in der Kopfzeile (Tippen = Popup), Leiste über dem Eingabefeld erst bei 100 % (Server cached ~60 s).
function costsVisible() {
  const u = S.me?.user;
  return u?.profile?.showCosts ?? (u?.role !== "child");
}
async function refreshBudget() {
  const b = await api("GET", "me/budget").catch(() => null);
  S.budget = b?.available && b.hasLimit ? b : null;
  renderBudget();
}
function ringSvg(p) {
  const C = 2 * Math.PI * 7.2;
  const full = p >= 100, w = p < 50 ? 2 : 2.6;
  const col = full ? "#d64550" : p >= 80 ? "#e0a526" : p >= 50 ? "#7c5cff" : "var(--muted)";
  const track = full ? "" : `<circle cx="9" cy="9" r="7.2" fill="none" stroke="var(--border)" stroke-width="${w}"/>`;
  const arc = full ? `<circle cx="9" cy="9" r="7.2" fill="none" stroke="${col}" stroke-width="${w}"/>`
    : `<circle cx="9" cy="9" r="7.2" fill="none" stroke="${col}" stroke-width="${w}" stroke-linecap="round" stroke-dasharray="${(C * p / 100).toFixed(1)} ${C.toFixed(1)}" transform="rotate(-90 9 9)"/>`;
  return `<svg width="20" height="20" viewBox="0 0 18 18" aria-hidden="true">${track}${arc}</svg>`;
}
function renderBudget() {
  if (!els.budgetRing) return;
  const b = S.budget;
  const kid = !costsVisible();     // ohne Kostenanzeige (Standard bei Kindern): keine Verbrauchsanzeige, nur die Sperre bei 100 %
  els.budgetRing.classList.toggle("hidden", !b || kid);
  els.budgetPop.classList.add("hidden");
  els.menuBtn?.classList.toggle("budget-dot", !!b && !kid && b.percent >= 80);
  els.budgetBar.classList.toggle("hidden", !b || b.percent < 100);
  if (!b) return;
  const reset = resetText(b) || t("budgetNoReset");
  els.budgetRing.innerHTML = ringSvg(b.percent);
  els.budgetRing.setAttribute("aria-label", t("budgetPct", { p: b.percent }));
  els.budgetPop.replaceChildren(h("strong", {}, t("budgetPct", { p: b.percent })), h("div", { class: "hint" }, reset));
  if (b.percent >= 100) els.budgetBar.textContent = b.resetsAt ? t("budgetEmptyUntil", { when: resetText(b) }) : t("budgetEmpty");
}
const fmtMoney = (v) => (v == null ? "–" : v < 0.01 && v > 0 ? "<0,01" : v.toFixed(2).replace(".", ","));

// ---------- state ----------
const S = {
  info: null, me: null, models: [], defaultModel: null, chats: [], chat: null, messages: [],
  readOnly: false, ownerName: "", abort: null, pending: [], devices: [], kids: [], streaming: false,
};

// ---------- boot ----------
async function boot() {
  S.info = await api("GET", "info");
  if (S.info?.aiName) document.title = S.info.aiName;
  setLanguage(S.info.language);
  if (S.info.needsSetup) return renderSetup();
  try { S.me = await api("GET", "me"); } catch { return renderLogin(); }
  setLanguage(S.me.language);
  await startApp();
}

function brand(sub) {
  return h("div", { class: "brand" }, h("img", { src: "/icon-192.png", alt: "" }),
    h("div", {}, h("h1", {}, S.info?.aiName || "Lumi"), sub ? h("p", {}, sub) : null));
}

function renderSetup() {
  const err = h("div", { class: "error-text" });
  const f = {
    username: h("input", { type: "text", autocomplete: "username", required: true }),
    displayName: h("input", { type: "text" }),
    password: h("input", { type: "password", autocomplete: "new-password", required: true }),
    aiName: h("input", { type: "text", value: "Lumi" }),
    familyName: h("input", { type: "text" }),
    apiKey: h("input", { type: "password", placeholder: "sk-or-…" }),
    language: h("select", {}, h("option", { value: "de" }, "Deutsch"), h("option", { value: "en" }, "English")),
  };
  if (S.info.setupCodeRequired) f.setupCode = h("input", { type: "text", autocomplete: "off", autocapitalize: "characters", required: true, placeholder: "XXXX-XXXX" });
  const form = h("form", { class: "auth-card", onsubmit: async (e) => {
    e.preventDefault(); err.textContent = "";
    try {
      await api("POST", "setup", Object.fromEntries(Object.entries(f).map(([k, el]) => [k, el.value.trim()])));
      location.reload();
    } catch (x) { err.textContent = x.message; }
  } },
    brand(t("setupTitle")), h("p", { class: "hint" }, t("welcomeSetup")),
    f.setupCode ? field(t("setupCode"), f.setupCode, t("setupCodeHint")) : null,
    field(t("username"), f.username), field(t("displayName"), f.displayName), field(t("password"), f.password),
    field(t("aiName"), f.aiName), field(t("familyName"), f.familyName), field(t("apiKey"), f.apiKey), field(t("language"), f.language),
    err, h("button", { class: "btn primary", type: "submit" }, t("createAdmin")));
  document.body.replaceChildren(h("div", { class: "auth" }, form));
}

function field(label, input, hint) {
  return h("label", { class: "field" }, h("span", {}, label), input, hint ? h("div", { class: "hint" }, hint) : null);
}

function renderLogin() {
  const err = h("div", { class: "error-text" });
  const user = h("input", { type: "text", autocomplete: "username webauthn", autocapitalize: "none", required: true });
  const pw = h("input", { type: "password", autocomplete: "current-password", required: true });
  const form = h("form", { class: "auth-card", onsubmit: async (e) => {
    e.preventDefault(); err.textContent = "";
    try { await api("POST", "login", { username: user.value, password: pw.value }); location.reload(); }
    catch (x) { err.textContent = x.message; }
  } },
    brand(), field(t("username"), user), field(t("password"), pw), err,
    h("button", { class: "btn primary", type: "submit" }, t("login")),
    S.info.passkeys && window.PublicKeyCredential ? [h("div", { class: "divider" }, t("or")),
      h("button", { class: "btn", type: "button", onclick: () => passkeyLogin(err) }, icon("key"), t("passkeyLogin"))] : null);
  document.body.replaceChildren(h("div", { class: "auth" }, form));
  user.focus();
}

// ---------- passkeys ----------
const b64u = {
  dec(s) { s = s.replace(/-/g, "+").replace(/_/g, "/"); while (s.length % 4) s += "="; return Uint8Array.from(atob(s), (c) => c.charCodeAt(0)); },
  enc(buf) { return btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, ""); },
};
const toBytes = (v) => (Array.isArray(v) ? new Uint8Array(v) : b64u.dec(v));

async function passkeyLogin(err) {
  try {
    const { challengeId, options } = await api("POST", "passkeys/login/begin", {});
    const pub = { ...options, challenge: toBytes(options.challenge) };
    if (pub.allowCredentials) pub.allowCredentials = pub.allowCredentials.map((c) => ({ ...c, id: toBytes(c.id) }));
    if (pub.timeout) pub.timeout = Number(pub.timeout);
    const cred = await navigator.credentials.get({ publicKey: pub });
    const r = cred.response;
    await api("POST", "passkeys/login/finish", { challengeId, credential: {
      id: cred.id, rawId: b64u.enc(cred.rawId), type: cred.type,
      response: { clientDataJSON: b64u.enc(r.clientDataJSON), authenticatorData: b64u.enc(r.authenticatorData),
        signature: b64u.enc(r.signature), userHandle: r.userHandle ? b64u.enc(r.userHandle) : null } } });
    location.reload();
  } catch (x) { err.textContent = x.message || String(x); }
}

async function passkeyRegister() {
  const { challengeId, options } = await api("POST", "passkeys/register/begin", {});
  const pub = { ...options, challenge: toBytes(options.challenge), user: { ...options.user, id: toBytes(options.user.id) } };
  if (pub.excludeCredentials) pub.excludeCredentials = pub.excludeCredentials.map((c) => ({ ...c, id: toBytes(c.id) }));
  if (pub.timeout) pub.timeout = Number(pub.timeout);
  const cred = await navigator.credentials.create({ publicKey: pub });
  const r = cred.response;
  const name = /iPhone|iPad/.test(navigator.userAgent) ? "iPhone/iPad" : /Mac/.test(navigator.userAgent) ? "Mac" : /Windows/.test(navigator.userAgent) ? "Windows" : "Gerät";
  await api("POST", "passkeys/register/finish", { challengeId, name, credential: {
    id: cred.id, rawId: b64u.enc(cred.rawId), type: cred.type,
    response: { clientDataJSON: b64u.enc(r.clientDataJSON), attestationObject: b64u.enc(r.attestationObject) } } });
}

// ---------- app shell ----------
let els = {};
async function startApp() {
  const p = S.me.user.profile;
  els.chatList = h("div", { class: "chat-list" });
  els.search = h("input", { type: "text", placeholder: t("search"), oninput: debounce(loadChats, 250) });
  els.title = h("div", { class: "title" });
  els.codeBtn = h("button", { class: "code-toggle hidden", onclick: onCodeToggle });
  els.modelSelect = h("select", { class: "model-select", onchange: onModelChange });
  els.messages = h("div", { class: "messages" });
  els.inner = h("div", { class: "messages-inner" });
  els.messages.append(els.inner);
  els.input = h("textarea", { rows: 1, placeholder: t("writePlaceholder", { ai: S.me.aiName }), oninput: autosize, onkeydown: onKey });
  els.pending = h("div", { class: "pending-files" });
  els.fileInput = h("input", { type: "file", multiple: true, class: "hidden", accept: "image/*,.pdf,.txt,.md,.docx,.doc,.rtf,.xlsx,.pptx,.csv,.json,.html,.py,.js,.swift,.java,.c,.cpp,.cs,.ts", onchange: onFiles });
  els.send = h("button", { class: "send-btn", title: t("send"), html: I.send, onclick: onSendClick });
  keepTapWithKeyboard(els.send);
  els.mic = p.voice ? h("button", { class: "icon-btn", title: t("dictate"), html: I.mic, onclick: toggleDictation }) : null;
  els.voice = p.voice ? h("button", { class: "icon-btn", title: t("voiceChat"), html: I.wave, onclick: startVoiceMode }) : null;
  els.notice = h("div", { class: "notice hidden" });
  els.budgetBar = h("div", { class: "budget-bar full hidden" });
  els.budgetPop = h("div", { class: "budget-pop hidden" });
  els.budgetRing = h("button", { class: "budget-ring hidden", onclick: (e) => { e.stopPropagation(); els.budgetPop.classList.toggle("hidden"); } });
  document.addEventListener("click", () => els.budgetPop?.classList.add("hidden"));
  els.composer = h("div", { class: "composer-wrap" }, els.budgetBar, els.notice,
    h("div", { class: "composer" }, els.pending, els.input,
      h("div", { class: "composer-row" },
        h("button", { class: "icon-btn", title: t("attach"), html: I.clip, onclick: () => els.fileInput.click() }), els.fileInput,
        els.mic, h("div", { class: "spacer" }), els.voice, els.send)));
  els.kidsBox = h("div");
  const sidebar = h("aside", { class: "sidebar" },
    h("div", { class: "sidebar-head" }, h("img", { src: "/icon-192.png", alt: "" }), h("strong", {}, S.me.aiName),
      h("button", { class: "icon-btn menu-toggle", html: I.x, onclick: closeDrawer })),
    h("button", { class: "btn new-chat", onclick: () => newChat() }, icon("plus"), t("newChat")),
    h("div", { class: "search" }, els.search),
    els.chatList, els.kidsBox,
    h("div", { class: "sidebar-foot" },
      S.me.user.role === "admin" ? h("button", { class: "nav-item", onclick: openAdmin }, icon("shield"), t("admin")) : null,
      h("div", { class: "foot-row" },
        h("button", { class: "nav-item", onclick: openSettings }, h("span", { class: "avatar" }, initials(S.me.user.displayName)),
          h("span", { style: "flex:1" }, S.me.user.displayName), h("span", { html: I.gear, style: "display:inline-flex;color:var(--muted)" })),
        els.budgetRing, els.budgetPop)));
  const main = h("main", { class: "main" },
    h("div", { class: "topbar" },
      els.menuBtn = h("button", { class: "icon-btn menu-toggle", html: I.menu, onclick: openDrawer }),
      els.title, els.codeBtn, els.modelSelect,
      h("button", { class: "icon-btn", title: t("newChat"), html: I.pencil, onclick: () => newChat() })),
    els.messages, els.composer);
  els.app = h("div", { class: "app" }, sidebar, h("div", { class: "scrim", onclick: closeDrawer }), main);
  document.body.replaceChildren(els.app);
  refreshBudget();
  if (S.me.parentNotice) { els.notice.textContent = t("parentNotice"); els.notice.classList.remove("hidden"); }
  if (!S.me.hasKey) { els.notice.textContent = t("noKey"); els.notice.classList.remove("hidden"); }

  const m = await api("GET", "models");
  S.models = m.models; S.defaultModel = m.default; S.codeModel = m.codeDefault || null;
  S.escalation = !!m.escalation;
  fillModelSelect(S.defaultModel);
  if (p.code) S.devices = await api("GET", "devices").catch(() => []);
  if (["parent", "admin"].includes(S.me.user.role)) loadKids();
  await loadChats();
  if (p.code) {
    setInterval(refreshDevices, 5000);
    setInterval(showPendingApprovals, 3000);
    setInterval(syncChat, 4000);
    setInterval(() => { if (!document.hidden && S.me && !els.search.value.trim()) loadChats(); }, 5000);   // laufende Antworten in der Seitenleiste
    document.addEventListener("visibilitychange", () => { refreshDevices(); showPendingApprovals(); syncChat(); });
  }
  window.addEventListener("hashchange", route);
  route();
}

// Verbindungsstatus der Computer nachziehen und die Chatliste nur bei einer Änderung neu zeichnen.
async function refreshDevices() {
  if (document.hidden) return;
  const next = await api("GET", "devices").catch(() => null);
  if (!next) return;
  const key = (l) => l.map((d) => d.id + (d.online ? "1" : "0")).join();
  const changed = key(next) !== key(S.devices);
  S.devices = next;
  if (changed) { renderChatList(); updateCodeBtn(); }
}

function fillModelSelect(selected) {
  els.modelSelect.replaceChildren(...S.models.map((m) => h("option", { value: m.id }, m.name.replace(/^[^:]+:\s*/, ""))));
  if (selected) els.modelSelect.value = selected;
  els.modelSelect.classList.toggle("hidden", S.models.length < 2);
}

function openDrawer() { els.app.classList.add("drawer-open"); }
function closeDrawer() { els.app.classList.remove("drawer-open"); }
function debounce(fn, ms) { let tm; return (...a) => { clearTimeout(tm); tm = setTimeout(() => fn(...a), ms); }; }
function autosize() { els.input.style.height = "auto"; els.input.style.height = Math.min(els.input.scrollHeight, 220) + "px"; }
function onKey(e) {
  const mobile = matchMedia("(max-width: 820px)").matches;
  if (e.key === "Enter" && !e.shiftKey && !mobile && !e.isComposing) { e.preventDefault(); onSendClick(); }
}

async function loadChats() {
  const q = els.search.value.trim();
  S.chats = await api("GET", "chats" + (q ? `?q=${encodeURIComponent(q)}` : ""));
  renderChatList();
}

// Markierung für Programmier-Chats rechts in der Liste: </> und ein Punkt (grün = Runner verbunden).
function codeMark(c) {
  const dev = S.devices.find((d) => d.id === c.deviceId);
  const label = dev ? `${t("codeOn", { device: dev.name })} – ${dev.online ? t("online") : t("offline")}` : t("codeOn", { device: "" });
  return h("span", { class: "code-mark", title: label }, h("span", { class: "code-ic", html: I.code }),
    c.running ? h("span", { class: "run-dot badge" }) : null);
}

// Uhrzeiten für die Elternansicht: wann ein Chat zuletzt benutzt wurde, und wann jede Nachricht kam.
const fmtClock = (ts) => new Date(ts * 1000).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
function fmtLast(c) { return `${new Date(c.updatedAt * 1000).toLocaleDateString()}, ${fmtClock(c.updatedAt)}`; }

function renderChatList() {
  const groups = { [t("today")]: [], [t("yesterday")]: [], [t("week")]: [], [t("older")]: [] };
  const now = new Date(); const start = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime() / 1000;
  for (const c of S.chats) {
    const ts = c.updatedAt;
    const g = ts >= start ? t("today") : ts >= start - 86400 ? t("yesterday") : ts >= start - 6 * 86400 ? t("week") : t("older");
    groups[g].push(c);
  }
  els.chatList.replaceChildren(...Object.entries(groups).filter(([, v]) => v.length).flatMap(([title, list]) => [
    h("div", { class: "group-title" }, title),
    list.map((c) => h("a", { class: "chat-item" + (S.chat && S.chat.id === c.id ? " active" : ""), href: `#/c/${c.id}`, onclick: closeDrawer, ...chatMenuEvents(c) },
      h("span", { class: "title" }, c.title),
      c.mode === "code" ? codeMark(c) : (c.running ? h("span", { class: "run-dot" }) : null))),
  ].flat()));
}

// Rechtsklick (Mac/PC) bzw. langes Drücken (Touch) auf einen Chat: Umbenennen / Löschen.
function chatMenuEvents(c) {
  let timer = null, fired = false;
  const cancel = () => clearTimeout(timer);
  return {
    oncontextmenu: (e) => { e.preventDefault(); showChatMenu(c, e.clientX, e.clientY); },
    ontouchstart: (e) => {
      fired = false; const t0 = e.touches[0];
      timer = setTimeout(() => { fired = true; showChatMenu(c, t0.clientX, t0.clientY); }, 550);
    },
    ontouchmove: cancel, ontouchend: (e) => { cancel(); if (fired) e.preventDefault(); }, ontouchcancel: cancel,
  };
}

function showChatMenu(c, x, y) {
  document.querySelector(".ctx-menu")?.remove();
  const close = () => { menu.remove(); removeEventListener("pointerdown", away, true); removeEventListener("keydown", esc, true); removeEventListener("resize", close); };
  const away = (e) => { if (!menu.contains(e.target)) close(); };
  const esc = (e) => { if (e.key === "Escape") close(); };
  const menu = h("div", { class: "ctx-menu", role: "menu" },
    h("button", { role: "menuitem", onclick: () => { close(); renameChat(c); } }, icon("pencil"), t("rename")),
    h("button", { role: "menuitem", class: "danger", onclick: () => { close(); deleteChat(c); } }, icon("trash"), t("delete")));
  document.body.append(menu);
  const r = menu.getBoundingClientRect();
  menu.style.left = Math.max(8, Math.min(x, innerWidth - r.width - 8)) + "px";
  menu.style.top = Math.max(8, Math.min(y, innerHeight - r.height - 8)) + "px";
  addEventListener("pointerdown", away, true); addEventListener("keydown", esc, true); addEventListener("resize", close);
}

async function renameChat(c) {
  const title = prompt(t("rename"), c.title)?.trim();
  if (!title || title === c.title) return;
  try {
    const updated = await api("PATCH", `chats/${c.id}`, { title });
    c.title = updated.title;
    if (S.chat?.id === c.id) { S.chat.title = updated.title; els.title.textContent = updated.title; }
    renderChatList();
  } catch (x) { alert(x.message); }
}

async function deleteChat(c) {
  if (!confirm(t("confirmDelete"))) return;
  try {
    if (S.chat?.id === c.id && S.streaming) S.abort?.abort();
    await api("DELETE", `chats/${c.id}`);
    S.chats = S.chats.filter((x) => x.id !== c.id);
    if (S.chat?.id === c.id) { location.hash = "#/"; showEmpty(); } else renderChatList();
  } catch (x) { alert(x.message); }
}

async function loadKids() {
  S.kids = await api("GET", "family/children").catch(() => []);
  if (!S.kids.length) { els.kidsBox.replaceChildren(); return; }
  els.kidsBox.replaceChildren(h("div", { class: "group-title", style: "padding: 8px 16px 4px" }, t("children")),
    ...S.kids.map((k) => h("a", { class: "chat-item", style: "margin: 0 8px", href: `#/kid/${k.id}`, onclick: closeDrawer },
      h("span", { class: "avatar", style: "width:22px;height:22px;font-size:11px" }, initials(k.displayName)), h("span", { class: "title" }, k.displayName))));
}

// ---------- routing ----------
async function route() {
  const hash = location.hash;
  let m;
  if ((m = hash.match(/^#\/c\/([\w-]+)/))) return openChat(m[1]);
  if ((m = hash.match(/^#\/kid\/([\w-]+)/))) return openKid(m[1]);
  showEmpty();
}

// Vorauswahl für einen neuen Chat: beim Programmieren das eigene Modell (falls eingestellt), sonst das zuletzt gewählte.
function newChatModel(mode) {
  if (mode === "code" && S.codeModel) return S.codeModel;
  const last = store.get("lastModel");
  return last && S.models.some((m) => m.id === last) ? last : S.defaultModel;
}
function setComposerVisible(v) { els.composer.classList.toggle("hidden", !v); }

function showEmpty(mode = "chat", deviceId = null) {
  S.chat = null; S.messages = []; S.readOnly = false; S.newMode = mode; S.newDevice = deviceId;
  els.title.textContent = "";
  setComposerVisible(true);
  updateCodeBtn();
  els.modelSelect.disabled = false;
  fillModelSelect(newChatModel(mode));
  const sug = t("suggestions").filter((s, i) => i !== 2 || S.me.user.profile.images);
  els.inner.replaceChildren(h("div", { class: "empty" },
    h("img", { src: "/icon-192.png", alt: "" }),
    h("h2", {}, t("hello", { name: S.me.user.displayName.split(" ")[0] })), h("p", {}, t("howHelp")),
    mode === "chat" ? h("div", { class: "suggestions" }, sug.map((s) => h("button", { onclick: () => { els.input.value = s; autosize(); els.input.focus(); } }, s))) : null));
  els.messages.style.height = "";
  renderChatList();
  if (!matchMedia("(max-width: 820px)").matches) els.input.focus();
}

function newChat() {
  closeDrawer();
  location.hash = "#/";
  showEmpty();
}

// ---------- Programmieren im Chat ein-/ausschalten ----------
function codeState() {
  return S.chat ? { mode: S.chat.mode, deviceId: S.chat.deviceId } : { mode: S.newMode || "chat", deviceId: S.newDevice };
}

function updateCodeBtn() {
  const btn = els.codeBtn;
  if (!btn) return;
  const usable = S.me.user.profile.code && S.devices.length && !S.readOnly && !els.composer.classList.contains("hidden");
  btn.classList.toggle("hidden", !usable);
  if (!usable) return;
  const { mode, deviceId } = codeState();
  const dev = mode === "code" ? S.devices.find((d) => d.id === deviceId) : null;
  btn.classList.toggle("active", mode === "code");
  btn.title = mode === "code" ? `${t("codeOn", { device: dev?.name || "" })} – ${dev?.online ? t("online") : t("offline")}. ${t("codeStop")}` : t("codeStart");
  btn.replaceChildren(...[h("span", { class: "code-ic", html: I.code }),
    mode === "code" ? h("span", { class: "code-name" }, dev?.name || "") : null,
    mode === "code" ? h("span", { class: "dot" + (dev?.online ? " on" : "") }) : null].filter(Boolean));
}

function onCodeToggle() {
  if (S.streaming || S.readOnly) return;
  if (codeState().mode === "code") return setCodeMode("chat", null);
  if (S.devices.length === 1) return setCodeMode("code", S.devices[0].id);
  const ov = overlay(t("codeChoose"), h("div", {},
    S.devices.map((d) => h("button", { class: "nav-item", onclick: () => { ov.remove(); setCodeMode("code", d.id); } },
      icon("code"), d.name, h("span", { class: "tag " + (d.online ? "ok" : "") }, d.online ? t("online") : t("offline"))))));
}

async function setCodeMode(mode, deviceId) {
  const dev = S.devices.find((d) => d.id === deviceId);
  if (S.chat) {
    try { S.chat = await api("PATCH", `chats/${S.chat.id}`, { mode, deviceId }); } catch { return; }
    const notice = h("div", { class: "notice" }, mode === "code" ? t("codeNotice", { ai: S.me.aiName, device: dev?.name || "" }) : t("codeEnded"));
    els.inner.append(notice);
    scrollDown(true);
    const c = S.chats.find((x) => x.id === S.chat.id);
    if (c) { c.mode = S.chat.mode; c.deviceId = S.chat.deviceId; c.model = S.chat.model; }
    fillModelSelect(S.chat.model);
  } else {
    S.newMode = mode; S.newDevice = deviceId;
    if (S.codeModel) fillModelSelect(newChatModel(mode));
  }
  updateCodeBtn();
  renderChatList();
}

async function openChat(id) {
  if (S.chat?.id === id && S.streaming) return;
  if (S.streaming) S.abort?.abort();
  let data;
  try { data = await api("GET", `chats/${id}`); } catch { location.hash = "#/"; return; }
  S.chat = data.chat; S.messages = data.messages; S.readOnly = data.readOnly; S.ownerName = data.ownerName || "";
  els.title.textContent = S.chat.title;
  setComposerVisible(!S.readOnly);
  if (!S.models.some((m) => m.id === S.chat.model)) els.modelSelect.append(h("option", { value: S.chat.model }, S.chat.model));
  els.modelSelect.value = S.chat.model;
  els.modelSelect.disabled = S.readOnly;
  els.modelSelect.classList.toggle("hidden", S.models.length < 2 && !S.readOnly);
  renderMessages();
  setRunningIndicator(!!data.running, runInfo(data));
  renderChatList();
  updateCodeBtn();
}

// Eltern-Übersicht: Kennzahlen ohne Chatinhalte + KI-Wochenbericht (auf Knopfdruck)
function kidOverview(kidId) {
  let days = 7;
  const box = h("div", { class: "card ov" });
  const body = h("div", {});
  const report = h("div", { class: "ov-report" });
  const seg = (n) => h("button", { class: "btn" + (days === n ? " primary" : ""), onclick: () => { days = n; load(); } }, t("ovLastDays", { n }));
  async function load() {
    body.replaceChildren(h("p", { class: "hint" }, "…"));
    const o = await api("GET", `family/children/${kidId}/overview?days=${days}`).catch(() => null);
    if (!o) { body.replaceChildren(h("p", { class: "error-text" }, t("error"))); return; }
    const max = Math.max(1, ...o.perDay.map((d) => d.messages));
    const models = Object.entries(o.models).sort((a, b) => b[1] - a[1]).map(([m, n]) => `${m.split("/").pop()} · ${n}`).join("  ·  ");
    body.replaceChildren(
      h("div", { class: "ov-seg" }, seg(7), seg(30)),
      h("div", { class: "ov-stats" },
        [[o.questions, t("ovQuestions")], [o.chats, t("ovChats")], [`${o.activeDays}/${o.days}`, t("ovActive")], [`${fmtMoney(o.cost)} $`, t("ovCost")]]
          .map(([v, l]) => h("div", { class: "ov-stat" }, h("div", { class: "ov-num" }, String(v)), h("div", { class: "hint" }, l)))),
      o.questions ? h("div", { class: "ov-bars", title: t("ovQuestions") }, o.perDay.map((d) =>
        h("div", { class: "ov-bar", title: `${d.date}: ${d.messages}`, style: `height:${Math.max(3, Math.round((d.messages / max) * 100))}%` + (d.messages ? "" : ";opacity:.25") }))) : h("p", { class: "hint" }, t("ovNone")),
      models ? h("div", { class: "hint", style: "margin-top:8px" }, `${t("ovModels")}: ${models}`) : null);
  }
  const btn = h("button", { class: "btn", onclick: async () => {
    btn.disabled = true; btn.textContent = t("ovWorking");
    report.replaceChildren();
    try {
      const r = await api("POST", `family/children/${kidId}/report`, { days });
      const md = h("div", { class: "md" }); md.innerHTML = renderMarkdown(r.report);
      report.replaceChildren(md, h("p", { class: "hint" }, t("ovReportNote")));
    } catch (e) { report.replaceChildren(h("p", { class: "error-text" }, String(e.message || e))); }
    btn.disabled = false; btn.textContent = t("ovReport");
  } }, t("ovReport"));
  box.append(h("h3", { style: "margin: 0 0 10px" }, t("ovTitle")), body, h("div", { style: "margin-top:12px" }, btn), report);
  load();
  return box;
}

async function openKid(kidId) {
  if (!S.kids?.some((k) => k.id === kidId)) await loadKids(); // direct load: sidebar may not be filled yet
  const kid = S.kids.find((k) => k.id === kidId);
  const [chats, memories] = await Promise.all([
    api("GET", `family/children/${kidId}/chats`).catch(() => []),
    api("GET", `family/children/${kidId}/memories`).catch(() => []),
  ]);
  S.chat = null;
  els.title.textContent = kid?.displayName || "";
  setComposerVisible(false);
  updateCodeBtn();
  els.inner.replaceChildren(h("div", { style: "padding: 8px 0" },
    h("h2", { style: "margin: 0 0 12px" }, kid?.displayName),
    kidOverview(kidId),
    h("h3", { style: "margin: 20px 0 8px" }, t("ovChats")),
    chats.length ? chats.map((c) => h("a", { class: "chat-item", href: `#/c/${c.id}` }, h("span", { class: "title" }, c.title),
      h("span", { class: "hint" }, fmtLast(c)))) : h("p", { class: "hint" }, "–"),
    h("h3", { style: "margin: 24px 0 8px" }, t("memory")),
    h("p", { class: "hint" }, t("kidMemoryHint", { ai: S.me.aiName, name: kid?.displayName || "" })),
    memories.length ? memories.map((m) => h("div", { class: "list-item" }, h("div", { class: "grow" }, m.content))) : h("p", { class: "hint" }, "–")));
}

async function onModelChange() {
  const model = els.modelSelect.value;
  // Die Wahl in einem Programmier-Chat soll nicht die Vorauswahl der normalen Chats ändern.
  if (!(S.codeModel && codeState().mode === "code")) store.set("lastModel", model);
  if (S.chat && !S.readOnly) {
    S.chat = await api("PATCH", `chats/${S.chat.id}`, { model });
  }
}

// ---------- messages ----------
function renderMessages() {
  els.inner.replaceChildren();
  if (S.readOnly) els.inner.append(h("div", { class: "notice" }, t("readOnly", { name: S.ownerName })));
  let lastDay = "";
  S.messages.forEach((m, i) => {
    if (S.readOnly) {
      const day = new Date(m.createdAt * 1000).toLocaleDateString();
      if (day !== lastDay) { lastDay = day; els.inner.append(h("div", { class: "notice day-mark" }, day)); }
    }
    els.inner.append(messageEl(m, i === S.messages.length - 1));
  });
  scrollDown(true);
}

function scrollDown(force) {
  const el = els.messages;
  if (force || el.scrollHeight - el.scrollTop - el.clientHeight < 160) el.scrollTop = el.scrollHeight;
}

function attachmentsEl(atts) {
  if (!atts?.length) return null;
  return h("div", { class: "attachments" }, atts.map((a) =>
    a.kind === "image" || a.kind === "generated"
      ? h("img", { src: `/api/files/${a.fileId}`, alt: a.name, loading: "lazy", onclick: () => lightbox(`/api/files/${a.fileId}`) })
      : h("a", { class: "file-chip", href: `/api/files/${a.fileId}`, target: "_blank",
          onclick: (e) => { if (e.ctrlKey || e.metaKey || e.shiftKey) return; e.preventDefault(); openPreview(a); } }, icon("file"), a.name)));
}

// Vorschau für Dateien im Chat: PDF/Bild direkt, erzeugte Dokumente als Markdown-Quelltext, Text/CSV, sonst Download.
async function openPreview(att) {
  const url = `/api/files/${att.fileId}`;
  const body = h("div", { class: "viewer-body" }, h("p", { class: "muted" }, "…"));
  const close = () => { ov.remove(); document.removeEventListener("keydown", onKey); };
  const onKey = (e) => { if (e.key === "Escape") close(); };
  const ov = h("div", { class: "viewer", onclick: (e) => { if (e.target === ov) close(); } },
    h("div", { class: "viewer-panel" },
      h("div", { class: "viewer-head" }, h("strong", {}, att.name || "Datei"),
        h("span", { class: "grow" }),
        h("a", { class: "btn", href: url, download: att.name || "" }, t("download")),
        h("button", { class: "btn", onclick: close }, t("close"))),
      body));
  document.addEventListener("keydown", onKey);
  document.body.append(ov);
  const name = (att.name || "").toLowerCase();
  const mime = att.mime || "";
  try {
    if (mime === "application/pdf" || name.endsWith(".pdf")) {
      body.replaceChildren(h("iframe", { class: "viewer-frame", src: url, title: att.name }));
      return;
    }
    if (mime.startsWith("image/") || /\.(png|jpe?g|gif|webp|svg)$/.test(name)) {
      body.replaceChildren(h("img", { class: "viewer-img", src: url, alt: att.name }));
      return;
    }
    const p = await api("GET", `files/${att.fileId}/preview`);
    if (p.kind === "md") {
      const md = h("div", { class: "md" }); md.innerHTML = renderMarkdown(p.text);
      body.replaceChildren(h("p", { class: "muted small" }, t("previewNote")), md);
    } else if (p.kind === "html") {
      body.replaceChildren(h("iframe", { class: "viewer-frame", sandbox: "", srcdoc: p.text, title: att.name }));
    } else if (p.kind === "csv") {
      const rows = p.text.replace(/^\uFEFF/, "").split(/\r?\n/).filter(Boolean).slice(0, 500)
        .map((l) => l.split(l.includes(";") ? ";" : ",").map((c) => c.replace(/^"|"$/g, "").replace(/""/g, '"')));
      const tbl = h("table", {}, ...rows.map((r, i) => h("tr", {}, ...r.map((c) => h(i ? "td" : "th", {}, c)))));
      body.replaceChildren(h("div", { class: "md" }, tbl));
    } else if (p.kind === "text") {
      body.replaceChildren(h("pre", { class: "viewer-pre" }, p.text));
    } else {
      body.replaceChildren(h("p", {}, t("noPreview")));
    }
  } catch (e) {
    body.replaceChildren(h("p", { class: "error-text" }, String(e.message || e)));
  }
}

function lightbox(src) {
  const lb = h("div", { class: "lightbox", onclick: () => lb.remove() }, h("img", { src }));
  document.body.append(lb);
}

// Quellen: eine ruhige Zeile mit den ersten Namen; „+ N weitere“ klappt die ganze Liste auf.
function sourceHost(u) { try { return new URL(u).hostname.replace(/^www\./, ""); } catch { return u; } }
function sourcesEl(list) {
  const seen = new Set(), src = [];
  for (const x of list || []) if (x?.url && !seen.has(x.url)) { seen.add(x.url); src.push(x); }
  if (!src.length) return null;
  const link = (x, label) => h("a", { href: x.url, target: "_blank", rel: "noopener noreferrer", title: x.title || x.url }, label);
  const hosts = [], first = [];
  for (const x of src) { const hn = sourceHost(x.url); if (!hosts.includes(hn)) { hosts.push(hn); first.push(x); } if (first.length === 2) break; }
  const rest = src.length - first.length;
  const box = h("div", { class: "sources" });
  const line = h("div", { class: "sources-line" }, h("span", {}, t("sourcesLabel")),
    first.map((x, i) => [i ? ", " : " ", link(x, sourceHost(x.url))]).flat());
  if (rest > 0) {
    const list = h("div", { class: "sources-list hidden" }, src.map((x) => link(x, x.title ? `${x.title} (${sourceHost(x.url)})` : sourceHost(x.url))));
    const more = h("button", { class: "sources-more", type: "button", onclick: () => {
      const open = list.classList.toggle("hidden") === false;
      more.textContent = open ? t("sourcesLess") : t("sourcesMore", { n: rest });
    } }, t("sourcesMore", { n: rest }));
    line.append(" ", more);
    box.append(line, list);
  } else box.append(line);
  return box;
}
function messageEl(m, isLast) {
  if (m.role === "user") {
    return h("div", { class: "msg user" }, h("div", { class: "bubble" }, m.content, attachmentsEl(m.attachments),
      S.readOnly ? h("span", { class: "msg-time" }, fmtClock(m.createdAt)) : null));
  }
  const body = h("div", { class: "md" });
  body.innerHTML = renderMarkdown(m.content);
  wireCodeCopy(body);
  const meta = m.meta || {};
  const actions = S.readOnly ? null : h("div", { class: "msg-actions" + (isLast ? " show" : "") },
    h("button", { class: "icon-btn", title: t("copy"), html: I.copy, onclick: () => { navigator.clipboard.writeText(m.content); toast(t("copied")); } }),
    S.me.user.profile.voice ? h("button", { class: "icon-btn", title: t("readAloud"), html: I.speaker, onclick: (e) => speak(m.content, e.currentTarget) }) : null,
    isLast ? h("button", { class: "icon-btn", title: t("regenerate"), html: I.refresh, onclick: () => regenerate() }) : null,
    isLast && S.escalation ? h("button", { class: "icon-btn escalate", title: t("escalateHint"), onclick: () => regenerate(true) }, h("span", { html: I.spark }), t("escalate")) : null,
    meta.cost && costsVisible() ? h("span", { class: "meta-line", style: "margin-left:6px;align-self:center" }, `${fmtMoney(meta.cost)} $`) : null);
  return h("div", { class: "msg assistant" },
    h("img", { class: "ai-avatar", src: "/icon-192.png", alt: "" }),
    h("div", { class: "bubble" }, body, attachmentsEl(m.attachments),
      sourcesEl(meta.sources),
      meta.error ? h("div", { class: "error-text" }, meta.error) : null,
      S.readOnly ? h("div", { class: "msg-time" }, fmtClock(m.createdAt)) : null,
      actions));
}

function wireCodeCopy(root) {
  root.querySelectorAll("pre .copy").forEach((b) => b.addEventListener("click", () => {
    navigator.clipboard.writeText(b.nextElementSibling.textContent); b.textContent = t("copied");
    setTimeout(() => (b.textContent = t("copy")), 1500);
  }));
}

// ---------- sending ----------
function onSendClick() {
  if (S.streaming) { S.abort?.abort(); return; }
  send(els.input.value);
}

// iPhone: Solange die Tastatur offen ist, kann beim Antippen der Fokus aus dem Textfeld wandern, die Ansicht verschiebt sich
// und der Klick geht verloren. Darum schon beim Loslassen des Fingers auslösen (preventDefault unterdrückt den Folge-Klick,
// sonst würde das Senden sofort wieder als „Stopp“ zählen). Maus und Tastatur laufen weiter über onclick.
function keepTapWithKeyboard(btn) {
  btn.addEventListener("mousedown", (e) => e.preventDefault());
  btn.addEventListener("touchend", (e) => {
    const p = e.changedTouches[0], r = btn.getBoundingClientRect();
    if (document.activeElement !== els.input || p.clientX < r.left || p.clientX > r.right || p.clientY < r.top || p.clientY > r.bottom) return;
    e.preventDefault();
    onSendClick();
    els.input.blur();   // wie bisher: nach dem Antippen schließt sich die Tastatur
  });
}

async function ensureChat() {
  if (S.chat) return S.chat;
  const chat = await api("POST", "chats", { model: els.modelSelect.value, mode: S.newMode || "chat", deviceId: S.newDevice });
  S.chat = chat; S.messages = [];
  history.replaceState(null, "", `#/c/${chat.id}`);
  els.inner.replaceChildren();
  return chat;
}

async function send(text, { voice = false } = {}) {
  text = (text || "").trim();
  if (!text && !S.pending.length) return null;
  if (S.pending.some((p) => p.uploading)) { toast(t("stillUploading")); return null; }
  const attachments = S.pending.map((p) => p.id);
  els.input.value = ""; autosize();
  S.pending = []; renderPending();
  const chat = await ensureChat();
  return stream(`chats/${chat.id}/messages`, { content: text, attachments }, { voice });
}

async function regenerate(escalate = false) {
  if (!S.chat || S.streaming) return;
  const last = S.messages[S.messages.length - 1];
  if (last?.role === "assistant") { S.messages.pop(); els.inner.lastElementChild?.remove(); }
  return stream(`chats/${S.chat.id}/regenerate`, escalate ? { escalate: true } : {});
}

async function stream(path, body, { voice = false } = {}) {
  S.streaming = true;
  els.send.innerHTML = I.stop; els.send.title = t("stop");
  const live = { content: "", attachments: [], sources: [], status: [] };
  const bodyEl = h("div", { class: "md" });
  const dotsEl = h("div", { class: "typing" }, h("span"), h("span"), h("span"));   // bleibt bis zum Ende der Antwort, auch wenn schon Text kommt
  const statusEl = h("div");
  const attEl = h("div");
  const srcEl = h("div");
  const hintEl = h("div", { class: "run-hint" });
  const startedAt = Date.now() / 1000;
  let lastEvent = startedAt;      // Hinweis nur, wenn eine Weile nichts Neues kommt (fließender Text braucht keinen)
  const hintTimer = setInterval(() => { hintEl.textContent = activityHint(lastEvent, startedAt); }, 4000);
  const bubble = h("div", { class: "msg assistant" }, h("img", { class: "ai-avatar", src: "/icon-192.png", alt: "" }),
    h("div", { class: "bubble" }, statusEl, bodyEl, dotsEl, hintEl, attEl, srcEl));
  let final = null;
  const streamChat = S.chat?.id;
  S.abort = new AbortController();
  let pendingRender = false;
  const renderLive = () => {
    if (pendingRender) return; pendingRender = true;
    requestAnimationFrame(() => { pendingRender = false; bodyEl.innerHTML = renderMarkdown(live.content); scrollDown(); });
  };
  try {
    const res = await api("POST", path, body, { raw: true, signal: S.abort.signal });
    const reader = res.body.getReader();
    const dec = new TextDecoder();
    let buf = "";
    let appended = false;
    if (!path.endsWith("regenerate")) { /* user message comes as first event */ } else { els.inner.append(bubble); appended = true; }
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      buf += dec.decode(value, { stream: true });
      let idx;
      while ((idx = buf.indexOf("\n\n")) >= 0) {
        const chunk = buf.slice(0, idx); buf = buf.slice(idx + 2);
        if (!chunk.startsWith("data:")) continue;
        let ev; try { ev = JSON.parse(chunk.slice(5)); } catch { continue; }
        lastEvent = Date.now() / 1000; hintEl.textContent = "";
        switch (ev.t) {
          case "user":
            loadChats();
            if (S.chat?.id !== streamChat) break;
            S.messages.push(ev.message);
            els.inner.querySelector(".empty")?.remove();
            els.inner.append(messageEl(ev.message));
            els.inner.append(bubble); appended = true; scrollDown(true);
            break;
          case "text": live.content += ev.v; renderLive(); break;
          case "status":   // technische Statuszeilen (Datei/Befehl) nur im Programmier-Modus; sonst Protokoll meta.toolLog
            if (S.chat?.mode === "code") { statusEl.append(h("div", { class: "status-line" }, ev.v)); scrollDown(); }
            break;
          case "image": attEl.append(attachmentsEl([{ fileId: ev.fileId, kind: "generated", name: "" }])); scrollDown(); break;
          case "file": attEl.append(attachmentsEl([{ fileId: ev.fileId, kind: "document-out", name: ev.name }])); scrollDown(); break;
          case "approval": statusEl.append(approvalCard(ev)); scrollDown(true); break;
          case "source": live.sources.push(ev); break;
          case "error": statusEl.append(h("div", { class: "error-text" }, ev.v)); break;
          case "done": final = ev.message; break;
          case "title":
            els.title.textContent = ev.v;
            if (S.chat) S.chat.title = ev.v;
            loadChats();
            break;
        }
      }
    }
    if (!appended && S.chat?.id === streamChat) els.inner.append(bubble);
  } catch (x) {
    if (x.name !== "AbortError") statusEl.append(h("div", { class: "error-text" }, x.message));
  } finally {
    S.streaming = false; S.abort = null; clearInterval(hintTimer); hintEl.remove(); dotsEl.remove();
    els.send.innerHTML = I.send; els.send.title = t("send");
  }
  if (S.chat?.id !== streamChat) { loadChats(); return final; }
  if (final) {
    S.messages.push(final);
    const el = messageEl(final, true);
    if (statusEl.childElementCount) el.querySelector(".bubble").prepend(...statusEl.childNodes);
    els.inner.querySelectorAll(".msg-actions.show").forEach((e) => e.classList.remove("show"));
    bubble.replaceWith(el);
    if (store.get("autoRead", false) && !voice && S.me.user.profile.voice) speak(final.content);
    refreshBudget();
  } else if (S.chat) {
    // Generation continues on the server if the connection dropped; reload shortly.
    setTimeout(() => S.chat && openChat(S.chat.id), 1500);
  }
  loadChats();
  scrollDown();
  return final;
}

// ---------- files ----------
const MAX_FILES = 50; // pro Nachricht, wie am Server
function takeFiles(files) {
  const room = Math.max(0, MAX_FILES - S.pending.length);
  if (files.length > room) toast(t("tooManyFiles").replace("{n}", MAX_FILES));
  return files.slice(0, room);
}
// bis zu 3 Dateien gleichzeitig hochladen (schneller bei vielen Fotos), Reihenfolge der Chips bleibt
async function uploadAll(files) {
  const queue = [...files];
  await Promise.all(Array.from({ length: Math.min(3, queue.length) }, async () => { while (queue.length) await uploadFile(queue.shift()); }));
}
async function onFiles() {
  const files = takeFiles([...els.fileInput.files]);
  els.fileInput.value = "";
  await uploadAll(files);
}

async function uploadFile(file, { library = false } = {}) {
  const entry = { name: file.name, uploading: true, preview: file.type.startsWith("image/") ? URL.createObjectURL(file) : null };
  if (!library) { S.pending.push(entry); renderPending(); }
  try {
    const res = await fetch(`/api/files${library ? "?library=1" : ""}`, { method: "POST", body: file, credentials: "same-origin",
      headers: { "X-Family-AI": "1", "Content-Type": file.type || "application/octet-stream", "X-Filename": encodeURIComponent(file.name) } });
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || res.statusText);
    Object.assign(entry, { id: data.id, uploading: false, kind: data.kind });
    return data;
  } catch (x) {
    toast(`${file.name}: ${x.message}`);
    S.pending = S.pending.filter((p) => p !== entry);
  } finally { renderPending(); }
}

function renderPending() {
  els.pending.replaceChildren(...S.pending.map((p) => h("span", { class: "file-chip" },
    p.preview ? h("img", { src: p.preview, alt: "" }) : icon("file"), p.uploading ? "…" : "", p.preview ? null : p.name,
    h("button", { html: "×", title: t("delete"), onclick: () => { S.pending = S.pending.filter((x) => x !== p); renderPending(); } }))));
}

document.addEventListener("paste", (e) => {
  if (!els.input || document.activeElement !== els.input) return;
  const files = [...(e.clipboardData?.files || [])];
  if (files.length) { e.preventDefault(); uploadAll(takeFiles(files)); }
});
document.addEventListener("dragover", (e) => { if (els.input) e.preventDefault(); });
document.addEventListener("drop", (e) => {
  if (!els.input || S.readOnly) return;
  e.preventDefault(); uploadAll(takeFiles([...(e.dataTransfer?.files || [])]));
});

// ---------- voice ----------
// iOS/Safari only allow audio.play() on an element that was started inside a user
// gesture. One shared element is "unlocked" by the first tap and reused afterwards,
// so playback also works after the async TTS request (and in hands-free voice chat).
const player = new Audio();
let playerUnlocked = false, currentAudio = null;
/** A valid 0.1 s silent WAV (an empty one is rejected by some browsers). */
function silentWav() {
  const n = 800, b = new DataView(new ArrayBuffer(44 + n * 2));
  const str = (o, s) => [...s].forEach((c, i) => b.setUint8(o + i, c.charCodeAt(0)));
  str(0, "RIFF"); b.setUint32(4, 36 + n * 2, true); str(8, "WAVEfmt "); b.setUint32(16, 16, true);
  b.setUint16(20, 1, true); b.setUint16(22, 1, true); b.setUint32(24, 8000, true); b.setUint32(28, 16000, true);
  b.setUint16(32, 2, true); b.setUint16(34, 16, true); str(36, "data"); b.setUint32(40, n * 2, true);
  return URL.createObjectURL(new Blob([b], { type: "audio/wav" }));
}
function unlockAudio() {
  if (playerUnlocked) return;
  playerUnlocked = true;
  player.src = silentWav();
  player.play().catch(() => { playerUnlocked = false; });
}
document.addEventListener("pointerdown", unlockAudio, { capture: true });
document.addEventListener("keydown", unlockAudio, { capture: true });

async function speak(text, btn) {
  if (currentAudio) { player.pause(); currentAudio = null; if (btn?.classList.contains("active")) { btn.classList.remove("active"); return; } }
  btn?.classList.add("active");
  unlockAudio();
  try {
    const res = await api("POST", "tts", { text }, { raw: true });
    const url = URL.createObjectURL(await res.blob());
    currentAudio = player;
    player.src = url;
    await new Promise((resolve, reject) => {
      player.onended = resolve;
      player.onerror = () => reject(new Error(t("audioFailed")));
      player.play().catch(reject);
    });
    URL.revokeObjectURL(url);
  } catch (x) { toast(x.name === "NotAllowedError" ? t("audioBlocked") : x.message); }
  finally { btn?.classList.remove("active"); currentAudio = null; }
}

function recorderMime() {
  for (const m of ["audio/webm;codecs=opus", "audio/webm", "audio/mp4", "audio/ogg"]) if (window.MediaRecorder?.isTypeSupported?.(m)) return m;
  return "";
}

/** Browsers only expose the microphone in a secure context (HTTPS or localhost). */
function micProblem() {
  if (navigator.mediaDevices?.getUserMedia && window.MediaRecorder) return null;
  if (window.isSecureContext) return { text: t("micUnsupported") };
  const url = (S.info?.publicURL || "").replace(/\/+$/, "");
  return url && /^https:\/\//i.test(url) ? { text: t("micNeedsHttpsAt", { url }), url } : { text: t("micNeedsHttps") };
}

function showMicProblem(p) {
  overlay(t("micTitle"), h("div", {},
    h("p", {}, p.text),
    p.url ? h("div", { style: "margin-top:12px" }, h("a", { class: "btn primary", href: p.url + location.pathname + location.search }, t("micOpenHttps"))) : null));
}

/** Records until stop() or (with autoStop) ~1.3 s of silence after speech. */
async function record({ autoStop = false, onLevel } = {}) {
  const streamM = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true } });
  const mime = recorderMime();
  const rec = new MediaRecorder(streamM, mime ? { mimeType: mime } : {});
  const chunks = [];
  rec.ondataavailable = (e) => e.data.size && chunks.push(e.data);
  let ctx, raf;
  const done = new Promise((resolve) => {
    rec.onstop = () => {
      streamM.getTracks().forEach((tr) => tr.stop());
      cancelAnimationFrame(raf); ctx?.close();
      resolve(new Blob(chunks, { type: rec.mimeType || mime || "audio/webm" }));
    };
  });
  rec.start(250);
  let spoke = false, silentSince = performance.now(); // Pegel-Zustand (für Autostopp, Live-Text und Stille-Erkennung)
  if (autoStop || onLevel) {
    ctx = new AudioContext();
    const an = ctx.createAnalyser(); an.fftSize = 1024;
    ctx.createMediaStreamSource(streamM).connect(an);
    const data = new Uint8Array(an.fftSize);
    const started = performance.now();
    const loop = () => {
      an.getByteTimeDomainData(data);
      let sum = 0; for (const v of data) sum += (v - 128) ** 2;
      const rms = Math.sqrt(sum / data.length) / 128;
      onLevel?.(rms);
      const nowT = performance.now();
      if (rms > 0.04) { spoke = true; silentSince = nowT; }
      if (autoStop && rec.state === "recording") {
        if (spoke && nowT - silentSince > 1300) return rec.stop();
        if (!spoke && nowT - started > 12000) return rec.stop();
        if (nowT - started > 90000) return rec.stop();
      }
      raf = requestAnimationFrame(loop);
    };
    loop();
  }
  return {
    stop: () => rec.state !== "inactive" && rec.stop(), done,
    snapshot: () => new Blob(chunks, { type: rec.mimeType || mime || "audio/webm" }), // bisherige Aufnahme (für Live-Text)
    spoke: () => spoke, silentMs: () => performance.now() - silentSince,
  };
}

// tailSilent: Die Aufnahme endet in einer Pause. Dann erfindet Whisper gern „Vielen Dank.“ – der Server streicht das am Ende.
async function transcribe(blob, { tailSilent = false } = {}) {
  if (blob.size < 1500) return "";
  const headers = { "Content-Type": blob.type };
  if (tailSilent) headers["X-Tail-Silent"] = "1";
  const res = await api("POST", "stt", blob, { headers });
  return (res.text || "").trim();
}

let dictation = null;
async function toggleDictation() {
  if (dictation) { dictation.stop(); return; }
  const problem = micProblem();
  if (problem) return showMicProblem(problem);
  let timer = null, inflight = Promise.resolve();
  try {
    dictation = await record({ onLevel: () => {} });
    els.mic.classList.add("recording");
    const rec = dictation;
    const base = els.input.value, sep = base ? " " : "";
    const show = (text) => { els.input.value = base + sep + text; autosize(); };
    // Live-Text: alle paar Sekunden die bisherige Aufnahme erkennen und anzeigen (am Ende ersetzt die endgültige Erkennung alles)
    let busy = false;
    timer = setInterval(() => {
      if (busy || !rec.spoke()) return;
      busy = true;
      inflight = transcribe(rec.snapshot(), { tailSilent: rec.silentMs() > 700 })
        .then((text) => { if (dictation === rec && text) show(text); })
        .catch(() => {}).finally(() => { busy = false; });
    }, 2500);
    const blob = await rec.done;
    clearInterval(timer); timer = null;
    const spoke = rec.spoke(), tailSilent = rec.silentMs() > 700;
    dictation = null; els.mic.classList.remove("recording");
    els.mic.disabled = true;
    await inflight;
    if (!spoke) { show(""); els.input.value = base; autosize(); return; } // nur Stille aufgenommen: nichts erkennen
    const text = await transcribe(blob, { tailSilent });
    show(text);
    if (text) els.input.focus(); else els.input.value = base;
    autosize();
  } catch (x) { toast(x.message || String(x)); dictation = null; els.mic.classList.remove("recording"); }
  finally { if (timer) clearInterval(timer); els.mic.disabled = false; }
}

async function startVoiceMode() {
  const problem = micProblem();
  if (problem) return showMicProblem(problem);
  const orb = h("div", { class: "duo idle" }, h("div", { class: "spin" }, h("i", { class: "c1" }), h("i", { class: "c2" })));
  const status = h("div", { class: "voice-status" }, t("voiceHint"));
  let active = true, rec = null;
  const ov = h("div", { class: "voice-overlay" }, orb, status,
    h("button", { class: "btn", onclick: () => { active = false; rec?.stop(); currentAudio?.pause(); ov.remove(); } }, icon("x"), t("tapToEnd")));
  $(".main").append(ov);
  while (active) {
    try {
      orb.className = "duo listening"; status.textContent = t("listening");
      let smooth = 0;
      rec = await record({ autoStop: true, onLevel: (v) => { smooth = Math.max(Math.min(1, v * 7), smooth * 0.82); orb.style.setProperty("--lvl", smooth.toFixed(3)); } });
      const blob = await rec.done; rec = null;
      if (!active) break;
      orb.className = "duo thinking"; orb.style.setProperty("--lvl", 0); status.textContent = t("thinking");
      const text = await transcribe(blob, { tailSilent: true });
      if (!text) continue;
      status.textContent = `„${text}“`;
      const answer = await send(text, { voice: true });
      if (!active || !answer?.content) continue;
      orb.className = "duo speaking"; orb.style.setProperty("--lvl", 0); status.textContent = t("speaking");
      await speak(answer.content);
    } catch (x) {
      status.textContent = x.message || String(x);
      orb.className = "duo idle";
      await new Promise((r) => setTimeout(r, 2500));
      if (/Permission|NotAllowed/i.test(String(x))) break;
    }
  }
}

// ---------- overlays ----------
function overlay(title, content, { wide = false, tabs = null } = {}) {
  const ov = h("div", { class: "overlay", onclick: (e) => { if (e.target === ov) ov.remove(); } },
    h("div", { class: "modal" + (wide ? " wide" : "") },
      h("div", { class: "modal-head" }, h("h2", {}, title), h("button", { class: "icon-btn", html: I.x, onclick: () => ov.remove() })),
      tabs, h("div", { class: "modal-body" }, content)));
  document.body.append(ov);
  return ov;
}

function tabbed(title, tabs, opts) {
  const body = h("div");
  const bar = h("div", { class: "tabs" });
  const show = (i) => {
    [...bar.children].forEach((b, j) => b.classList.toggle("active", i === j));
    body.replaceChildren(h("div", { class: "hint" }, "…"));
    Promise.resolve(tabs[i][1]()).then((c) => body.replaceChildren(c)).catch((x) => body.replaceChildren(h("div", { class: "error-text" }, x.message)));
  };
  tabs.forEach(([name], i) => bar.append(h("button", { onclick: () => show(i) }, name)));
  const ov = overlay(title, body, { ...opts, tabs: bar });
  show(0);
  return ov;
}

const sw = (label, checked, onchange) => h("label", { class: "switch" }, h("span", {}, label), h("input", { type: "checkbox", checked, onchange }));

// ---------- personal settings ----------
function openSettings() {
  closeDrawer();
  const p = S.me.user.profile;
  const tabs = [[t("account"), accountTab]];
  if (p.memory) tabs.push([t("memory"), memoryTab]);
  if (p.documents) tabs.push([t("documents"), documentsTab]);
  if (p.code) tabs.push([t("devices"), devicesTab]);
  tabbed(t("settings"), tabs);
}

async function accountTab() {
  const box = h("div");
  const b = await api("GET", "me/budget").catch(() => null);
  if (b?.available && costsVisible()) {
    box.append(h("div", { class: "section" }, h("h3", {}, t("budget")),
      b.hasLimit ? [h("div", {}, t("budgetPct", { p: b.percent }),
        h("span", { class: "hint" }, ` · ${resetText(b) || t("budgetNoReset")}`)),
        h("div", { class: "bar " + budgetLevel(b.percent) }, h("div", { style: `width:${b.percent}%` }))] : h("div", { class: "hint" }, t("noLimit"))));
  }
  const prefs = h("div", { class: "section" }, h("h3", {}, t("preferences")),
    S.me.user.profile.voice ? sw(t("autoRead"), store.get("autoRead", false), (e) => store.set("autoRead", e.target.checked)) : null);
  const oldPw = h("input", { type: "password", autocomplete: "current-password" });
  const newPw = h("input", { type: "password", autocomplete: "new-password" });
  const err = h("div", { class: "error-text" });
  const pwBox = h("div", { class: "section" }, h("h3", {}, t("changePassword")), field(t("oldPassword"), oldPw), field(t("newPassword"), newPw), err,
    h("button", { class: "btn", onclick: async () => {
      err.textContent = "";
      try { await api("POST", "me/password", { old: oldPw.value, new: newPw.value }); oldPw.value = newPw.value = ""; toast(t("passwordChanged")); }
      catch (x) { err.textContent = x.message; }
    } }, t("save")));
  const pkList = h("div");
  const loadPk = async () => {
    const list = await api("GET", "passkeys").catch(() => []);
    pkList.replaceChildren(...list.map((k) => h("div", { class: "list-item" }, icon("key"), h("div", { class: "grow" }, k.name,
      h("div", { class: "hint" }, new Date(k.createdAt * 1000).toLocaleDateString())),
      h("button", { class: "icon-btn", html: I.trash, onclick: async () => { await api("DELETE", `passkeys/${encodeURIComponent(k.id)}`); loadPk(); } }))));
  };
  loadPk();
  const pkErr = h("div", { class: "error-text" });
  const pkBox = h("div", { class: "section" }, h("h3", {}, t("passkeys")), pkList,
    S.info.passkeys && window.PublicKeyCredential
      ? h("button", { class: "btn", onclick: async () => { pkErr.textContent = ""; try { await passkeyRegister(); loadPk(); toast(t("saved")); } catch (x) { pkErr.textContent = x.message || String(x); } } }, icon("key"), t("addPasskey"))
      : h("div", { class: "hint" }, t("passkeysNeedURL")), pkErr);
  box.append(prefs, pwBox, pkBox,
    h("button", { class: "btn danger", onclick: async () => { await api("POST", "logout", {}); location.hash = ""; location.reload(); } }, icon("logout"), t("logout")));
  return box;
}

async function memoryTab() {
  const list = h("div");
  const load = async () => {
    const mems = await api("GET", "memories");
    list.replaceChildren(...mems.map((m) => h("div", { class: "list-item" }, h("div", { class: "grow" }, m.content),
      h("button", { class: "icon-btn", html: I.trash, onclick: async () => { await api("DELETE", `memories/${m.id}`); load(); } }))));
  };
  await load();
  const input = h("input", { type: "text", placeholder: t("addMemory") });
  return h("div", {}, h("p", { class: "hint" }, t("memoryHint", { ai: S.me.aiName })), list,
    h("div", { class: "row", style: "margin-top:12px" }, h("div", { class: "grow" }, input),
      h("button", { class: "btn", onclick: async () => { if (!input.value.trim()) return; await api("POST", "memories", { content: input.value }); input.value = ""; load(); } }, t("add"))));
}

async function documentsTab() {
  const list = h("div");
  const load = async () => {
    const docs = await api("GET", "documents");
    list.replaceChildren(...docs.map((d) => h("div", { class: "list-item" }, icon("file"),
      h("div", { class: "grow" }, h("a", { href: `/api/files/${d.id}`, target: "_blank" }, d.name)),
      h("span", { class: "tag " + (d.indexed ? "ok" : "") }, d.indexed ? t("indexed") : t("indexing")),
      h("button", { class: "icon-btn", html: I.trash, onclick: async () => { await api("DELETE", `documents/${d.id}`); load(); } }))));
  };
  await load();
  const input = h("input", { type: "file", multiple: true, class: "hidden", accept: ".pdf,.txt,.md,.docx,.doc,.rtf,.xlsx,.pptx,.csv,.json,.html", onchange: async () => {
    for (const f of input.files) await uploadFile(f, { library: true });
    input.value = ""; load(); setTimeout(load, 4000);
  } });
  return h("div", {}, h("p", { class: "hint" }, t("documentsHint", { ai: S.me.aiName })), list,
    h("button", { class: "btn", style: "margin-top:12px", onclick: () => input.click() }, icon("plus"), t("upload")), input);
}

const RUNNER_FILES = [
  ["family-ai-runner-tray-windows-x64.exe", "runnerWinApp"],
  ["family-ai-runner-tray-windows-arm64.exe", "runnerWinAppArm"],
  ["family-ai-runner-macos-app.zip", "runnerMacApp"],
  ["family-ai-runner-macos", "macOS (Terminal)"], // only without the app (Docker image)
  ["family-ai-runner-linux-x64", "Linux (x64)"],
  ["family-ai-runner-linux-arm64", "Linux (ARM)"],
];

async function runnerHelp(token) {
  const server = location.origin;
  // SHA256SUMS lists exactly the runner builds bundled with this server.
  const sums = await fetch("/runner/SHA256SUMS", { cache: "no-store" }).then((r) => (r.ok ? r.text() : "")).catch(() => "");
  const have = new Set(sums.split("\n").map((l) => l.trim().split(/\s+/)[1]).filter(Boolean));
  const files = RUNNER_FILES.filter(([f]) => have.has(f) && !(f === "family-ai-runner-macos" && have.has("family-ai-runner-macos-app.zip")));
  const tokenText = h("div", { class: "code-block" }, token);
  const copyBtn = h("button", { class: "btn", onclick: async () => {
    try { await navigator.clipboard.writeText(token); toast(t("copied")); }
    catch { // no clipboard access (e.g. plain http): select the key so Cmd/Ctrl+C works
      const r = document.createRange(); r.selectNodeContents(tokenText);
      const sel = getSelection(); sel.removeAllRanges(); sel.addRange(r);
    }
  } }, icon("copy"), t("copy"));
  const tokenBox = h("div", { class: "row", style: "flex-wrap:wrap;gap:8px;align-items:center" }, tokenText, copyBtn);
  const ua = navigator.userAgent;
  const mine = /Windows/.test(ua) ? "family-ai-runner-tray-windows-x64.exe" : /Mac OS X/.test(ua) && !/iPhone|iPad/.test(ua) ? "family-ai-runner-macos-app.zip" : "";
  const terminalOnly = files.some(([f]) => f === "family-ai-runner-macos") || files.some(([f]) => f.includes("linux"));
  return h("div", { class: "card" },
    h("p", {}, t("tokenOnce")), tokenBox,
    h("p", {}, h("strong", {}, "1. "), t("runnerStep1")),
    files.length
      ? h("div", { class: "row", style: "flex-wrap:wrap;gap:8px" }, files.map(([f, label]) =>
          h("a", { class: "btn" + (f === mine ? " primary" : ""), href: `/runner/${f}`, download: f }, icon("download"), /^runner/.test(label) ? t(label) : label)))
      : h("p", { class: "hint" }, t("runnerMissing")),
    h("p", {}, h("strong", {}, "2. "), t("runnerStep2")),
    h("div", { class: "code-block" }, `${t("runnerServer")}: ${server}\n${t("runnerToken")}: ${token}\n${t("runnerWorkspace")}: ${t("runnerWorkspaceEx")}`),
    h("p", { class: "hint" }, t("runnerMacApp2"), " ", t("runnerSmartScreen")),
    terminalOnly ? h("details", {}, h("summary", { class: "hint" }, t("runnerCli")),
      files.some(([f]) => f === "family-ai-runner-macos") ? h("p", { class: "hint" }, t("runnerMac")) : null,
      h("div", { class: "code-block" }, `./family-ai-runner-linux-x64 --server ${server} --token ${token} --workspace ~/projekte/spiel`),
      h("p", { class: "hint" }, t("runnerFlags"))) : null);
}

async function devicesTab() {
  const list = h("div");
  const out = h("div");
  const load = async () => {
    S.devices = await api("GET", "devices");
    list.replaceChildren(...S.devices.map((d) => h("div", { class: "list-item" }, icon("code"),
      h("div", { class: "grow" }, d.name, h("div", { class: "hint" }, [d.platform, d.workspace].filter(Boolean).join(" · "))),
      h("span", { class: "tag " + (d.online ? "ok" : "") }, d.online ? t("online") : t("offline")),
      h("button", { class: "icon-btn", html: I.trash, onclick: async () => { await api("DELETE", `devices/${d.id}`); load(); } }))));
  };
  await load();
  const name = h("input", { type: "text", placeholder: t("deviceName") });
  return h("div", {}, h("p", { class: "hint" }, t("devicesHint", { ai: S.me.aiName })), list,
    h("div", { class: "row", style: "margin-top:12px" }, h("div", { class: "grow" }, name),
      h("button", { class: "btn", onclick: async () => {
        const r = await api("POST", "devices", { name: name.value || "Computer" });
        name.value = ""; load();
        out.replaceChildren(await runnerHelp(r.token));
      } }, t("addDevice"))), out);
}

// ---------- admin ----------
let catalogCache = null;
async function getCatalog() { if (!catalogCache) catalogCache = await api("GET", "admin/catalog"); return catalogCache; }

function openAdmin() {
  closeDrawer();
  tabbed(t("admin"), [[t("people"), peopleTab], [t("family"), familyTab], [t("budgets"), budgetsTab]], { wide: true });
}

async function peopleTab() {
  const users = await api("GET", "admin/users");
  const box = h("div");
  const roleName = (r) => t("role" + r[0].toUpperCase() + r.slice(1));
  box.append(...users.map((u) => h("div", { class: "list-item" }, h("span", { class: "avatar" }, initials(u.displayName)),
    h("div", { class: "grow" }, h("strong", {}, u.displayName), " ", h("span", { class: "hint" }, `@${u.username}`),
      h("div", { class: "row", style: "gap:6px;margin-top:2px" }, h("span", { class: "tag" }, roleName(u.role)),
        h("span", { class: "tag " + (u.hasKey ? "ok" : "warn") }, u.hasKey ? t("keySet") : t("keyMissing")),
        u.disabled ? h("span", { class: "tag warn" }, t("disabled")) : null)),
    h("button", { class: "btn", onclick: () => editUser(u, box) }, t("edit")))));
  box.append(h("button", { class: "btn primary", style: "margin-top:12px", onclick: () => editUser(null, box) }, icon("plus"), t("addPerson")));
  return box;
}

function modelPicker(catalog, selected, { single = false, name = "mp" + Math.random() } = {}) {
  const sel = new Set(selected || []);
  // Freigegebene Modelle, die nicht (mehr) angeboten werden, bleiben sichtbar, damit man sie abwählen kann.
  catalog = [...catalog, ...[...sel].filter((id) => !catalog.some((m) => m.id === id)).map((id) => ({ id, name: `${id} (${t("modelUnavailable")})` }))];
  const filter = h("input", { type: "text", placeholder: t("filterModels"), style: "margin-bottom:6px" });
  const list = h("div", { class: "model-picker" });
  const render = () => {
    const q = filter.value.toLowerCase();
    const items = catalog.filter((m) => !q || m.id.toLowerCase().includes(q) || m.name.toLowerCase().includes(q))
      .sort((a, b) => (sel.has(b.id) - sel.has(a.id)) || a.id.localeCompare(b.id)).slice(0, 200);
    list.replaceChildren(...items.map((m) => h("label", {},
      h("input", { type: single ? "radio" : "checkbox", name, checked: sel.has(m.id), onchange: (e) => {
        if (single) { sel.clear(); sel.add(m.id); } else e.target.checked ? sel.add(m.id) : sel.delete(m.id);
      } }), h("span", {}, m.name), h("small", {}, m.prompt != null ? `${(m.prompt * 1e6).toFixed(2)} / ${(m.completion * 1e6).toFixed(2)} $` : ""))));
  };
  filter.addEventListener("input", render);
  render();
  return { el: h("div", {}, filter, list), value: () => [...sel] };
}

async function editUser(u, listBox) {
  const isNew = !u;
  const p = u?.profile || { images: true, voice: true, webSearch: true, memory: true, documents: true, code: false, parentalView: false, allowedModels: [], systemPrompt: "" };
  const catalog = (await getCatalog()).filter((m) => m.out.includes("text"));
  const f = {
    displayName: h("input", { type: "text", value: u?.displayName || "" }),
    username: h("input", { type: "text", value: u?.username || "", disabled: !isNew, autocapitalize: "none" }),
    role: h("select", {}, ["child", "parent", "admin"].map((r) => h("option", { value: r }, t("role" + r[0].toUpperCase() + r.slice(1))))),
    password: h("input", { type: "password", autocomplete: "new-password" }),
    apiKey: h("input", { type: "password", placeholder: u?.hasKey ? "••••••• (" + t("keepKey") + ")" : "sk-or-…" }),
    systemPrompt: h("textarea", { rows: 4 }, p.systemPrompt || ""),
    defaultModel: h("select", {}, h("option", { value: "" }, t("familyDefault")), catalog.map((m) => h("option", { value: m.id }, m.name))),
    codeModel: h("select", {}, h("option", { value: "" }, t("familyDefault")), catalog.map((m) => h("option", { value: m.id }, m.name))),
    escalation: h("select", {}, h("option", { value: "" }, t("familyDefault")), h("option", { value: "off" }, t("escalationOff")),
      catalog.map((m) => h("option", { value: m.id }, m.name))),
  };
  f.role.value = u?.role || "child";
  if (p.defaultModel && !catalog.some((m) => m.id === p.defaultModel)) f.defaultModel.append(h("option", { value: p.defaultModel }, `${p.defaultModel} (${t("modelUnavailable")})`));
  f.defaultModel.value = p.defaultModel || "";
  if (p.codeModel && !catalog.some((m) => m.id === p.codeModel)) f.codeModel.append(h("option", { value: p.codeModel }, `${p.codeModel} (${t("modelUnavailable")})`));
  f.codeModel.value = p.codeModel || "";
  if (p.escalationModel && p.escalationModel !== "off" && !catalog.some((m) => m.id === p.escalationModel)) f.escalation.append(h("option", { value: p.escalationModel }, `${p.escalationModel} (${t("modelUnavailable")})`));
  f.escalation.value = p.escalationModel || "";
  const picker = modelPicker(catalog, p.allowedModels);
  const feats = { images: p.images, voice: p.voice, webSearch: p.webSearch, memory: p.memory, documents: p.documents, code: p.code, minecraftConsole: p.minecraftConsole ?? false, parentalView: p.parentalView,
    learningMode: p.learningMode ?? ((u?.role || "child") === "child"),
    showCosts: p.showCosts ?? ((u?.role || "child") !== "child") };
  const featBox = h("div", { class: "card" },
    [["images", "fImages"], ["voice", "fVoice"], ["webSearch", "fWeb"], ["memory", "fMemory"], ["documents", "fDocs"], ["code", "fCode"], ["minecraftConsole", "fMinecraft"], ["learningMode", "fLearning"], ["showCosts", "fCosts"], ["parentalView", "parentalView"]]
      .map(([k, label]) => sw(t(label), feats[k], (e) => (feats[k] = e.target.checked))));
  const err = h("div", { class: "error-text" });
  const ov = overlay(isNew ? t("addPerson") : u.displayName, h("div", {},
    h("div", { class: "grid2" }, field(t("displayName"), f.displayName), field(t("username"), f.username),
      field(t("role"), f.role), field(isNew ? t("password") : t("newPasswordOpt"), f.password)),
    field(t("apiKey"), f.apiKey),
    h("h3", {}, t("features")), featBox,
    h("h3", { style: "margin-top:16px" }, t("allowedModels")), h("p", { class: "hint" }, t("allowedModelsHint")), picker.el,
    field(t("defaultModel"), f.defaultModel), field(t("personCodeModel"), f.codeModel), field(t("escalationModel"), f.escalation), h("p", { class: "hint" }, t("escalationHint")), field(t("systemPrompt"), f.systemPrompt),
    err,
    h("div", { class: "row", style: "margin-top:8px" },
      !isNew ? h("button", { class: "btn danger", onclick: async () => {
        if (!confirm(t("confirmDeleteUser"))) return;
        try { await api("DELETE", `admin/users/${u.id}`); ov.remove(); listBox.replaceWith(await peopleTab()); } catch (x) { err.textContent = x.message; }
      } }, icon("trash"), t("delete")) : null,
      !isNew ? h("label", { class: "row hint" }, h("input", { type: "checkbox", checked: u.disabled, onchange: (e) => (feats.disabled = e.target.checked) }), t("disabled")) : null,
      h("div", { class: "grow" }),
      h("button", { class: "btn", onclick: () => ov.remove() }, t("cancel")),
      h("button", { class: "btn primary", onclick: async () => {
        err.textContent = "";
        const profile = { ...p, images: feats.images, voice: feats.voice, webSearch: feats.webSearch, memory: feats.memory, documents: feats.documents,
          code: feats.code, minecraftConsole: feats.minecraftConsole, parentalView: feats.parentalView, learningMode: feats.learningMode, showCosts: feats.showCosts, escalationModel: f.escalation.value, allowedModels: picker.value(), defaultModel: f.defaultModel.value || null, codeModel: f.codeModel.value || null, systemPrompt: f.systemPrompt.value };
        const body = { displayName: f.displayName.value, role: f.role.value, profile };
        if (f.password.value) body.password = f.password.value;
        if (f.apiKey.value.trim()) body.apiKey = f.apiKey.value.trim();
        if (feats.disabled !== undefined) body.disabled = feats.disabled;
        try {
          if (isNew) await api("POST", "admin/users", { ...body, username: f.username.value.trim() });
          else await api("PUT", `admin/users/${u.id}`, body);
          ov.remove(); toast(t("userSaved")); listBox.replaceWith(await peopleTab());
        } catch (x) { err.textContent = x.message; }
      } }, t("save")))));
}

async function familyTab() {
  const s = await api("GET", "admin/settings");
  const catalog = await getCatalog();
  const inp = (k, type = "text") => h("input", { type, value: s[k] ?? "", oninput: (e) => (s[k] = type === "number" ? Number(e.target.value) : e.target.value) });
  const lang = h("select", { onchange: (e) => (s.language = e.target.value) }, h("option", { value: "de" }, "Deutsch"), h("option", { value: "en" }, "English"));
  lang.value = s.language;
  const opts = (filter) => catalog.filter(filter).map((m) => h("option", { value: m.id }, m.id));
  const sel = (k, filter) => { const e = h("select", { onchange: (ev) => (s[k] = ev.target.value) }, h("option", { value: "" }, "–"), opts(filter)); e.value = s[k]; if (s[k] && e.value !== s[k]) { e.append(h("option", { value: s[k] }, `${s[k]} (${t("modelUnavailable")})`)); e.value = s[k]; } return e; };
  // Stimme: Auswahl aus den Stimmen des gewählten Sprachmodells; ohne Liste (manche Modelle) bleibt es ein Textfeld.
  const voiceBox = h("div");
  const fillVoice = () => {
    const voices = catalog.find((m) => m.id === s.ttsModel)?.voices || [];
    if (!voices.length) { voiceBox.replaceChildren(inp("ttsVoice")); return; }
    if (!voices.includes(s.ttsVoice)) s.ttsVoice = voices.find((v) => v.startsWith(s.language === "en" ? "en-" : "de-")) || voices[0];
    const e = h("select", { onchange: (ev) => (s.ttsVoice = ev.target.value) }, voices.map((v) => h("option", { value: v }, v)));
    e.value = s.ttsVoice; voiceBox.replaceChildren(e);
  };
  const ttsModelSel = sel("ttsModel", (m) => m.out.includes("speech"));
  ttsModelSel.addEventListener("change", fillVoice);
  fillVoice();
  const smtpSec = h("select", { onchange: (e) => (s.smtpSecurity = e.target.value) },
    ["none", "starttls", "tls"].map((v) => h("option", { value: v }, t("smtpSec_" + v))));
  smtpSec.value = s.smtpSecurity || "none";
  const smtpPw = h("input", { type: "password", autocomplete: "new-password", placeholder: s.smtpPasswordSet ? t("smtpPwSet") : "" });
  delete s.smtpPasswordSet;
  const err = h("div", { class: "error-text" });
  return h("div", {},
    h("div", { class: "grid2" }, field(t("aiName"), inp("aiName")), field(t("familyName"), inp("familyName")),
      field(t("language"), lang), field(t("publicURL"), inp("publicURL", "url"))),
    h("div", { class: "card" },
      sw(t("kidNotice"), s.kidNoticeVisible, (e) => (s.kidNoticeVisible = e.target.checked)),
      sw(t("adminLocal"), s.adminLocalOnly, (e) => (s.adminLocalOnly = e.target.checked))),
    h("div", { class: "grid2" },
      field(t("imageModel"), sel("imageModel", (m) => m.out.includes("image"))),
      field(t("ttsModel"), ttsModelSel),
      field(t("ttsVoice"), voiceBox),
      field(t("sttModel"), sel("sttModel", (m) => m.out.includes("transcription"))),
      field(t("embedModel"), sel("embedModel", (m) => m.out.includes("embeddings"))),
      field(t("titleModel"), sel("titleModel", (m) => m.out.includes("text"))),
      field(t("defaultModel"), sel("defaultModel", (m) => m.out.includes("text"))),
      field(t("codeModel"), sel("codeModel", (m) => m.out.includes("text"))),
      field(t("escalationModel"), sel("escalationModel", (m) => m.out.includes("text"))),
      field(t("retention"), inp("retentionDays", "number")),
      field(t("webResults"), inp("webSearchMaxResults", "number")),
      field(t("minecraftContainers"), inp("minecraftContainers"))),
    h("h3", { style: "margin-top:16px" }, t("mail")),
    h("div", { class: "card" }, sw(t("notifyBudget"), s.notifyOnBudget, (e) => (s.notifyOnBudget = e.target.checked))),
    h("div", { class: "grid2" }, field(t("threshold"), inp("budgetThreshold", "number")), field(t("accountWarn"), inp("accountWarnBelow", "number")), field(t("mailTo"), inp("mailRecipient", "email")),
      field(t("mailFrom"), inp("mailSender", "email")), field(t("smtpHost"), inp("smtpHost")), field(t("smtpPort"), inp("smtpPort", "number")),
      field(t("smtpSecurity"), smtpSec), field(t("smtpUser"), inp("smtpUser")), field(t("smtpPassword"), smtpPw)),
    err,
    h("div", { class: "row" },
      h("button", { class: "btn", onclick: async () => {
        err.textContent = "";
        const r = await api("POST", "admin/test-mail", {});
        toast(r.ok ? t("mailOk") : t("mailFail"));
        if (!r.ok && r.error) err.textContent = r.error;
      } }, t("testMail")),
      h("div", { class: "grow" }),
      h("button", { class: "btn primary", onclick: async () => {
        err.textContent = "";
        try {
          const body = { ...s };
          if (smtpPw.value) body.smtpPassword = smtpPw.value;
          else if (!s.smtpUser) body.smtpPassword = "";
          await api("PUT", "admin/settings", body);
          smtpPw.value = "";
          toast(t("saved"));
        } catch (x) { err.textContent = x.message; }
      } }, t("save"))));
}

async function budgetsTab() {
  const rows = await api("GET", "admin/budgets");
  return h("div", {}, rows.map((r) => {
    const used = r.limit != null && r.remaining != null ? r.limit - r.remaining : r.usage;
    const pct = r.limit ? Math.min(100, (used / r.limit) * 100) : 0;
    return h("div", { class: "card" }, h("div", { class: "row" }, h("strong", { class: "grow" }, r.displayName),
      !r.hasKey ? h("span", { class: "tag warn" }, t("keyMissing")) :
        r.limit ? h("span", {}, t("budgetOf", { used: fmtMoney(used), limit: fmtMoney(r.limit) })) : h("span", { class: "hint" }, `${fmtMoney(r.usage)} $ · ${t("noLimit")}`)),
      r.limit ? h("div", { class: "bar" }, h("div", { style: `width:${pct}%` })) : null);
  }));
}

// ---------- service worker ----------
if ("serviceWorker" in navigator) navigator.serviceWorker.register("/sw.js").catch(() => {});

boot().catch((x) => {
  document.body.replaceChildren(h("div", { class: "auth" }, h("div", { class: "auth-card" }, h("h2", {}, t("error")), h("p", {}, x.message),
    h("button", { class: "btn", onclick: () => location.reload() }, t("retry")))));
});

document.addEventListener("keydown", (e) => {
  if (e.key !== "Escape") return;
  const lb = document.querySelector(".lightbox");
  if (lb) return lb.remove();
  const ovs = document.querySelectorAll(".overlay");
  if (ovs.length) ovs[ovs.length - 1].remove();
});
