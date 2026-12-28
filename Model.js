.pragma library

// Pure parsing and formatting helpers for the collector.
function parseCpu(text) {
  var line = String(text).split("\n", 1)[0].trim().split(/\s+/).slice(1).map(Number)
  if (line.length < 4) return null
  var idle = line[3] + (line[4] || 0)
  var total = 0
  for (var i = 0; i < Math.min(line.length, 8); i++) total += line[i]
  return { idle: idle, total: total }
}

function cpuPercent(prev, cur) {
  if (!prev || !cur) return 0
  var dt = cur.total - prev.total
  if (dt <= 0) return 0
  return Math.max(0, Math.min(100, (1 - (cur.idle - prev.idle) / dt) * 100))
}

function parseMeminfo(text) {
  var out = {}
  var lines = String(text).split("\n")
  for (var i = 0; i < lines.length; i++) {
    var m = lines[i].match(/^(\w+):\s+(\d+)/)
    if (m) out[m[1]] = Number(m[2]) * 1024
  }
  return out
}

// Installed memory sticks, from the MEMORY_DEVICE_n_* properties udev reads
// out of the firmware tables. Empty slots have no size and are left out.
function parseMemorySticks(text) {
  var slots = {}
  String(text).split("\n").forEach(function(line) {
    var m = line.match(/^E: MEMORY_DEVICE_(\d+)_(\w+)=(.*)$/)
    if (!m) return
    if (!slots[m[1]]) slots[m[1]] = {}
    slots[m[1]][m[2]] = m[3].trim()
  })
  return Object.keys(slots).map(Number).sort(function(a, b) { return a - b }).map(function(i) {
    var d = slots[i]
    var speed = Number(d.CONFIGURED_SPEED_MTS || d.SPEED_MTS) || 0
    return {
      slot: d.LOCATOR || "Slot " + i,
      size: Number(d.SIZE) || 0,
      type: d.TYPE || "",
      speed: speed,
      // MT/s times the bus width in bytes gives the peak in MB/s.
      peakGBs: speed * (Number(d.DATA_WIDTH) || 64) / 8 / 1000,
      maker: d.MANUFACTURER || "",
      part: d.PART_NUMBER || ""
    }
  }).filter(function(s) { return s.size > 0 })
}

// What memory holds, in bytes. The parts add up to MemTotal.
function memoryParts(mem) {
  var total = mem.MemTotal || 0
  var apps = mem.AnonPages || 0
  var shared = mem.Shmem || 0
  var free = mem.MemFree || 0
  var cache = Math.max(0, (mem.Cached || 0) + (mem.Buffers || 0) + (mem.SReclaimable || 0) - shared)
  return [
    { label: "Apps", bytes: apps },
    { label: "Shared memory", bytes: shared },
    { label: "File cache (freed when needed)", bytes: cache },
    { label: "Kernel and drivers", bytes: Math.max(0, total - apps - shared - cache - free) },
    { label: "Free", bytes: free }
  ]
}

// Share of the last 10 and 60 seconds that something waited for memory.
function parsePressure(text) {
  var m = String(text).match(/some avg10=([\d.]+) avg60=([\d.]+)/)
  return m ? { avg10: Number(m[1]), avg60: Number(m[2]) } : null
}

function parseZram(text) {
  var f = String(text).trim().split(/\s+/).map(Number)
  if (f.length < 3 || isNaN(f[0])) return null
  return { original: f[0], compressed: f[1], used: f[2] }
}

function push(list, value, max) {
  var next = list.concat([value])
  return next.length > max ? next.slice(next.length - max) : next
}

function formatBytes(bytes) {
  var units = ["B", "KiB", "MiB", "GiB", "TiB"]
  var v = Number(bytes)
  var i = 0
  while (v >= 1024 && i < units.length - 1) { v /= 1024; i++ }
  return v.toFixed(i >= 3 ? 1 : 0) + " " + units[i]
}

function formatPercent(value) {
  return Math.round(value) + "%"
}

function formatTemp(celsius) {
  return celsius > 0 ? Math.round(celsius) + "°" : "--"
}

function parseCpuCores(text) {
  var out = []
  var lines = String(text).split("\n")
  for (var i = 0; i < lines.length; i++) {
    if (!/^cpu\d+\s/.test(lines[i])) continue
    var f = lines[i].trim().split(/\s+/).slice(1).map(Number)
    var total = 0
    for (var j = 0; j < Math.min(f.length, 8); j++) total += f[j]
    out.push({ idle: f[3] + (f[4] || 0), total: total })
  }
  return out
}

function coresPercent(prev, cur) {
  var out = []
  for (var i = 0; i < cur.length; i++) out.push(prev && prev[i] ? cpuPercent(prev[i], cur[i]) : 0)
  return out
}

function parseDf(text) {
  var lines = String(text).trim().split("\n").slice(1)
  var seen = {}
  var out = []
  for (var i = 0; i < lines.length; i++) {
    var f = lines[i].trim().split(/\s+/)
    if (f.length < 5 || seen[f[0]]) continue
    var size = Number(f[2])
    if (!(size > 0)) continue
    seen[f[0]] = true
    out.push({ source: f[0], mount: f[1], size: size, used: Number(f[3]), avail: Number(f[4]) })
  }
  return out
}

function parseNet(text) {
  var out = {}
  var lines = String(text).split("\n").slice(2)
  for (var i = 0; i < lines.length; i++) {
    var m = lines[i].match(/^\s*([^:\s]+):\s*(.*)$/)
    if (!m || /^(lo|veth|docker|br-|virbr)/.test(m[1])) continue
    var f = m[2].trim().split(/\s+/).map(Number)
    if (f.length < 9) continue
    out[m[1]] = { rx: f[0], tx: f[8] }
  }
  return out
}

function parseDiskstats(text) {
  var out = {}
  var lines = String(text).split("\n")
  for (var i = 0; i < lines.length; i++) {
    var f = lines[i].trim().split(/\s+/)
    if (f.length < 14) continue
    var name = f[2]
    if (!/^(nvme\d+n\d+|sd[a-z]+|vd[a-z]+|mmcblk\d+)$/.test(name)) continue
    out[name] = { read: Number(f[5]) * 512, write: Number(f[9]) * 512, ioMs: Number(f[12]) }
  }
  return out
}

function rates(prev, cur, dtMs, fields) {
  var out = []
  if (!prev || dtMs <= 0) return out
  var keys = Object.keys(cur).sort()
  for (var i = 0; i < keys.length; i++) {
    var a = prev[keys[i]], b = cur[keys[i]]
    if (!a) continue
    var row = { name: keys[i] }
    for (var j = 0; j < fields.length; j++)
      row[fields[j]] = Math.max(0, (b[fields[j]] - a[fields[j]]) * 1000 / dtMs)
    out.push(row)
  }
  return out
}

function sum(rows, field) {
  var t = 0
  for (var i = 0; i < rows.length; i++) t += rows[i][field]
  return t
}

function formatRate(bytesPerSec) {
  return formatBytes(bytesPerSec) + "/s"
}

function batteryWatts(powerNowUw, currentNowUa, voltageNowUv) {
  if (powerNowUw > 0) return powerNowUw / 1e6
  return Math.abs(currentNowUa) * voltageNowUv / 1e12
}

function _toKb(token) {
  var m = String(token).match(/^([\d.]+)([kmgt]?)$/i)
  if (!m) return 0
  var mult = { "": 1, k: 1, m: 1024, g: 1024 * 1024, t: 1024 * 1024 * 1024 }
  return Number(m[1]) * mult[m[2].toLowerCase()]
}

function parseTop(text) {
  var lines = String(text).split("\n")
  var start = -1
  for (var i = lines.length - 1; i >= 0; i--) {
    if (/^\s*PID\s+USER/.test(lines[i])) { start = i; break }
  }
  if (start < 0) return []
  var out = []
  for (var j = start + 1; j < lines.length; j++) {
    var f = lines[j].trim().split(/\s+/)
    if (f.length < 12) continue
    out.push({ pid: Number(f[0]), cpu: Number(f[8]), memPct: Number(f[9]), memKb: _toKb(f[5]), name: f.slice(11).join(" ") })
  }
  return out
}

function topBy(procs, field, n) {
  return procs.slice().sort(function(a, b) { return b[field] - a[field] }).slice(0, n)
}

function gpuBusyPercent(prevRc6Ms, curRc6Ms, dtMs) {
  if (dtMs <= 0 || prevRc6Ms < 0) return 0
  return Math.max(0, Math.min(100, 100 - (curRc6Ms - prevRc6Ms) / dtMs * 100))
}

// One CSV line from nvidia-smi; fields the driver can't read become NaN.
function parseNvidia(line) {
  var f = String(line).split(",").map(function(s) { return s.trim() })
  if (f.length < 9) return null
  var n = f.slice(1).map(function(s) { return parseFloat(s) })
  return {
    name: f[0].replace(/^NVIDIA\s+/, ""), busy: n[0], freq: n[1], maxFreq: n[2],
    memUsed: n[3] * 1048576, memTotal: n[4] * 1048576, temp: n[5], watts: n[6], limit: n[7]
  }
}

// Watts between two RAPL energy counters (microjoules), which wrap at maxUj.
function energyWatts(prevUj, curUj, maxUj, dtMs) {
  if (isNaN(prevUj) || isNaN(curUj) || dtMs <= 0) return NaN
  var d = curUj - prevUj
  if (d < 0) d += maxUj
  return d >= 0 ? d / dtMs / 1000 : NaN
}

function formatWatts(w) {
  return isNaN(w) ? "n/a" : w.toFixed(w < 10 ? 1 : 0) + " W"
}

function parseLoad(text) {
  var f = String(text).trim().split(/\s+/)
  return f.length >= 3 ? f.slice(0, 3).join("  ") : ""
}

function parseUevent(text) {
  var out = {}
  var lines = String(text).split("\n")
  for (var i = 0; i < lines.length; i++) {
    var k = lines[i].indexOf("=")
    if (k > 0) out[lines[i].slice(0, k)] = lines[i].slice(k + 1)
  }
  return out
}
