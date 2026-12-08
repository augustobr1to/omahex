import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

// Talks to the running Hex through its own CLI. Every command goes in as an
// argv list, never through a shell, and every run has a watchdog (Run.qml),
// so a Hex that stops answering can't block later commands.
//
// Polling: `hex status --json` is a local call over Hex's owner-only socket.
// It runs every refreshIntervalSec (default 4) while the panel is closed,
// every 2 seconds while it is open, and every second while a dictation
// records or transcribes, so the bar icon follows the microphone. Settings,
// models, vocabulary, Launch at Login and the tray state are read when the
// panel opens and after every change. Nothing here touches the network.
Item {
  id: root
  visible: false

  property var settings: ({})
  property bool panelOpen: false
  // "idle", "recording", "transcribing", "stopped" or "trayshown": canned
  // data, nothing runs.
  property string demo: ""
  readonly property bool demoing: demo !== ""

  readonly property int idleInterval: {
    var s = Number(settings && settings.refreshIntervalSec)
    return Math.max(2, Math.min(600, isFinite(s) && s > 0 ? s : 4)) * 1000
  }
  readonly property bool hideTraySetting: !(settings && settings.hideHexTray === false)
  readonly property bool trayManaged: !!(settings && settings.trayManaged === true)

  property bool installed: true
  // Nothing runs until `which` has answered, so a missing CLI never gets spawned.
  property bool probed: false
  property var status: Model.parseStatus("", -1)
  property var hexSettings: Model.parseSettings("")
  property var models: Model.parseModels("")
  property var vocabulary: Model.parseVocabulary("")
  property string launchAtLogin: ""
  // The tray widget's hidden list, or null when it couldn't be read.
  property var trayHidden: null
  property bool trayRead: false
  property string lastError: ""
  property string flashKey: ""
  // A setting flips the instant it is clicked; this holds the requested
  // value until the next read confirms or undoes it.
  property var wantSettings: ({})

  readonly property bool running: status.ok && status.running
  readonly property bool known: status.ok
  readonly property bool active: running && status.capture !== "idle"
  readonly property bool busy: actionRun.running || trayWriteRun.running || systemdRun.running
  readonly property bool trayHiddenNow: Array.isArray(trayHidden) && trayHidden.indexOf(Model.TRAY_ID) !== -1

  // Asks the panel to record that Omahex has applied its tray choice once.
  signal trayHandled(bool hidden)

  function flash(key) {
    flashKey = key
    flashTimer.restart()
  }

  function setting(key) {
    if (wantSettings[key] !== undefined) return wantSettings[key]
    var s = hexSettings.values[key]
    return s ? s.value : undefined
  }

  function choicesFor(key) {
    var s = hexSettings.values[key]
    return s ? s.choices : []
  }

  function applyDemo() {
    if (demo === "") {
      status = Model.parseStatus("", -1)
      hexSettings = Model.parseSettings("")
      models = Model.parseModels("")
      vocabulary = Model.parseVocabulary("")
      launchAtLogin = ""
      trayHidden = null
      trayRead = false
      Qt.callLater(refresh)
      Qt.callLater(readDetails)
      return
    }
    var canned = Model.demo(demo)
    installed = true
    lastError = ""
    wantSettings = ({})
    status = Model.parseStatus(canned.status, canned.running ? 0 : 3)
    hexSettings = Model.parseSettings(canned.settings)
    models = Model.parseModels(canned.models)
    vocabulary = Model.parseVocabulary(canned.vocabulary)
    launchAtLogin = Model.parseLaunchAtLogin(canned.launch)
    trayHidden = Model.parseHidden(canned.hidden, 0)
    trayRead = true
  }

  function refresh() {
    if (demoing || !probed) return
    if (!installed) { whichProc.start(["which", "hex"]); return }
    statusRun.start(Model.statusCommand())
  }

  // The slower reads: what the panel's sections show.
  function readDetails() {
    if (demoing || !probed || !installed) return
    trayReadRun.start(Model.trayReadCommand())
    launchRun.start(Model.launchCommand(""))
    unitRun.start(Model.unitStateCommand())
    if (!running) return
    settingsRun.start(Model.settingsCommand())
    modelsRun.start(Model.modelsCommand())
    vocabularyRun.start(Model.vocabularyListCommand())
  }

  function runAction(command, flashKey) {
    if (demoing || command.length === 0) return false
    if (!actionRun.start(command)) return false
    lastError = ""
    actionRun.flashOnSuccess = flashKey || ""
    return true
  }

  function setSetting(key, value) {
    var command = Model.settingCommand(key, value)
    if (command.length === 0) return false
    var next = {}
    for (var k in wantSettings) next[k] = wantSettings[k]
    next[key] = value
    if (demoing) { wantSettings = next; return true }
    if (!runAction(command, "")) return false
    wantSettings = next
    return true
  }

  function toggleSetting(key) {
    var v = setting(key)
    return typeof v === "boolean" ? setSetting(key, !v) : false
  }

  function cycleSetting(key, step) {
    var next = Model.cycleChoice(choicesFor(key), setting(key), step)
    return next !== "" ? setSetting(key, next) : false
  }

  function dictation(action) {
    if (demoing) {
      if (action === "toggle") demo = demo === "recording" ? "transcribing" : "recording"
      else if (action === "cancel" || action === "stop") demo = "idle"
      return true
    }
    return runAction(Model.dictationCommand(action), "")
  }

  function pasteLast() { return demoing || runAction(Model.pasteLastCommand(), "pasted") }

  function useModel(id) {
    if (demoing) return true
    return runAction(Model.useCommand(id, models), "model")
  }

  function lifecycle(action) {
    if (demoing) { demo = action === "quit" ? "stopped" : "idle"; return true }
    return runAction(Model.lifecycleCommand(action), "")
  }

  function setLaunchAtLogin(on) {
    if (demoing) { launchAtLogin = on ? "on" : "off"; return true }
    // Where Hex starts through its systemd user unit (the Omarchy package),
    // change the unit, so turning it back on restores the same setup rather
    // than adding Hex's own autostart file beside it.
    if (unitState !== "") {
      if (systemdRun.running) return false
      lastError = ""
      return systemdRun.start(Model.systemdLaunchCommand(on))
    }
    if (!runAction(Model.launchCommand(on ? "on" : "off"), "")) return false
    actionRun.launchWanted = on ? 1 : 0
    return true
  }

  function vocabularyChange(action, term) {
    var command = Model.vocabularyCommand(action, term)
    if (command.length === 0) return false
    if (demoing) {
      var list = vocabulary.entries.slice()
      var t = Model.safeTerm(term)
      if (action === "add") list.push({ term: t, soundsLike: [] })
      else list = list.filter(function(e) { return e.term !== t })
      vocabulary = { ok: true, entries: list, truncated: false }
      return true
    }
    return runAction(command, action === "add" ? "termAdded" : "termRemoved")
  }

  function showWindow(pane) {
    if (demoing) return true
    return runAction(Model.windowCommand(pane || ""), "")
  }

  // Logs follow in a terminal; only a click opens one.
  function openLogs() {
    if (!demoing) Quickshell.execDetached(Model.logsCommand())
  }

  // Add or remove Hex in the Omarchy tray's hidden list, and only that.
  // quiet: the automatic default, which says nothing when the tray isn't on
  // the bar at all.
  function setTrayHidden(hide, quiet) {
    if (demoing) { trayHidden = Model.hiddenWith(trayHidden, hide); trayHandled(hide); return true }
    if (!probed) return false
    if (!trayWriteRun.start(Model.trayWriteCommand(trayHidden, hide))) return false
    trayWriteRun.hide = hide
    trayWriteRun.quiet = quiet === true
    return true
  }

  onPanelOpenChanged: if (panelOpen) { refresh(); readDetails() }
  onRunningChanged: if (running && panelOpen) readDetails()
  onDemoChanged: applyDemo()
  Component.onCompleted: if (demoing) applyDemo()

  Timer {
    interval: root.active ? 1000 : root.panelOpen ? 2000 : root.idleInterval
    running: !root.demoing && root.probed && root.installed
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Timer {
    id: flashTimer
    interval: 2200
    onTriggered: root.flashKey = ""
  }

  // Hex takes a moment to settle after start, quit or a model switch.
  Timer {
    id: settle
    interval: 1200
    onTriggered: { root.refresh(); root.readDetails() }
  }

  Run {
    id: whichProc
    timeoutMs: 5000
    Component.onCompleted: start(["which", "hex"])
    onFinished: function(exitCode, out, err) {
      root.probed = true
      if (root.demoing) return
      root.installed = exitCode === 0
      if (root.installed) {
        root.refresh()
        // The tray is read once at start, so the default can be applied.
        trayReadRun.start(Model.trayReadCommand())
      }
    }
  }

  Run {
    id: statusRun
    timeoutMs: 8000
    onFinished: function(exitCode, out, err) {
      if (root.demoing) return
      var parsed = Model.parseStatus(out, timedOut ? -1 : exitCode)
      // A read that failed says nothing: show "unknown", not the last state.
      root.status = parsed
      if (!parsed.ok && timedOut) root.lastError = "timeout"
    }
  }

  Run {
    id: settingsRun
    onFinished: function(exitCode, out, err) {
      if (root.demoing) return
      var parsed = Model.parseSettings(out)
      if (exitCode === 0 && parsed.ok) { root.hexSettings = parsed; root.wantSettings = ({}) }
    }
  }

  Run {
    id: modelsRun
    onFinished: function(exitCode, out, err) {
      if (root.demoing) return
      var parsed = Model.parseModels(out)
      if (exitCode === 0 && parsed.ok) root.models = parsed
    }
  }

  Run {
    id: vocabularyRun
    onFinished: function(exitCode, out, err) {
      if (root.demoing) return
      var parsed = Model.parseVocabulary(out)
      if (exitCode === 0 && parsed.ok) root.vocabulary = parsed
    }
  }

  Run {
    id: launchRun
    onFinished: function(exitCode, out, err) {
      if (!root.demoing) root.launchAtLogin = exitCode === 0 ? Model.parseLaunchAtLogin(out) : ""
    }
  }

  Run {
    id: trayReadRun
    onFinished: function(exitCode, out, err) {
      if (root.demoing) return
      root.trayHidden = Model.parseHidden(out, exitCode)
      root.trayRead = true
      // The default: hide Hex's tray icon once, the first time Omahex runs.
      // After that the user's choice stands, wherever it was made.
      if (!root.trayManaged && root.hideTraySetting) {
        if (root.trayHiddenNow) root.trayHandled(true)
        else root.setTrayHidden(true, true)
      }
    }
  }

  Run {
    id: trayWriteRun
    property bool hide: true
    property bool quiet: false
    onFinished: function(exitCode, out, err) {
      var reply = String(out || "").trim()
      if (exitCode === 0 && reply === "ok") {
        root.trayHandled(hide)
        if (!quiet) root.flash(hide ? "trayHidden" : "trayShown")
      } else if (!quiet) {
        root.lastError = "tray"
      }
      trayReadRun.start(Model.trayReadCommand())
    }
  }

  Run {
    id: actionRun
    property string flashOnSuccess: ""
    // Set by setLaunchAtLogin: 1 on, 0 off, -1 not a launch change.
    property int launchWanted: -1
    onFinished: function(exitCode, out, err) {
      var reply = Model.parseReply(out, exitCode)
      var launch = launchWanted
      launchWanted = -1
      if (launch !== -1 && !timedOut && !reply.ok && Model.launchViaSystemd(reply.message)) {
        // Hex starts through hex.service; change that, as Hex suggests.
        systemdRun.start(Model.systemdLaunchCommand(launch === 1))
        return
      }
      if (timedOut) root.lastError = "timeout"
      else if (reply.notRunning) root.lastError = "notRunning"
      else if (!reply.ok) root.lastError = reply.message || String(err || "").trim().split("\n")[0].slice(0, 200) || "failed"
      else if (flashOnSuccess !== "") root.flash(flashOnSuccess)
      root.wantSettings = ({})
      root.refresh()
      root.readDetails()
      settle.restart()
    }
  }

  // "enabled" or "disabled" when hex.service exists, else "".
  property string unitState: ""

  Run {
    id: unitRun
    onFinished: function(exitCode, out, err) { if (!timedOut) root.unitState = Model.parseUnitState(out) }
  }

  Run {
    id: systemdRun
    onFinished: function(exitCode, out, err) {
      if (timedOut) root.lastError = "timeout"
      else if (exitCode !== 0) root.lastError = String(err || "").trim().split("\n")[0].slice(0, 200) || "failed"
      else root.lastError = ""
      root.readDetails()
    }
  }
}
