import QtQuick
import Quickshell.Io
import Quickshell.Networking
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "debuggingmadejoyful.netlimit"

  readonly property string helper: "/usr/local/bin/omarchy-netlimit"
  readonly property bool inBytes: String(setting("unit", "Mbit/s")) === "MB/s"
  readonly property int kbitPerUnit: inBytes ? 8000 : 1000
  readonly property var downPresets: inBytes
    ? [2000, 4000, 8000, 16000, 40000, 80000, 200000]
    : [1000, 2000, 5000, 10000, 25000, 50000, 100000]
  readonly property var upPresets: inBytes
    ? [800, 2000, 4000, 8000, 16000, 40000]
    : [500, 1000, 2000, 5000, 10000, 20000]
  readonly property int minKbit: 256
  readonly property int maxKbit: 10000000
  readonly property int fallbackDown: 10000
  readonly property int fallbackUp: 2000

  property bool helperFound: false
  property bool limited: false
  property bool failed: false
  property bool blocked: false
  property bool helperOutdated: false
  readonly property int expectedHelperVersion: 3
  readonly property int foreignQdiscExitCode: 3
  property bool selectionLoaded: false
  property string limitedIface: ""
  property string routeIface: ""
  property int activeDown: 0
  property int activeUp: 0
  property int chosenDown: fallbackDown
  property int chosenUp: fallbackUp
  property bool refreshPending: false
  property var queuedCommand: null

  readonly property bool stale: limited && routeIface !== "" && limitedIface !== routeIface
  readonly property bool busy: applyProc.running

  property bool popupOpen: false
  readonly property bool opened: popupOpen
  function open() { popupOpen = true }
  function close() { popupOpen = false }
  function toggle() { popupOpen = !popupOpen }
  onPopupOpenChanged: {
    if (popupOpen) refresh()
    else forgetSamples()
  }

  readonly property string sampleIface: routeIface !== "" ? routeIface : limitedIface
  onSampleIfaceChanged: forgetSamples()
  property bool liveKnown: false
  property real liveDown: 0
  property real liveUp: 0
  property real previousRx: 0
  property real previousTx: 0
  property real previousSampleTime: 0

  function forgetSamples() {
    liveKnown = false
    previousSampleTime = 0
  }

  function readSample(raw) {
    var lines = String(raw || "").trim().split("\n")
    if (lines.length < 2) return
    var rx = Number(lines[0])
    var tx = Number(lines[1])
    if (!isFinite(rx) || !isFinite(tx)) return
    var now = Date.now()
    var elapsed = (now - previousSampleTime) / 1000
    if (previousSampleTime > 0 && elapsed > 0.2 && rx >= previousRx && tx >= previousTx) {
      liveDown = (rx - previousRx) / elapsed
      liveUp = (tx - previousTx) / elapsed
      liveKnown = true
    }
    previousRx = rx
    previousTx = tx
    previousSampleTime = now
  }

  function liveText(bytesPerSecond) {
    if (!liveKnown) return "--"
    var kbit = bytesPerSecond * 8 / 1000
    if (kbit < kbitPerUnit)
      return strings.t(inBytes ? "rate.kbyte" : "rate.kbit").arg(Commons.I18n.formatNumber(Math.round(inBytes ? kbit / 8 : kbit), 0))
    return strings.t(inBytes ? "rate.mbyte" : "rate.mbit").arg(Commons.I18n.formatNumber(kbit / kbitPerUnit, 1))
  }

  readonly property bool online: Networking.connectivity === NetworkConnectivity.Full
  onOnlineChanged: refresh()
  Component.onCompleted: refresh()

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function refresh() {
    if (statusProc.running) refreshPending = true
    else statusProc.running = true
  }

  function readStatus(raw) {
    var parsed
    try {
      parsed = JSON.parse(raw || "")
    } catch (e) {
      helperFound = false
      limited = false
      return
    }
    helperFound = true
    helperOutdated = parsed.version !== expectedHelperVersion
    limited = parsed.limited === true
    limitedIface = cleanIface(parsed.iface)
    routeIface = cleanIface(parsed.defaultIface)
    activeDown = cleanRate(parsed.down)
    activeUp = cleanRate(parsed.up)
    if (limited) {
      chosenDown = activeDown
      chosenUp = activeUp
      selectionLoaded = true
    } else if (!selectionLoaded) {
      var lastDown = cleanRate(parsed.lastDown)
      var lastUp = cleanRate(parsed.lastUp)
      if (lastDown > 0 || lastUp > 0) {
        chosenDown = lastDown
        chosenUp = lastUp
      }
      selectionLoaded = true
    }
  }

  function cleanIface(value) {
    var name = String(value === undefined || value === null ? "" : value)
    return /^[a-zA-Z0-9_.-]{1,15}$/.test(name) ? name : ""
  }

  function cleanRate(value) {
    var rate = Math.floor(Number(value))
    return rate > 0 && rate <= 10000000 ? rate : 0
  }

  function send(args) {
    failed = false
    blocked = false
    if (applyProc.running) {
      queuedCommand = args
      return
    }
    applyProc.command = ["sudo", "-n", helper].concat(args)
    applyProc.running = true
  }

  function applyChosen() {
    if (chosenDown === 0 && chosenUp === 0) {
      chosenDown = fallbackDown
      chosenUp = fallbackUp
    }
    send(["set", String(chosenDown), String(chosenUp)])
  }

  function turnOff() { send(["off"]) }

  function flip() {
    downCustom.commit()
    upCustom.commit()
    if (limited) turnOff()
    else applyChosen()
  }

  function choose(direction, rate) {
    if (direction === "down") chosenDown = rate
    else chosenUp = rate
    if (!limited) return
    if (chosenDown === 0 && chosenUp === 0) turnOff()
    else send(["set", String(chosenDown), String(chosenUp)])
  }

  function rateText(kbit) {
    if (kbit <= 0) return strings.t("rate.none")
    if (kbit < kbitPerUnit)
      return strings.t(inBytes ? "rate.kbyte" : "rate.kbit").arg(Commons.I18n.formatNumber(inBytes ? kbit / 8 : kbit, 0))
    return strings.t(inBytes ? "rate.mbyte" : "rate.mbit").arg(chipLabel(kbit))
  }

  function chipLabel(kbit) {
    var amount = kbit / kbitPerUnit
    var decimals = 0
    while (decimals < 2 && Math.abs(amount * Math.pow(10, decimals) - Math.round(amount * Math.pow(10, decimals))) > 0.0001) decimals++
    return Commons.I18n.formatNumber(amount, decimals)
  }

  function chips(presets) {
    var options = [{ value: "0", label: strings.t("unlimited") }]
    for (var i = 0; i < presets.length; i++)
      options.push({ value: String(presets[i]), label: chipLabel(presets[i]) })
    return options
  }

  function customText(presets, current) {
    return current === 0 || presets.indexOf(current) >= 0 ? "" : chipLabel(current)
  }

  function chooseTyped(direction, typed) {
    var amount = Number(String(typed).trim().replace(",", "."))
    if (!isFinite(amount) || amount <= 0) return
    var kbit = Math.round(amount * kbitPerUnit)
    choose(direction, Math.max(minKbit, Math.min(maxKbit, kbit)))
  }

  readonly property string unitLabel: inBytes ? "MB/s" : "Mbit/s"
  readonly property string statusLine: !helperFound ? strings.t("status.missing")
    : helperOutdated ? strings.t("status.outdated")
    : blocked ? strings.t("status.blocked")
    : failed ? strings.t("status.failed")
    : stale ? strings.t("status.stale").arg(limitedIface).arg(routeIface)
    : limited ? strings.t("status.on").arg(limitedIface)
    : strings.t("status.off")

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: statusProc
    command: [root.helper, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.readStatus(text)
    }
    onExited: {
      if (root.refreshPending) {
        root.refreshPending = false
        Qt.callLater(root.refresh)
      }
    }
  }

  Process {
    id: sampleProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.readSample(text)
    }
  }

  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: root.popupOpen && root.sampleIface !== ""
    onTriggered: {
      if (sampleProc.running) return
      var stats = "/sys/class/net/" + root.sampleIface + "/statistics/"
      sampleProc.command = ["cat", stats + "rx_bytes", stats + "tx_bytes"]
      sampleProc.running = true
    }
  }

  Process {
    id: applyProc
    onExited: function(exitCode) {
      if (exitCode === root.foreignQdiscExitCode) root.blocked = true
      else if (exitCode !== 0) root.failed = true
      if (root.queuedCommand) {
        var next = root.queuedCommand
        root.queuedCommand = null
        root.send(next)
        return
      }
      root.broadcast("refresh")
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.limited ? "\u{F0F86}" : "\u{F04C5}"
    slotSize: Style.bar.statusSlot
    active: root.limited
    useActiveColor: true
    opacity: root.limited ? 1.0 : 0.55
    tooltipText: root.limited
      ? strings.t("tooltip.on").arg(root.rateText(root.activeDown)).arg(root.rateText(root.activeUp))
      : strings.t("tooltip.off")
    Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.flip()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: popup
    anchorItem: button
    bar: root.bar
    owner: root
    open: root.popupOpen
    focusTarget: column
    contentWidth: popup.fittedContentWidth(Math.max(Style.space(320), downRow.implicitWidth, upRow.implicitWidth)
      + popup.padding * 2 + Border.left(popup.borderSpec) + Border.right(popup.borderSpec))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)
      focus: true
      Keys.onEscapePressed: root.close()

      Item {
        width: parent.width
        height: Math.max(title.implicitHeight, power.implicitHeight)

        Text {
          id: title
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("title")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        ToggleSwitch {
          id: power
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          checked: root.limited
          busy: root.busy || !root.helperFound
          foreground: Commons.Color.popups.text
          onToggled: root.flip()
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: root.statusLine
        color: Commons.Color.popups.text
        opacity: root.failed || root.blocked || root.helperOutdated || root.stale || !root.helperFound ? 1.0 : 0.6
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.WordWrap
      }

      Row {
        width: parent.width

        Text {
          width: parent.width / 2
          textFormat: Text.PlainText
          text: "\u{F0045} " + root.liveText(root.liveDown)
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
        }

        Text {
          width: parent.width / 2
          textFormat: Text.PlainText
          text: "\u{F005D} " + root.liveText(root.liveUp)
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
        }
      }

      PanelSeparator { width: parent.width }

      Text {
        textFormat: Text.PlainText
        text: strings.t("download").arg(root.unitLabel)
        color: Commons.Color.popups.text
        opacity: 0.6
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      Row {
        id: downRow
        spacing: Style.spacing.md

        ButtonGroup {
          id: downChips
          options: root.chips(root.downPresets)
          value: String(root.chosenDown)
          foreground: Commons.Color.popups.text
          background: Commons.Color.popups.background
          focusable: false
          onChanged: function(picked) { root.choose("down", Number(picked)) }
        }

        TextField {
          id: downCustom
          readonly property string shown: root.customText(root.downPresets, root.chosenDown)
          width: Style.space(76)
          height: downChips.height
          verticalPadding: 0
          verticalAlignment: TextInput.AlignVCenter
          horizontalAlignment: TextInput.AlignHCenter
          placeholderText: strings.t("custom")
          foreground: Commons.Color.popups.text
          inputMethodHints: Qt.ImhFormattedNumbersOnly
          validator: RegularExpressionValidator { regularExpression: /^[0-9]{0,5}([.,][0-9]{0,3})?$/ }
          onShownChanged: if (!activeFocus) text = shown
          onActiveFocusChanged: if (!activeFocus) text = shown
          Component.onCompleted: text = shown
          function commit() {
            downSettle.stop()
            if (text.trim() !== "" && text !== shown) root.chooseTyped("down", text)
          }
          onTextEdited: downSettle.restart()
          onAccepted: {
            commit()
            column.forceActiveFocus()
          }

          Timer {
            id: downSettle
            interval: 800
            onTriggered: downCustom.commit()
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        text: strings.t("upload").arg(root.unitLabel)
        color: Commons.Color.popups.text
        opacity: 0.6
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      Row {
        id: upRow
        spacing: Style.spacing.md

        ButtonGroup {
          id: upChips
          options: root.chips(root.upPresets)
          value: String(root.chosenUp)
          foreground: Commons.Color.popups.text
          background: Commons.Color.popups.background
          focusable: false
          onChanged: function(picked) { root.choose("up", Number(picked)) }
        }

        TextField {
          id: upCustom
          readonly property string shown: root.customText(root.upPresets, root.chosenUp)
          width: Style.space(76)
          height: upChips.height
          verticalPadding: 0
          verticalAlignment: TextInput.AlignVCenter
          horizontalAlignment: TextInput.AlignHCenter
          placeholderText: strings.t("custom")
          foreground: Commons.Color.popups.text
          inputMethodHints: Qt.ImhFormattedNumbersOnly
          validator: RegularExpressionValidator { regularExpression: /^[0-9]{0,5}([.,][0-9]{0,3})?$/ }
          onShownChanged: if (!activeFocus) text = shown
          onActiveFocusChanged: if (!activeFocus) text = shown
          Component.onCompleted: text = shown
          function commit() {
            upSettle.stop()
            if (text.trim() !== "" && text !== shown) root.chooseTyped("up", text)
          }
          onTextEdited: upSettle.restart()
          onAccepted: {
            commit()
            column.forceActiveFocus()
          }

          Timer {
            id: upSettle
            interval: 800
            onTriggered: upCustom.commit()
          }
        }
      }
    }
  }
}
