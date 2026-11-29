extends Node
class_name PerformanceMetrics
## Runs a SystemSampler and broadcasts three different sets

## SHORT SET: Runs every interval, saves up to SHORT_CAP
const SAMPLE_INTERVAL := 1.0
const SHORT_CAP := 60

## LONG SET: Appends every LONG_INTERVAL short sample when top processes are present, up to LONG_CAP
const LONG_INTERVAL := 5
const LONG_CAP := 720
const TOP_N := 10

## ANOMALY: Check if the last ANOMALY_N items are significantly higher than before
const ANOMALY_N := 10

const CHANNELS := ["short", "long", "status"]
const MAX_ERRORS := 3

var _detector := AnomalyDetector.new()
var _current_errors := 0
var _stopped := false
var _sampler: SystemSampler
var _timer: Timer
var _tick := 0
var _subscribers: Dictionary = {}
var _next_sub_id := 1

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


## Subscribe for changes. Callbacks receive the updated data or ERR_UNAVAILABLE on fatal error.
func subscribe(
		on_short: Callable = Callable(),
		on_long: Callable = Callable(),
		on_status: Callable = Callable()
) -> int:
	var id := _next_sub_id
	_next_sub_id += 1
	_subscribers[id] = {
		"short": on_short,
		"long": on_long,
		"status": on_status
	}
	return id


func unsubscribe(sub_id: int) -> void:
	_subscribers.erase(sub_id)


func accept_current_as_normal() -> void:
	_detector.accept(status)
	_reevaluate()


func _dispatch(channel: String, args: Array) -> void:
	var dead_ids: Array[int] = []
	for id in _subscribers:
		var entry: Dictionary = _subscribers[id]
		var any_valid := false
		for ch in CHANNELS:
			var cb: Callable = entry.get(ch, Callable())
			if cb.is_valid():
				any_valid = true
				if ch == channel:
					cb.callv(args)
		if not any_valid:
			dead_ids.append(id)
	for id in dead_ids:
		_subscribers.erase(id)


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
			_dispatch("short", [ERR_UNAVAILABLE])
			_dispatch("long", [ERR_UNAVAILABLE])
			_dispatch("status", [ERR_UNAVAILABLE])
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
	_dispatch("short", [OK])

	if top_cpu.is_empty() and top_ram.is_empty():
		return
	_push(long_samples, entry, LONG_CAP)
	_reevaluate()
	_dispatch("long", [OK])


func _push(arr: Array, entry: Dictionary, cap: int) -> void:
	arr.append(entry)
	if arr.size() > cap:
		arr.pop_front()


func _reevaluate() -> void:
	var count := long_samples.size()
	var start := maxi(count - ANOMALY_N, 0)
	var recent := long_samples.slice(start, count)
	status = _detector.evaluate(recent)
	_dispatch("status", [OK])
