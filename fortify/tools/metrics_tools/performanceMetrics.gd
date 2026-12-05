extends Node
class_name PerformanceMetrics
## Polls SystemSampler periodically, buffers short/long histories, and tracks anomalies.
##
## Drives a child `SystemSampler` via a `Timer` to record short-term and
## periodic long-term samples with top processes, evaluates anomalies through
## `AnomalyDetector`, emits `updated(channel, err)` for `"short"`, `"long"`,
## and `"status"`, and stops after `MAX_ERRORS` consecutive failures.

signal updated(channel: String, err: Error)

const SAMPLE_INTERVAL := 1.0
# Maximum retained entries in `short_samples` before oldest items are dropped.
const SHORT_CAP := 60

# Number of timer ticks between long-history process-inclusive samples.
const LONG_INTERVAL := 5
# Maximum retained entries in `long_samples` before oldest items are dropped.
const LONG_CAP := 720
const TOP_N := 10

# Window size of recent `long_samples` passed to `AnomalyDetector.evaluate`.
const ANOMALY_N := 10

# Consecutive sampling errors allowed before stopping and entering `"error"` state.
const MAX_ERRORS := 3

var _detector := AnomalyDetector.new()
var _current_errors := 0
var _stopped := false
var _sampler: SystemSampler
var _timer: Timer
var _tick := 0

var short_samples: Array[Dictionary] = []
var long_samples: Array[Dictionary] = []
var status: Dictionary = {"state": "learning"}


func _ready() -> void:
	_sampler = SystemSampler.new()
	add_child(_sampler)
	_sampler.sample_ready.connect(_on_sample)

	_timer = Timer.new()
	_timer.wait_time = SAMPLE_INTERVAL
	_timer.timeout.connect(_on_tick)
	add_child(_timer)
	_timer.start()
	_on_tick()


func is_unavailable() -> bool:
	return _stopped or status.get("state") == "error"


func accept_current_as_normal() -> void:
	if is_unavailable():
		return
	_detector.accept(status)
	_reevaluate()


func _stop_running() -> void:
	if _stopped:
		return
	_stopped = true
	if is_instance_valid(_timer):
		_timer.stop()
	if is_instance_valid(_sampler) and _sampler.sample_ready.is_connected(_on_sample):
		_sampler.sample_ready.disconnect(_on_sample)


func _on_tick() -> void:
	if _stopped:
		return
	_tick += 1
	_sampler.request_sample(TOP_N if _tick % LONG_INTERVAL == 0 else 0)


## Handles a completed sample payload or error and updates channels/status.
##
## Increments `_current_errors` on `s["error"]` and halts polling with
## `updated("status", ERR_UNAVAILABLE)` at `MAX_ERRORS`; otherwise resets the
## error count, appends to `short_samples`, emits `updated("short", OK)`, and
## when top processes are non-empty appends to `long_samples`, re-evaluates
## anomalies, and emits `updated("long", OK)`.
func _on_sample(s: Dictionary) -> void:
	if _stopped:
		return

	if s.has("error"):
		var err_msg := str(s.get("error", "Unknown error"))
		GlobalLogger.InfoLog("Performance metric sample failed: " + err_msg + "\n")
		_current_errors += 1
		if _current_errors >= MAX_ERRORS:
			GlobalLogger.InfoLog("Performance metric sample failed fatally.\n")
			_stop_running()
			status = {"state": "error"}
			updated.emit("status", ERR_UNAVAILABLE)
		return

	_current_errors = 0
	var top_cpu: Array = s.get("top_cpu", [])
	var top_ram: Array = s.get("top_ram", [])
	var entry := {
		"t": Time.get_unix_time_from_system(),
		"cpu": float(s.get("cpu_percent", 0.0)),
		"ram": float(s.get("ram_percent", 0.0)),
		"top_cpu": top_cpu,
		"top_ram": top_ram,
	}
	_push(short_samples, entry, SHORT_CAP)
	updated.emit("short", OK)

	if top_cpu.is_empty() and top_ram.is_empty():
		return
	_push(long_samples, entry, LONG_CAP)
	_reevaluate()
	updated.emit("long", OK)


func _push(arr: Array, entry: Dictionary, cap: int) -> void:
	arr.append(entry)
	if arr.size() > cap:
		arr.pop_front()


func _reevaluate() -> void:
	var count := long_samples.size()
	var start := maxi(count - ANOMALY_N, 0)
	var recent := long_samples.slice(start, count)
	status = _detector.evaluate(recent)
	updated.emit("status", OK)
