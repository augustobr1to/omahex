// Run with: node --test tests/*.test.js
// Loads Model.js the way QML would, minus the `.pragma library` line. The
// payloads are the shapes Hex 3.5.2 prints with --json, with invented values.
const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const source = fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8").replace(/^\.pragma library\s*/, "")
const sandbox = { module: { exports: {} } }
vm.runInNewContext(source, sandbox)
const M = sandbox.module.exports
const plain = (v) => JSON.parse(JSON.stringify(v))

const STATUS = {
  version: 4, status: "status", app_version: "3.5.2",
  listener: { running: true, status: "Enabled", shortcuts: [{ name: "Dictation", trigger: null }] },
  capture: { state: "idle", recording: null, pending_jobs: 0 },
  meeting: { state: "idle", title: null },
  model: { id: "parakeet_unified_en", name: "Parakeet Unified English", language: "en", installed: true, error: null, backend: { kind: "vulkan", device: "GPU" } },
  permissions: { ready: true }, window: { open: false }, update: "available"
}

test("status: running, idle, model, shortcuts", () => {
  const s = M.parseStatus(JSON.stringify(STATUS), 0)
  assert.equal(s.ok, true)
  assert.equal(s.running, true)
  assert.equal(s.capture, "idle")
  assert.equal(s.modelId, "parakeet_unified_en")
  assert.equal(s.language, "en")
  assert.equal(s.backend, "vulkan")
  assert.equal(s.update, true)
  assert.deepEqual(plain(s.shortcuts), [{ name: "Dictation", trigger: "" }])
})

test("status: capture states, and pending jobs count as transcribing", () => {
  const at = (capture) => M.parseStatus(JSON.stringify(Object.assign({}, STATUS, { capture })), 0).capture
  assert.equal(at({ state: "recording" }), "recording")
  assert.equal(at({ state: "Transcribing" }), "transcribing")
  assert.equal(at({ state: "idle", pending_jobs: 2 }), "transcribing")
  assert.equal(at({ state: "warming_up" }), "busy")
})

test("status: exit 3 is a stopped Hex, anything unreadable is unknown", () => {
  const stopped = M.parseStatus("", 3)
  assert.equal(stopped.ok, true)
  assert.equal(stopped.running, false)
  assert.equal(M.parseStatus("garbage", 0).ok, false)
  assert.equal(M.parseStatus('{"status":"other"}', 0).ok, false)
  assert.equal(M.parseStatus("", -1).ok, false)
})

test("status: hostile values are bounded and checked", () => {
  const s = M.parseStatus(JSON.stringify(Object.assign({}, STATUS, {
    model: { id: "../../x; rm", name: "<img src=x>" + "a".repeat(500), language: "en;id", backend: { kind: "<b>" } }
  })), 0)
  assert.equal(s.modelId, "")
  assert.equal(s.language, "")
  assert.equal(s.backend, "")
  assert.ok(s.modelName.length <= 60)
})

test("settings: only the allowed keys, with Hex's choices intersected", () => {
  const s = M.parseSettings(JSON.stringify({ version: 4, status: "settings", settings: [
    { key: "sound_effects", value: true, kind: "bool", writable: true, available: true },
    { key: "shortcut_mode", value: "hold", kind: "choice", choices: ["hold", "toggle", "evil;rm"], writable: true, available: true },
    { key: "screenshots.folder", value: "/x", kind: "path", writable: true, available: true },
    { key: "double_tap_lock", value: "yes", kind: "bool", writable: true, available: true },
    { key: "pause_browser_media", value: true, kind: "bool", writable: true, available: false }
  ] }))
  assert.equal(s.ok, true)
  assert.deepEqual(Object.keys(s.values).sort(), ["shortcut_mode", "sound_effects"])
  assert.deepEqual(plain(s.values.shortcut_mode.choices), ["hold", "toggle"])
})

test("setting commands only for allowed keys and values", () => {
  assert.deepEqual([...M.settingCommand("sound_effects", false)], ["hex", "settings", "set", "sound_effects", "off", "--json"])
  assert.deepEqual([...M.settingCommand("shortcut_mode", "toggle")], ["hex", "settings", "set", "shortcut_mode", "toggle", "--json"])
  assert.deepEqual([...M.settingCommand("shortcut_mode", "sideways")], [])
  assert.deepEqual([...M.settingCommand("sound_effects", "on")], [])
  assert.deepEqual([...M.settingCommand("screenshots.folder", "/tmp")], [])
  assert.equal(M.cycleChoice(["a", "b", "c"], "c", 1), "a")
  assert.equal(M.cycleChoice(["a", "b", "c"], "a", -1), "c")
  assert.equal(M.cycleChoice(["a", "b"], "zzz", 1), "a")
  assert.equal(M.cycleChoice([], "a", 1), "")
})

test("models: installed ones listed, the rest counted, use never downloads", () => {
  const m = M.parseModels(JSON.stringify({ version: 4, status: "models", models: [
    { id: "parakeet_unified_en", name: "Parakeet", languages: ["en"], size: "731 MB", installed: true, selected: true },
    { id: "whisper_large_v3_turbo", installed: false },
    { id: "bad id; rm", installed: true }
  ] }))
  assert.equal(m.installed.length, 1)
  assert.equal(m.available, 1)
  assert.equal(m.installed[0].size, "731 MB")
  assert.deepEqual([...M.useCommand("parakeet_unified_en", m)], ["hex", "model", "use", "parakeet_unified_en", "--json"])
  assert.deepEqual([...M.useCommand("whisper_large_v3_turbo", m)], [])
  assert.deepEqual([...M.useCommand("-x", m)], [])
})

test("vocabulary: entries as strings or objects, capped", () => {
  const v = M.parseVocabulary(JSON.stringify({ version: 4, status: "vocabulary", entries: [
    "Omarchy", { term: "Hyprland", sounds_like: ["hyper land"] }, { text: "<b>bold</b>" }, { term: "" }
  ] }))
  assert.deepEqual(plain(v.entries), [
    { term: "Omarchy", soundsLike: [] }, { term: "Hyprland", soundsLike: ["hyper land"] }, { term: "<b>bold</b>", soundsLike: [] }
  ])
  const many = M.parseVocabulary(JSON.stringify({ entries: Array.from({ length: 150 }, (_, i) => "t" + i) }))
  assert.equal(many.entries.length, 100)
  assert.equal(many.truncated, true)
  assert.equal(M.parseVocabulary("{}").ok, false)
})

test("vocabulary terms go in as one argv entry, never option-shaped", () => {
  assert.deepEqual([...M.vocabularyCommand("add", "  Omarchy ")], ["hex", "vocabulary", "add", "Omarchy", "--json"])
  assert.deepEqual([...M.vocabularyCommand("add", "$(id); rm -rf ~")], ["hex", "vocabulary", "add", "$(id); rm -rf ~", "--json"])
  for (const bad of ["", "-rf", "--sounds-like=x", "a\nb", "x".repeat(65), "ab\u202ecd", "a\u200bb"]) assert.deepEqual([...M.vocabularyCommand("add", bad)], [], bad)
  assert.deepEqual([...M.vocabularyCommand("drop", "x")], [])
})

test("bidi and zero-width characters never reach the screen", () => {
  const v = M.parseVocabulary(JSON.stringify({ entries: ["safe\u202etxt.exe", "zero\u200bwidth"] }))
  assert.deepEqual([...v.entries].map((e) => e.term), ["safetxt.exe", "zerowidth"])
  const s = M.parseStatus(JSON.stringify(Object.assign({}, STATUS, { model: { id: "a", name: "x\u2066y\u2069" } })), 0)
  assert.equal(s.modelName, "xy")
})

test("launch at login, replies, window and dictation", () => {
  assert.equal(M.parseLaunchAtLogin('{"version":4,"status":"done","message":"Launch at login is on","changed":false}'), "on")
  assert.equal(M.parseLaunchAtLogin('{"message":"Launch at login is off"}'), "off")
  assert.equal(M.parseLaunchAtLogin("nope"), "")
  assert.deepEqual([...M.launchCommand("on")], ["hex", "launch-at-login", "on", "--json"])
  assert.deepEqual([...M.launchCommand("")], ["hex", "launch-at-login", "--json"])
  assert.equal(M.parseReply('{"status":"error","message":"no"}', 1).message, "no")
  assert.equal(M.parseReply("", 3).notRunning, true)
  assert.deepEqual([...M.windowCommand("models")], ["hex", "window", "show", "models", "--json"])
  assert.deepEqual([...M.windowCommand("")], ["hex", "window", "show", "--json"])
  assert.deepEqual([...M.windowCommand("../x")], [])
  assert.deepEqual([...M.dictationCommand("toggle")], ["hex", "dictation", "toggle", "--json"])
  assert.deepEqual([...M.dictationCommand("start --print")], [])
  assert.deepEqual([...M.lifecycleCommand("quit")], ["hex", "quit", "--json"])
  assert.deepEqual([...M.lifecycleCommand("rm")], [])
  assert.deepEqual([...M.logsCommand()].slice(2), ["hex", "logs", "--follow", "--lines", "200"])
})

test("tray: only Hex's entry is added or removed, everything else stays", () => {
  assert.deepEqual(plain(M.parseHidden('["hex","other"]', 0)), ["hex", "other"])
  assert.equal(M.parseHidden('["hex"]', 1), null)
  assert.equal(M.parseHidden("{}", 0), null)
  assert.deepEqual(plain(M.hiddenWith(["a", "b"], true)), ["a", "b", "hex"])
  assert.deepEqual(plain(M.hiddenWith(["a", "hex", "b"], false)), ["a", "b"])
  assert.deepEqual(plain(M.hiddenWith(["hex"], true)), ["hex"])
  // An unknown list is never written over.
  assert.equal(M.hiddenWith(null, true), null)
  assert.equal(M.hiddenWith(undefined, false), null)
  assert.deepEqual([...M.trayTxWriteCommand(null)], [])
  assert.deepEqual([...M.trayTxWriteCommand(writeTx(["a"], true))], ["omarchy-shell", "shell", "setBarWidget", "omarchy.tray", "hidden", '["a","hex"]', "{}"])
  assert.deepEqual([...M.trayReadCommand()], ["omarchy", "bar", "get", "omarchy.tray", "hidden"])
})

test("demo data covers each state with invented values", () => {
  const idle = M.demo("idle")
  assert.equal(M.parseStatus(idle.status, 0).capture, "idle")
  assert.equal(M.parseStatus(M.demo("recording").status, 0).capture, "recording")
  assert.equal(M.parseStatus(M.demo("transcribing").status, 0).capture, "transcribing")
  assert.equal(M.parseStatus(M.demo("stopped").status, 3).running, false)
  assert.equal(Object.keys(M.parseSettings(idle.settings).values).length, 11)
  assert.equal(M.parseModels(idle.models).installed.length, 2)
  assert.equal(M.parseVocabulary(idle.vocabulary).entries.length, 3)
  assert.deepEqual(plain(M.parseHidden(M.demo("trayshown").hidden, 0)), [])
  for (const m of M.parseModels(idle.models).installed) assert.match(m.id, /^demo_/)
})

test("launch at login falls back to the systemd unit when Hex says so", () => {
  const real = "couldn't change launch at login: Hex starts at login through its systemd user service (hex.service); turn it off where it was enabled, such as programs.hex.autostart in Home Manager or `systemctl --user disable hex.service`"
  assert.equal(M.launchViaSystemd(real), true)
  assert.equal(M.launchViaSystemd("Launch at login is on"), false)
  assert.deepEqual([...M.systemdLaunchCommand(false)], ["systemctl", "--user", "disable", "hex.service"])
  assert.deepEqual([...M.systemdLaunchCommand(true)], ["systemctl", "--user", "enable", "hex.service"])
})

test("the systemd unit state is read as one known word", () => {
  assert.equal(M.parseUnitState("enabled\n"), "enabled")
  assert.equal(M.parseUnitState("disabled"), "disabled")
  assert.equal(M.parseUnitState("not-found"), "")
  assert.equal(M.parseUnitState(""), "")
  assert.deepEqual([...M.unitStateCommand()], ["systemctl", "--user", "is-enabled", "hex.service"])
})

test("the tray list resolves to [] only when the tray itself answered", () => {
  // Key present.
  assert.deepEqual(plain(M.resolveHidden('["a"]', 0, "", 1)), ["a"])
  // Key absent, tray present and readable: empty list.
  assert.deepEqual(plain(M.resolveHidden("", 1, "omarchy.tray\n", 0)), [])
  // Key absent and the probe failed (no tray, file mid-write, timeout): unknown.
  assert.equal(M.resolveHidden("", 1, "", 1), null)
  assert.equal(M.resolveHidden("", 1, "something else", 0), null)
  // A read that answered with garbage is unknown, whatever the probe says.
  assert.equal(M.resolveHidden("{\"broken", 0, "omarchy.tray", 0), null)
  assert.equal(M.resolveHidden("partial output", 1, "omarchy.tray", 0), null)
  // A timed-out read (no output, killed) with a failed probe stays unknown.
  assert.equal(M.resolveHidden("", -1, "", -1), null)
  assert.deepEqual([...M.trayProbeCommand()], ["omarchy", "bar", "get", "omarchy.tray", "id"])
})

test("model sizes split into a number and a unit", () => {
  assert.deepEqual(plain(M.parseSize("731 MB")), { value: 731, decimals: 0, unit: "MB" })
  assert.deepEqual(plain(M.parseSize("1.6 GB")), { value: 1.6, decimals: 1, unit: "GB" })
  assert.deepEqual(plain(M.parseSize("12KB")), { value: 12, decimals: 0, unit: "KB" })
  for (const bad of ["", "big", "1.6 PB", "<b>1 GB</b>", "1..6 GB", "9999999 GB"]) assert.equal(M.parseSize(bad), null, bad)
})

test("the hidden list is kept byte for byte, or refused", () => {
  const odd = ["hex", "a​b", "x".repeat(300), "Ünïcode"]
  assert.deepEqual([...M.parseHidden(JSON.stringify(odd), 0)], odd)
  assert.equal(M.parseHidden(JSON.stringify(["a", 5]), 0), null)
  assert.equal(M.parseHidden(JSON.stringify(["a", null]), 0), null)
  assert.equal(M.parseHidden(JSON.stringify(["x".repeat(513)]), 0), null)
  assert.equal(M.parseHidden(JSON.stringify(Array.from({ length: 501 }, (_, i) => "i" + i)), 0), null)
  assert.equal(M.parseHidden(JSON.stringify({ a: 1 }), 0), null)
  const cmd = [...M.trayTxWriteCommand(writeTx(M.parseHidden(JSON.stringify(["a​b", "keep me"]), 0), true))]
  assert.deepEqual(JSON.parse(cmd[5]), ["a​b", "keep me", "hex"])
  // A refused list ends the change at its first read: nothing to write.
  const refused = M.trayStep(M.trayBegin(true, false).tx, M.parseHidden(JSON.stringify(["a", 5]), 0))
  assert.equal(refused.run, "")
  assert.equal(refused.outcome, "unread")
})

test("launch at login goes through the unit only where it should", () => {
  assert.equal(M.launchRoute(false, "enabled", false), "unit")
  assert.equal(M.launchRoute(false, "disabled", false), "hex")
  assert.equal(M.launchRoute(false, "", false), "hex")
  assert.equal(M.launchRoute(true, "disabled", true), "unit")
  assert.equal(M.launchRoute(true, "disabled", false), "hex")
  assert.equal(M.launchRoute(true, "enabled", true), "hex")
  assert.equal(M.launchRoute(true, "", true), "hex")
})

// Drives one tray change through Model.trayStep against a fake tray: reads
// returns each read's list in turn, write says whether the shell took it.
function driveTray(hide, quiet, reads, writeOk) {
  let step = M.trayBegin(hide, quiet)
  const writes = []
  let r = 0
  while (step.run !== "") {
    if (step.run === "read") step = M.trayStep(step.tx, r < reads.length ? reads[r++] : null)
    else {
      writes.push(JSON.parse(M.trayTxWriteCommand(step.tx)[5]))
      step = M.trayStep(step.tx, writeOk)
    }
  }
  return { outcome: step.outcome, written: step.written, writes, reads: r }
}

// A transaction stepped to its write phase on an unchanged list.
function writeTx(list, hide) {
  const a = M.trayStep(M.trayBegin(hide, false).tx, list)
  return M.trayStep(a.tx, list.slice()).tx
}

test("tray change: the successful path writes B once and confirms it", () => {
  const run = driveTray(true, false, [["a", "b"], ["a", "b"], ["a", "b", "hex"]], true)
  assert.equal(run.outcome, "done")
  assert.deepEqual(run.writes, [["a", "b", "hex"]])
  assert.equal(run.reads, 3)
  const show = driveTray(false, false, [["a", "hex", "b"], ["a", "hex", "b"], ["a", "b"]], true)
  assert.equal(show.outcome, "done")
  assert.deepEqual(show.writes, [["a", "b"]])
  assert.deepEqual(plain(M.trayOutcomeMessage("done", true, false)), { flash: "trayHidden", error: "" })
})

test("tray change: a list that changed between read and write is not written", () => {
  const run = driveTray(true, false, [["a"], ["a", "pinned-meanwhile"]], true)
  assert.equal(run.outcome, "conflict")
  assert.deepEqual(run.writes, [])
  assert.equal(run.written, false)
  // Same entries in another order, or a changed byte, is a change too.
  assert.equal(driveTray(true, false, [["a", "b"], ["b", "a"]], true).writes.length, 0)
  assert.equal(driveTray(true, false, [["a"], ["a "]], true).writes.length, 0)
  // A check read that fails also means no write.
  assert.equal(driveTray(true, false, [["a"], null], true).writes.length, 0)
  assert.deepEqual(plain(M.trayOutcomeMessage("conflict", true, false)), { flash: "", error: "trayConflict" })
})

test("tray change: a list that isn't B after the write is reported", () => {
  const run = driveTray(true, false, [["a"], ["a"], ["a", "hex", "other"]], true)
  assert.equal(run.outcome, "conflict")
  assert.equal(run.written, true)
  assert.deepEqual(run.writes, [["a", "hex"]])
  assert.equal(run.reads, 3)
  // An unreadable list after the write is not taken as success.
  assert.equal(driveTray(true, false, [["a"], ["a"], null], true).outcome, "unread")
  // A refused write is not verified or retried.
  const refused = driveTray(true, false, [["a"], ["a"]], false)
  assert.equal(refused.outcome, "failed")
  assert.equal(refused.reads, 2)
  assert.equal(refused.writes.length, 1)
})

test("tray change: nothing to change writes nothing", () => {
  const run = driveTray(true, false, [["hex", "a"]], true)
  assert.equal(run.outcome, "unchanged")
  assert.deepEqual(run.writes, [])
  assert.equal(driveTray(true, false, [null], true).outcome, "unread")
})

test("first-run hide: tried once a session, a conflict is never retried", () => {
  // A session as Service runs it: every read that isn't part of a change
  // offers the automatic hide, which is spent the moment it starts.
  const session = { tried: false, managed: false, writes: 0, changes: 0 }
  const tray = [["a"], ["a"], ["a", "b"], ["a", "b"], ["a", "b"]]
  let r = 0
  function displayRead() {
    const list = tray[r++]
    const action = M.autoHideAction(list, session.tried, session.managed, true)
    if (action === "") return
    session.tried = true
    if (action === "hidden") { session.managed = true; return }
    session.changes++
    let step = M.trayBegin(true, true)
    while (step.run !== "") {
      if (step.run === "read") step = M.trayStep(step.tx, tray[r++])
      else { session.writes++; step = M.trayStep(step.tx, true) }
    }
    assert.equal(step.outcome, "conflict")
    assert.deepEqual(plain(M.trayOutcomeMessage(step.outcome, true, true)), { flash: "", error: "" })
  }
  // First read, then the change's own two reads (the list changes between
  // them), then later reads that must not start anything.
  for (let i = 0; i < 3; i++) displayRead()
  assert.equal(session.changes, 1)
  assert.equal(session.writes, 0)
  assert.equal(session.managed, false)
  assert.equal(M.autoHideAction(["a", "b"], true, false, true), "")
  // Not on an unknown list, not once settled, not when turned off.
  assert.equal(M.autoHideAction(null, false, false, true), "")
  assert.equal(M.autoHideAction(["a"], false, true, true), "")
  assert.equal(M.autoHideAction(["a"], false, false, false), "")
  assert.equal(M.autoHideAction(["hex"], false, false, true), "hidden")
  assert.equal(M.autoHideAction([], false, false, true), "start")
})
