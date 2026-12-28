.pragma library

// Pure parsing and command building for Omahex. No QML types in here, so the
// tests in tests/ can run this file under plain Node.
//
// Hex answers every control command with versioned JSON (`--json`). What it
// prints is treated as untrusted: strings are bounded, lists are capped, and
// a value reaches a command line only after it matches a strict pattern or a
// fixed list of allowed values. Vocabulary terms are the one free text a
// person types; they go in as a single argv entry, never through a shell.

var MAX_STRING = 200

function str(value, max) {
  var text = value === undefined || value === null ? "" : String(value)
  var limit = max || MAX_STRING
  // Control, bidi-override and zero-width characters could reorder or hide
  // what a line says, so they never reach the screen.
  text = text.replace(/[\u0000-\u001f\u007f]/g, " ").replace(/[\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]/g, "")
  return text.length > limit ? text.slice(0, limit) : text
}

function json(text) {
  var raw = String(text || "").trim()
  if (raw === "" || raw.length > 1048576) return null
  try {
    var data = JSON.parse(raw)
    return data && typeof data === "object" && !Array.isArray(data) ? data : null
  } catch (e) {
    return null
  }
}

// "PendingJobs" or "pending_jobs" -> "Pending jobs".
function words(tag) {
  var text = str(tag, 60).replace(/_/g, " ").replace(/[^A-Za-z0-9 ]/g, "").replace(/([a-z0-9])([A-Z])/g, "$1 $2").trim()
  if (text === "") return ""
  return text.charAt(0).toUpperCase() + text.slice(1).toLowerCase()
}

var EXIT_NOT_RUNNING = 3

// What the microphone is doing, from capture.state.
function captureKind(state) {
  var s = str(state, 40).toLowerCase()
  if (s === "" || s === "idle") return "idle"
  if (/record|listen|captur/.test(s)) return "recording"
  if (/transcrib|process|finish|pasting|paste/.test(s)) return "transcribing"
  return "busy"
}

function safeModelId(value) {
  var id = str(value, 80)
  return /^[a-z0-9][a-z0-9_.-]{0,63}$/.test(id) ? id : ""
}

function safeLanguage(value) {
  var l = str(value, 16)
  return /^[a-z]{2,3}(-[A-Za-z]{2,4})?$/.test(l) ? l : ""
}

// `hex status --json`. exitCode 3 means Hex isn't running.
function parseStatus(text, exitCode) {
  var out = {
    ok: false, running: false, capture: "idle", captureState: "", pending: 0,
    modelId: "", modelName: "", language: "", modelInstalled: false, modelError: "", backend: "",
    listening: false, shortcuts: [], update: false, windowOpen: false, version: "", meeting: false, ready: true
  }
  if (exitCode === EXIT_NOT_RUNNING) { out.ok = true; return out }
  var data = json(text)
  if (!data || data.status !== "status") return out
  out.ok = true
  out.running = true
  out.version = /^[0-9][0-9A-Za-z.+-]{0,30}$/.test(str(data.app_version, 32)) ? str(data.app_version, 32) : ""
  var capture = data.capture && typeof data.capture === "object" ? data.capture : {}
  out.captureState = words(capture.state)
  out.capture = captureKind(capture.state)
  var pending = Number(capture.pending_jobs)
  out.pending = isFinite(pending) && pending > 0 ? Math.min(999, Math.round(pending)) : 0
  if (out.capture === "idle" && out.pending > 0) out.capture = "transcribing"
  var model = data.model && typeof data.model === "object" ? data.model : {}
  out.modelId = safeModelId(model.id)
  out.modelName = str(model.name, 60)
  out.language = safeLanguage(model.language)
  out.modelInstalled = model.installed === true
  out.modelError = str(model.error, 160)
  var backend = model.backend && typeof model.backend === "object" ? model.backend : {}
  out.backend = /^[a-z0-9_-]{1,20}$/.test(str(backend.kind, 20)) ? str(backend.kind, 20) : ""
  var listener = data.listener && typeof data.listener === "object" ? data.listener : {}
  out.listening = listener.running === true
  var shortcuts = Array.isArray(listener.shortcuts) ? listener.shortcuts : []
  for (var i = 0; i < shortcuts.length && out.shortcuts.length < 8; i++) {
    var s = shortcuts[i]
    if (!s || typeof s !== "object") continue
    out.shortcuts.push({ name: str(s.name, 40), trigger: str(s.trigger, 40) })
  }
  out.update = data.update === "available"
  out.windowOpen = !!(data.window && data.window.open === true)
  out.meeting = !!(data.meeting && typeof data.meeting === "object" && str(data.meeting.state, 20) !== "" && data.meeting.state !== "idle")
  out.ready = !(data.permissions && data.permissions.ready === false)
  return out
}

// The settings Omahex shows, and every value it will ever pass to
// `hex settings set`. Hex's own `choices` are intersected with these, so an
// unknown value from a newer Hex is shown but never sent.
var BOOL_SETTINGS = ["sound_effects", "release_microphone_while_idle", "avoid_bluetooth_microphone", "pause_browser_media", "double_tap_lock"]
var CHOICE_SETTINGS = {
  shortcut_mode: ["hold", "toggle"],
  indicator_position: ["top", "bottom", "hidden"],
  recording_audio_behavior: ["do_nothing", "duck", "pause_media", "mute"],
  sound_theme: ["classic", "signature", "click", "soft", "wood", "analog", "thock"],
  vocabulary_boost: ["off", "light", "normal", "strong"],
  history_retention: ["off", "day", "week", "month", "forever"]
}
var CHOICE_ORDER = ["shortcut_mode", "indicator_position", "recording_audio_behavior", "sound_theme", "vocabulary_boost", "history_retention"]

// `hex settings list --json`: only the allowed settings, by key.
function parseSettings(text) {
  var out = { ok: false, values: {} }
  var data = json(text)
  var list = data && Array.isArray(data.settings) ? data.settings : null
  if (!list) return out
  out.ok = true
  for (var i = 0; i < list.length && i < 2000; i++) {
    var s = list[i]
    if (!s || typeof s !== "object") continue
    var key = str(s.key, 80)
    var isBool = BOOL_SETTINGS.indexOf(key) !== -1
    var allowed = CHOICE_SETTINGS[key]
    if (!isBool && !allowed) continue
    if (s.available === false || s.writable === false) continue
    if (isBool) {
      if (typeof s.value === "boolean") out.values[key] = { kind: "bool", value: s.value, choices: [] }
      continue
    }
    var choices = []
    var offered = Array.isArray(s.choices) ? s.choices : allowed
    for (var c = 0; c < offered.length && c < 20; c++) if (allowed.indexOf(offered[c]) !== -1) choices.push(offered[c])
    out.values[key] = { kind: "choice", value: str(s.value, 40), choices: choices }
  }
  return out
}

function settingCommand(key, value) {
  if (BOOL_SETTINGS.indexOf(key) !== -1) {
    if (typeof value !== "boolean") return []
    return ["hex", "settings", "set", key, value ? "on" : "off", "--json"]
  }
  var allowed = CHOICE_SETTINGS[key]
  if (!allowed || allowed.indexOf(value) === -1) return []
  return ["hex", "settings", "set", key, value, "--json"]
}

// The next choice, for left/right and Enter on a choice row.
function cycleChoice(choices, current, step) {
  var list = Array.isArray(choices) ? choices : []
  if (list.length === 0) return ""
  var at = list.indexOf(current)
  if (at === -1) return list[0]
  return list[(at + step + list.length) % list.length]
}

// `hex model list --json`.
function parseModels(text) {
  var out = { ok: false, installed: [], available: 0 }
  var data = json(text)
  var list = data && Array.isArray(data.models) ? data.models : null
  if (!list) return out
  out.ok = true
  for (var i = 0; i < list.length && i < 200; i++) {
    var m = list[i]
    if (!m || typeof m !== "object") continue
    var id = safeModelId(m.id)
    if (id === "") continue
    if (m.installed !== true) { out.available++; continue }
    if (out.installed.length >= 30) continue
    var langs = []
    var ls = Array.isArray(m.languages) ? m.languages : []
    for (var l = 0; l < ls.length && langs.length < 6; l++) { var lang = safeLanguage(ls[l]); if (lang) langs.push(lang) }
    out.installed.push({
      id: id,
      name: str(m.name, 60) || id,
      languages: langs,
      multilingual: ls.length > 6,
      size: /^[0-9.]+ ?[KMGT]?B$/.test(str(m.size, 16)) ? str(m.size, 16) : "",
      selected: m.selected === true
    })
  }
  return out
}

// Switch only to a model the list says is installed; `use` never downloads.
function useCommand(id, models) {
  var safe = safeModelId(id)
  var list = models && Array.isArray(models.installed) ? models.installed : []
  for (var i = 0; i < list.length; i++) if (list[i].id === safe && safe !== "") return ["hex", "model", "use", safe, "--json"]
  return []
}

// `hex vocabulary list --json`: {"entries": [...]}. An entry is a term, or an
// object with the term and its "sounds like" spellings.
function parseVocabulary(text) {
  var out = { ok: false, entries: [], truncated: false }
  var data = json(text)
  var list = data && Array.isArray(data.entries) ? data.entries : null
  if (!list) return out
  out.ok = true
  for (var i = 0; i < list.length; i++) {
    if (out.entries.length >= 100) { out.truncated = true; break }
    var e = list[i]
    var term = typeof e === "string" ? e : (e && typeof e === "object" ? (e.term || e.text || e.word || "") : "")
    term = str(term, 100).trim()
    if (term === "") continue
    var spellings = []
    var raw = e && typeof e === "object" ? (e.sounds_like || e.spellings || e.aliases || []) : []
    if (Array.isArray(raw)) for (var s = 0; s < raw.length && spellings.length < 6; s++) { var sp = str(raw[s], 60).trim(); if (sp) spellings.push(sp) }
    out.entries.push({ term: term, soundsLike: spellings })
  }
  return out
}

// A term someone typed: one line, not too long, and not shaped like an
// option, so it can't be read as a flag by `hex`.
function safeTerm(value) {
  var term = String(value === undefined || value === null ? "" : value).trim()
  if (term.length < 1 || term.length > 64) return ""
  if (/[\u0000-\u001f\u007f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]/.test(term)) return ""
  if (term.charAt(0) === "-") return ""
  return term
}

function vocabularyCommand(action, term) {
  var t = safeTerm(term)
  if (t === "" || (action !== "add" && action !== "remove")) return []
  return ["hex", "vocabulary", action, t, "--json"]
}

// `hex launch-at-login --json`: {"message": "Launch at login is on", ...}
function parseLaunchAtLogin(text) {
  var data = json(text)
  var message = data ? str(data.message, 120) : ""
  if (/\bis on\b/i.test(message)) return "on"
  if (/\bis off\b/i.test(message)) return "off"
  return ""
}

// The reply to a change: {"status": "done"|"error"|…, "message": "…"}.
function parseReply(text, exitCode) {
  var data = json(text)
  var message = data ? str(data.message || data.error, 200) : ""
  return { ok: exitCode === 0, notRunning: exitCode === EXIT_NOT_RUNNING, message: message }
}

var PANES = ["settings", "models", "modes", "history", "meetings"]

function windowCommand(pane) {
  if (pane === "" || pane === undefined) return ["hex", "window", "show", "--json"]
  return PANES.indexOf(pane) !== -1 ? ["hex", "window", "show", pane, "--json"] : []
}

var DICTATION_ACTIONS = ["toggle", "start", "stop", "cancel"]

function dictationCommand(action) {
  return DICTATION_ACTIONS.indexOf(action) !== -1 ? ["hex", "dictation", action, "--json"] : []
}

function statusCommand() { return ["hex", "status", "--json"] }
function settingsCommand() { return ["hex", "settings", "list", "--json"] }
function modelsCommand() { return ["hex", "model", "list", "--json"] }
function vocabularyListCommand() { return ["hex", "vocabulary", "list", "--json"] }
// Hex refuses `launch-at-login` when it starts through its systemd user unit
// (as the Omarchy package sets it up) and says where to change it instead.
// A model size as Hex prints it ("731 MB", "1.6 GB"), split so the number
// can be written the way the user's language writes numbers.
function parseSize(text) {
  var m = /^([0-9]{1,6})(?:\.([0-9]{1,3}))? ?([KMGT]?B)$/.exec(str(text, 16))
  if (!m) return null
  return { value: Number(m[1] + (m[2] ? "." + m[2] : "")), decimals: m[2] ? m[2].length : 0, unit: m[3] }
}

function launchViaSystemd(message) {
  return /systemd user service \(hex\.service\)/i.test(str(message, 600))
}

// The fallback Hex itself points at: enable or disable the user unit. User
// level, no password; it changes only whether Hex starts at login.
// How to change Launch at Login, given the state of hex.service and whether
// Omahex itself turned that unit off earlier:
//   "unit"  systemctl --user enable|disable hex.service
//   "hex"   hex launch-at-login on|off (which may still point back at the unit)
// The unit is only touched where it is how Hex starts now, or where Omahex
// disabled it and is now turning it back on; otherwise Hex decides.
function launchRoute(on, unitState, disabledByOmahex) {
  if (!on && unitState === "enabled") return "unit"
  if (on && unitState === "disabled" && disabledByOmahex === true) return "unit"
  return "hex"
}

function systemdLaunchCommand(on) {
  return ["systemctl", "--user", on ? "enable" : "disable", "hex.service"]
}

function unitStateCommand() { return ["systemctl", "--user", "is-enabled", "hex.service"] }

// `systemctl --user is-enabled hex.service` prints one word: enabled,
// disabled, static, masked, not-found... Only enabled and disabled mean the
// unit is how Hex starts at login.
function parseUnitState(text) {
  var word = str(text, 40).trim().split("\n")[0]
  return word === "enabled" || word === "disabled" ? word : ""
}

function launchCommand(state) {
  if (state === "on" || state === "off") return ["hex", "launch-at-login", state, "--json"]
  return ["hex", "launch-at-login", "--json"]
}
function pasteLastCommand() { return ["hex", "paste-last", "--json"] }
// start waits until Hex answers; quit refuses while something records.
function lifecycleCommand(action) {
  if (action === "start") return ["hex", "start", "--json"]
  if (action === "quit") return ["hex", "quit", "--json"]
  if (action === "restart") return ["hex", "restart", "--json"]
  return []
}
// Followed live in a terminal; argv only, no shell.
function logsCommand() { return ["omarchy-launch-tui", "--title=Hex logs", "hex", "logs", "--follow", "--lines", "200"] }

// Hex's tray icon. Hex can hide it only on macOS, so Omahex hides it the
// way the Omarchy tray does itself: by listing its id in the tray widget's
// `hidden` setting. The tray item's id is the one Hex registers.
var TRAY_ID = "hex"

// `omarchy bar get omarchy.tray hidden` prints a JSON array, or fails when
// the tray isn't on the bar or has never hidden anything (null then).
// The hidden list exactly as it is on disk, or null. Omahex writes this list
// back with only "hex" added or removed, so it is kept byte for byte: a list
// with anything Omahex wouldn't write back unchanged (a non-string entry, an
// entry over 512 characters, more than 500 entries) is refused rather than
// trimmed, and refused means no write. Nothing here is displayed.
var HIDDEN_MAX = 500
var HIDDEN_ENTRY_MAX = 512

function parseHidden(text, exitCode) {
  if (exitCode !== 0) return null
  var raw = String(text || "").trim()
  if (raw === "" || raw.length > 262144) return null
  try {
    var list = JSON.parse(raw)
    if (!Array.isArray(list) || list.length > HIDDEN_MAX) return null
    for (var i = 0; i < list.length; i++) {
      if (typeof list[i] !== "string" || list[i].length > HIDDEN_ENTRY_MAX) return null
    }
    return list.slice()
  } catch (e) {
    return null
  }
}

// The hidden list as it stands, from two reads: the `hidden` key, and the
// tray's own `id` as proof that the tray is on the bar and the file was
// readable. A missing key counts as an empty list only when that proof came
// back; anything else (a timeout, a file caught mid-write, no tray) is null,
// and a null list is never written over.
function resolveHidden(hiddenText, hiddenExit, idText, idExit) {
  var list = parseHidden(hiddenText, hiddenExit)
  if (list !== null) return list
  if (hiddenExit === 0 || String(hiddenText || "").trim() !== "") return null
  return idExit === 0 && String(idText || "").trim() === "omarchy.tray" ? [] : null
}

// The list with Hex added or removed, or null when the current list is
// unknown: Omahex never guesses at someone else's hidden items.
function hiddenWith(list, hide) {
  if (!Array.isArray(list)) return null
  var current = list.slice()
  var at = current.indexOf(TRAY_ID)
  if (hide && at === -1) current.push(TRAY_ID)
  if (!hide && at !== -1) current.splice(at, 1)
  return current
}

function trayReadCommand() { return ["omarchy", "bar", "get", "omarchy.tray", "hidden"] }
function trayProbeCommand() { return ["omarchy", "bar", "get", "omarchy.tray", "id"] }

// Two hidden lists are the same only when every entry matches exactly, in
// the same order.
function sameList(a, b) {
  if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length) return false
  for (var i = 0; i < a.length; i++) if (a[i] !== b[i]) return false
  return true
}

// Changing the tray is a compare-and-swap, because the Omarchy shell offers
// no way to add or remove one hidden item on its own: `setBarWidget` replaces
// the whole list. So a change is a small transaction, stepped by trayStep:
//
//   read    A, and work out B = A with only "hex" added or removed
//   check   read again right before writing; anything but A exactly: no write
//   write   B
//   verify  read again; anything but B exactly is reported as a conflict
//
// tx is { phase, hide, quiet, before, after }. Each step takes what the last
// run gave (a list or null from a read, true or false from a write) and
// returns { tx, run, outcome }: run is "read", "write" or "" (nothing more to
// do), and outcome, set once the transaction is over, is one of
//   done       B is on disk
//   unchanged  Hex was already where it was asked to be; nothing written
//   unread     a read failed; nothing written (or, after the write, unverified)
//   conflict   the list changed under Omahex: before the write (nothing
//              written) or after it (written, but no longer B)
//   failed     the shell refused the write
// A transaction never loops: every path ends after at most three reads and
// one write.
function trayBegin(hide, quiet) {
  return { tx: { phase: "read", hide: !!hide, quiet: !!quiet, before: null, after: null }, run: "read", outcome: "" }
}

function trayStep(tx, result) {
  function end(outcome, written) { return { tx: null, run: "", outcome: outcome, written: !!written } }
  if (!tx) return end("unread")
  if (tx.phase === "read") {
    var after = hiddenWith(result, tx.hide)
    if (after === null) return end("unread")
    if (sameList(after, result)) return end("unchanged")
    return { tx: { phase: "check", hide: tx.hide, quiet: tx.quiet, before: result.slice(), after: after }, run: "read", outcome: "" }
  }
  if (tx.phase === "check") {
    if (!Array.isArray(result)) return end("unread")
    if (!sameList(result, tx.before)) return end("conflict")
    return { tx: { phase: "write", hide: tx.hide, quiet: tx.quiet, before: tx.before, after: tx.after }, run: "write", outcome: "" }
  }
  if (tx.phase === "write") {
    if (result !== true) return end("failed")
    return { tx: { phase: "verify", hide: tx.hide, quiet: tx.quiet, before: tx.before, after: tx.after }, run: "read", outcome: "" }
  }
  if (tx.phase === "verify") {
    if (!Array.isArray(result)) return end("unread", true)
    return end(sameList(result, tx.after) ? "done" : "conflict", true)
  }
  return end("unread")
}

// The write for a transaction in its write phase: exactly the B it computed,
// through the shell's documented IPC, the same call `omarchy bar set` makes.
// Anything else gives no command at all.
function trayTxWriteCommand(tx) {
  if (!tx || tx.phase !== "write" || !Array.isArray(tx.after)) return []
  return ["omarchy-shell", "shell", "setBarWidget", "omarchy.tray", "hidden", JSON.stringify(tx.after), "{}"]
}

// The automatic first-run hide, on a list that was just read: start it only
// if it hasn't been tried this session, the user hasn't settled the tray, the
// setting allows it and the list is known. "hidden" means Hex already is, so
// it only needs recording; "start" begins one transaction; "" does nothing.
// Whatever that transaction's outcome, the session's one try is spent.
function autoHideAction(list, tried, managed, wanted) {
  if (tried || managed || !wanted || !Array.isArray(list)) return ""
  return list.indexOf(TRAY_ID) !== -1 ? "hidden" : "start"
}

// What a finished transaction tells the user: a flash key, an error key, or
// nothing. The automatic hide (quiet) says nothing, whatever happened.
function trayOutcomeMessage(outcome, hide, quiet) {
  if (quiet) return { flash: "", error: "" }
  if (outcome === "done" || outcome === "unchanged") return { flash: hide ? "trayHidden" : "trayShown", error: "" }
  if (outcome === "conflict") return { flash: "", error: "trayConflict" }
  return { flash: "", error: "tray" }
}

// Canned replies for looking at every state without Hex, or without showing
// a real setup. Invented values only.
function demo(kind) {
  var status = {
    version: 4, status: "status", app_version: "3.5.2",
    listener: { running: true, status: "Enabled", shortcuts: [{ name: "Dictation", trigger: "right-ctrl" }, { name: "Paste last dictation", trigger: "ctrl+shift+v" }] },
    capture: { state: "idle", recording: null, pending_jobs: 0 },
    meeting: { state: "idle" },
    model: { id: "demo_parakeet_en", name: "Parakeet English", language: "en", installed: true, error: null, backend: { kind: "vulkan" } },
    permissions: { ready: true }, window: { open: false }, update: "none"
  }
  if (kind === "recording") status.capture = { state: "recording", pending_jobs: 0 }
  if (kind === "transcribing") status.capture = { state: "transcribing", pending_jobs: 1 }
  var settings = { version: 4, status: "settings", settings: [
    { key: "sound_effects", value: true, kind: "bool", writable: true, available: true },
    { key: "release_microphone_while_idle", value: false, kind: "bool", writable: true, available: true },
    { key: "avoid_bluetooth_microphone", value: true, kind: "bool", writable: true, available: true },
    { key: "pause_browser_media", value: true, kind: "bool", writable: true, available: true },
    { key: "double_tap_lock", value: false, kind: "bool", writable: true, available: true },
    { key: "shortcut_mode", value: "hold", kind: "choice", choices: ["hold", "toggle"], writable: true, available: true },
    { key: "indicator_position", value: "top", kind: "choice", choices: ["top", "bottom", "hidden"], writable: true, available: true },
    { key: "recording_audio_behavior", value: "duck", kind: "choice", choices: ["mute", "pause_media", "do_nothing", "duck"], writable: true, available: true },
    { key: "sound_theme", value: "soft", kind: "choice", choices: ["classic", "signature", "click", "soft", "wood", "analog", "thock"], writable: true, available: true },
    { key: "vocabulary_boost", value: "normal", kind: "choice", choices: ["off", "light", "normal", "strong"], writable: true, available: true },
    { key: "history_retention", value: "week", kind: "choice", choices: ["off", "day", "week", "month", "forever"], writable: true, available: true }
  ] }
  var models = { version: 4, status: "models", models: [
    { id: "demo_parakeet_en", name: "Parakeet English", languages: ["en"], size: "731 MB", installed: true, selected: true },
    { id: "demo_whisper_turbo", name: "Whisper Turbo", languages: ["en", "pt", "es", "de", "fr"], size: "1.6 GB", installed: true, selected: false },
    { id: "demo_other", name: "Other", languages: ["en"], size: "1 GB", installed: false }
  ] }
  var vocabulary = { version: 4, status: "vocabulary", entries: [
    { term: "Omarchy", sounds_like: ["oh marky"] }, { term: "Hyprland", sounds_like: [] }, { term: "Quickshell", sounds_like: [] }
  ] }
  return {
    running: kind !== "stopped",
    status: kind === "stopped" ? "" : JSON.stringify(status),
    settings: JSON.stringify(settings),
    models: JSON.stringify(models),
    vocabulary: JSON.stringify(vocabulary),
    launch: JSON.stringify({ version: 4, status: "done", message: "Launch at login is on", changed: false }),
    hidden: kind === "trayshown" ? "[]" : "[\"hex\"]"
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    words: words, captureKind: captureKind, safeModelId: safeModelId, safeLanguage: safeLanguage,
    parseStatus: parseStatus, parseSettings: parseSettings, settingCommand: settingCommand, cycleChoice: cycleChoice,
    parseModels: parseModels, useCommand: useCommand, parseVocabulary: parseVocabulary, safeTerm: safeTerm,
    vocabularyCommand: vocabularyCommand, parseLaunchAtLogin: parseLaunchAtLogin, parseReply: parseReply,
    windowCommand: windowCommand, dictationCommand: dictationCommand, statusCommand: statusCommand,
    settingsCommand: settingsCommand, modelsCommand: modelsCommand, vocabularyListCommand: vocabularyListCommand,
    launchCommand: launchCommand, launchRoute: launchRoute, unitStateCommand: unitStateCommand, parseUnitState: parseUnitState, launchViaSystemd: launchViaSystemd, parseSize: parseSize, systemdLaunchCommand: systemdLaunchCommand, pasteLastCommand: pasteLastCommand, lifecycleCommand: lifecycleCommand,
    logsCommand: logsCommand, parseHidden: parseHidden, hiddenWith: hiddenWith, trayReadCommand: trayReadCommand, trayProbeCommand: trayProbeCommand, resolveHidden: resolveHidden,
    sameList: sameList, trayBegin: trayBegin, trayStep: trayStep,
    trayTxWriteCommand: trayTxWriteCommand, autoHideAction: autoHideAction, trayOutcomeMessage: trayOutcomeMessage, demo: demo,
    BOOL_SETTINGS: BOOL_SETTINGS, CHOICE_SETTINGS: CHOICE_SETTINGS, CHOICE_ORDER: CHOICE_ORDER, PANES: PANES, TRAY_ID: TRAY_ID
  }
}
