import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

// Talks to the running Hex through its own CLI. Every command goes in as an
// argv list, never through a shell, and every run has a watchdog (Run.qml),
// so a Hex that stops answering can't block later commands.
//
// Polling: `hex status --json` is a local call over Hex's owner-only socket.
// It runs every refreshIntervalSec (default 15, three times that while Hex
// isn't running) while the panel is closed,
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
    return Math.max(2, Math.min(600, isFinite(s) && s > 0 ? s : 15)) * 1000
  }
  readonly property bool hideTraySetting: !(settings && settings.hideHexTray === false)
  // Settled once the tray choice was applied; the session flag keeps it
  // settled even if writing the plugin's settings failed.
  property bool trayManagedSession: false
  readonly property bool trayManaged: trayManagedSession || !!(settings && settings.trayManaged === true)
  // The automatic hide is tried once per session at most, so a write that
  // keeps failing can't turn into a read-write loop.
  property bool _autoTried: false
  // Omahex disabled hex.service for Launch at Login, so turning it back on
  // re-enables the unit rather than adding Hex's own autostart file.
  property bool launchUnitSession: false
  readonly property bool launchUnitDisabledByOmahex: launchUnitSession || !!(settings && settings.launchUnit === true)
  signal launchUnitChanged(bool disabledByOmahex)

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
  readonly property bool busy: actionRun.running || _trayTx !== null || systemdRun.running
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
    // Reads are ignored while demoing, so a tray change in flight ends here.
    _trayTx = null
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
    readTray()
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
    if (Model.launchRoute(on, unitState, launchUnitDisabledByOmahex) === "unit") return setUnit(on)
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
  // quiet: the automatic default, which says nothing whatever happens.
  //
  // The shell can only replace the whole list, so this is a compare-and-swap
  // (Model.trayStep): read the list, read it again right before writing and
  // write only if nothing changed in between, then read it once more to
  // confirm. A list that can't be read is never written.
  function setTrayHidden(hide, quiet) {
    if (demoing) {
      var next = Model.hiddenWith(trayHidden, hide)
      if (next !== null) { trayHidden = next; markTrayHandled(hide) }
      return next !== null
    }
    if (!probed || _trayTx !== null || trayWriteRun.running) return false
    var begun = Model.trayBegin(hide, quiet)
    _trayTx = begun.tx
    trayRun(begun.run)
    return true
  }

  // The tray change in progress (see Model.trayStep), or null.
  property var _trayTx: null
  property string _trayOut: ""
  property int _trayExit: -1

  function readTray() {
    if (demoing || !probed) return
    if (!trayReadRun.start(Model.trayReadCommand()) && !trayReadRun.running && !trayProbeRun.running) {
      // Neither read could start; a waiting change ends rather than guess.
      trayResolved(null)
    }
  }

  // A read starts on the next turn, so one asked for from a read's own
  // result never finds that run still marked running. A write starts at
  // once, to keep the gap after the check read as short as it can be.
  function trayRun(what) {
    if (what === "read") Qt.callLater(readTray)
    else if (what === "write") {
      var command = Model.trayTxWriteCommand(_trayTx)
      if (command.length === 0 || !trayWriteRun.start(command)) trayAdvance(false)
    }
  }

  // Feeds a read or write result to the change in progress.
  function trayAdvance(result) {
    var tx = _trayTx
    if (tx === null) return
    var step = Model.trayStep(tx, result)
    _trayTx = step.tx
    if (step.tx !== null) { trayRun(step.run); return }
    if (step.outcome === "done" || step.outcome === "unchanged") markTrayHandled(tx.hide)
    var message = Model.trayOutcomeMessage(step.outcome, tx.hide, tx.quiet)
    if (message.error !== "") lastError = message.error
    if (message.flash !== "") flash(message.flash)
    // A write that may have landed but wasn't read back: show the list as it
    // is now. This read never starts another change: the automatic hide was
    // spent before its one transaction began.
    if (step.outcome === "failed" || (step.written && step.outcome === "unread")) Qt.callLater(readTray)
  }

  function trayResolved(list) {
    trayHidden = list
    trayRead = true
    if (_trayTx !== null) { trayAdvance(list); return }
    // The default: hide Hex's tray icon once, the first time Omahex runs.
    // After that the user's choice stands, wherever it was made. Tried at
    // most once a session, on a list that was actually read; a conflict or a
    // failed read gives up quietly until the next session.
    var action = Model.autoHideAction(list, _autoTried, trayManaged, hideTraySetting)
    if (action === "") return
    _autoTried = true
    if (action === "hidden") markTrayHandled(true)
    else setTrayHidden(true, true)
  }

  function markTrayHandled(hidden) {
    trayManagedSession = true
    trayHandled(hidden)
  }

  onPanelOpenChanged: if (panelOpen) { refresh(); readDetails() }
  onRunningChanged: if (running && panelOpen) readDetails()
  onDemoChanged: applyDemo()
  Component.onCompleted: if (demoing) applyDemo()

  Timer {
    // A stopped Hex is looked for three times less often.
    interval: root.active ? 1000 : root.panelOpen ? 2000 : root.running ? root.idleInterval : root.idleInterval * 3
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
        root.readTray()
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
      // A read cut short says nothing about the list.
      if (timedOut) { root.trayResolved(null); return }
      var list = Model.parseHidden(out, exitCode)
      if (list !== null) { root.trayResolved(list); return }
      // No list: either the key is absent (an empty list) or the tray or the
      // file couldn't be read. Only the tray's own id tells them apart.
      root._trayOut = out
      root._trayExit = exitCode
      if (!trayProbeRun.start(Model.trayProbeCommand())) root.trayResolved(null)
    }
  }

  Run {
    id: trayProbeRun
    onFinished: function(exitCode, out, err) {
      if (root.demoing) return
      root.trayResolved(timedOut ? null : Model.resolveHidden(root._trayOut, root._trayExit, out, exitCode))
    }
  }

  Run {
    id: trayWriteRun
    onFinished: function(exitCode, out, err) {
      root.trayAdvance(!timedOut && exitCode === 0 && String(out || "").trim() === "ok")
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
        root.setUnit(launch === 1)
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

  function setUnit(on) {
    if (systemdRun.running) return false
    lastError = ""
    systemdRun.enabling = on
    return systemdRun.start(Model.systemdLaunchCommand(on))
  }

  Run {
    id: systemdRun
    property bool enabling: false
    onFinished: function(exitCode, out, err) {
      if (timedOut) root.lastError = "timeout"
      else if (exitCode !== 0) root.lastError = String(err || "").trim().split("\n")[0].slice(0, 200) || "failed"
      else {
        root.lastError = ""
        root.launchUnitSession = !enabling
        root.launchUnitChanged(!enabling)
      }
      root.readDetails()
    }
  }
}
