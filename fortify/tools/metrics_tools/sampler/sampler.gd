extends Node
class_name SystemSampler
## Unified cross-platform system and process resource sampler node.
##
## Selects `_WindowsBackend` or `_LinuxBackend` at runtime, exposes both
## synchronous (`sample`) and background-threaded (`request_sample`) sampling
## with mutex protection, coalesces overlapping async requests, and cleans up
## worker resources on tree exit.

signal sample_ready(sample: Dictionary)

const _WindowsBackend := preload("res://tools/metrics_tools/sampler/windowsSampler.gd")
const _LinuxBackend := preload("res://tools/metrics_tools/sampler/linuxSampler.gd")

var _mutex := Mutex.new()
var _thread := Thread.new()
var _backend: RefCounted
var _busy := false
# Queued `n` value for a single follow-up sample when `request_sample` is
# called while a background sample is already in flight; -1 means none queued.
var _queued_n := -1
var _closing := false


func _ready() -> void:
	match OS.get_name():
		"Windows": _backend = _WindowsBackend.new()
		"Linux": _backend = _LinuxBackend.new()
	if _backend != null:
		_start(0, false)


## Shuts down the backend and joins any active sampling thread on exit.
##
## Marks the sampler as closing, calls `shutdown()` on `_backend` if
## supported, and waits for `_thread` to finish before teardown.
func _exit_tree() -> void:
	_closing = true
	if _backend != null and _backend.has_method("shutdown"):
		_backend.shutdown()
	if _thread.is_started():
		_thread.wait_to_finish()


## Synchronously collects a system and top-`n` process resource snapshot.
##
## Locks `_mutex` around `_backend.collect(n)` and adds `ram_percent` (when
## no `error` key is present) plus `timestamp_msec`. Returns
## `{"error": ..., "timestamp_msec": ...}` on unsupported OS or backend error.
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


## Starts or queues a background sample and emits `sample_ready` on completion.
##
## If `_busy`, stores `n` in `_queued_n` to run once the current sample
## finishes rather than spawning overlapping threads; emits immediately on
## unsupported OSes.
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
