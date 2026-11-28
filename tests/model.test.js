// Run with: node tests/model.test.js
const fs = require("fs")
const path = require("path")
const vm = require("vm")
const assert = require("assert")

// Model.js is a QML JS library; drop the pragma line and load it as CommonJS.
const src = fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8").replace(/^\.pragma library\s*/, "")
const mod = { exports: {} }
vm.runInNewContext(src, { module: mod, Math, Number, JSON, String, Array, Date, Object, isFinite })
const M = mod.exports
// Objects from the vm realm have a foreign prototype; normalize before deep-compare.
const plain = (o) => JSON.parse(JSON.stringify(o))

const cfg = M.config({})
assert.deepStrictEqual(plain(cfg), {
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
})

// Settings are clamped and type-checked.
const c2 = M.config({
  focusMinutes: "abc",
  shortBreakMinutes: 0,
  longBreakMinutes: 9999,
  longBreakEvery: 2.6,
  autoStart: "yes",
  sound: false,
  musicEnabled: false,
  musicStation: "https://evil.invalid",
  musicVolume: 250,
  musicShuffle: true
})
assert.strictEqual(c2.focusMinutes, 25)
assert.strictEqual(c2.shortBreakMinutes, 1)
assert.strictEqual(c2.longBreakMinutes, 120)
assert.strictEqual(c2.longBreakEvery, 3)
assert.strictEqual(c2.autoStart, false)
assert.strictEqual(c2.sound, false)
assert.strictEqual(c2.musicEnabled, false)
assert.strictEqual(c2.musicStation, "lofi")
assert.strictEqual(c2.musicVolume, 100)
assert.strictEqual(c2.musicShuffle, true)

// Presets.
assert.strictEqual(M.matchingPreset(cfg), "classic")
assert.strictEqual(M.matchingPreset(M.config(M.presetPatch("deep"))), "deep")
assert.strictEqual(M.matchingPreset(M.config(M.presetPatch("sprint"))), "sprint")
assert.strictEqual(M.matchingPreset(M.config({ focusMinutes: 33 })), "")
assert.strictEqual(M.presetPatch("unknown"), null)

// Stations: all curated HTTPS, navigation & shuffle.
assert.ok(M.STATIONS.length >= 6)
for (const st of M.STATIONS) {
  assert.ok(st.url.startsWith("https://"), "station must be HTTPS: " + st.id)
}
assert.strictEqual(M.stationById("game").id, "game")
assert.strictEqual(M.stationById("bogus").id, "lofi")
assert.strictEqual(M.nextStationId("lofi", 1), "groove")
assert.strictEqual(M.nextStationId("lofi", -1), M.STATIONS[M.STATIONS.length - 1].id)
assert.notStrictEqual(M.pickRandomStationId("lofi", () => 0), "lofi")
assert.notStrictEqual(M.pickRandomStationId("jazz", () => 0.99), "jazz")

assert.strictEqual(M.durationMs("focus", cfg), 25 * 60000)
assert.strictEqual(M.durationMs("short", cfg), 5 * 60000)
assert.strictEqual(M.durationMs("long", cfg), 15 * 60000)

// Cycle: focus -> short x3, 4th focus -> long, long -> focus with reset.
let s = { phase: "focus", done: 0 }
const seq = []
for (let i = 0; i < 8; i++) {
  const n = M.advance(s.phase, s.done, cfg, true)
  seq.push(n.phase)
  s = { phase: n.phase, done: n.completedInCycle }
}
assert.deepStrictEqual(seq, ["short", "focus", "short", "focus", "short", "focus", "long", "focus"])
assert.strictEqual(s.done, 0)

// Skipped focus doesn't count and never triggers a long break.
const sk = M.advance("focus", 3, cfg, false)
assert.deepStrictEqual(plain(sk), { phase: "short", completedInCycle: 3, countedFocus: false })

assert.strictEqual(M.formatClock(25 * 60000), "25:00")
assert.strictEqual(M.formatClock(59001), "01:00")
assert.strictEqual(M.formatClock(1), "00:01")
assert.strictEqual(M.formatClock(0), "00:00")
assert.strictEqual(M.formatClock(-5), "00:00")
assert.strictEqual(M.formatClock(NaN), "00:00")
assert.strictEqual(M.formatClock(3600000 + 61000), "1:01:01")

// Task sanitization & markup neutralization regression tests.
assert.strictEqual(M.sanitizeTask("  Ship\nfeature\tnow  "), "Ship feature now")
assert.strictEqual(M.sanitizeTask("a".repeat(100)).length, 60)
assert.strictEqual(
  M.neutralizeMarkup('<img src="https://example.invalid/tracker"> & <b>hi</b>'),
  '&lt;img src="https://example.invalid/tracker"&gt; &amp; &lt;b&gt;hi&lt;/b&gt;'
)

// 7-day history tracking & pruning.
const refDate = new Date(2026, 10, 27) // 2026-11-27
let hist = {
  "2026-11-10": { sessions: 5, minutes: 125 }, // older than 7 days -> pruned
  "2026-11-26": { sessions: 2, minutes: 50 }
}
hist = M.recordHistory(hist, "2026-11-27", 25, refDate)
hist = M.recordHistory(hist, "2026-11-27", 50, refDate)
assert.strictEqual(hist["2026-11-10"], undefined)
assert.deepStrictEqual(plain(hist["2026-11-27"]), { sessions: 2, minutes: 75 })
assert.strictEqual(M.todayMinutes(hist, "2026-11-27"), 75)
assert.strictEqual(M.weekMinutes(hist, refDate), 125)
const days = M.last7Days(hist, refDate)
assert.strictEqual(days.length, 7)
assert.strictEqual(days[6].day, "2026-11-27")
assert.strictEqual(days[6].isToday, true)
assert.strictEqual(days[6].minutes, 75)

// State round-trip (including task & history).
const st = {
  phase: "short", running: true, endsAt: 1700000000000, remainingMs: 1234,
  pristine: false, completedInCycle: 2, completedToday: 5, day: "2026-11-27",
  task: "Refactor API", history: hist
}
const back = M.parseState(M.serializeState(st), refDate)
assert.strictEqual(back.phase, "short")
assert.strictEqual(back.running, true)
assert.strictEqual(back.endsAt, 1700000000000)
assert.strictEqual(back.completedToday, 5)
assert.strictEqual(back.task, "Refactor API")
assert.strictEqual(back.history["2026-11-27"].minutes, 75)

// Hostile / malformed state is rejected or sanitized.
assert.strictEqual(M.parseState(""), null)
assert.strictEqual(M.parseState("not json"), null)
assert.strictEqual(M.parseState("[]"), null)
assert.strictEqual(M.parseState(JSON.stringify({ phase: "<img src=x>" })), null)
assert.strictEqual(M.parseState("x".repeat(9000)), null)
const evil = M.parseState(JSON.stringify({
  phase: "focus", running: true, endsAt: "nope", remainingMs: 1e12,
  completedInCycle: -4, completedToday: 1e9, day: "<b>bad</b>",
  task: "  <b>test</b>\nline2  ",
  history: { "bad-key": { sessions: 1, minutes: 25 }, "2026-11-27": { sessions: 9999, minutes: 99999 } }
}), refDate)
assert.strictEqual(evil.running, false)
assert.strictEqual(evil.remainingMs, 180 * 60000)
assert.strictEqual(evil.completedInCycle, 0)
assert.strictEqual(evil.completedToday, 999)
assert.strictEqual(evil.day, "")
assert.strictEqual(evil.task, "<b>test</b> line2")
assert.strictEqual(evil.history["bad-key"], undefined)
assert.deepStrictEqual(plain(evil.history["2026-11-27"]), { sessions: 200, minutes: 1440 })

assert.strictEqual(M.phaseGlyph("focus").codePointAt(0), 0xF051B)
assert.strictEqual(M.phaseGlyph("short").codePointAt(0), 0xF0176)
assert.strictEqual(M.phaseGlyph("long").codePointAt(0), 0xF04B2)

console.log("model tests: ok")
