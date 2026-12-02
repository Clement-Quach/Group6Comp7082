extends GutTest

var _checker: EntropyChecker
var _test_path := ""


func before_each() -> void:
	_checker = EntropyChecker.new()
	_test_path = "user://gut_entropy_%d_%d.bin" % [OS.get_process_id(), Time.get_ticks_usec()]


func after_each() -> void:
	_remove_test_file()


func test_entropy_is_zero_for_empty_and_repeated_bytes() -> void:
	var empty := PackedByteArray()
	var repeated := PackedByteArray()
	for _i in 64:
		repeated.append(7)

	assert_eq(_checker._calculate_entropy(empty), 0.0)
	assert_true(absf(_checker._calculate_entropy(repeated)) < 0.0001)


func test_each_possible_byte_has_eight_bits_of_entropy() -> void:
	var all_bytes := PackedByteArray()
	for byte_value in 256:
		all_bytes.append(byte_value)
	assert_true(absf(_checker._calculate_entropy(all_bytes) - 8.0) < 0.0001)


func test_entropy_thresholds_classify_low_medium_and_high() -> void:
	assert_eq(_checker._classify_entropy(5.99), "Low")
	assert_eq(_checker._classify_entropy(6.0), "Medium")
	assert_eq(_checker._classify_entropy(7.0), "High")


func test_analyze_empty_file_reports_empty_success() -> void:
	var file := FileAccess.open(_test_path, FileAccess.WRITE)
	file.close()

	var result := _checker.analyze_file(_test_path)

	assert_true(result["success"])
	assert_eq(result["file_size"], 0)
	assert_eq(result["entropy"], 0.0)
	assert_eq(result["entropy_level"], "Empty")


func test_analyze_missing_file_reports_failure() -> void:
	var result := _checker.analyze_file(_test_path)

	assert_false(result["success"])
	assert_eq(result["error"], "File does not exist.")
	assert_eq(result["entropy_level"], "Unknown")
	assert_eq(result["file_size"], 0)


func test_analyze_rejects_file_above_configured_size_limit() -> void:
	_checker.max_file_size_bytes = 3
	var file := FileAccess.open(_test_path, FileAccess.WRITE)
	file.store_buffer(PackedByteArray([1, 2, 3, 4]))
	file.close()

	var result := _checker.analyze_file(_test_path)

	assert_false(result["success"])
	assert_eq(result["file_size"], 4)
	assert_eq(result["error"], "File exceeds maximum analysis size.")


func test_check_entropy_warns_for_high_entropy_file() -> void:
	var all_bytes := PackedByteArray()
	for byte_value in 256:
		all_bytes.append(byte_value)
	var file := FileAccess.open(_test_path, FileAccess.WRITE)
	file.store_buffer(all_bytes)
	file.close()

	var output := _checker.check_entropy(_test_path)

	assert_true(output.contains("File randomness (entropy): 8.00 / 8.00 — High"))
	assert_true(output.contains("not a malware verdict"))
	assert_true(output.contains("common in compressed or encrypted files"))
	assert_true(output.contains("does not confirm malware"))


func _remove_test_file() -> void:
	if FileAccess.file_exists(_test_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_test_path))
