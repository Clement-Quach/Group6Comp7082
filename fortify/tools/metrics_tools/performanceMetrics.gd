extends Node
class_name PerformanceMetrics
## Runs a SystemSampler and broadcasts channel updates and fatal errors via a single signal.

signal updated(channel: String, err: Error)

## SHORT SET: Runs every interval, saves up to SHORT_CAP
const SAMPLE_INTERVAL := 1.0
const SHORT_CAP := 60

## LONG SET: Appends every LONG_INTERVAL short sample when top processes are present, up to LONG_CAP
const LONG_INTERVAL := 5
const LONG_CAP := 720
const TOP_N := 10

## ANOMALY: Check if the last ANOMALY_N items are significantly higher than before
const ANOMALY_N := 10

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
