extends RefCounted
## Ratios are in [0, 1]. A negative value is missing, including the first CPU
## reading while the sampler establishes its baseline. History stays in RAM.
const SPAN := 60000
const LABELS := ["CPU", "Memory", "Disk free"]
const SHORT := ["CPU", "RAM", "FREE"]

var serial := 0
var system := ""
var threads := 0
var gpu_percent := -1.
var levels := Vector3(-1., -1., -1.)
var memory_total := 0
var memory_available := 0
var disk_total := 0
var disk_available := 0
var history: Array[Vector3] = []
var stamps: Array[int] = []


func reset() -> void:
    serial = 0
    system = ""
    threads = 0
    gpu_percent = -1.
    levels = Vector3(-1., -1., -1.)
    memory_total = 0
    memory_available = 0
    disk_total = 0
    disk_available = 0
    stamps.clear()
    history.clear()


static func _number(value) -> float:
    if (value is float or value is int) and is_finite(value) and value >= 0: return value
    return -1.


func read(sample: Dictionary, now: int) -> bool:
    var current := maxi(0,int(_number(sample.get("serial"))))
    if current == serial: return false
    if current < serial or (stamps and now - stamps.back() >= 3000):
        reset()
    if current == 0: return true
    serial = current
    system = sample.system if sample.get("system") is String else ""
    threads = maxi(0,int(_number(sample.get("logical_cpus"))))
    gpu_percent = _number(sample.get("gpu_percent"))
    if gpu_percent > 100.: gpu_percent = -1.
    var cpu := _number(sample.get("cpu_percent"))
    levels.x = cpu * .01 if cpu >= 0. and cpu <= 100. else -1.
    memory_total = int(_number(sample.get("memory_total_bytes")))
    memory_available = int(_number(sample.get("memory_available_bytes")))
    disk_total = int(_number(sample.get("disk_total_bytes")))
    disk_available = int(_number(sample.get("disk_available_bytes")))
    levels.y = 1. - float(memory_available) / memory_total if memory_total > 0 and memory_available >= 0 and memory_available <= memory_total else -1.
    levels.z = float(disk_available) / disk_total if disk_total > 0 and disk_available >= 0 and disk_available <= disk_total else -1.
    while stamps and (stamps.front() < now - SPAN or stamps.size() >= 61):
        stamps.pop_front()
        history.pop_front()
    stamps.append(now)
    history.append(levels)
    return true


static func capacity(bytes: int) -> String:
    if bytes < 0: return "—"
    if bytes == 0: return "0 B"
    var quantity := float(bytes)
    var units := ["B", "KiB", "MiB", "GiB", "TiB", "PiB"]
    var index := 0
    while quantity >= 1024. and index < units.size()-1:
        quantity /= 1024.
        index += 1
    return (("%.1f" % quantity) if quantity < 100. and index else str(roundi(quantity))) + " " + units[index]


func value(i: int) -> String:
    if levels[i] < 0.: return "—"
    if i == 2: return capacity(disk_available)
    return "%d%%" % roundi(levels[i] * 100.)


func gpu_value() -> String:
    return "%d%%" % roundi(gpu_percent) if gpu_percent >= 0. else "—"


func detail(i: int) -> String:
    if levels[i] < 0.:
        return "Measuring…" if serial < 2 else "Unavailable"
    if i == 0: return "%d logical CPUs" % threads if threads > 0 else "System activity"
    if i == 1: return "%s of %s used" % [capacity(memory_total-memory_available),capacity(memory_total)]
    return "%d%% of %s free" % [roundi(100.*levels.z),capacity(disk_total)]


func summary() -> String:
    var lines := PackedStringArray()
    for i in 3:
        lines.append("%s   %s   ·   %s" % [LABELS[i],value(i),detail(i)])
    return "\n".join(lines)
