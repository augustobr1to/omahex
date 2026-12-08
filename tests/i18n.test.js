// Every string the QML asks for exists in English, and every translation
// only carries keys English has, with the same placeholders.
const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")

const root = path.join(__dirname, "..")
const load = (name) => JSON.parse(fs.readFileSync(path.join(root, "i18n", name), "utf8"))
const en = load("en.json")
const qml = fs.readdirSync(root).filter((f) => f.endsWith(".qml")).map((f) => fs.readFileSync(path.join(root, f), "utf8")).join("\n")

// Keys built at run time, listed here because no literal names them.
const dynamic = [
  "setting.sound_effects",
  "setting.sound_effects.description",
  "setting.pause_browser_media",
  "setting.pause_browser_media.description",
  "setting.double_tap_lock",
  "setting.double_tap_lock.description",
  "setting.release_microphone_while_idle",
  "setting.release_microphone_while_idle.description",
  "setting.avoid_bluetooth_microphone",
  "setting.avoid_bluetooth_microphone.description",
  "setting.shortcut_mode",
  "setting.shortcut_mode.description",
  "setting.indicator_position",
  "setting.indicator_position.description",
  "setting.recording_audio_behavior",
  "setting.recording_audio_behavior.description",
  "setting.sound_theme",
  "setting.sound_theme.description",
  "setting.vocabulary_boost",
  "setting.vocabulary_boost.description",
  "setting.history_retention",
  "setting.history_retention.description",
  "choice.shortcut_mode.hold",
  "choice.shortcut_mode.toggle",
  "choice.indicator_position.top",
  "choice.indicator_position.bottom",
  "choice.indicator_position.hidden",
  "choice.recording_audio_behavior.do_nothing",
  "choice.recording_audio_behavior.duck",
  "choice.recording_audio_behavior.pause_media",
  "choice.recording_audio_behavior.mute",
  "choice.sound_theme.classic",
  "choice.sound_theme.signature",
  "choice.sound_theme.click",
  "choice.sound_theme.soft",
  "choice.sound_theme.wood",
  "choice.sound_theme.analog",
  "choice.sound_theme.thock",
  "choice.vocabulary_boost.off",
  "choice.vocabulary_boost.light",
  "choice.vocabulary_boost.normal",
  "choice.vocabulary_boost.strong",
  "choice.history_retention.off",
  "choice.history_retention.day",
  "choice.history_retention.week",
  "choice.history_retention.month",
  "choice.history_retention.forever",
  "system.launch",
  "system.launch.description",
  "system.tray",
  "system.tray.hidden",
  "system.tray.shown",
  "system.logs",
  "system.logs.description",
  "system.restart",
  "system.restart.description",
  "status.pasted",
  "status.model",
  "status.termAdded",
  "status.termRemoved",
  "status.trayHidden",
  "status.trayShown",
  "error.timeout",
  "error.notRunning",
  "error.tray",
  "error.failed"
]

const placeholders = (value) => {
  const text = typeof value === "string" ? value : value.other
  return [...new Set(text.match(/%\d/g) || [])].sort().join("")
}

test("every key the QML uses is in en.json", () => {
  const used = [...qml.matchAll(/strings\.tn?\("([^"]+)"[,)]/g)].map((m) => m[1])
  assert.ok(used.length > 20)
  for (const key of [...used, ...dynamic]) assert.ok(key in en, "missing in en.json: " + key)
})

test("en.json carries nothing the QML no longer uses", () => {
  for (const key of Object.keys(en)) {
    assert.ok(qml.includes('"' + key + '"') || dynamic.includes(key), "unused key: " + key)
  }
})

test("plural entries have the forms English needs", () => {
  for (const [key, value] of Object.entries(en)) {
    if (typeof value === "object") assert.deepEqual(Object.keys(value).sort(), ["one", "other"], key)
  }
})

for (const file of fs.readdirSync(path.join(root, "i18n")).filter((f) => f !== "en.json")) {
  test(file + " matches en.json", () => {
    const tr = load(file)
    for (const [key, value] of Object.entries(tr)) {
      assert.ok(key in en, file + " has a key en.json lacks: " + key)
      assert.equal(typeof value, typeof en[key], file + " " + key + " has the wrong shape")
      assert.equal(placeholders(value), placeholders(en[key]), file + " " + key + " placeholders differ")
    }
  })
}
