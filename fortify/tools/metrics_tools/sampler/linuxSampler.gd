extends RefCounted
class_name _LinuxSampler
## Sampling function for linux systems

## n = 0
var _prev_total := 0
var _prev_idle := 0

## n > 0
var _prev_proc_total := 0
var _prev_ticks := {}

## fallback page size
var _page_size := 4096


func _init() -> void:
	var out := []
	if OS.execute("getconf", ["PAGESIZE"], out) == 0 and out.size() > 0:
		var v := int(str(out[0]).strip_edges())
		if v > 0:
			_page_size = v


## Gives total CPU and RAM usage, as well as CPU and RAM for the top n process names
func collect(n: int) -> Dictionary:
	if _prev_total == 0 or (n > 0 and _prev_proc_total == 0):
		_scan(n)
		OS.delay_msec(100)
	return _scan(n)


func _scan(n: int) -> Dictionary:
	var result := {
		"cpu_percent": 0.0,
		"ram_total_bytes": 0,
		"ram_used_bytes": 0,
		"top_cpu": [],
		"top_ram": [],
	}

	var sys_cpu := _read_system_cpu()
	if sys_cpu.has("error"):
		return {"error": sys_cpu["error"]}

	var total: int = sys_cpu["total"]
	var delta_total := total - _prev_total
	if _prev_total > 0 and delta_total > 0:
		result["cpu_percent"] = 100.0 * (delta_total - (sys_cpu["idle"] - _prev_idle)) / delta_total

	var mem := OS.get_memory_info()
	result["ram_total_bytes"] = mem.get("physical", 0)
	result["ram_used_bytes"] = mem.get("physical", 0) - mem.get("available", 0)

	if n > 0:
		var procs := _scan_processes(total)
		var grouped := _group_by_name(procs)
		result["top_cpu"] = _top(grouped, "cpu_percent", n)
		result["top_ram"] = _top(grouped, "ram_bytes", n)

	_prev_total = total
	_prev_idle = sys_cpu["idle"]
	return result


## Gives total CPU ticks and time spent idle
func _read_system_cpu() -> Dictionary:
	var f := FileAccess.open("/proc/stat", FileAccess.READ)
	if f == null:
		return {"error": "Cannot read /proc/stat"}
	var parts := f.get_line().split(" ", false)
	f.close()

	if parts.size() < 6:
		return {"error": "Malformed /proc/stat"}

	var total := 0
	for i in range(1, mini(parts.size(), 9)):
		total += int(parts[i])
	var idle := int(parts[4]) + int(parts[5])
	return {"total": total, "idle": idle}


## Gives list of current processes, their cpu and ram usage, and updates _prev_ticks and _prev_proc_total
func _scan_processes(total: int) -> Array:
	var d_total := total - _prev_proc_total
	var have_prev := _prev_proc_total > 0 and d_total > 0
	var new_ticks := {}
	var procs := []

	for entry in DirAccess.get_directories_at("/proc"):
		if not entry.is_valid_int():
			continue
		var p := _read_process_stat(entry)
		if p.is_empty():
			continue

		var pid: int = p["pid"]
		var ticks: int = p["ticks"]
		new_ticks[pid] = ticks

		var pcpu := 0.0
		if have_prev and _prev_ticks.has(pid):
			pcpu = maxf(100.0 * (ticks - int(_prev_ticks[pid])) / d_total, 0.0)

		procs.append({
			"pid": pid,
			"name": p["name"],
			"cpu_percent": pcpu,
			"ram_bytes": int(p["rss_pages"]) * _page_size,
		})

	_prev_ticks = new_ticks
	_prev_proc_total = total
	return procs


## Reads the actual CPU ticks and RAM usage of a single process
func _read_process_stat(pid_dir: String) -> Dictionary:
	var pf := FileAccess.open("/proc/" + pid_dir + "/stat", FileAccess.READ)
	if pf == null:
		return {}
	var line := pf.get_line()
	pf.close()

	var lp := line.find("(")
	var rp := line.rfind(")")
	if lp < 0 or rp < 0:
		return {}
	var rest := line.substr(rp + 2).split(" ")
	if rest.size() < 22:
		return {}

	return {
		"pid": int(pid_dir),
		"name": line.substr(lp + 1, rp - lp - 1),
		"ticks": int(rest[11]) + int(rest[12]),
		"rss_pages": int(rest[21]),
	}


## Aggregates CPU and RAM across all processes sharing the same name
func _group_by_name(procs: Array) -> Array:
	var by_name := {}
	for p in procs:
		var proc_name: String = p["name"]
		if not by_name.has(proc_name):
			by_name[proc_name] = {
				"name": proc_name,
				"cpu_percent": 0.0,
				"ram_bytes": 0,
				"count": 0,
				"pids": [],
			}
		var entry: Dictionary = by_name[proc_name]
		entry["cpu_percent"] = float(entry["cpu_percent"]) + float(p["cpu_percent"])
		entry["ram_bytes"] = int(entry["ram_bytes"]) + int(p["ram_bytes"])
		entry["count"] = int(entry["count"]) + 1
		(entry["pids"] as Array).append(int(p["pid"]))

	var grouped := []
	for proc_name in by_name:
		var entry: Dictionary = by_name[proc_name]
		entry["cpu_percent"] = snappedf(float(entry["cpu_percent"]), 0.1)
		grouped.append(entry)
	return grouped


## Gives top n items in proc array
func _top(procs: Array, key: String, n: int) -> Array:
	var sorted := procs.duplicate()
	sorted.sort_custom(func(a, b): return a[key] > b[key])
	return sorted.slice(0, n)
