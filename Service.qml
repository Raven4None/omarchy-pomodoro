import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "Model.js" as Model

// Single source of truth for the Pomodoro timer, task/history log, and
// optional chill lo-fi HTTPS radio player (mpv --no-video). The bar draws one
// widget per monitor; every widget renders this service and forwards actions.
//
// State is saved to $XDG_STATE_HOME/raven.pomodoro.json as an absolute end
// time, so a running session survives a shell restart or plugin reload.
Item {
  id: root
  visible: false

  // Injected by the shell.
  property var shell: null
  property var manifest: null

  // Pushed in by the bar widget from its shell.json entry.
  property var settings: ({})
  readonly property var config: Model.config(settings)

  property string phase: "focus"         // "focus" | "short" | "long"
  property bool running: false
  property real endsAt: 0                // epoch ms, valid while running
  property real remainingMs: Model.durationMs("focus", config)
  property bool pristine: true           // phase not started yet
  property int completedInCycle: 0
  property int completedToday: 0
  property string day: Model.dayKey()
  property string task: ""
  property var history: ({})
  property bool stateLoaded: false
  property real now: Date.now()

  // Active radio station id (follows config.musicStation unless auto-rotated).
  property string activeStationId: Model.DEFAULTS.musicStation
  property bool musicPaused: false
  property string _loadedStationId: ""

  readonly property real totalMs: Model.durationMs(phase, config)
  readonly property real leftMs: running ? Math.max(0, endsAt - now) : remainingMs
  readonly property real progress: totalMs > 0 ? Math.max(0, Math.min(1, 1 - leftMs / totalMs)) : 0
  readonly property string clock: Model.formatClock(leftMs)
  readonly property string glyph: Model.phaseGlyph(phase)
  readonly property bool active: running || !pristine
  readonly property var activeStation: Model.stationById(activeStationId)
  readonly property bool musicPlaying: mpvProc.running && !musicPaused
  readonly property int todayMinutes: Model.todayMinutes(history, day)
  readonly property int weekMinutes: Model.weekMinutes(history)
  readonly property var weekDays: Model.last7Days(history)

  readonly property string statePath: {
    var base = Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")
    return base + "/raven.pomodoro.json"
  }

  readonly property string mpvSocketPath: {
    var base = Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    return base + "/raven.pomodoro-mpv.sock"
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---------- Actions ----------

  function start() {
    if (running) return
    rollDay()
    var wasPristine = pristine
    if (phase === "focus" && wasPristine && config.musicEnabled && config.musicShuffle) {
      activeStationId = Model.pickRandomStationId(activeStationId)
    }
    now = Date.now()
    var left = remainingMs > 0 ? remainingMs : totalMs
    endsAt = now + left
    running = true
    pristine = false
    save()
    syncMusic()
  }

  function pause() {
    if (!running) return
    now = Date.now()
    remainingMs = Math.max(0, endsAt - now)
    running = false
    save()
    syncMusic()
  }

  function toggle() { running ? pause() : start() }

  // Restart the current phase from its full length, stopped.
  function reset() {
    running = false
    remainingMs = totalMs
    pristine = true
    save()
    syncMusic()
  }

  // Back to a fresh cycle: first focus session, nothing completed.
  function resetCycle() {
    running = false
    phase = "focus"
    completedInCycle = 0
    remainingMs = Model.durationMs("focus", config)
    pristine = true
    save()
    syncMusic()
  }

  // Jump to the next phase. A skipped focus session doesn't count.
  function skip() { finishPhase(false, false) }

  function setTask(raw) {
    var clean = Model.sanitizeTask(raw)
    if (clean === task) return
    task = clean
    save()
  }

  function setActiveStation(id) {
    var st = Model.stationById(id)
    activeStationId = st.id
    if (mpvProc.running && _loadedStationId !== st.id) {
      _loadedStationId = st.id
      sendMpv(["loadfile", st.url, "replace"])
      if (musicPaused) {
        musicPaused = false
        sendMpv(["set_property", "pause", false])
      }
    }
  }

  function finishPhase(counted, notify) {
    rollDay()
    var ended = phase
    var next = Model.advance(phase, completedInCycle, config, counted)
    if (next.countedFocus) {
      completedToday += 1
      history = Model.recordHistory(history, day, config.focusMinutes)
    }
    completedInCycle = next.completedInCycle
    phase = next.phase
    remainingMs = Model.durationMs(phase, config)
    pristine = true
    running = false
    if (notify) announce(ended, phase)
    if (config.autoStart && counted) start()
    else {
      save()
      syncMusic()
    }
  }

  function rollDay() {
    var key = Model.dayKey()
    if (key !== day) {
      day = key
      completedToday = 0
    }
  }

  function phaseName(p) {
    if (p === "short") return strings.t("phase.short")
    if (p === "long") return strings.t("phase.long")
    return strings.t("phase.focus")
  }

  function announce(ended, next) {
    var headline = ended === "focus" ? strings.t("notify.focusDone") : strings.t("notify.breakDone")
    var minutes = Math.round(Model.durationMs(next, config) / 60000)
    var body = strings.tn("notify.next", minutes)
      .arg(phaseName(next))
      .arg(Commons.I18n.formatNumber(minutes))
    if (ended === "focus" && task !== "") {
      // Neutralize markup before passing dynamic text to the shared notification daemon.
      body = Model.neutralizeMarkup(task) + " — " + body
    }
    Quickshell.execDetached(["omarchy-notification-send", "-g", Model.phaseGlyph(next),
      "-u", "normal", headline, body])
    if (config.sound)
      Quickshell.execDetached(["pw-play", "/usr/share/sounds/freedesktop/stereo/complete.oga"])
  }

  function statusLine() {
    var state = running ? "running" : (pristine ? "idle" : "paused")
    var out = phase + " " + state + " " + clock + " " + completedInCycle + "/" + config.longBreakEvery
      + " today=" + completedToday + " (" + todayMinutes + "m)"
    if (musicPlaying) out += " radio=" + activeStation.id
    if (task !== "") out += " task=" + task
    return out
  }

  // ---------- Chill Lo-Fi Radio (mpv --no-video + IPC) ----------

  function sendMpv(cmdArray) {
    if (!mpvProc.running) return
    var payload = JSON.stringify({ command: cmdArray })
    Quickshell.execDetached([
      "sh", "-c",
      "printf '%s\\n' \"$1\" | socat -t 0.2 - \"UNIX-CONNECT:$2\" >/dev/null 2>&1 || true",
      "_", payload, mpvSocketPath
    ])
  }

  function startMpv() {
    var st = Model.stationById(activeStationId)
    _loadedStationId = st.id
    musicPaused = false
    mpvProc.command = [
      "mpv",
      "--no-video",
      "--no-config",
      "--no-terminal",
      "--ao=pipewire",
      "--audio-client-name=omarchy-pomodoro",
      "--cache=yes",
      "--demuxer-max-bytes=2MiB",
      "--demuxer-readahead-secs=3",
      "--network-timeout=10",
      "--volume=" + String(config.musicVolume),
      "--input-ipc-server=" + mpvSocketPath,
      st.url
    ]
    mpvProc.running = true
  }

  function stopMpv() {
    musicPaused = false
    _loadedStationId = ""
    if (mpvProc.running) mpvProc.running = false
  }

  function syncMusic() {
    var wantActive = config.musicEnabled && phase === "focus" && (running || !pristine)
    if (!wantActive) {
      stopMpv()
      return
    }
    if (running) {
      if (!mpvProc.running) {
        startMpv()
      } else if (musicPaused) {
        musicPaused = false
        sendMpv(["set_property", "pause", false])
      }
    } else if (mpvProc.running && !musicPaused) {
      // Focus paused: keep mpv paused on the socket for instant <10ms resume.
      musicPaused = true
      sendMpv(["set_property", "pause", true])
    }
  }

  Process {
    id: mpvProc
    running: false
    onExited: {
      root.musicPaused = false
      root._loadedStationId = ""
    }
  }

  onConfigChanged: {
    if (activeStationId !== config.musicStation && !config.musicShuffle) {
      setActiveStation(config.musicStation)
    } else if (activeStationId !== config.musicStation && !running) {
      activeStationId = config.musicStation
    }
    if (mpvProc.running) {
      sendMpv(["set_property", "volume", config.musicVolume])
    }
    syncMusic()
  }

  Component.onDestruction: stopMpv()

  // ---------- Clock ----------

  Timer {
    interval: 500
    repeat: true
    running: root.running
    onTriggered: {
      root.now = Date.now()
      // Ran to completion: counts towards the cycle and notifies.
      if (root.endsAt - root.now <= 0) root.finishPhase(true, true)
    }
  }

  // A phase that hasn't started follows duration changes made in shell.json.
  onTotalMsChanged: if (stateLoaded && pristine && !running) remainingMs = totalMs

  // ---------- Persistence ----------

  function save() {
    if (!stateLoaded) return
    stateFile.setText(Model.serializeState({
      phase: phase, running: running, endsAt: endsAt, remainingMs: remainingMs,
      pristine: pristine, completedInCycle: completedInCycle,
      completedToday: completedToday, day: day,
      task: task, history: history
    }))
  }

  function restore(text) {
    var s = Model.parseState(text)
    if (s) {
      phase = s.phase
      completedInCycle = s.completedInCycle
      completedToday = s.completedToday
      day = s.day || Model.dayKey()
      pristine = s.pristine
      remainingMs = s.remainingMs >= 0 && !s.pristine ? s.remainingMs : Model.durationMs(s.phase, config)
      endsAt = s.endsAt
      running = s.running
      task = s.task
      history = s.history
    }
    activeStationId = config.musicStation
    stateLoaded = true
    rollDay()
    now = Date.now()
    // The session ended while the shell was down: move on and say so once.
    if (running && endsAt <= now) finishPhase(true, true)
    else syncMusic()
  }

  FileView {
    id: stateFile
    path: root.statePath
    watchChanges: false
    atomicWrites: true
    printErrors: false
    onLoaded: root.restore(text())
    onLoadFailed: root.restore("")
  }

  // ---------- IPC: omarchy-shell raven.pomodoro.timer <fn> ----------

  Commons.ShellIpc {
    target: "raven.pomodoro.timer"

    function start(): void { root.start() }
    function pause(): void { root.pause() }
    function toggle(): void { root.toggle() }
    function reset(): void { root.reset() }
    function resetCycle(): void { root.resetCycle() }
    function skip(): void { root.skip() }
    function setTask(text: string): void { root.setTask(text) }
    function nextStation(): void { root.setActiveStation(Model.nextStationId(root.activeStationId, 1)) }
    function status(): string { return root.statusLine() }
  }
}
