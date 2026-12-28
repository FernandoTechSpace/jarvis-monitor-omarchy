import QtQuick
import Quickshell.Io
import "Model.js" as Model

// Reads /proc and /sys on one timer and keeps a short history.
Item {
  id: root
  visible: false

  property bool running: true
  property int interval: 2000
  property int historyLength: 60

  property real cpu: 0
  property real memUsed: 0
  property real memTotal: 0
  property real memAvailable: 0
  property var memParts: []
  property var memSticks: []
  property var memPressure: null
  property real swapUsed: 0
  property real swapTotal: 0
  property real zramOriginal: 0
  property real zramCompressed: 0
  property real temp: 0
  property var coreUsage: []
  property var disks: []

  property var netIfaces: []
  property real netRx: 0
  property real netTx: 0
  property var netRxHistory: []
  property var netTxHistory: []

  property var diskIo: []
  property real diskRead: 0
  property real diskWrite: 0
  property var diskReadHistory: []
  property var diskWriteHistory: []

  property string gpuPath: ""
  property bool hasGpu: false
  property real gpuBusy: 0
  property real gpuFreq: 0
  property real gpuMaxFreq: 0
  property var gpuHistory: []
  property var gpuFreqHistory: []

  // NVIDIA card, read from nvidia-smi. It is the main GPU when present.
  property bool hasNvidia: false
  property var nvidia: null
  property var nvBusyHistory: []
  property var nvFreqHistory: []
  property real _nvStartedAt: 0

  // Power by source, in watts. NaN means it can't be read.
  property var raplPaths: ({})
  property bool raplBlocked: false
  property real cpuWatts: NaN
  property real coreWatts: NaN
  property real igpuWatts: NaN
  readonly property real gpuWatts: nvidia ? nvidia.watts : NaN
  readonly property bool hasPower: !isNaN(cpuWatts) || !isNaN(gpuWatts)
  readonly property real totalWatts: (isNaN(cpuWatts) ? 0 : cpuWatts) + (isNaN(gpuWatts) ? 0 : gpuWatts)
  property var powerHistory: []
  property var cpuWattsHistory: []
  property var gpuWattsHistory: []
  property var _prevEnergy: null

  property string load: ""
  property int coreCount: coreUsage.length

  property bool processesActive: false
  property var topCpu: []
  property var topMem: []

  property var batHistory: []

  property string batPath: ""
  property var batFiles: []
  property bool hasBattery: false
  property real batPercent: 0
  property string batStatus: ""
  property real batWatts: 0

  property var cpuHistory: []
  property var memHistory: []
  property var tempHistory: []

  readonly property real memPercent: memTotal > 0 ? memUsed / memTotal * 100 : 0

  property var _prevCpu: null
  property var _prevCores: null
  property var _prevNet: null
  property var _prevDisk: null
  property real _prevAt: 0
  property real _prevRc6: -1
  property string tempPath: ""

  function readText(view) {
    try { view.reload(); return String(view.text()).trim() } catch (e) { return "" }
  }
  function readNumber(view) {
    var t = readText(view)
    return t === "" ? NaN : Number(t)
  }

  // Keeps one nvidia-smi streaming. On a laptop only while the panel is open,
  // because polling would stop the card from powering down.
  function updateNvidia(now) {
    var want = root.hasNvidia && (root.batPath === "" || root.processesActive)
    if (!want) {
      if (nvProc.running) nvProc.running = false
      root.nvidia = null
    } else if (!nvProc.running && now - root._nvStartedAt > 10000) {
      root._nvStartedAt = now
      nvProc.running = true
    }
    var g = root.nvidia
    if (!g) return
    root.nvBusyHistory = Model.push(root.nvBusyHistory, g.busy || 0, root.historyLength)
    root.nvFreqHistory = Model.push(root.nvFreqHistory, g.freq || 0, root.historyLength)
  }

  function updatePower() {
    if (root.raplPaths["package-0"]) {
      var cur = { at: Date.now(), pkg: readNumber(raplPkg), core: readNumber(raplCore), uncore: readNumber(raplUncore) }
      var p = root._prevEnergy
      if (p) {
        var dt = cur.at - p.at
        root.cpuWatts = Model.energyWatts(p.pkg, cur.pkg, readNumber(raplPkgMax), dt)
        root.coreWatts = Model.energyWatts(p.core, cur.core, readNumber(raplCoreMax), dt)
        root.igpuWatts = Model.energyWatts(p.uncore, cur.uncore, readNumber(raplUncoreMax), dt)
      }
      root._prevEnergy = cur
    }
    if (!root.hasPower) return
    root.powerHistory = Model.push(root.powerHistory, root.totalWatts, root.historyLength)
    root.cpuWattsHistory = Model.push(root.cpuWattsHistory, root.cpuWatts || 0, root.historyLength)
    root.gpuWattsHistory = Model.push(root.gpuWattsHistory, root.gpuWatts || 0, root.historyLength)
  }

  function tick() {
    statFile.reload()
    var cur = Model.parseCpu(statFile.text())
    root.cpu = Model.cpuPercent(root._prevCpu, cur)
    root._prevCpu = cur

    var cores = Model.parseCpuCores(statFile.text())
    root.coreUsage = Model.coresPercent(root._prevCores, cores)
    root._prevCores = cores

    memFile.reload()
    var mem = Model.parseMeminfo(memFile.text())
    root.memTotal = mem.MemTotal || 0
    root.memAvailable = mem.MemAvailable || 0
    root.memUsed = root.memTotal - root.memAvailable
    root.memParts = Model.memoryParts(mem)
    root.memPressure = Model.parsePressure(readText(pressureFile))
    root.swapTotal = mem.SwapTotal || 0
    root.swapUsed = root.swapTotal - (mem.SwapFree || 0)

    zramFile.reload()
    var z = Model.parseZram(zramFile.text())
    root.zramOriginal = z ? z.original : 0
    root.zramCompressed = z ? z.compressed : 0

    if (root.tempPath !== "") {
      tempFile.reload()
      var raw = parseInt(tempFile.text())
      root.temp = isNaN(raw) ? 0 : raw / 1000
    }

    var now = Date.now()
    var dt = now - root._prevAt

    netFile.reload()
    var net = Model.parseNet(netFile.text())
    root.netIfaces = Model.rates(root._prevNet, net, dt, ["rx", "tx"])
    root.netRx = Model.sum(root.netIfaces, "rx")
    root.netTx = Model.sum(root.netIfaces, "tx")
    root._prevNet = net

    diskFile.reload()
    var dsk = Model.parseDiskstats(diskFile.text())
    var rows = Model.rates(root._prevDisk, dsk, dt, ["read", "write", "ioMs"])
    for (var i = 0; i < rows.length; i++) rows[i].busy = Math.min(100, rows[i].ioMs / 10)
    root.diskIo = rows
    root.diskRead = Model.sum(rows, "read")
    root.diskWrite = Model.sum(rows, "write")
    root._prevDisk = dsk

    root._prevAt = now

    if (root.gpuPath !== "") {
      var rc6 = readNumber(gpuRc6)
      var act = readNumber(gpuAct)
      root.hasGpu = !isNaN(rc6) || !isNaN(act)
      root.gpuBusy = isNaN(rc6) ? 0 : Model.gpuBusyPercent(root._prevRc6, rc6, dt)
      root._prevRc6 = isNaN(rc6) ? -1 : rc6
      root.gpuFreq = isNaN(act) ? 0 : act
      root.gpuMaxFreq = readNumber(gpuMax) || 0
      root.gpuHistory = Model.push(root.gpuHistory, root.gpuBusy, root.historyLength)
      root.gpuFreqHistory = Model.push(root.gpuFreqHistory, root.gpuFreq, root.historyLength)
    }

    updateNvidia(now)
    updatePower()

    root.load = Model.parseLoad(readText(loadFile))

    if (root.batPath !== "") {
      var bat = Model.parseUevent(readText(batUevent))
      var cap = Number(bat.POWER_SUPPLY_CAPACITY)
      root.hasBattery = bat.POWER_SUPPLY_PRESENT === "1" && !isNaN(cap)
      root.batPercent = root.hasBattery ? cap : 0
      root.batStatus = bat.POWER_SUPPLY_STATUS || ""
      if (root.hasBattery && root.batStatus !== "Full") {
        root.batWatts = Model.batteryWatts(readNumber(batPower), readNumber(batCurrent), Number(bat.POWER_SUPPLY_VOLTAGE_NOW))
      } else {
        root.batWatts = 0
      }
    }

    root.batHistory = Model.push(root.batHistory, root.batWatts, root.historyLength)
    root.netRxHistory = Model.push(root.netRxHistory, root.netRx, root.historyLength)
    root.netTxHistory = Model.push(root.netTxHistory, root.netTx, root.historyLength)
    root.diskReadHistory = Model.push(root.diskReadHistory, root.diskRead, root.historyLength)
    root.diskWriteHistory = Model.push(root.diskWriteHistory, root.diskWrite, root.historyLength)
    root.cpuHistory = Model.push(root.cpuHistory, root.cpu, root.historyLength)
    root.memHistory = Model.push(root.memHistory, root.memPercent, root.historyLength)
    root.tempHistory = Model.push(root.tempHistory, root.temp, root.historyLength)
  }

  FileView { id: statFile; path: "/proc/stat"; blockLoading: true }
  FileView { id: memFile; path: "/proc/meminfo"; blockLoading: true }
  FileView { id: pressureFile; path: "/proc/pressure/memory"; blockLoading: true }
  FileView { id: zramFile; path: "/sys/block/zram0/mm_stat"; blockLoading: true }
  FileView { id: netFile; path: "/proc/net/dev"; blockLoading: true }
  FileView { id: diskFile; path: "/proc/diskstats"; blockLoading: true }
  FileView { id: batUevent; path: root.batPath !== "" ? root.batPath + "/uevent" : ""; blockLoading: true }
  FileView { id: batPower; path: root.batPath !== "" && root.batFiles.indexOf("power_now") >= 0 ? root.batPath + "/power_now" : ""; blockLoading: true }
  FileView { id: batCurrent; path: root.batPath !== "" && root.batFiles.indexOf("current_now") >= 0 ? root.batPath + "/current_now" : ""; blockLoading: true }
  FileView { id: loadFile; path: "/proc/loadavg"; blockLoading: true }
  FileView { id: gpuRc6; path: root.gpuPath !== "" ? root.gpuPath + "/gt/gt0/rc6_residency_ms" : ""; blockLoading: true }
  FileView { id: gpuAct; path: root.gpuPath !== "" ? root.gpuPath + "/gt_act_freq_mhz" : ""; blockLoading: true }
  FileView { id: gpuMax; path: root.gpuPath !== "" ? root.gpuPath + "/gt_max_freq_mhz" : ""; blockLoading: true }
  FileView { id: tempFile; path: root.tempPath; blockLoading: true }

  FileView { id: raplPkg; path: root.raplPaths["package-0"] ? root.raplPaths["package-0"] + "/energy_uj" : ""; blockLoading: true }
  FileView { id: raplPkgMax; path: root.raplPaths["package-0"] ? root.raplPaths["package-0"] + "/max_energy_range_uj" : ""; blockLoading: true }
  FileView { id: raplCore; path: root.raplPaths["core"] ? root.raplPaths["core"] + "/energy_uj" : ""; blockLoading: true }
  FileView { id: raplCoreMax; path: root.raplPaths["core"] ? root.raplPaths["core"] + "/max_energy_range_uj" : ""; blockLoading: true }
  FileView { id: raplUncore; path: root.raplPaths["uncore"] ? root.raplPaths["uncore"] + "/energy_uj" : ""; blockLoading: true }
  FileView { id: raplUncoreMax; path: root.raplPaths["uncore"] ? root.raplPaths["uncore"] + "/max_energy_range_uj" : ""; blockLoading: true }

  Process {
    id: findSticks
    command: ["udevadm", "info", "/sys/devices/virtual/dmi/id"]
    stdout: StdioCollector {
      onStreamFinished: root.memSticks = Model.parseMemorySticks(text)
    }
  }

  // Finds the CPU energy counters. The kernel makes them root-only by default.
  Process {
    id: findRapl
    command: ["sh", "-c",
      "for d in /sys/class/powercap/intel-rapl:*; do [ -e $d/energy_uj ] || continue; " +
      "if [ -r $d/energy_uj ]; then echo \"$(cat $d/name) $d\"; else echo blocked; fi; done"]
    stdout: StdioCollector {
      onStreamFinished: {
        var found = {}
        var blocked = false
        text.trim().split("\n").forEach(function(line) {
          var f = line.split(" ")
          if (f[0] === "blocked") blocked = true
          else if (f.length === 2 && !found[f[0]]) found[f[0]] = f[1]
        })
        root.raplPaths = found
        root.raplBlocked = blocked && !found["package-0"]
      }
    }
  }

  Process {
    id: nvProc
    command: ["nvidia-smi", "-i", "0",
      "--query-gpu=name,utilization.gpu,clocks.gr,clocks.max.gr,memory.used,memory.total,temperature.gpu,power.draw,power.limit",
      "--format=csv,noheader,nounits", "-lms", String(root.interval)]
    stdout: SplitParser {
      onRead: function(line) {
        var g = Model.parseNvidia(line)
        if (g) root.nvidia = g
      }
    }
    onExited: root.nvidia = null
  }

  Process {
    id: findNvidia
    command: ["sh", "-c", "[ -e /proc/driver/nvidia/version ] && command -v nvidia-smi"]
    stdout: StdioCollector {
      onStreamFinished: root.hasNvidia = text.trim() !== ""
    }
  }

  // Locates the CPU package sensor by name.
  Process {
    id: findTemp
    command: ["sh", "-c",
      "for d in /sys/class/hwmon/hwmon*; do case \"$(cat $d/name 2>/dev/null)\" in coretemp|k10temp|zenpower) echo $d/temp1_input; exit;; esac; done; " +
      "for z in /sys/class/thermal/thermal_zone*; do case \"$(cat $z/type 2>/dev/null)\" in x86_pkg_temp) echo $z/temp; exit;; esac; done"]
    stdout: StdioCollector {
      onStreamFinished: root.tempPath = text.trim()
    }
  }

  // Locates the DRM card that exposes GPU frequency.
  Process {
    id: findGpu
    command: ["sh", "-c", "for c in /sys/class/drm/card[0-9]; do [ -e $c/gt_act_freq_mhz ] && echo $c && break; done"]
    stdout: StdioCollector {
      onStreamFinished: root.gpuPath = text.trim()
    }
  }

  // Only the second top iteration reflects current usage.
  Process {
    id: topProc
    command: ["env", "LC_ALL=C", "top", "-b", "-n", "2", "-d", "1", "-w", "512", "-e", "k", "-o", "%CPU"]
    stdout: StdioCollector {
      onStreamFinished: {
        var all = Model.parseTop(text)
        root.topCpu = Model.topBy(all, "cpu", 10)
        root.topMem = Model.topBy(all, "memKb", 10)
      }
    }
  }

  Timer {
    interval: 3000
    running: root.running && root.processesActive
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!topProc.running) topProc.running = true
  }

  Process {
    id: findBattery
    command: ["sh", "-c",
      "d=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -1); [ -n \"$d\" ] || exit 0; echo $d; " +
      "for f in power_now current_now; do [ -e $d/$f ] && echo $f; done"]
    stdout: StdioCollector {
      onStreamFinished: {
        var lines = text.trim().split("\n")
        root.batFiles = lines.slice(1)
        root.batPath = lines[0] || ""
        findNvidia.running = true
      }
    }
  }

  // df runs on a slower timer than the other metrics.
  Process {
    id: dfProc
    command: ["df", "-B1", "--output=source,target,size,used,avail",
      "-x", "tmpfs", "-x", "devtmpfs", "-x", "efivarfs", "-x", "squashfs", "-x", "overlay"]
    stdout: StdioCollector {
      onStreamFinished: root.disks = Model.parseDf(text)
    }
  }

  Timer {
    interval: 15000
    running: root.running
    repeat: true
    triggeredOnStart: true
    onTriggered: dfProc.running = true
  }

  Timer {
    interval: root.interval
    running: root.running
    repeat: true
    triggeredOnStart: true
    onTriggered: root.tick()
  }

  Component.onCompleted: {
    findTemp.running = true
    findBattery.running = true
    findGpu.running = true
    findRapl.running = true
    findSticks.running = true
  }
}
