extends GutTest

var _sampler: SystemSampler


func before_each() -> void:
	_sampler = SystemSampler.new()


func after_each() -> void:
	if is_instance_valid(_sampler):
		if _sampler.is_inside_tree():
			_sampler.get_parent().remove_child(_sampler)
		_sampler.queue_free()
		_sampler = null


func test_sample_returns_expected_keys_and_ram_percent() -> void:
	var res := _sampler.sample(3)
	assert_true(res.has("timestamp_msec"))
	if res.has("error"):
		assert_true(str(res["error"]).length() > 0)
	else:
		assert_true(res.has("cpu_percent"))
		assert_true(res.has("ram_total_bytes"))
		assert_true(res.has("ram_used_bytes"))
		assert_true(res.has("ram_percent"))
		assert_true(float(res["ram_percent"]) >= 0.0)
		assert_true(float(res["ram_percent"]) <= 100.0)


func test_request_sample_emits_sample_ready() -> void:
	add_child(_sampler)
	watch_signals(_sampler)
	_sampler.request_sample(2)
	await _sampler.sample_ready
	assert_signal_emitted(_sampler, "sample_ready")
