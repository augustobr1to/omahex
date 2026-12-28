import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Omahex: Hex voice dictation from the bar, with Hex's own tray icon tucked
// away.
//
// The bar shows the icon alone. The panel follows the composition of
// Omarchy's agents panel and of Omawarp: a hero with square buttons in its
// corner, labelled lines for what Hex is doing, the installed models, tiles
// for the switches, rows for the choices, the vocabulary, and a system row.
//
// Keyboard: j/k or arrows move, left/right change a choice, Enter activates,
// d dictate, c cancel, p paste last, w Hex window, a add a vocabulary term,
// x remove the selected term, l logs, r refresh, Esc closes.
Panel {
  id: omahex
  moduleName: "augustobr1to.omahex"
  ipcTarget: "augustobr1to.omahex"
  manageIpc: false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property real labelColumnRatio: 0.38

  readonly property var boolTiles: [
    { key: "sound_effects", glyph: "\u{F057E}" },
    { key: "pause_browser_media", glyph: "\u{F03E4}" },
    { key: "double_tap_lock", glyph: "\u{F073C}" },
    { key: "release_microphone_while_idle", glyph: "\u{F036E}" },
    { key: "avoid_bluetooth_microphone", glyph: "\u{F00B2}" }
  ]
  readonly property var shownBools: {
    var out = []
    for (var i = 0; i < boolTiles.length; i++) if (hex.hexSettings.values[boolTiles[i].key]) out.push(boolTiles[i])
    return out
  }
  readonly property var shownChoices: {
    var out = []
    for (var i = 0; i < Model.CHOICE_ORDER.length; i++) {
      var key = Model.CHOICE_ORDER[i]
      if (hex.hexSettings.values[key] && hex.hexSettings.values[key].choices.length > 0) out.push(key)
    }
    return out
  }
  readonly property var systemTiles: [
    { name: "launch", glyph: "\u{F14DE}" },
    { name: "tray", glyph: "\u{F1299}" },
    { name: "logs", glyph: "\u{F09AA}" },
    { name: "restart", glyph: "\u{F0709}" }
  ]

  // One flat cursor over everything focusable, top to bottom.
  readonly property int pasteIndex: 0
  readonly property int windowIndex: 1
  readonly property int dictateIndex: 2
  readonly property int powerIndex: 3
  readonly property bool showHex: hex.running
  readonly property var modelRows: showHex ? hex.models.installed : []
  readonly property int firstModel: 4
  readonly property int moreModelsIndex: firstModel + modelRows.length
  readonly property int firstBool: showHex ? moreModelsIndex + 1 : firstModel
  readonly property int firstChoice: firstBool + (showHex ? shownBools.length : 0)
  // The choice settings stay folded behind one row until asked for, like
  // the models Hex can still download.
  property bool settingsExpanded: false
  readonly property int settingsToggleIndex: firstChoice + (showHex && settingsExpanded ? shownChoices.length : 0)
  readonly property int vocabIndex: settingsToggleIndex + (showHex && shownChoices.length > 0 ? 1 : 0)
  readonly property int firstSystem: showHex ? vocabIndex + 1 : firstModel
  // "main", or "vocabulary": the vocabulary has a page of its own.
  property string page: "main"
  readonly property var vocabRows: showHex ? hex.vocabulary.entries : []
  readonly property int backIndex: 0
  readonly property int firstTerm: 1
  readonly property int lastIndex: page === "vocabulary"
    ? firstTerm + vocabRows.length - 1
    : firstSystem + systemTiles.length - 1
  property int cursor: dictateIndex
  property bool cursorActive: false
  property string demoState: ""
  // A disruptive action waits for a second press within four seconds:
  // "quit", "restart" or "term:<term>".
  property string armed: ""

  readonly property string selectedChoice: page === "main" && settingsExpanded && cursor >= firstChoice && cursor < settingsToggleIndex ? shownChoices[cursor - firstChoice] : ""
  readonly property var selectedTerm: page === "vocabulary" && cursor >= firstTerm && cursor - firstTerm < vocabRows.length ? vocabRows[cursor - firstTerm] : null

  // Chevrons that mean forward and back swap in right-to-left languages.
  readonly property string forwardGlyph: Commons.I18n.rightToLeft ? "\u{F0141}" : "\u{F0142}"
  readonly property string backGlyph: Commons.I18n.rightToLeft ? "\u{F0142}" : "\u{F0141}"
  readonly property bool vertical: bar ? bar.vertical : false
  readonly property string labelMode: String(setting("label", "Off"))
  readonly property string barLabel: {
    if (vertical || labelMode === "Off") return ""
    if (labelMode === "Title") return "Omahex"
    if (!hex.running) return ""
    if (labelMode === "Model") return hex.status.modelName
    if (labelMode === "Language") return hex.status.language.toUpperCase()
    return ""
  }
  readonly property real openPanelIndicatorWidth: barLabel !== "" ? button.paintedContentWidth : 0

  readonly property string stateText: {
    var text = !hex.installed ? strings.t("meta.missing")
      : !hex.known ? strings.t("meta.unknown")
      : !hex.running ? strings.t("meta.stopped")
      : hex.status.capture === "recording" ? strings.t("meta.recording")
      : hex.status.capture === "transcribing" ? strings.t("meta.transcribing")
      : hex.status.capture === "busy" ? hex.status.captureState
      : hex.status.modelName !== "" ? strings.t("meta.ready").arg(hex.status.modelName)
      : strings.t("meta.idle")
    return hex.demoing ? strings.t("meta.demo").arg(text) : text
  }

  function confirm(key, action) {
    if (armed === key) {
      armed = ""
      armTimer.stop()
      action()
      return
    }
    armed = key
    armTimer.restart()
  }

  function quitOrStart() {
    if (hex.running) confirm("quit", function() { hex.lifecycle("quit") })
    else hex.lifecycle("start")
  }

  function removeTerm(term) {
    confirm("term:" + term, function() { hex.vocabularyChange("remove", term) })
  }

  function armedText() {
    if (armed === "quit") return strings.t("confirm.quit")
    if (armed === "restart") return strings.t("confirm.restart")
    if (armed.indexOf("term:") === 0) return strings.t("confirm.remove").arg(armed.slice(5))
    return ""
  }

  function hoverAt(index) {
    cursorActive = true
    cursor = index
  }

  function moveCursor(dx, dy) {
    if (!cursorActive) { cursorActive = true; return }
    if (dx !== 0 && selectedChoice !== "") { hex.cycleSetting(selectedChoice, dx); return }
    cursor = Math.max(0, Math.min(lastIndex, cursor + (dy !== 0 ? dy : dx)))
  }

  function activate() {
    if (page === "vocabulary") {
      if (cursor === backIndex) showPage("main")
      return
    }
    if (cursor === pasteIndex) pasteLast()
    else if (cursor === windowIndex) openWindow("")
    else if (cursor === dictateIndex) hex.dictation("toggle")
    else if (cursor === powerIndex) quitOrStart()
    else if (cursor < moreModelsIndex) hex.useModel(modelRows[cursor - firstModel].id)
    else if (cursor === moreModelsIndex) openWindow("models")
    else if (cursor < firstChoice) hex.toggleSetting(shownBools[cursor - firstBool].key)
    else if (cursor < settingsToggleIndex) hex.cycleSetting(selectedChoice, 1)
    else if (cursor === settingsToggleIndex && cursor < vocabIndex) toggleSettings()
    else if (cursor === vocabIndex && cursor < firstSystem) showPage("vocabulary")
    else systemAction(systemTiles[cursor - firstSystem].name)
  }

  function toggleSettings() {
    settingsExpanded = !settingsExpanded
    // Keep the cursor on the row that was pressed, which moves as rows fold.
    cursor = settingsToggleIndex
  }

  // Switch between the main page and the vocabulary page. Back lands on the
  // vocabulary row it came from.
  function showPage(name) {
    page = name
    armed = ""
    if (panel.loadedContent) panel.loadedContent.flick.contentY = 0
    if (name === "vocabulary") cursor = vocabRows.length > 0 ? firstTerm : backIndex
    else { cursor = vocabIndex; if (panel.loadedContent) Qt.callLater(function() { omahex.ensureVisible(panel.loadedContent.vocabRow) }) }
  }

  function systemAction(name) {
    if (name === "launch") hex.setLaunchAtLogin(hex.launchAtLogin !== "on")
    else if (name === "tray") hex.setTrayHidden(!hex.trayHiddenNow, false)
    else if (name === "logs") { hex.openLogs(); close() }
    else if (name === "restart") confirm("restart", function() { hex.lifecycle("restart") })
  }

  // Paste lands wherever the focus was before the panel opened, so the panel
  // gets out of the way first.
  function pasteLast() {
    close()
    hex.pasteLast()
  }

  function openWindow(pane) {
    hex.showWindow(pane)
    close()
  }

  function removeSelectedTerm() {
    if (selectedTerm) removeTerm(selectedTerm.term)
  }

  // Applied locally first so the panel redraws at once; the shell.json write
  // comes back through the bar as the same value. Only Omahex's own entry.
  function persistSettings(values) {
    var entry = { id: omahex.moduleName }
    for (var existing in omahex.settings) if (existing !== "id") entry[existing] = omahex.settings[existing]
    for (var key in values) entry[key] = values[key]
    omahex.settings = entry
    var saved = false
    if (omahex.bar && omahex.bar.shell && typeof omahex.bar.shell.updateEntryInline === "function")
      saved = omahex.bar.shell.updateEntryInline(omahex.moduleName, entry) !== false
    // The Service keeps what matters (tray settled, unit disabled by Omahex)
    // for the session either way; a failed save only means it isn't kept
    // across a restart.
    if (!saved) console.warn("Omahex: couldn't save its settings to shell.json")
    return saved
  }

  // A model's languages and size, as one whole string so a translation can
  // order them; the size takes the language's number format.
  function modelDetail(model) {
    var languages = model.multilingual ? strings.t("multilingual") : model.languages.join(" ").toUpperCase()
    var size = Model.parseSize(model.size)
    if (!size) return languages
    var sizeText = strings.t("model.size").arg(Commons.I18n.formatNumber(size.value, size.decimals)).arg(size.unit)
    return strings.t("model.detail").arg(languages).arg(sizeText)
  }

  function choiceText(key, value) {
    var known = Model.CHOICE_SETTINGS[key]
    return known && known.indexOf(value) !== -1 ? strings.t("choice." + key + "." + value) : value
  }

  function errorText(key) {
    if (key === "timeout") return strings.t("error.timeout")
    if (key === "notRunning") return strings.t("error.notRunning")
    if (key === "tray") return strings.t("error.tray")
    if (key === "trayConflict") return strings.t("error.trayConflict")
    if (key === "failed") return strings.t("error.failed")
    return key
  }

  function systemOn(name) {
    if (name === "launch") return hex.launchAtLogin === "on"
    if (name === "tray") return hex.trayHiddenNow
    return false
  }

  function ensureVisible(item) {
    var flick = panel.loadedContent ? panel.loadedContent.flick : null
    if (!flick || !item) return
    var pos = item.mapToItem(flick.contentItem, 0, 0)
    var margin = Style.space(8)
    if (pos.y < flick.contentY + margin) flick.contentY = Math.max(0, pos.y - margin)
    else if (pos.y + item.height > flick.contentY + flick.height - margin)
      flick.contentY = Math.min(Math.max(0, flick.contentHeight - flick.height), pos.y + item.height + margin - flick.height)
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: if (opened) {
    cursorActive = false
    page = "main"
    settingsExpanded = false
    cursor = dictateIndex
    if (panel.loadedContent) panel.loadedContent.flick.contentY = 0
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  } else if (panel.loadedContent) {
    panel.loadedContent.termField.text = ""
  }
  onLastIndexChanged: if (cursor > lastIndex) cursor = lastIndex
  onShowHexChanged: if (!showHex && page !== "main") page = "main"
  onCursorChanged: armed = ""

  Timer {
    id: armTimer
    interval: 4000
    onTriggered: omahex.armed = ""
  }

  Service {
    id: hex
    settings: omahex.settings
    panelOpen: omahex.opened
    demo: omahex.demoState
    onTrayHandled: function(hidden) {
      if (!hex.demoing) omahex.persistSettings({ hideHexTray: hidden, trayManaged: true })
    }
    onLaunchUnitChanged: function(disabledByOmahex) {
      if (!hex.demoing) omahex.persistSettings({ launchUnit: disabledByOmahex })
    }
  }

  ShellIpc {
    target: omahex.ipcTarget
    function open(): void { omahex.open() }
    function close(): void { omahex.close() }
    function show(): void { omahex.open() }
    function hide(): void { omahex.close() }
    function toggle(): void { omahex.toggle() }
    function refresh(): string { hex.refresh(); hex.readDetails(); return "ok" }
    // idle, recording, transcribing, busy, stopped, unknown or missing.
    function status(): string {
      if (!hex.installed) return "missing"
      if (!hex.known) return "unknown"
      return hex.running ? hex.status.capture : "stopped"
    }
    // dictation toggle|start|stop|cancel, as Hex's own shortcut would.
    function dictation(action: string): string {
      if (["toggle", "start", "stop", "cancel"].indexOf(action) === -1) return "action must be toggle, start, stop or cancel"
      return hex.dictation(action) ? "ok" : "busy"
    }
    function pasteLast(): string { return hex.pasteLast() ? "ok" : "busy" }
    function start(): string { return hex.lifecycle("start") ? "ok" : "busy" }
    function quit(): string { return hex.lifecycle("quit") ? "ok" : "busy" }
    function restart(): string { return hex.lifecycle("restart") ? "ok" : "busy" }
    // model <id>: switch to an installed model. Never downloads.
    function model(id: string): string {
      if (Model.useCommand(id, hex.models).length === 0) return "not an installed model"
      return hex.useModel(id) ? "ok" : "busy"
    }
    // set <key> <value>, for the settings the panel shows; on/off for switches.
    function set(key: string, value: string): string {
      if (Model.BOOL_SETTINGS.indexOf(key) !== -1) {
        if (value !== "on" && value !== "off") return "value must be on or off"
        return hex.setSetting(key, value === "on") ? "ok" : "busy"
      }
      if (!Model.CHOICE_SETTINGS[key]) return "unknown setting"
      if (Model.CHOICE_SETTINGS[key].indexOf(value) === -1) return "value must be one of " + Model.CHOICE_SETTINGS[key].join(", ")
      return hex.setSetting(key, value) ? "ok" : "busy"
    }
    function vocabularyAdd(term: string): string {
      if (Model.safeTerm(term) === "") return "invalid term"
      return hex.vocabularyChange("add", term) ? "ok" : "busy"
    }
    function vocabularyRemove(term: string): string {
      if (Model.safeTerm(term) === "") return "invalid term"
      return hex.vocabularyChange("remove", term) ? "ok" : "busy"
    }
    function launchAtLogin(state: string): string {
      if (state !== "on" && state !== "off") return "state must be on or off"
      return hex.setLaunchAtLogin(state === "on") ? "ok" : "busy"
    }
    // tray hidden|shown: Hex's icon in the Omarchy tray.
    function tray(state: string): string {
      if (state !== "hidden" && state !== "shown") return "state must be hidden or shown"
      return hex.setTrayHidden(state === "hidden", false) ? "ok" : "busy"
    }
    function openWindow(pane: string): string {
      if (pane !== "" && Model.PANES.indexOf(pane) === -1) return "pane must be one of " + Model.PANES.join(", ")
      return hex.showWindow(pane) ? "ok" : "busy"
    }
    // demo idle|recording|transcribing|stopped|trayshown; demo "" goes back.
    function demo(kind: string): string {
      omahex.demoState = ["idle", "recording", "transcribing", "stopped", "trayshown"].indexOf(kind) !== -1 ? kind : ""
      return omahex.demoState || "real"
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: omahex.bar
    text: hex.running || !hex.known ? "\u{F036C}" : "\u{F036D}"
    dimmed: !hex.running
    active: hex.active
    labelText: omahex.barLabel
    tooltipText: omahex.stateText
    onPressed: function(b) {
      if (b === Qt.RightButton) { if (hex.running) hex.dictation("toggle") }
      else if (b === Qt.MiddleButton) { hex.refresh(); hex.readDetails() }
      else omahex.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: omahex
    bar: omahex.bar
    open: omahex.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(640))

    content: PanelKeyCatcher {
      id: keys
      property alias flick: flick
      property alias termField: termField
      property alias vocabRow: vocabRow
      blocked: termField.activeFocus
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onMoveRequested: function(dx, dy) { omahex.moveCursor(dx, dy) }
      onActivateRequested: { if (!omahex.cursorActive) omahex.cursorActive = true; else omahex.activate() }
      onCloseRequested: {
        if (omahex.armed !== "") omahex.armed = ""
        else if (omahex.page !== "main") omahex.showPage("main")
        else omahex.close()
      }
      onTabRequested: function(direction) { omahex.switchPanel(direction) }
      onTextKey: function(t) {
        var k = t.toLowerCase()
        if (k === "d") hex.dictation("toggle")
        else if (k === "c") hex.dictation("cancel")
        else if (k === "p") omahex.pasteLast()
        else if (k === "w") omahex.openWindow("")
        else if (k === "l") { hex.openLogs(); omahex.close() }
        else if (k === "r") { hex.refresh(); hex.readDetails() }
        else if (k === "x" && omahex.page === "vocabulary") omahex.removeSelectedTerm()
        else if (k === "s" && omahex.page === "main" && omahex.showHex && omahex.shownChoices.length > 0) omahex.toggleSettings()
        else if (k === "v" && omahex.page === "main" && omahex.showHex) omahex.showPage("vocabulary")
        else if (k === "a" && omahex.showHex) {
          if (omahex.page !== "vocabulary") omahex.showPage("vocabulary")
          termField.forceActiveFocus()
        }
      }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: flick.width
          spacing: Style.space(14)

          PanelHero {
            width: parent.width
            foreground: omahex.foreground
            fontFamily: omahex.fontFamily
            iconOpacity: hex.running ? 1.0 : 0.5
            title: "Omahex"
            meta: omahex.stateText
            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                text: hex.running ? "\u{F036C}" : "\u{F036D}"
                color: hex.active ? omahex.urgent : omahex.foreground
                font.family: omahex.fontFamily
                font.pixelSize: Style.font.display
              }
            }
            trailingControl: Component {
              Row {
                spacing: Style.space(6)

                HeroButton {
                  visible: hex.running
                  fontFamily: omahex.fontFamily
                  glyph: "\u{F0192}"
                  tooltip: strings.t("pasteLast")
                  hasCursor: omahex.cursorActive && omahex.cursor === omahex.pasteIndex
                  onHovered: omahex.hoverAt(omahex.pasteIndex)
                  onClicked: omahex.pasteLast()
                }

                HeroButton {
                  visible: hex.running
                  fontFamily: omahex.fontFamily
                  glyph: "\u{F0675}"
                  tooltip: strings.t("window")
                  hasCursor: omahex.cursorActive && omahex.cursor === omahex.windowIndex
                  onHovered: omahex.hoverAt(omahex.windowIndex)
                  onClicked: omahex.openWindow("")
                }

                SquareButton {
                  visible: hex.running
                  on: hex.active
                  glyph: hex.status.capture === "recording" ? "\u{F044B}" : "\u{F036C}"
                  tooltip: hex.active ? strings.t("dictate.stop") : strings.t("dictate.start")
                  hasCursor: omahex.cursorActive && omahex.cursor === omahex.dictateIndex
                  onHovered: omahex.hoverAt(omahex.dictateIndex)
                  onClicked: hex.dictation("toggle")
                }

                SquareButton {
                  visible: hex.installed
                  on: hex.running
                  glyph: "\u{F0425}"
                  tooltip: hex.running ? strings.t("power.quit") : strings.t("power.start")
                  opacity: hex.busy ? 0.5 : 1
                  hasCursor: omahex.cursorActive && omahex.cursor === omahex.powerIndex
                  onHovered: omahex.hoverAt(omahex.powerIndex)
                  onClicked: omahex.quitOrStart()
                }
              }
            }
          }

          Text {
            width: parent.width
            visible: text !== ""
            textFormat: Text.PlainText
            text: omahex.armed !== "" ? omahex.armedText()
              : hex.flashKey !== "" ? strings.t("status." + hex.flashKey)
              : hex.lastError !== "" ? omahex.errorText(hex.lastError)
              : hex.status.modelError !== "" ? hex.status.modelError
              : hex.running && !hex.status.ready ? strings.t("permissions") : ""
            color: omahex.armed !== "" || hex.flashKey === "" && (hex.lastError !== "" || hex.status.modelError !== "" || !hex.status.ready) ? omahex.urgent : omahex.dim
            font.family: omahex.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          ActionRow {
            visible: hex.installed && hex.known && !hex.running
            text: strings.t("start.needed")
            onClicked: hex.lifecycle("start")
          }

          Column {
            id: mainPage
            visible: omahex.page === "main"
            width: parent.width
            spacing: Style.space(14)

            // The header already says what Hex is doing and with which model.
            PanelSeparator { foreground: omahex.foreground; visible: omahex.showHex && hex.status.update }

            Column {
              visible: omahex.showHex && hex.status.update
              width: parent.width
              spacing: Style.space(8)

            ValueRow {
                visible: hex.status.update
                label: strings.t("row.update")
                value: strings.t("update.available")
              }
            }

            PanelSeparator { foreground: omahex.foreground; visible: omahex.showHex }

            PanelSectionHeader {
              visible: omahex.showHex
              text: strings.t("section.models")
              foreground: omahex.foreground
              fontFamily: omahex.fontFamily
            }

            Column {
              visible: omahex.showHex
              width: parent.width
              spacing: Style.space(4)

              Repeater {
                model: omahex.modelRows

                PickRow {
                  required property var modelData
                  required property int index
                  width: parent ? parent.width : 0
                  glyph: modelData.selected ? "\u{F012C}" : "\u{F09D1}"
                  title: modelData.name
                  detail: omahex.modelDetail(modelData)
                  on: modelData.selected || hex.status.modelId === modelData.id
                  hasCursor: omahex.cursorActive && omahex.cursor === omahex.firstModel + index
                  onHovered: omahex.hoverAt(omahex.firstModel + index)
                  onClicked: hex.useModel(modelData.id)
                }
              }

              PickRow {
                width: parent.width
                glyph: "\u{F0415}"
                title: hex.models.available > 0 ? strings.tn("models.more", hex.models.available).arg(Commons.I18n.formatNumber(hex.models.available)) : strings.t("models.manage")
                detail: strings.t("models.inHex")
                on: false
                hasCursor: omahex.cursorActive && omahex.cursor === omahex.moreModelsIndex
                onHovered: omahex.hoverAt(omahex.moreModelsIndex)
                onClicked: omahex.openWindow("models")
              }
            }

            PanelSectionHeader {
              visible: omahex.showHex && omahex.shownBools.length > 0
              text: strings.t("section.dictation")
              foreground: omahex.foreground
              fontFamily: omahex.fontFamily
            }

            Grid {
              id: boolGrid
              visible: omahex.showHex && omahex.shownBools.length > 0
              width: parent.width
              columns: Math.min(3, Math.max(1, omahex.shownBools.length))
              spacing: Style.space(8)

              Repeater {
                model: omahex.shownBools

                Tile {
                  required property var modelData
                  required property int index
                  width: (boolGrid.width - boolGrid.spacing * (boolGrid.columns - 1)) / boolGrid.columns
                  glyph: modelData.glyph
                  title: strings.t("setting." + modelData.key)
                  description: strings.t("setting." + modelData.key + ".description")
                  on: hex.setting(modelData.key) === true
                  hasCursor: omahex.cursorActive && omahex.cursor === omahex.firstBool + index
                  onHovered: omahex.hoverAt(omahex.firstBool + index)
                  onClicked: hex.toggleSetting(modelData.key)
                }
              }
            }

            Column {
              visible: omahex.showHex && omahex.shownChoices.length > 0
              width: parent.width
              spacing: Style.space(4)

              Column {
                visible: omahex.settingsExpanded
                width: parent.width
                spacing: Style.space(4)

                Repeater {
                  model: omahex.shownChoices

                  ChoiceRow {
                    required property var modelData
                    required property int index
                    width: parent ? parent.width : 0
                    label: strings.t("setting." + modelData)
                    description: strings.t("setting." + modelData + ".description")
                    value: omahex.choiceText(modelData, String(hex.setting(modelData) || ""))
                    hasCursor: omahex.cursorActive && omahex.cursor === omahex.firstChoice + index
                    onHovered: omahex.hoverAt(omahex.firstChoice + index)
                    onStep: function(direction) { hex.cycleSetting(modelData, direction) }
                  }
                }

                Column {
                  width: parent.width
                  leftPadding: Style.space(8)
                  rightPadding: Style.space(8)
                  topPadding: Style.space(4)
                  spacing: Style.space(6)

                  Repeater {
                    model: hex.status.shortcuts

                    ValueRow {
                      required property var modelData
                      width: parent ? parent.width - Style.space(16) : 0
                      visible: modelData.name !== ""
                      label: modelData.name
                      value: modelData.trigger !== "" ? modelData.trigger : strings.t("shortcut.none")
                    }
                  }

                  ValueRow {
                    width: parent ? parent.width - Style.space(16) : 0
                    visible: hex.status.backend !== ""
                    label: strings.t("row.backend")
                    value: hex.status.backend.toUpperCase()
                  }
                }
              }

              PickRow {
                width: parent.width
                glyph: omahex.settingsExpanded ? "\u{F0143}" : "\u{F0415}"
                title: omahex.settingsExpanded ? strings.t("settings.fewer")
                  : strings.tn("settings.more", omahex.shownChoices.length).arg(Commons.I18n.formatNumber(omahex.shownChoices.length))
                detail: omahex.settingsExpanded ? "" : strings.t("settings.moreDetail")
                on: false
                hasCursor: omahex.cursorActive && omahex.cursor === omahex.settingsToggleIndex
                onHovered: omahex.hoverAt(omahex.settingsToggleIndex)
                onClicked: omahex.toggleSettings()
              }
            }

            // The vocabulary lives on its own page.
            PickRow {
              id: vocabRow
              visible: omahex.showHex
              width: parent.width
              glyph: "\u{F061D}"
              title: strings.t("vocabulary.open")
              detail: strings.t("detail.forward").arg(strings.tn("vocabulary.count", omahex.vocabRows.length).arg(Commons.I18n.formatNumber(omahex.vocabRows.length))).arg(omahex.forwardGlyph)
              on: false
              hasCursor: omahex.cursorActive && omahex.cursor === omahex.vocabIndex
              onHovered: omahex.hoverAt(omahex.vocabIndex)
              onClicked: omahex.showPage("vocabulary")
            }

            PanelSeparator { foreground: omahex.foreground; visible: hex.installed }

            PanelSectionHeader {
              visible: hex.installed
              text: strings.t("section.system")
              foreground: omahex.foreground
              fontFamily: omahex.fontFamily
            }

            Grid {
              id: systemGrid
              visible: hex.installed
              width: parent.width
              columns: omahex.systemTiles.length
              spacing: Style.space(8)

              Repeater {
                model: omahex.systemTiles

                Tile {
                  required property var modelData
                  required property int index
                  width: (systemGrid.width - systemGrid.spacing * (systemGrid.columns - 1)) / systemGrid.columns
                  glyph: modelData.name === "tray" && !hex.trayHiddenNow ? "\u{F1294}" : modelData.glyph
                  title: strings.t("system." + modelData.name)
                  description: modelData.name === "tray"
                    ? (hex.trayHiddenNow ? strings.t("system.tray.hidden") : strings.t("system.tray.shown"))
                    : strings.t("system." + modelData.name + ".description")
                  on: omahex.systemOn(modelData.name)
                  hasCursor: omahex.cursorActive && omahex.cursor === omahex.firstSystem + index
                  onHovered: omahex.hoverAt(omahex.firstSystem + index)
                  onClicked: omahex.systemAction(modelData.name)
                }
              }
            }
          }

          Column {
            id: vocabPage
            visible: omahex.page === "vocabulary" && omahex.showHex
            width: parent.width
            spacing: Style.space(14)

            PanelSeparator { foreground: omahex.foreground }

            PickRow {
              width: parent.width
              glyph: omahex.backGlyph
              title: strings.t("vocabulary.back")
              detail: strings.tn("vocabulary.count", omahex.vocabRows.length).arg(Commons.I18n.formatNumber(omahex.vocabRows.length))
              on: false
              hasCursor: omahex.cursorActive && omahex.cursor === omahex.backIndex
              onHovered: omahex.hoverAt(omahex.backIndex)
              onClicked: omahex.showPage("main")
            }

            Text {
              visible: omahex.showHex && omahex.vocabRows.length === 0
              width: parent.width
              textFormat: Text.PlainText
              text: strings.t("vocabulary.empty")
              color: omahex.dim
              font.family: omahex.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }

            Column {
              visible: omahex.showHex && omahex.vocabRows.length > 0
              width: parent.width
              spacing: Style.space(2)

              Repeater {
                model: omahex.vocabRows

                TermRow {
                  required property var modelData
                  required property int index
                  width: parent ? parent.width : 0
                  term: modelData.term
                  soundsLike: modelData.soundsLike.join(", ")
                  hasCursor: omahex.cursorActive && omahex.cursor === omahex.firstTerm + index
                  onHovered: omahex.hoverAt(omahex.firstTerm + index)
                  onRemove: omahex.removeTerm(modelData.term)
                }
              }
            }

            TextField {
              id: termField
              visible: omahex.showHex
              width: parent.width
              foreground: omahex.foreground
              placeholderText: strings.t("vocabulary.placeholder")
              maximumLength: 64
              onAccepted: {
                if (Model.safeTerm(text) !== "" && hex.vocabularyChange("add", text)) text = ""
                keys.forceActiveFocus()
              }
              Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape || event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
                  if (event.key === Qt.Key_Escape && termField.text !== "") termField.text = ""
                  else keys.forceActiveFocus()
                  event.accepted = true
                }
              }
            }
          }

          Text {
            visible: hex.running
            width: parent.width
            topPadding: Style.space(2)
            textFormat: Text.PlainText
            text: omahex.page === "vocabulary" ? strings.t("hint.vocabulary") : strings.t("hint")
            color: omahex.dim
            font.family: omahex.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
          }
        }
      }
    }
  }

  component ActionRow: Rectangle {
    id: actionRow
    signal clicked()
    property string text: ""
    width: parent ? parent.width : 0
    implicitHeight: actionText.implicitHeight + Style.space(20)
    radius: Style.cornerRadius
    color: Util.alpha(omahex.accent, actionMouse.containsMouse ? 0.22 : 0.12)

    Text {
      id: actionText
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.margins: Style.space(12)
      textFormat: Text.PlainText
      text: actionRow.text
      color: omahex.foreground
      font.family: omahex.fontFamily
      font.pixelSize: Style.font.bodySmall
      wrapMode: Text.WordWrap
    }

    MouseArea {
      id: actionMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: actionRow.clicked()
    }
  }

  // A hero square that holds the accent while its thing is on.
  component SquareButton: Rectangle {
    id: square
    signal clicked()
    signal hovered()
    property bool on: false
    property bool hasCursor: false
    property string glyph: ""
    property string tooltip: ""
    readonly property bool hot: squareMouse.containsMouse || hasCursor
    implicitWidth: Style.space(34)
    implicitHeight: implicitWidth
    radius: Style.cornerRadius
    color: Util.alpha(on ? omahex.accent : omahex.dim, on ? 0.16 : 0.12)
    border.width: hot ? Math.max(1, Style.hoverBorderWidth) : 0
    border.color: omahex.accent

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: square.glyph
      color: square.on || square.hot ? omahex.accent : omahex.dim
      font.family: omahex.fontFamily
      font.pixelSize: Style.font.heading
    }

    MouseArea {
      id: squareMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: square.hovered()
      onClicked: square.clicked()
    }

    PanelToolTip {
      visible: squareMouse.containsMouse
      fontFamily: omahex.fontFamily
      text: square.tooltip
    }
  }

  // A row to pick from a list: glyph, name, detail on the right.
  component PickRow: Rectangle {
    id: pick
    signal clicked()
    signal hovered()
    property string glyph: ""
    property string title: ""
    property string detail: ""
    property bool on: false
    property bool hasCursor: false
    readonly property bool hot: hasCursor || pickMouse.containsMouse
    implicitHeight: pickTitle.implicitHeight + Style.space(14)
    radius: Style.cornerRadius
    color: hot ? Util.alpha(omahex.accent, 0.16) : on ? Util.alpha(omahex.accent, 0.08) : "transparent"
    onHasCursorChanged: if (hasCursor) omahex.ensureVisible(pick)

    Text {
      id: pickGlyph
      anchors.left: parent.left
      anchors.leftMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: pick.glyph
      color: pick.on ? omahex.accent : omahex.dim
      font.family: omahex.fontFamily
      font.pixelSize: Style.font.body
    }

    Text {
      id: pickTitle
      // Explicit, so right-to-left layouts mirror it to the right edge.
      horizontalAlignment: Text.AlignLeft
      anchors.left: pickGlyph.right
      anchors.leftMargin: Style.space(10)
      anchors.right: pickDetail.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: pick.title
      color: pick.hot ? omahex.accent : omahex.foreground
      font.family: omahex.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: pick.on
      elide: Text.ElideRight
    }

    Text {
      id: pickDetail
      anchors.right: parent.right
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, parent.width * 0.45)
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: pick.detail
      color: omahex.dim
      font.family: omahex.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }

    MouseArea {
      id: pickMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: pick.hovered()
      onClicked: pick.clicked()
    }
  }

  // A setting with a few choices: the label, then the value between arrows.
  // Left and right (or a click on either half) step through the choices.
  component ChoiceRow: Rectangle {
    id: choice
    signal step(int direction)
    signal hovered()
    property string label: ""
    property string value: ""
    property string description: ""
    property bool hasCursor: false
    readonly property bool hot: hasCursor || choiceMouse.containsMouse
    implicitHeight: choiceLabel.implicitHeight + Style.space(14)
    radius: Style.cornerRadius
    color: hot ? Util.alpha(omahex.accent, 0.12) : "transparent"
    onHasCursorChanged: if (hasCursor) omahex.ensureVisible(choice)

    Text {
      id: choiceLabel
      // Explicit, so right-to-left layouts mirror it to the right edge.
      horizontalAlignment: Text.AlignLeft
      anchors.left: parent.left
      anchors.leftMargin: Style.space(8)
      width: parent.width * omahex.labelColumnRatio
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: choice.label
      color: omahex.foreground
      font.family: omahex.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    Text {
      anchors.right: parent.right
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, parent.width * (1 - omahex.labelColumnRatio) - Style.space(16))
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: strings.t("choice.value").arg(choice.value)
      color: choice.hot ? omahex.accent : omahex.dim
      font.family: omahex.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    MouseArea {
      id: choiceMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: choice.hovered()
      onClicked: function(mouse) {
        var forward = LayoutMirroring.enabled ? mouse.x < width / 2 : mouse.x >= width / 2
        choice.step(forward ? 1 : -1)
      }
    }

    PanelToolTip {
      visible: choiceMouse.containsMouse && choice.description !== ""
      fontFamily: omahex.fontFamily
      text: choice.description
    }
  }

  // A vocabulary term, with its "sounds like" spellings and a remove button.
  component TermRow: Rectangle {
    id: termRow
    signal remove()
    signal hovered()
    property string term: ""
    property string soundsLike: ""
    property bool hasCursor: false
    readonly property bool hot: hasCursor || termMouse.containsMouse
    implicitHeight: termText.implicitHeight + Style.space(12)
    radius: Style.cornerRadius
    color: hot ? Util.alpha(omahex.accent, 0.12) : "transparent"
    onHasCursorChanged: if (hasCursor) omahex.ensureVisible(termRow)

    MouseArea {
      id: termMouse
      anchors.fill: parent
      hoverEnabled: true
      onEntered: termRow.hovered()
    }

    Text {
      id: termText
      // Explicit, so right-to-left layouts mirror it to the right edge.
      horizontalAlignment: Text.AlignLeft
      anchors.left: parent.left
      anchors.leftMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, parent.width * 0.5)
      textFormat: Text.PlainText
      text: termRow.term
      color: termRow.hot ? omahex.accent : omahex.foreground
      font.family: omahex.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    Text {
      anchors.left: termText.right
      anchors.leftMargin: Style.space(10)
      anchors.right: removeButton.left
      anchors.rightMargin: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      horizontalAlignment: Text.AlignLeft
      textFormat: Text.PlainText
      text: termRow.soundsLike !== "" ? strings.t("vocabulary.soundsLike").arg(termRow.soundsLike) : ""
      color: omahex.dim
      font.family: omahex.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }

    PanelActionButton {
      id: removeButton
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      iconText: "\u{F09E7}"
      tooltipText: strings.t("vocabulary.remove")
      foreground: omahex.dim
      hoverColor: omahex.urgent
      fontFamily: omahex.fontFamily
      onHovered: function(h) { if (h) termRow.hovered() }
      onClicked: termRow.remove()
    }
  }

  component ValueRow: Item {
    id: valueRow
    property string label: ""
    property string value: ""
    property bool alarming: false
    width: parent ? parent.width : 0
    implicitHeight: Math.max(rowLabel.implicitHeight, rowValue.implicitHeight)

    Text {
      id: rowLabel
      // Explicit, so right-to-left layouts mirror it to the right edge.
      horizontalAlignment: Text.AlignLeft
      anchors.left: parent.left
      width: parent.width * omahex.labelColumnRatio
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: valueRow.label
      color: omahex.foreground
      font.family: omahex.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    Text {
      id: rowValue
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, parent.width * (1 - omahex.labelColumnRatio))
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: valueRow.value
      color: valueRow.alarming ? omahex.urgent : omahex.dim
      font.family: omahex.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }
  }

  component Tile: Rectangle {
    id: tile
    signal clicked()
    signal hovered()
    property string glyph: ""
    property string title: ""
    property string description: ""
    property bool on: false
    property bool hasCursor: false
    readonly property bool hot: hasCursor || tileMouse.containsMouse
    implicitHeight: tileBody.implicitHeight + Style.space(18)
    radius: Style.cornerRadius
    color: hot || on ? Util.alpha(omahex.accent, hot ? 0.2 : 0.12) : Util.alpha(omahex.foreground, 0.05)
    onHasCursorChanged: if (hasCursor) omahex.ensureVisible(tile)

    Column {
      id: tileBody
      anchors.centerIn: parent
      width: parent.width - Style.space(8)
      spacing: Style.space(4)

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: tile.glyph
        color: tile.on ? omahex.accent : omahex.dim
        font.family: omahex.fontFamily
        font.pixelSize: Style.font.heading
      }

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: tile.title
        color: tile.hot ? omahex.accent : omahex.foreground
        opacity: tile.on || tile.hot ? 1 : 0.7
        font.family: omahex.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true
        elide: Text.ElideRight
      }
    }

    MouseArea {
      id: tileMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: tile.hovered()
      onClicked: tile.clicked()
    }

    PanelToolTip {
      visible: tileMouse.containsMouse && tile.description !== ""
      fontFamily: omahex.fontFamily
      text: tile.description
    }
  }
}
