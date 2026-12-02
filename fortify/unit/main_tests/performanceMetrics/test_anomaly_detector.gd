extends GutTest

var _detector: AnomalyDetector


func before_each() -> void:
	_detector = AnomalyDetector.new()


func test_returns_learning_until_min_samples_reached() -> void:
	var samples := _make_samples(AnomalyDetector.MIN_RECENT_SAMPLES - 1, 20.0, 40.0)
	var res := _detector.evaluate(samples)
	assert_eq(res["state"], "learning")


func test_establishes_baseline_and_evaluates_normal_samples_as_ok() -> void:
	var initial := _make_samples(AnomalyDetector.MIN_RECENT_SAMPLES, 20.0, 50.0)
	var first := _detector.evaluate(initial)
	assert_eq(first["state"], "ok")
	assert_almost_eq(float(first["metrics"]["cpu"]["baseline"]), 20.0, 0.001)
	assert_almost_eq(float(first["metrics"]["ram"]["baseline"]), 50.0, 0.001)

	var next_res := _detector.evaluate(_make_samples(AnomalyDetector.MIN_RECENT_SAMPLES, 22.0, 52.0))
	assert_eq(next_res["state"], "ok")
	assert_false(bool(next_res["metrics"]["cpu"]["suspicious"]))
	assert_false(bool(next_res["metrics"]["ram"]["suspicious"]))


func test_detects_spike_and_allows_accepting_as_normal() -> void:
	_detector.evaluate(_make_samples(AnomalyDetector.MIN_RECENT_SAMPLES, 15.0, 40.0))

	var spike := _detector.evaluate(_make_samples(AnomalyDetector.MIN_RECENT_SAMPLES, 85.0, 40.0))
	assert_eq(spike["state"], "suspicious")
	assert_true(bool(spike["metrics"]["cpu"]["suspicious"]))
	assert_false(bool(spike["metrics"]["ram"]["suspicious"]))

	_detector.accept(spike)
	var after_accept := _detector.evaluate(_make_samples(AnomalyDetector.MIN_RECENT_SAMPLES, 85.0, 40.0))
	assert_eq(after_accept["state"], "ok")


func _make_samples(count: int, cpu: float, ram: float) -> Array:
	var out: Array = []
	for i in count:
		out.append({"cpu": cpu, "ram": ram, "t": 1700000000 + i})
	return out
