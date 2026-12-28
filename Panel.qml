import QtQuick
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Overview cards and per-category detail views.
Panel {
  id: root
  moduleName: "fernando.jarvis-monitor"
  ipcTarget: "fernando.jarvis-monitor"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property var collector: null
  readonly property var barIdentity: hostWidget || root

  readonly property var c: collector
  readonly property var nv: c ? c.nvidia : null

  // Everything that reports its own power draw, as rows for the detail view.
  readonly property var powerSources: {
    if (!c) return []
    var rows = []
    if (nv) rows.push({ label: nv.name, watts: nv.watts })
    if (!isNaN(c.cpuWatts)) {
      var rest = c.cpuWatts - (c.coreWatts || 0) - (c.igpuWatts || 0)
      if (!isNaN(c.coreWatts)) rows.push({ label: "CPU cores", watts: c.coreWatts })
      if (!isNaN(c.igpuWatts)) rows.push({ label: "Integrated graphics", watts: c.igpuWatts })
      rows.push({ label: isNaN(c.coreWatts) ? "CPU" : "Rest of the CPU chip", watts: Math.max(0, rest) })
    }
    return rows
  }

  readonly property color fg: bar ? bar.foreground : Color.foreground
  readonly property color dim: Qt.darker(fg, 1.4)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property var categories: [
    { id: "cpu", title: "CPU" },
    { id: "memory", title: "Memory" },
    { id: "thermal", title: "Temperature" },
    { id: "gpu", title: "GPU" },
    { id: "network", title: "Network" },
    { id: "diskio", title: "Disk I/O" },
    { id: "storage", title: "Storage" },
    { id: "power", title: c && c.hasBattery ? "Battery" : "Power" },
    { id: "processes", title: "Processes" }
  ]
  readonly property int columns: 3

  property string view: "overview"
  property int sel: 0

  readonly property bool inDetail: view !== "overview"
  readonly property string viewTitle: {
    for (var i = 0; i < categories.length; i++) if (categories[i].id === view) return categories[i].title
    return ""
  }

  function open() { root.controller.show() }
  function close() {
    root.controller.hide()
    root.view = "overview"
  }
  function toggle() { root.opened ? root.close() : root.open() }

  function openCategory(index) {
    if (index < 0 || index >= categories.length) return
    root.sel = index
    root.view = categories[index].id
    detailScroll.contentY = 0
  }

  function back() {
    root.view = "overview"
  }

  function move(dx, dy) {
    if (root.inDetail) {
      if (dx < 0) root.back()
      if (dy !== 0) {
        var max = Math.max(0, detailScroll.contentHeight - detailScroll.height)
        detailScroll.contentY = Math.max(0, Math.min(max, detailScroll.contentY + dy * 80))
      }
      return
    }
    var col = Math.max(0, Math.min(columns - 1, sel % columns + dx))
    var row = Math.max(0, Math.min(Math.ceil(categories.length / columns) - 1, Math.floor(sel / columns) + dy))
    root.sel = Math.min(categories.length - 1, row * columns + col)
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: true
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(800))
    contentHeight: panel.fittedContentHeight(Style.space(560))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) { root.move(dx, dy) }
      onActivateRequested: { if (!root.inDetail) root.openCategory(root.sel) }
      onCloseRequested: { if (root.inDetail) root.back(); else root.close() }
      onTabRequested: function(direction) { if (root.bar) root.bar.switchPanelFrom(root.barIdentity, direction) }
      onTextKey: function(t) {
        if (t === "b" || t === "B") root.back()
        else if (t >= "1" && t <= "9") root.openCategory(Number(t) - 1)
      }

      Column {
        anchors.fill: parent
        visible: !root.inDetail
        spacing: Style.space(10)

        Grid {
          id: cardGrid
          width: parent.width
          columns: root.columns
          columnSpacing: Style.space(10)
          rowSpacing: Style.space(10)

          readonly property int rowCount: Math.ceil(root.categories.length / columns)
          readonly property real cardWidth: (width - columnSpacing * (columns - 1)) / columns
          readonly property real cardHeight: (parent.height - hint.implicitHeight - parent.spacing
            - rowSpacing * (rowCount - 1)) / rowCount

          Card {
            index: 0
            title: "CPU"
            value: c ? Model.formatPercent(c.cpu) : "--"
            sub: c ? c.coreCount + " threads  ·  load " + c.load.split("  ")[0] : ""
            history: c ? c.cpuHistory : []
          }

          Card {
            index: 1
            title: "Memory"
            value: c ? Model.formatPercent(c.memPercent) : "--"
            sub: c ? Model.formatBytes(c.memUsed) + " of " + Model.formatBytes(c.memTotal) : ""
            history: c ? c.memHistory : []
          }

          Card {
            index: 2
            title: "Temperature"
            value: c ? Model.formatTemp(c.temp) + "C" : "--"
            sub: "CPU package"
            history: c ? c.tempHistory : []
          }

          Card {
            index: 3
            title: "GPU"
            value: root.nv ? Model.formatPercent(root.nv.busy) : c && c.hasGpu ? Model.formatPercent(c.gpuBusy) : "n/a"
            sub: root.nv ? Model.formatTemp(root.nv.temp) + "C  ·  " + Model.formatBytes(root.nv.memUsed) + " of " + Model.formatBytes(root.nv.memTotal)
              : c && c.hasGpu ? Math.round(c.gpuFreq) + " / " + Math.round(c.gpuMaxFreq) + " MHz" : "No GPU stats"
            history: !c ? [] : root.nv ? c.nvBusyHistory : c.gpuHistory
          }

          Card {
            index: 4
            title: "Network"
            value: c ? "↓ " + Model.formatRate(c.netRx) : "--"
            sub: c ? "↑ " + Model.formatRate(c.netTx) : ""
            history: c ? c.netRxHistory : []
            autoScale: true
            graphMax: 100 * 1024
          }

          Card {
            index: 5
            title: "Disk I/O"
            value: c ? "R " + Model.formatRate(c.diskRead) : "--"
            sub: c ? "W " + Model.formatRate(c.diskWrite) : ""
            history: c ? c.diskReadHistory : []
            autoScale: true
            graphMax: 1024 * 1024
          }

          Card {
            index: 6
            title: "Storage"
            value: c && c.disks.length > 0 ? Model.formatPercent(c.disks[0].used / c.disks[0].size * 100) : "--"
            sub: c && c.disks.length > 0 ? Model.formatBytes(c.disks[0].avail) + " free on " + c.disks[0].mount : ""
            fraction: c && c.disks.length > 0 ? c.disks[0].used / c.disks[0].size : -1
          }

          Card {
            index: 7
            title: c && c.hasBattery ? "Battery" : "Power"
            value: !c ? "--" : c.hasBattery ? Model.formatPercent(c.batPercent) : c.hasPower ? Model.formatWatts(c.totalWatts) : "n/a"
            sub: !c ? "" : c.hasBattery ? c.batStatus + "  ·  " + c.batWatts.toFixed(1) + " W"
              : c.hasPower ? "CPU " + Model.formatWatts(c.cpuWatts) + "  ·  GPU " + Model.formatWatts(c.gpuWatts) : "No power sensors"
            fraction: c && c.hasBattery ? c.batPercent / 100 : -1
            history: c ? c.powerHistory : []
            autoScale: true
            graphMax: 100
          }

          Card {
            index: 8
            title: "Processes"
            value: c && c.topCpu.length > 0 ? c.topCpu[0].name : "--"
            sub: c && c.topCpu.length > 0 ? c.topCpu[0].cpu.toFixed(1) + "% CPU" : "Sampling…"
          }
        }

        Text {
          id: hint
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: "← ↑ ↓ →  navigate   ·   Enter / click  open   ·   1-9  jump   ·   Esc  close"
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }
      }

      Column {
        anchors.fill: parent
        visible: root.inDetail
        spacing: Style.space(8)

        Item {
          id: detailHeader
          width: parent.width
          height: backText.implicitHeight + Style.space(4)

          Text {
            id: backText
            text: "←  " + root.viewTitle
            textFormat: Text.PlainText
            color: backMouse.containsMouse ? Style.hoverStateColor(root.fg, Color.accent) : root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.display
            font.bold: true

            MouseArea {
              id: backMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.back()
            }
          }

          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: "Esc / ←  back   ·   ↑ ↓  scroll"
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }
        }

        PanelSeparator { foreground: root.fg }

        Flickable {
          id: detailScroll
          width: parent.width
          height: parent.height - detailHeader.height - parent.spacing * 2 - 1
          contentWidth: width
          contentHeight: detailColumn.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height

          Column {
            id: detailColumn
            width: detailScroll.width
            spacing: Style.space(12)

            Column {
              width: parent.width
              visible: root.view === "cpu"
              spacing: Style.space(12)

              MetricSection {
                title: "Total"
                value: c ? Model.formatPercent(c.cpu) : "--"
                detail: c ? "Load average  " + c.load : ""
                history: c ? c.cpuHistory : []
              }

              SectionTitle { text: "CORES" }

              Grid {
                id: coreGrid
                width: parent.width
                columns: 3
                columnSpacing: Style.space(14)
                rowSpacing: Style.space(10)

                Repeater {
                  model: c ? c.coreUsage : []

                  UsageBar {
                    required property int index
                    required property real modelData
                    width: (coreGrid.width - coreGrid.columnSpacing * (coreGrid.columns - 1)) / coreGrid.columns
                    label: "CPU " + index
                    fraction: modelData / 100
                    valueText: Model.formatPercent(modelData)
                  }
                }
              }
            }

            Column {
              width: parent.width
              visible: root.view === "memory"
              spacing: Style.space(12)

              MetricSection {
                title: "RAM"
                value: c ? Model.formatBytes(c.memUsed) + " / " + Model.formatBytes(c.memTotal) : "--"
                detail: c ? Model.formatBytes(c.memAvailable) + " available"
                  + (c.memPressure ? "  ·  waiting for memory " + c.memPressure.avg10.toFixed(1) + "% of the last 10 s" : "") : ""
                history: c ? c.memHistory : []
              }

              SectionTitle {
                visible: !!c && c.memSticks.length > 0
                text: "STICKS"
              }

              Grid {
                id: stickGrid
                visible: !!c && c.memSticks.length > 0
                width: parent.width
                columns: 2
                columnSpacing: Style.space(14)
                rowSpacing: Style.space(10)

                Repeater {
                  model: c ? c.memSticks : []

                  Column {
                    id: stick
                    required property var modelData
                    width: (stickGrid.width - stickGrid.columnSpacing) / 2
                    spacing: Style.space(2)

                    Repeater {
                      model: [
                        { text: stick.modelData.slot, color: root.dim },
                        { text: Model.formatBytes(stick.modelData.size) + " " + stick.modelData.type + "  ·  "
                          + stick.modelData.speed + " MT/s  ·  up to " + stick.modelData.peakGBs.toFixed(1) + " GB/s", color: root.fg },
                        { text: stick.modelData.maker + "  " + stick.modelData.part, color: root.dim }
                      ]

                      Text {
                        required property var modelData
                        width: stick.width
                        text: modelData.text
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: modelData.color
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.body
                      }
                    }
                  }
                }
              }

              SectionTitle { text: "WHAT IS USING IT" }

              Repeater {
                model: c ? c.memParts : []

                UsageBar {
                  required property var modelData
                  width: detailColumn.width
                  label: modelData.label
                  fraction: c && c.memTotal > 0 ? modelData.bytes / c.memTotal : 0
                  warn: false
                  valueText: Model.formatBytes(modelData.bytes) + "  ·  " + Model.formatPercent(fraction * 100)
                }
              }

              ProcessList {
                width: parent.width
                title: "TOP APPS"
                rows: c ? c.topMem.slice(0, 5) : []
                byMemory: true
              }

              SectionTitle { text: "SWAP" }
              UsageBar {
                width: parent.width
                label: "Swap"
                fraction: c && c.swapTotal > 0 ? c.swapUsed / c.swapTotal : 0
                valueText: c ? Model.formatBytes(c.swapUsed) + " / " + Model.formatBytes(c.swapTotal) : ""
              }

              SectionTitle { text: "ZRAM" }
              Text {
                text: c ? Model.formatBytes(c.zramOriginal) + " stored  ·  "
                  + Model.formatBytes(c.zramCompressed) + " compressed"
                  + (c.zramCompressed > 0 ? "  (" + (c.zramOriginal / c.zramCompressed).toFixed(1) + "x)" : "") : ""
                textFormat: Text.PlainText
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }
            }

            Column {
              width: parent.width
              visible: root.view === "thermal"
              spacing: Style.space(12)

              MetricSection {
                title: "CPU package"
                value: c ? Model.formatTemp(c.temp) + "C" : "--"
                history: c ? c.tempHistory : []
              }
            }

            Column {
              width: parent.width
              visible: root.view === "gpu"
              spacing: Style.space(12)

              MetricSection {
                visible: root.nv !== null
                title: root.nv ? root.nv.name : ""
                value: root.nv ? Model.formatPercent(root.nv.busy) : ""
                detail: root.nv ? Model.formatTemp(root.nv.temp) + "C  ·  " + Model.formatWatts(root.nv.watts)
                  + " of " + Model.formatWatts(root.nv.limit) : ""
                history: c ? c.nvBusyHistory : []
              }

              UsageBar {
                visible: root.nv !== null
                width: parent.width
                label: "Video memory"
                fraction: root.nv && root.nv.memTotal > 0 ? root.nv.memUsed / root.nv.memTotal : 0
                valueText: root.nv ? Model.formatBytes(root.nv.memUsed) + " / " + Model.formatBytes(root.nv.memTotal) : ""
              }

              MetricSection {
                visible: root.nv !== null
                title: "Clock"
                value: root.nv ? Math.round(root.nv.freq) + " MHz" : ""
                detail: root.nv ? "Max " + Math.round(root.nv.maxFreq) + " MHz" : ""
                history: c ? c.nvFreqHistory : []
                graphMax: root.nv && root.nv.maxFreq > 0 ? root.nv.maxFreq : 3000
              }

              MetricSection {
                visible: !!c && (c.hasGpu || !root.nv)
                title: root.nv ? "Integrated graphics" : "Busy"
                value: c && c.hasGpu ? Model.formatPercent(c.gpuBusy) : "n/a"
                detail: "Estimated from the time the GPU is not in RC6 power-down (no privileges needed)."
                history: c ? c.gpuHistory : []
              }

              MetricSection {
                visible: !!c && (c.hasGpu || !root.nv)
                title: root.nv ? "Integrated graphics frequency" : "Frequency"
                value: c && c.hasGpu ? Math.round(c.gpuFreq) + " MHz" : "n/a"
                detail: c && c.hasGpu ? "Max " + Math.round(c.gpuMaxFreq) + " MHz" : ""
                history: c ? c.gpuFreqHistory : []
                graphMax: c && c.gpuMaxFreq > 0 ? c.gpuMaxFreq : 1200
              }
            }

            Column {
              width: parent.width
              visible: root.view === "network"
              spacing: Style.space(12)

              Row {
                width: parent.width
                spacing: Style.space(14)

                Repeater {
                  model: [
                    { title: "Down", rate: c ? c.netRx : 0, hist: c ? c.netRxHistory : [] },
                    { title: "Up", rate: c ? c.netTx : 0, hist: c ? c.netTxHistory : [] }
                  ]

                  MetricSection {
                    required property var modelData
                    width: (parent.width - Style.space(14)) / 2
                    title: modelData.title
                    value: Model.formatRate(modelData.rate)
                    history: modelData.hist
                    autoScale: true
                    graphMax: 100 * 1024
                  }
                }
              }

              SectionTitle { text: "INTERFACES" }

              Repeater {
                model: c ? c.netIfaces : []

                Text {
                  required property var modelData
                  text: modelData.name + "     ↓ " + Model.formatRate(modelData.rx) + "     ↑ " + Model.formatRate(modelData.tx)
                  textFormat: Text.PlainText
                  color: root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                }
              }
            }

            Column {
              width: parent.width
              visible: root.view === "diskio"
              spacing: Style.space(12)

              Row {
                width: parent.width
                spacing: Style.space(14)

                Repeater {
                  model: [
                    { title: "Read", rate: c ? c.diskRead : 0, hist: c ? c.diskReadHistory : [] },
                    { title: "Write", rate: c ? c.diskWrite : 0, hist: c ? c.diskWriteHistory : [] }
                  ]

                  MetricSection {
                    required property var modelData
                    width: (parent.width - Style.space(14)) / 2
                    title: modelData.title
                    value: Model.formatRate(modelData.rate)
                    history: modelData.hist
                    autoScale: true
                    graphMax: 1024 * 1024
                  }
                }
              }

              SectionTitle { text: "DEVICES" }

              Repeater {
                model: c ? c.diskIo : []

                UsageBar {
                  required property var modelData
                  width: detailColumn.width
                  label: modelData.name
                  fraction: modelData.busy / 100
                  valueText: "R " + Model.formatRate(modelData.read) + "  ·  W " + Model.formatRate(modelData.write)
                    + "  ·  busy " + Model.formatPercent(modelData.busy)
                }
              }
            }

            Column {
              width: parent.width
              visible: root.view === "storage"
              spacing: Style.space(12)

              Repeater {
                model: c ? c.disks : []

                UsageBar {
                  required property var modelData
                  width: detailColumn.width
                  label: modelData.mount + "   (" + modelData.source + ")"
                  fraction: modelData.size > 0 ? modelData.used / modelData.size : 0
                  valueText: Model.formatBytes(modelData.used) + " used  ·  "
                    + Model.formatBytes(modelData.avail) + " free  ·  "
                    + Model.formatBytes(modelData.size)
                }
              }
            }

            Column {
              width: parent.width
              visible: root.view === "power"
              spacing: Style.space(12)

              UsageBar {
                visible: !!c && c.hasBattery
                width: parent.width
                label: c ? c.batStatus : ""
                fraction: c ? c.batPercent / 100 : 0
                valueText: c ? Model.formatPercent(c.batPercent) : ""
              }

              MetricSection {
                visible: !!c && c.hasBattery
                title: "Battery power"
                value: c ? c.batWatts.toFixed(1) + " W" : "--"
                history: c ? c.batHistory : []
                autoScale: true
                graphMax: 20
              }

              MetricSection {
                visible: !!c && c.hasPower
                title: "Total measured"
                value: c && c.hasPower ? Model.formatWatts(c.totalWatts) : "n/a"
                detail: "CPU and graphics card only. Motherboard, memory, drives, fans and monitors have no sensor."
                history: c ? c.powerHistory : []
                autoScale: true
                graphMax: 100
              }

              SectionTitle {
                visible: root.powerSources.length > 0
                text: "BY SOURCE"
              }

              Repeater {
                model: root.powerSources

                UsageBar {
                  required property var modelData
                  width: detailColumn.width
                  label: modelData.label
                  fraction: c && c.totalWatts > 0 && !isNaN(modelData.watts) ? modelData.watts / c.totalWatts : 0
                  warn: false
                  valueText: Model.formatWatts(modelData.watts) + "  ·  " + Model.formatPercent(fraction * 100)
                }
              }

              Row {
                visible: !!c && c.hasPower
                width: parent.width
                spacing: Style.space(14)

                Repeater {
                  model: [
                    { title: "CPU", watts: c ? c.cpuWatts : NaN, hist: c ? c.cpuWattsHistory : [] },
                    { title: "GPU", watts: c ? c.gpuWatts : NaN, hist: c ? c.gpuWattsHistory : [] }
                  ]

                  MetricSection {
                    required property var modelData
                    width: (parent.width - Style.space(14)) / 2
                    title: modelData.title
                    value: Model.formatWatts(modelData.watts)
                    history: modelData.hist
                    autoScale: true
                    graphMax: 100
                  }
                }
              }

              Text {
                visible: !!c && c.raplBlocked
                width: parent.width
                wrapMode: Text.WordWrap
                text: "CPU power is readable only by root on this system. The README explains how to allow it."
                textFormat: Text.PlainText
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }
            }

            Row {
              width: parent.width
              visible: root.view === "processes"
              spacing: Style.space(14)

              ProcessList {
                width: (parent.width - Style.space(14)) / 2
                title: "TOP CPU  (100% = one core)"
                rows: c ? c.topCpu : []
                byMemory: false
              }

              ProcessList {
                width: (parent.width - Style.space(14)) / 2
                title: "TOP MEMORY"
                rows: c ? c.topMem : []
                byMemory: true
              }
            }
          }
        }
      }
    }
  }

  component Card: Rectangle {
    id: card
    required property int index
    property string title: ""
    property string value: ""
    property string sub: ""
    property var history: []
    property real graphMax: 100
    property bool autoScale: false
    property real fraction: -1

    readonly property bool selected: root.sel === index

    width: cardGrid.cardWidth
    height: cardGrid.cardHeight
    color: selected ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08) : "transparent"
    border.width: 1
    border.color: selected ? Color.accent : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.18)

    Column {
      id: cardColumn
      anchors.fill: parent
      anchors.margins: Style.space(10)
      spacing: Style.space(2)

      Text {
        text: (card.index + 1) + "  " + card.title.toUpperCase()
        textFormat: Text.PlainText
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
      }

      Text {
        width: parent.width
        text: card.value
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.display
        font.bold: true
      }

      Text {
        width: parent.width
        text: card.sub
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Sparkline {
        visible: card.fraction < 0 && card.history.length > 1
        width: parent.width
        height: Math.max(Style.space(20), cardColumn.height - y)
        values: card.history
        maxValue: card.graphMax
        autoScale: card.autoScale
        lineColor: Color.accent
      }

      Rectangle {
        visible: card.fraction >= 0
        width: parent.width
        height: Style.space(8)
        color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.12)

        Rectangle {
          width: parent.width * Math.max(0, Math.min(1, card.fraction))
          height: parent.height
          color: card.fraction > 0.9 ? Color.urgent : Color.accent
        }
      }
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.sel = card.index
      onClicked: root.openCategory(card.index)
    }
  }

  component SectionTitle: PanelSectionHeader {
    foreground: root.fg
    fontFamily: root.fontFamily
    fontSize: Style.font.body
  }

  component MetricSection: Column {
    property string title: ""
    property string value: ""
    property string detail: ""
    property var history: []
    property real graphMax: 100
    property bool autoScale: false

    width: parent ? parent.width : 0
    spacing: Style.space(4)

    SectionTitle { text: title.toUpperCase() }

    Text {
      text: value
      textFormat: Text.PlainText
      color: root.fg
      font.family: root.fontFamily
      font.pixelSize: Style.font.display
      font.bold: true
    }

    Text {
      visible: detail !== ""
      width: parent.width
      wrapMode: Text.WordWrap
      text: detail
      textFormat: Text.PlainText
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
    }

    Sparkline {
      width: parent.width
      height: Style.space(48)
      values: history
      maxValue: graphMax
      autoScale: parent.autoScale
      lineColor: Color.accent
    }
  }

  component UsageBar: Column {
    property string label: ""
    property string valueText: ""
    property real fraction: 0
    property bool warn: true

    spacing: Style.space(3)

    Item {
      width: parent.width
      height: labelText.implicitHeight

      Text {
        id: labelText
        text: label
        textFormat: Text.PlainText
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }

      Text {
        anchors.right: parent.right
        text: valueText
        textFormat: Text.PlainText
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }
    }

    Rectangle {
      width: parent.width
      height: Style.space(8)
      color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.12)

      Rectangle {
        width: parent.width * Math.max(0, Math.min(1, fraction))
        height: parent.height
        color: warn && fraction > 0.9 ? Color.urgent : Color.accent
      }
    }
  }

  component ProcessList: Column {
    property string title: ""
    property var rows: []
    property bool byMemory: false

    spacing: Style.space(6)

    SectionTitle { text: title }

    Text {
      visible: rows.length === 0
      text: "Sampling…"
      textFormat: Text.PlainText
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
    }

    Repeater {
      model: rows

      Item {
        required property var modelData
        width: parent.width
        height: nameText.implicitHeight

        Text {
          id: nameText
          width: parent.width - valueText.implicitWidth - Style.space(8)
          text: modelData.name
          textFormat: Text.PlainText
          elide: Text.ElideRight
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }

        Text {
          id: valueText
          anchors.right: parent.right
          text: byMemory ? Model.formatBytes(modelData.memKb * 1024) : modelData.cpu.toFixed(1) + "%"
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }
      }
    }
  }
}
