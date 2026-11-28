import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Bar button + popup for the Pomodoro timer. One of these exists per monitor;
// all of them render the shared Service and forward actions to it.
//
//   left click    open/close the panel
//   right click   start / pause
//   middle click  reset the current phase
//   scroll        skip to the next phase (down)
Panel {
  id: root
  moduleName: "raven.pomodoro"
  ipcTarget: "raven.pomodoro"

  property var service: null
  property int cursor: 0               // 0 start/pause, 1 reset, 2 skip
  property bool cursorActive: false

  readonly property bool ready: service !== null
  readonly property bool running: ready && service.running
  readonly property bool active: ready && service.active
  readonly property string phase: ready ? service.phase : "focus"
  readonly property var cfg: ready ? service.config : Model.config(root.settings)
  readonly property var station: ready ? service.activeStation : Model.stationById(cfg.musicStation)
  readonly property string activePreset: Model.matchingPreset(cfg)
  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
  readonly property bool showClock: active && setting("showClockInBar", true) !== false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function resolveService() {
    if (service || !bar || !bar.shell || typeof bar.shell.serviceFor !== "function") return
    var s = bar.shell.serviceFor("raven.pomodoro")
    if (s) service = s
  }

  function pushSettings() {
    if (service) service.settings = root.settings || ({})
  }

  function updateSettings(patch) {
    var next = Object.assign({}, root.settings || {}, patch)
    root.settings = next
    if (service) service.settings = next
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, next)
  }

  function applyPreset(presetId) {
    var patch = Model.presetPatch(presetId)
    if (patch) updateSettings(patch)
  }

  function stepStation(delta) {
    var cur = ready ? service.activeStationId : cfg.musicStation
    var nextId = Model.nextStationId(cur, delta)
    updateSettings({ musicStation: nextId })
    if (service) service.setActiveStation(nextId)
  }

  function phaseName(p) {
    if (p === "short") return strings.t("phase.short")
    if (p === "long") return strings.t("phase.long")
    return strings.t("phase.focus")
  }

  function stateLabel() {
    if (!ready) return ""
    if (service.running) return strings.t("state.running")
    if (!service.pristine) return strings.t("state.paused")
    return strings.t("state.ready")
  }

  function weekdayLetter(weekday) {
    var keys = ["day.sun", "day.mon", "day.tue", "day.wed", "day.thu", "day.fri", "day.sat"]
    return strings.t(keys[weekday] || "day.mon")
  }

  function activate(index) {
    if (!service) return
    if (index === 0) service.toggle()
    else if (index === 1) service.reset()
    else if (index === 2) service.skip()
  }

  onBarChanged: resolveService()
  onServiceChanged: pushSettings()
  onSettingsChanged: pushSettings()
  Component.onCompleted: resolveService()
  onOpenedChanged: if (opened) { cursor = 0; cursorActive = false }

  // The service may register after the widget loads; keep looking until then.
  Timer {
    interval: 500
    repeat: true
    running: !root.ready
    onTriggered: root.resolveService()
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  TextMetrics {
    id: clockMetrics
    font.family: root.fontFamily
    font.pixelSize: Style.bar.iconFont
    text: root.ready && root.service.leftMs >= 3600000 ? "0:00:00" : "00:00"
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Model.phaseGlyph(root.phase)
    labelText: root.showClock && !vertical && root.ready ? root.service.clock : ""
    slotSize: labelText !== "" ? Style.bar.iconSlot + Math.ceil(clockMetrics.advanceWidth) + Style.space(4) : Style.bar.iconSlot
    opacity: root.active && !root.running ? 0.6 : 1
    tooltipText: ""

    onPressed: function(b) {
      if (b === Qt.RightButton) { if (root.service) root.service.toggle() }
      else if (b === Qt.MiddleButton) { if (root.service) root.service.reset() }
      else root.toggle()
    }
    onWheelMoved: function(delta) { if (delta < 0 && root.service) root.service.skip() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(356))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      blocked: taskField.activeFocus
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        var d = dx !== 0 ? dx : dy
        root.cursor = (root.cursor + d + 3) % 3
      }
      onActivateRequested: root.activate(root.cursorActive ? root.cursor : 0)
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "r") root.activate(1)
        else if (t === "s") root.activate(2)
        else if (t === "R" && root.service) root.service.resetCycle()
        else if (t === "m") root.updateSettings({ musicEnabled: !root.cfg.musicEnabled })
        else if (t === "]") root.stepStation(1)
        else if (t === "[") root.stepStation(-1)
      }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(12)

        // ---------- Hero: phase glyph · name/state · clock ----------
        Item {
          width: parent.width
          implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, heroClock.implicitHeight)

          PlainText {
            id: heroIcon
            text: Model.phaseGlyph(root.phase)
            font.pixelSize: Style.font.display
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
          }

          Column {
            id: heroLabels
            anchors.left: heroIcon.right
            anchors.leftMargin: Style.space(14)
            anchors.right: heroClock.left
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            PlainText {
              text: root.phaseName(root.phase)
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
              width: parent.width
            }

            PlainText {
              text: root.stateLabel().toUpperCase()
              color: Qt.darker(root.fg, 1.4)
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
              elide: Text.ElideRight
              width: parent.width
            }
          }

          PlainText {
            id: heroClock
            text: root.ready ? root.service.clock : "--:--"
            font.pixelSize: Style.font.displayLarge
            font.bold: true
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        // ---------- Progress ----------
        Item {
          width: parent.width
          implicitHeight: Style.space(7)

          Rectangle {
            id: track
            anchors.fill: parent
            radius: height / 2
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.12)
          }

          Rectangle {
            anchors.left: track.left
            anchors.verticalCenter: track.verticalCenter
            height: track.height
            radius: track.radius
            color: root.fg
            visible: root.ready && root.service.progress > 0
            width: Math.max(track.height, track.width * (root.ready ? root.service.progress : 0))
            Behavior on width { NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
          }
        }

        // ---------- Cycle dots + today summary ----------
        Item {
          width: parent.width
          implicitHeight: Math.max(dots.implicitHeight, todayLabel.implicitHeight)

          Row {
            id: dots
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            Repeater {
              model: root.cfg.longBreakEvery
              Rectangle {
                required property int index
                readonly property bool filled: root.ready && index < root.service.completedInCycle
                width: Style.space(9)
                height: width
                radius: width / 2
                color: filled ? root.fg : "transparent"
                border.width: Math.max(1, Style.space(1))
                border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, filled ? 1 : 0.4)
                Behavior on color { ColorAnimation { duration: Style.duration(180) } }
              }
            }
          }

          PlainText {
            id: todayLabel
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            readonly property int count: root.ready ? root.service.completedToday : 0
            readonly property int mins: root.ready ? root.service.todayMinutes : 0
            text: strings.tn("today.summary", count)
              .arg(Commons.I18n.formatNumber(count))
              .arg(Commons.I18n.formatNumber(mins))
            opacity: 0.65
            font.pixelSize: Style.font.bodySmall
          }
        }

        // ---------- Task tag ----------
        TextField {
          id: taskField
          width: parent.width
          foreground: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          verticalPadding: Style.space(5)
          maximumLength: 60
          placeholderText: strings.t("task.placeholder")
          text: root.ready ? root.service.task : ""
          onTextEdited: if (root.service) root.service.setTask(text)
          onAccepted: {
            if (root.service) root.service.setTask(text)
            keyCatcher.forceActiveFocus()
          }
          Keys.onEscapePressed: function(event) {
            keyCatcher.forceActiveFocus()
            event.accepted = true
          }
        }

        // ---------- Main Controls ----------
        Row {
          id: controls
          width: parent.width
          spacing: Style.space(6)
          readonly property real cellWidth: (width - spacing * 2) / 3

          Repeater {
            model: [
              { icon: root.running ? "󰏤" : "󰐊", label: root.running ? strings.t("action.pause") : (root.active ? strings.t("action.resume") : strings.t("action.start")) },
              { icon: "󰑐", label: strings.t("action.reset") },
              { icon: "󰒭", label: strings.t("action.skip") }
            ]
            Button {
              required property var modelData
              required property int index
              width: controls.cellWidth
              iconText: modelData.icon
              iconSize: Style.font.title
              text: modelData.label
              fontSize: Style.font.bodySmall
              foreground: root.fg
              fontFamily: root.fontFamily
              bordered: true
              active: index === 0 && root.running
              hasCursor: root.cursorActive && root.cursor === index
              enabled: root.ready
              onClicked: root.activate(index)
              onHovered: function(h) { if (h) { root.cursorActive = true; root.cursor = index } }
            }
          }
        }

        PanelSeparator { foreground: root.fg }

        // ---------- Chill Lo-Fi Radio ----------
        Column {
          width: parent.width
          spacing: Style.space(8)

          Item {
            width: parent.width
            implicitHeight: Math.max(radioHeader.implicitHeight, radioToggle.implicitHeight)

            Row {
              id: radioHeader
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)

              PlainText {
                text: "󰝚"
                font.pixelSize: Style.font.iconSmall
                opacity: root.ready && root.service.musicPlaying ? 1 : 0.65
                anchors.verticalCenter: parent.verticalCenter
              }

              PanelSectionHeader {
                text: strings.t("radio.title")
                foreground: root.fg
                fontFamily: root.fontFamily
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Row {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(8)

              Button {
                iconText: "󰒝"
                iconSize: Style.font.iconSmall
                text: strings.t("radio.rotate")
                fontSize: Style.font.caption
                foreground: root.fg
                fontFamily: root.fontFamily
                horizontalPadding: Style.space(7)
                verticalPadding: Style.space(3)
                bordered: true
                active: root.cfg.musicShuffle
                visible: root.cfg.musicEnabled
                onClicked: root.updateSettings({ musicShuffle: !root.cfg.musicShuffle })
              }

              ToggleSwitch {
                id: radioToggle
                checked: root.cfg.musicEnabled
                foreground: root.fg
                anchors.verticalCenter: parent.verticalCenter
                onToggled: root.updateSettings({ musicEnabled: !root.cfg.musicEnabled })
              }
            }
          }

          // Station picker + volume (shown when radio is enabled)
          Column {
            width: parent.width
            spacing: Style.space(8)
            visible: root.cfg.musicEnabled

            Item {
              width: parent.width
              implicitHeight: Math.max(prevBtn.implicitHeight, stationInfo.implicitHeight)

              PanelActionButton {
                id: prevBtn
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                iconText: Commons.I18n.rightToLeft ? "󰅂" : "󰅁"
                foreground: root.fg
                fontFamily: root.fontFamily
                bordered: true
                onClicked: root.stepStation(-1)
              }

              Column {
                id: stationInfo
                anchors.left: prevBtn.right
                anchors.right: nextBtn.left
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(1)

                PlainText {
                  width: parent.width
                  text: root.station.name
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                  horizontalAlignment: Text.AlignHCenter
                  elide: Text.ElideRight
                }

                PlainText {
                  width: parent.width
                  text: root.station.vibe
                  opacity: 0.6
                  font.pixelSize: Style.font.caption
                  horizontalAlignment: Text.AlignHCenter
                  elide: Text.ElideRight
                }
              }

              PanelActionButton {
                id: nextBtn
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                iconText: Commons.I18n.rightToLeft ? "󰅁" : "󰅂"
                foreground: root.fg
                fontFamily: root.fontFamily
                bordered: true
                onClicked: root.stepStation(1)
              }
            }

            // Volume slider
            Item {
              width: parent.width
              implicitHeight: Math.max(volIcon.implicitHeight, volSlider.implicitHeight, volPct.implicitHeight)

              PlainText {
                id: volIcon
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.cfg.musicVolume === 0 ? "󰖁" : "󰕾"
                font.pixelSize: Style.font.iconSmall
                opacity: 0.7
              }

              PanelSlider {
                id: volSlider
                anchors.left: volIcon.right
                anchors.right: volPct.left
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                bar: root.bar
                minimum: 0
                maximum: 100
                step: 5
                integer: true
                value: root.cfg.musicVolume
                onMoved: function(v) {
                  var n = Math.round(v)
                  if (root.service) root.service.sendMpv(["set_property", "volume", n])
                }
                onReleased: function(v) {
                  root.updateSettings({ musicVolume: Math.round(v) })
                }
              }

              PlainText {
                id: volPct
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(32)
                horizontalAlignment: Text.AlignRight
                text: Commons.I18n.formatNumber(Math.round(volSlider.liveValue)) + "%"
                font.pixelSize: Style.font.caption
                opacity: 0.65
              }
            }
          }
        }

        PanelSeparator { foreground: root.fg }

        // ---------- Presets & Toggles ----------
        Column {
          width: parent.width
          spacing: Style.space(8)

          PanelSectionHeader {
            text: strings.t("presets.title")
            foreground: root.fg
            fontFamily: root.fontFamily
          }

          Row {
            id: presetRow
            width: parent.width
            spacing: Style.space(6)
            readonly property real cellWidth: (width - spacing * 2) / 3

            Repeater {
              model: [
                { id: "classic", label: strings.t("preset.classic") },
                { id: "deep", label: strings.t("preset.deep") },
                { id: "sprint", label: strings.t("preset.sprint") }
              ]
              Button {
                required property var modelData
                width: presetRow.cellWidth
                text: modelData.label
                fontSize: Style.font.caption
                foreground: root.fg
                fontFamily: root.fontFamily
                horizontalPadding: Style.space(6)
                verticalPadding: Style.space(5)
                bordered: true
                active: root.activePreset === modelData.id
                onClicked: root.applyPreset(modelData.id)
              }
            }
          }

          Row {
            id: optionRow
            width: parent.width
            spacing: Style.space(6)
            readonly property real cellWidth: (width - spacing) / 2

            Button {
              width: optionRow.cellWidth
              iconText: root.cfg.sound ? "󰕾" : "󰖁"
              iconSize: Style.font.iconSmall
              text: strings.t("option.sound")
              fontSize: Style.font.caption
              foreground: root.fg
              fontFamily: root.fontFamily
              verticalPadding: Style.space(5)
              bordered: true
              active: root.cfg.sound
              onClicked: root.updateSettings({ sound: !root.cfg.sound })
            }

            Button {
              width: optionRow.cellWidth
              iconText: "󰑖"
              iconSize: Style.font.iconSmall
              text: strings.t("option.autoStart")
              fontSize: Style.font.caption
              foreground: root.fg
              fontFamily: root.fontFamily
              verticalPadding: Style.space(5)
              bordered: true
              active: root.cfg.autoStart
              onClicked: root.updateSettings({ autoStart: !root.cfg.autoStart })
            }
          }
        }

        PanelSeparator { foreground: root.fg }

        // ---------- 7-Day Focus History ----------
        Column {
          width: parent.width
          spacing: Style.space(6)

          Item {
            width: parent.width
            implicitHeight: Math.max(weekHeader.implicitHeight, weekTotal.implicitHeight)

            PanelSectionHeader {
              id: weekHeader
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              text: strings.t("history.title")
              foreground: root.fg
              fontFamily: root.fontFamily
            }

            PlainText {
              id: weekTotal
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              readonly property int mins: root.ready ? root.service.weekMinutes : 0
              text: strings.tn("history.weekTotal", mins).arg(Commons.I18n.formatNumber(mins))
              opacity: 0.6
              font.pixelSize: Style.font.caption
            }
          }

          Row {
            id: chartRow
            width: parent.width
            spacing: Style.space(6)
            readonly property var days: root.ready ? root.service.weekDays : Model.last7Days({})
            readonly property int maxMinutes: {
              var m = 25
              for (var i = 0; i < days.length; i++) if (days[i].minutes > m) m = days[i].minutes
              return m
            }
            readonly property real colWidth: (width - spacing * 6) / 7

            Repeater {
              model: chartRow.days
              Column {
                required property var modelData
                width: chartRow.colWidth
                spacing: Style.space(3)

                Item {
                  width: parent.width
                  height: Style.space(34)

                  Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: parent.height
                    radius: Style.space(3)
                    color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08)
                  }

                  Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    radius: Style.space(3)
                    height: modelData.minutes > 0
                      ? Math.max(Style.space(4), parent.height * (modelData.minutes / chartRow.maxMinutes))
                      : 0
                    color: root.fg
                    opacity: modelData.isToday ? 0.95 : 0.45
                    Behavior on height { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
                  }
                }

                PlainText {
                  width: parent.width
                  text: root.weekdayLetter(modelData.weekday)
                  horizontalAlignment: Text.AlignHCenter
                  font.pixelSize: Style.font.caption
                  font.bold: modelData.isToday
                  opacity: modelData.isToday ? 0.95 : 0.5
                }
              }
            }
          }
        }
      }
    }
  }

  // Every label in this plugin is plain text: no rich-text interpretation.
  component PlainText: Text {
    textFormat: Text.PlainText
    color: root.fg
    font.family: root.fontFamily
  }
}
