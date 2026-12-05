class_name _WindowsSampler
extends RefCounted
## Samples system and per-process CPU and RAM usage on Windows.
##
## Spawns a long-lived background PowerShell worker over piped stdio to read
## aggregate CPU and per-process CPU deltas and working set memory, while
## querying physical and free memory natively via Godot. Rebuilds the worker
## if it exits or stops responding, and supports clean shutdown.

# Startup timeout in milliseconds waiting for the PowerShell worker to print
# READY.
const _PS_STARTUP_TIMEOUT_MSEC := 20000

## Embedded PowerShell worker script for Windows CPU and process sampling.
##
## Initializes a BelowNormal-priority worker using a total CPU performance
## counter, takes a 100 ms baseline sample, prints READY, and loops on stdin
## line counts (`n`) to output compressed JSON with `cpu_percent`, `top_cpu`,
## and `top_ram` (grouped by process name above PID 4), or `error` on failure.
## Excludes system-wide RAM totals because Godot supplies those natively.
const _PS_SCRIPT := """
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
[Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal'

$cores = [Environment]::ProcessorCount
$cpuCounter = New-Object Diagnostics.PerformanceCounter 'Processor', '% Processor Time', '_Total'
$sw = [Diagnostics.Stopwatch]::StartNew()
$state = @{ time = 0.0; prev = @{} }

# Total CPU usage, plus the top N CPU and RAM consumers grouped by process name
function Sample([int]$n) {
  $result = @{ cpu_percent = [Math]::Round($cpuCounter.NextValue(), 1); top_cpu = @(); top_ram = @() }
  if ($n -le 0) { return $result }

  $now = $sw.Elapsed.TotalSeconds
  $dt = $now - $state.time
  $cur = @{}
  $grouped = @{}

  foreach ($p in (Get-Process | Where-Object Id -gt 4)) {
    $cpu = $p.TotalProcessorTime.TotalSeconds   # $null if access denied
    $cur[$p.Id] = $cpu
    $pct = 0.0
    if ($dt -gt 0 -and $state.prev.ContainsKey($p.Id) -and $null -ne $cpu -and $null -ne $state.prev[$p.Id]) {
      $pct = [Math]::Max(0.0, ($cpu - $state.prev[$p.Id]) / $dt * 100.0 / $cores)
    }

    $pname = $p.ProcessName
    if (-not $grouped.ContainsKey($pname)) {
      $grouped[$pname] = @{
        name = $pname
        cpu_raw = 0.0
        ram_bytes = [int64]0
        count = 0
        pids = [System.Collections.Generic.List[int]]::new()
      }
    }
    $entry = $grouped[$pname]
    $entry.cpu_raw += $pct
    $entry.ram_bytes += [int64]$p.WorkingSet64
    $entry.count += 1
    $entry.pids.Add([int]$p.Id)
  }

  $state.prev = $cur
  $state.time = $now

  $procs = foreach ($entry in $grouped.Values) {
    [pscustomobject]@{
      name = $entry.name
      cpu_percent = [Math]::Round($entry.cpu_raw, 1)
      ram_bytes = $entry.ram_bytes
      count = $entry.count
      pids = @($entry.pids)
    }
  }

  $result.top_cpu = @($procs | Sort-Object cpu_percent -Descending | Select-Object -First $n)
  $result.top_ram = @($procs | Sort-Object ram_bytes -Descending | Select-Object -First $n)
  $result
}

# baseline for deltas
[void](Sample 1)
Start-Sleep -Milliseconds 100
[Console]::Out.WriteLine('READY')

while ($null -ne ($line = [Console]::In.ReadLine())) {
  try { $json = Sample ([int]$line) | ConvertTo-Json -Compress -Depth 4 }
  catch { $json = @{ error = "$_" } | ConvertTo-Json -Compress }
  [Console]::Out.WriteLine($json)
}
"""

var _ps_pid := -1
var _ps_stdio: FileAccess
var _ps_stderr: FileAccess
var _closing := false


func shutdown() -> void:
	_closing = true
	_kill_powershell()


## Queries system CPU/RAM and top `n` process groups via the PowerShell worker.
##
## Sends `n` to the worker and parses its JSON response; returns `{"error":
## String}` if PowerShell cannot start, stops responding (also killing the
## worker), or reports a script error. Otherwise merges native `OS.get_memory_info`
## RAM metrics and normalizes integer fields in `top_cpu` and `top_ram`.
func collect(n: int) -> Dictionary:
	if not _ensure_powershell():
		return {"error": "Could not start PowerShell"}
	_ps_stdio.store_line(str(n))
	_ps_stdio.flush()
	var line := _ps_read_line()
	var parsed: Variant = JSON.parse_string(line) if not line.is_empty() else null
	if typeof(parsed) != TYPE_DICTIONARY:
		_kill_powershell()
		return {"error": "PowerShell stopped responding"}
	if parsed.has("error"):
		return {"error": str(parsed["error"])}

	var mem := OS.get_memory_info()
	return {
		"cpu_percent": float(parsed["cpu_percent"]),
		"ram_total_bytes": mem["physical"],
		"ram_used_bytes": mem["physical"] - mem["free"],
		"top_cpu": _fix_ints(parsed["top_cpu"]),
		"top_ram": _fix_ints(parsed["top_ram"]),
	}


## Coerces JSON-decoded numeric fields in process entries back to integers.
##
## Mutates and returns `entries`, converting `ram_bytes`, optional `count`, and
## each element of optional `pids` arrays to `int` for consistency with
## `_LinuxSampler`.
func _fix_ints(entries: Array) -> Array:
	for e in entries:
		e["ram_bytes"] = int(e["ram_bytes"])
		if e.has("count"):
			e["count"] = int(e["count"])
		if e.has("pids") and e["pids"] is Array:
			var fixed_pids := []
			for pid in e["pids"]:
				fixed_pids.append(int(pid))
			e["pids"] = fixed_pids
	return entries


func _ensure_powershell() -> bool:
	if _closing:
		return false
	if _ps_pid > 0 and OS.is_process_running(_ps_pid):
		return true
	_kill_powershell()
	var encoded := Marshalls.raw_to_base64(_PS_SCRIPT.to_utf16_buffer())
	var info := OS.execute_with_pipe("powershell.exe", PackedStringArray([
		"-NoLogo", "-NoProfile", "-NonInteractive",
		"-ExecutionPolicy", "Bypass", "-EncodedCommand", encoded,
	]))
	if info.is_empty():
		return false
	_ps_stdio = info["stdio"]
	_ps_stderr = info["stderr"]
	_ps_pid = info["pid"]
	if _ps_read_line(_PS_STARTUP_TIMEOUT_MSEC).contains("READY"):
		return true
	_kill_powershell()
	return false


## Polls `_ps_stdio` until a non-empty line arrives or timeout/exit occurs.
##
## When `timeout_msec` is greater than 0, stops waiting after that duration;
## returns `""` if `_closing`, the process exits, or the timeout expires.
func _ps_read_line(timeout_msec := 0) -> String:
	var deadline := Time.get_ticks_msec() + timeout_msec
	while not _closing:
		var line := _ps_stdio.get_line().strip_edges()
		if not line.is_empty():
			return line
		if not OS.is_process_running(_ps_pid):
			return ""
		if timeout_msec > 0 and Time.get_ticks_msec() > deadline:
			return ""
		OS.delay_msec(2)
	return ""


## Closes the powershell
func _kill_powershell() -> void:
	if _ps_pid > 0 and OS.is_process_running(_ps_pid):
		OS.kill(_ps_pid)
	_ps_pid = -1
	_ps_stdio = null
	_ps_stderr = null
