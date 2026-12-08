import QtQuick
import Quickshell
import Quickshell.Io

// A process whose result is handed over once, whole: exit code, stdout and
// stderr. Exit and the end of each stream arrive in no set order, so
// `finished` waits for all three.
//
// Every run has a watchdog: a CLI can hang talking to a wedged app, and a
// process that never exits would block every later run of the same kind.
// A run that outlives `timeoutMs` is stopped and reported with `timedOut`.
// It runs in the home directory, never wherever the shell happened to start.
Process {
  id: run
  signal finished(int exitCode, string out, string err)

  property int timeoutMs: 15000
  property bool timedOut: false
  property int _code: -1
  property int _pending: 0
  property string _out: ""
  property string _err: ""

  workingDirectory: Quickshell.env("HOME") || "/"

  function start(command) {
    if (running) return false
    _code = -1
    _pending = 3
    _out = ""
    _err = ""
    timedOut = false
    run.command = command
    run.running = true
    guard.restart()
    return true
  }

  function _settle() {
    _pending--
    if (_pending === 0) {
      guard.stop()
      run.finished(_code, _out, _err)
    }
  }

  property Timer guard: Timer {
    interval: run.timeoutMs
    onTriggered: if (run.running) { run.timedOut = true; run.running = false }
  }

  stdout: StdioCollector {
    waitForEnd: true
    onStreamFinished: { run._out = String(text || "").slice(0, 4194304); run._settle() }
  }
  stderr: StdioCollector {
    waitForEnd: true
    onStreamFinished: { run._err = String(text || "").slice(0, 8192); run._settle() }
  }
  onExited: function(exitCode) { run._code = exitCode; run._settle() }
}
