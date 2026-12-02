extends GutTest

var _metrics: PerformanceMetrics


func before_each() -> void:
	_metrics = PerformanceMetrics.new()
	add_child(_metrics)
	# Stop real timer so tests drive _on_sample deterministically without thread/OS races
	if _metrics._timer != null:
		_metrics._timer.stop()


func after_each() -> void:
	if is_instance_valid(_metrics):
		_metrics._stop_running()
		_metrics.free()


func test_short_samples_cap_at_short_cap_and_emit_channel() -> void:
	watch_signals(_metrics)

	for i in range(PerformanceMetrics.SHORT_CAP + 5):
		_metrics._on_sample({
			"cpu_percent": float(i),
			"ram_percent": 50.0,
			"top_cpu": [],
			"top_ram": [],
		})

	assert_eq(_metrics.short_samples.size(), PerformanceMetrics.SHORT_CAP)
	assert_eq(_metrics.short_samples.back()["cpu"], float(PerformanceMetrics.SHORT_CAP + 4))
	assert_true(_metrics.long_samples.is_empty())
	assert_signal_emitted(_metrics, "updated")


func test_long_samples_recorded_when_top_processes_present() -> void:
	for i in range(PerformanceMetrics.ANOMALY_N):
		_metrics._on_sample({
			"cpu_percent": 25.0,
			"ram_percent": 45.0,
			"top_cpu": [{"name": "app", "cpu_percent": 10.0}],
			"top_ram": [{"name": "app", "ram_bytes": 1024}],
		})

	assert_eq(_metrics.long_samples.size(), PerformanceMetrics.ANOMALY_N)
	assert_eq(_metrics.status["state"], "ok")
	assert_false(_metrics.is_unavailable())


func test_consecutive_errors_reach_max_errors_and_mark_unavailable() -> void:
	watch_signals(_metrics)

	for i in range(PerformanceMetrics.MAX_ERRORS):
		_metrics._on_sample({"error": "simulated failure"})

	assert_true(_metrics.is_unavailable())
	assert_eq(_metrics.status.get("state"), "error")
	assert_signal_emit_count(_metrics, "updated", 1)
