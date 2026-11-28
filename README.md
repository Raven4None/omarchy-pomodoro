# Pomodoro (`raven.pomodoro`)

A Pomodoro focus timer for the Omarchy shell bar with built-in chill lo-fi
HTTPS radio, presets, task tagging, and 7-day focus stats.

## Install

```bash
omarchy plugin add https://github.com/Raven4None/omarchy-pomodoro --enable
```

Requires `mpv` and `socat` for the optional Focus Radio (already included on
Omarchy or installable via `omarchy pkg add mpv socat`).

## Features
- **Bar widget:** Shows phase icon (󰔛 focus, 󰅶 short break, 󰒲 long break) and
  live `MM:SS` countdown while active (dimmed when paused).
  - **Left click** open/close panel · **right click** start/pause · **middle
    click** reset phase · **scroll down** skip phase.
- **Chill Focus Radio (`mpv --no-video`):** Plays curated, direct HTTPS streams
  during active focus sessions (pauses on focus pause for instant resume, stops
  automatically on breaks):
  - *Lo-Fi Beats* (FluxFM Chillhop)
  - *Groove Salad* (SomaFM Downtempo)
  - *ChillSynth* (Nightride FM)
  - *Nightwave Plaza* (Vaporwave)
  - *Rainwave Game* (Video Game OST)
  - *Game Covers* (Rainwave VGM Remixes)
  - *Swiss Jazz* (Radio Swiss Jazz)
  - *Drone Zone* (SomaFM Ambient)
  - Includes an in-panel enable toggle, station switcher, **Rotate** (new
    station each focus session), and volume slider via `mpv` IPC.
- **In-panel Presets & Toggles:** Switch between *Classic 25/5*, *Deep 50/10*,
  and *Sprint 15/3*, and toggle **Sound** or **Auto-start** (persisted to
  `~/.config/omarchy/shell.json`).
- **Task Tag & 7-Day History:** Label what you're working on (included in
  completion notifications) and track daily minutes + a 7-day activity chart
  stored in `$XDG_STATE_HOME/raven.pomodoro.json`.
- **Keyboard shortcuts (in panel):** `Space`/`Enter` start/pause/activate ·
  `←`/`→` move · `r` reset · `s` skip · `Shift+R` new cycle · `m` toggle radio ·
  `[` / `]` prev/next station · `Esc` close.

## Settings (`~/.config/omarchy/shell.json`)

```json
{
  "id": "raven.pomodoro",
  "focusMinutes": 25,
  "shortBreakMinutes": 5,
  "longBreakMinutes": 15,
  "longBreakEvery": 4,
  "autoStart": false,
  "sound": true,
  "musicEnabled": true,
  "musicStation": "lofi",
  "musicVolume": 45,
  "musicShuffle": false,
  "showClockInBar": true
}
```

## IPC

```bash
omarchy-shell raven.pomodoro toggle                # open/close panel
omarchy-shell raven.pomodoro.timer toggle          # start/pause
omarchy-shell raven.pomodoro.timer start|pause|reset|resetCycle|skip
omarchy-shell raven.pomodoro.timer setTask "Write docs"
omarchy-shell raven.pomodoro.timer nextStation
omarchy-shell raven.pomodoro.timer status
```

## Development

```bash
node tests/model.test.js
omarchy plugin validate ~/.config/omarchy/plugins/raven.pomodoro
```
