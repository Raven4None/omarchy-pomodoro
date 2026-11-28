.pragma library

// Pure helpers for the Pomodoro timer. Kept free of QML so they can be unit
// tested with plain Node (see tests/model.test.js).

var PHASES = ["focus", "short", "long"]

var DEFAULTS = {
  focusMinutes: 25,
  shortBreakMinutes: 5,
  longBreakMinutes: 15,
  longBreakEvery: 4,
  autoStart: false,
  sound: true,
  musicEnabled: true,
  musicStation: "lofi",
  musicVolume: 45,
  musicShuffle: false
}

var PRESETS = [
  { id: "classic", focusMinutes: 25, shortBreakMinutes: 5, longBreakMinutes: 15, longBreakEvery: 4 },
  { id: "deep", focusMinutes: 50, shortBreakMinutes: 10, longBreakMinutes: 20, longBreakEvery: 4 },
  { id: "sprint", focusMinutes: 15, shortBreakMinutes: 3, longBreakMinutes: 10, longBreakEvery: 4 }
]

// Curated direct HTTPS audio streams — strictly chill (lo-fi, downtempo,
// chillsynth, vaporwave, video game OST/covers, smooth jazz, ambient).
var STATIONS = [
  { id: "lofi", name: "Lo-Fi Beats", vibe: "Chillhop", url: "https://streams.fluxfm.de/Chillhop/mp3-128/" },
  { id: "groove", name: "Groove Salad", vibe: "Downtempo", url: "https://ice2.somafm.com/groovesalad-128-mp3" },
  { id: "chillsynth", name: "ChillSynth", vibe: "Synthwave", url: "https://stream.nightride.fm/chillsynth.mp3" },
  { id: "plaza", name: "Nightwave Plaza", vibe: "Vaporwave", url: "https://radio.plaza.one/mp3" },
  { id: "game", name: "Rainwave Game", vibe: "Game OST", url: "https://relay.rainwave.cc/game.mp3" },
  { id: "gamecovers", name: "Game Covers", vibe: "VGM Remixes", url: "https://relay.rainwave.cc/covers.mp3" },
  { id: "jazz", name: "Swiss Jazz", vibe: "Smooth Jazz", url: "https://stream.srg-ssr.ch/srgssr/rsj/mp3/128" },
  { id: "ambient", name: "Drone Zone", vibe: "Ambient", url: "https://ice2.somafm.com/dronezone-128-mp3" }
]

var MAX_TASK_LEN = 60
var MAX_HISTORY_DAYS = 7

function clampInt(value, min, max, fallback) {
  var n = Math.round(Number(value))
  if (!isFinite(n)) return fallback
  return Math.max(min, Math.min(max, n))
}

function stationById(id) {
  var key = String(id || "")
  for (var i = 0; i < STATIONS.length; i++) {
    if (STATIONS[i].id === key) return STATIONS[i]
  }
  return STATIONS[0]
}

function isStation(id) {
  var key = String(id || "")
  for (var i = 0; i < STATIONS.length; i++) {
    if (STATIONS[i].id === key) return true
  }
  return false
}

function nextStationId(currentId, delta) {
  var idx = 0
  for (var i = 0; i < STATIONS.length; i++) {
    if (STATIONS[i].id === currentId) { idx = i; break }
  }
  var step = delta < 0 ? -1 : 1
  return STATIONS[(idx + step + STATIONS.length) % STATIONS.length].id
}

function pickRandomStationId(currentId, rand) {
  if (STATIONS.length <= 1) return STATIONS[0].id
  var r = typeof rand === "function" ? rand() : Math.random()
  var choices = []
  for (var i = 0; i < STATIONS.length; i++) {
    if (STATIONS[i].id !== currentId) choices.push(STATIONS[i].id)
  }
  var idx = Math.floor(Math.max(0, Math.min(0.999999, Number(r) || 0)) * choices.length)
  return choices[idx]
}

function matchingPreset(cfg) {
  if (!cfg) return ""
  for (var i = 0; i < PRESETS.length; i++) {
    var p = PRESETS[i]
    if (cfg.focusMinutes === p.focusMinutes
        && cfg.shortBreakMinutes === p.shortBreakMinutes
        && cfg.longBreakMinutes === p.longBreakMinutes) {
      return p.id
    }
  }
  return ""
}

function presetPatch(presetId) {
  for (var i = 0; i < PRESETS.length; i++) {
    var p = PRESETS[i]
    if (p.id === presetId) {
      return {
        focusMinutes: p.focusMinutes,
        shortBreakMinutes: p.shortBreakMinutes,
        longBreakMinutes: p.longBreakMinutes,
        longBreakEvery: p.longBreakEvery
      }
    }
  }
  return null
}

// Normalize the widget's shell.json entry into a trusted config object.
function config(settings) {
  var s = settings && typeof settings === "object" ? settings : {}
  return {
    focusMinutes: clampInt(s.focusMinutes, 1, 180, DEFAULTS.focusMinutes),
    shortBreakMinutes: clampInt(s.shortBreakMinutes, 1, 60, DEFAULTS.shortBreakMinutes),
    longBreakMinutes: clampInt(s.longBreakMinutes, 1, 120, DEFAULTS.longBreakMinutes),
    longBreakEvery: clampInt(s.longBreakEvery, 1, 12, DEFAULTS.longBreakEvery),
    autoStart: s.autoStart === true,
    sound: s.sound !== false,
    musicEnabled: s.musicEnabled !== false,
    musicStation: isStation(s.musicStation) ? String(s.musicStation) : DEFAULTS.musicStation,
    musicVolume: clampInt(s.musicVolume, 0, 100, DEFAULTS.musicVolume),
    musicShuffle: s.musicShuffle === true
  }
}

function isPhase(phase) {
  return PHASES.indexOf(phase) !== -1
}

function durationMs(phase, cfg) {
  var minutes = phase === "short" ? cfg.shortBreakMinutes
    : phase === "long" ? cfg.longBreakMinutes
    : cfg.focusMinutes
  return minutes * 60 * 1000
}

// Where the cycle goes after `phase` ends. `counted` is false when the user
// skipped a focus session, which then doesn't count towards the long break.
// Returns { phase, completedInCycle, countedFocus }.
function advance(phase, completedInCycle, cfg, counted) {
  var done = Math.max(0, completedInCycle | 0)
  if (phase === "focus") {
    if (counted) done += 1
    var long = counted && done >= cfg.longBreakEvery
    return { phase: long ? "long" : "short", completedInCycle: done, countedFocus: !!counted }
  }
  if (phase === "long") return { phase: "focus", completedInCycle: 0, countedFocus: false }
  return { phase: "focus", completedInCycle: done, countedFocus: false }
}

function pad2(n) {
  return n < 10 ? "0" + n : String(n)
}

// Milliseconds -> "MM:SS" (or "H:MM:SS" past an hour). Rounds up so the
// display never shows 00:00 while time is still left.
function formatClock(ms) {
  var total = Math.max(0, Math.ceil(Number(ms) / 1000))
  if (!isFinite(total)) total = 0
  var h = Math.floor(total / 3600)
  var m = Math.floor((total % 3600) / 60)
  var s = total % 60
  return h > 0 ? h + ":" + pad2(m) + ":" + pad2(s) : pad2(m) + ":" + pad2(s)
}

function dayKey(date) {
  var d = date || new Date()
  return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate())
}

// Sanitize a user-entered task label: single line, trimmed, bounded length.
function sanitizeTask(raw) {
  if (typeof raw !== "string") return ""
  var clean = raw.replace(/[\r\n\t\x00-\x1f\x7f]+/g, " ").replace(/\s+/g, " ").trim()
  if (clean.length > MAX_TASK_LEN) clean = clean.substring(0, MAX_TASK_LEN).trim()
  return clean
}

// Neutralize HTML/QML rich-text markup before passing dynamic text to shared
// sinks whose Text format the plugin cannot control (e.g. desktop notifications).
function neutralizeMarkup(raw) {
  return sanitizeTask(raw).replace(/[&<>]/g, function(ch) {
    if (ch === "&") return "&amp;"
    if (ch === "<") return "&lt;"
    return "&gt;"
  })
}

function isDayKey(key) {
  return typeof key === "string" && /^\d{4}-\d{2}-\d{2}$/.test(key)
}

function parseDayKey(key) {
  if (!isDayKey(key)) return null
  var parts = key.split("-")
  return new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
}

function pruneHistory(history, todayDate) {
  var out = {}
  if (!history || typeof history !== "object" || Array.isArray(history)) return out
  var ref = todayDate || new Date()
  var cutoff = new Date(ref.getFullYear(), ref.getMonth(), ref.getDate() - (MAX_HISTORY_DAYS - 1))
  var keys = Object.keys(history)
  for (var i = 0; i < keys.length; i++) {
    var k = keys[i]
    if (!isDayKey(k)) continue
    var d = parseDayKey(k)
    if (!d || d < cutoff) continue
    var entry = history[k]
    if (!entry || typeof entry !== "object") continue
    var sessions = clampInt(entry.sessions, 0, 200, 0)
    var minutes = clampInt(entry.minutes, 0, 1440, 0)
    if (sessions > 0 || minutes > 0) out[k] = { sessions: sessions, minutes: minutes }
  }
  return out
}

function recordHistory(history, day, minutes, todayDate) {
  var next = pruneHistory(history, todayDate)
  if (!isDayKey(day)) return next
  var prev = next[day] || { sessions: 0, minutes: 0 }
  next[day] = {
    sessions: clampInt(prev.sessions + 1, 0, 200, prev.sessions),
    minutes: clampInt(prev.minutes + clampInt(minutes, 1, 180, 25), 0, 1440, prev.minutes)
  }
  return next
}

function last7Days(history, todayDate) {
  var ref = todayDate || new Date()
  var h = history && typeof history === "object" ? history : {}
  var out = []
  for (var offset = MAX_HISTORY_DAYS - 1; offset >= 0; offset--) {
    var d = new Date(ref.getFullYear(), ref.getMonth(), ref.getDate() - offset)
    var k = dayKey(d)
    var entry = h[k]
    out.push({
      day: k,
      weekday: d.getDay(),
      sessions: entry ? clampInt(entry.sessions, 0, 200, 0) : 0,
      minutes: entry ? clampInt(entry.minutes, 0, 1440, 0) : 0,
      isToday: offset === 0
    })
  }
  return out
}

function todayMinutes(history, day) {
  if (!history || typeof history !== "object" || !history[day]) return 0
  return clampInt(history[day].minutes, 0, 1440, 0)
}

function weekMinutes(history, todayDate) {
  var days = last7Days(history, todayDate)
  var sum = 0
  for (var i = 0; i < days.length; i++) sum += days[i].minutes
  return sum
}

// Parse and validate the persisted state file. Anything malformed or out of
// range is dropped, so a corrupted file can never wedge the timer.
function parseState(text, todayDate) {
  if (typeof text !== "string" || text.length === 0 || text.length > 8192) return null
  var raw
  try { raw = JSON.parse(text) } catch (e) { return null }
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null
  if (!isPhase(raw.phase)) return null

  var maxMs = 180 * 60 * 1000
  var endsAt = Number(raw.endsAt)
  var remainingMs = Number(raw.remainingMs)
  var day = isDayKey(raw.day) ? raw.day : ""

  return {
    phase: raw.phase,
    running: raw.running === true && isFinite(endsAt) && endsAt > 0,
    endsAt: isFinite(endsAt) && endsAt > 0 ? endsAt : 0,
    remainingMs: isFinite(remainingMs) ? Math.max(0, Math.min(maxMs, remainingMs)) : -1,
    pristine: raw.pristine !== false,
    completedInCycle: clampInt(raw.completedInCycle, 0, 12, 0),
    completedToday: clampInt(raw.completedToday, 0, 999, 0),
    day: day,
    task: sanitizeTask(raw.task),
    history: pruneHistory(raw.history, todayDate)
  }
}

function serializeState(s) {
  return JSON.stringify({
    phase: s.phase,
    running: !!s.running,
    endsAt: s.running ? Math.round(s.endsAt) : 0,
    remainingMs: Math.round(s.remainingMs),
    pristine: !!s.pristine,
    completedInCycle: s.completedInCycle | 0,
    completedToday: s.completedToday | 0,
    day: s.day,
    task: sanitizeTask(s.task),
    history: pruneHistory(s.history)
  }) + "\n"
}

function phaseGlyph(phase) {
  if (phase === "short") return "󰅶"   // nf-md-coffee (U+F0176)
  if (phase === "long") return "󰒲"    // nf-md-sleep (U+F04B2)
  return "󰔛"                          // nf-md-timer (U+F051B)
}

// Node export for tests; ignored by QML.
if (typeof module !== "undefined") {
  module.exports = {
    DEFAULTS: DEFAULTS, PRESETS: PRESETS, STATIONS: STATIONS,
    config: config, durationMs: durationMs, advance: advance,
    formatClock: formatClock, dayKey: dayKey, parseState: parseState,
    serializeState: serializeState, phaseGlyph: phaseGlyph, isPhase: isPhase,
    stationById: stationById, isStation: isStation, nextStationId: nextStationId,
    pickRandomStationId: pickRandomStationId, matchingPreset: matchingPreset,
    presetPatch: presetPatch, sanitizeTask: sanitizeTask,
    neutralizeMarkup: neutralizeMarkup, recordHistory: recordHistory,
    last7Days: last7Days, todayMinutes: todayMinutes, weekMinutes: weekMinutes
  }
}
