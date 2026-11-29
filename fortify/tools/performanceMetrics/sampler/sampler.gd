extends Node
class_name SystemSampler
## Wraps _LinuxSampler and _WindowsSampler into one interface. Exposes a sync and an async sample function

signal sample_ready(sample: Dictionary)

const _WindowsBackend := preload("res://tools/performanceMetrics/sampler/windowsSampler.gd")
const _LinuxBackend := preload("res://tools/performanceMetrics/sampler/linuxSampler.gd")

var _mutex := Mutex.new()
var _thread := Thread.new()
var _backend: RefCounted
var _busy := false
var _queued_n := -1
var _closing := false


func _ready() -> void:
	match OS.get_name():
		"Windows": _backend = _WindowsBackend.new()
		"Linux": _backend = _LinuxBackend.new()
	if _backend != null:
		_start(0, false)

## Safely closes current thread and powershell process (for windows only)
func _exit_tree() -> void:
	_closing = true
	if _backend != null and _backend.has_method("shutdown"):
		_backend.shutdown()
	if _thread.is_started():
		_thread.wait_to_finish()

## Gives total CPU and RAM usage, as well as CPU and RAM for the top n processes
func sample(n: int = 5) -> Dictionary:
	var r: Dictionary
	if _backend == null:
		r = {"error": "Unsupported OS: " + OS.get_name()}
	else:
		_mutex.lock()
		r = _backend.collect(n)
		_mutex.unlock()

	if not r.has("error"):
		var total: int = r["ram_total_bytes"]
		r["ram_percent"] = 100.0 * r["ram_used_bytes"] / total if total > 0 else 0.0
	r["timestamp_msec"] = Time.get_ticks_msec()
	return r

## Async sample function
func request_sample(n: int = 5) -> void:
	if _backend == null:
		sample_ready.emit(sample(n))
	elif _busy:
		_queued_n = n
	else:
		_start(n, true)


func _start(n: int, emit: bool) -> void:
	_busy = true
	if _thread.is_started():
		_thread.wait_to_finish()
	_thread.start(func(): _on_done.call_deferred(sample(n), emit))


func _on_done(s: Dictionary, emit: bool) -> void:
	_busy = false
	if _closing:
		return
	if emit:
		sample_ready.emit(s)
	if _queued_n >= 0:
		var n := _queued_n
		_queued_n = -1
		request_sample(n)
