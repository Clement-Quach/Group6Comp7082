extends RefCounted

## Measures byte-level Shannon entropy for files.
##
## Entropy describes how unpredictable a file's bytes are, on a scale from 0 to
## 8 bits per byte. It is a heuristic measure of randomness, not a malware
## verdict.
##
## Files larger than [member max_file_size_bytes] are not analyzed.
## [member medium_entropy_threshold] and [member high_entropy_threshold]
## determine the labels returned with the calculated score.

class_name EntropyChecker


## Maximum file size accepted for analysis, in bytes. Defaults to 500 MiB.
var max_file_size_bytes: int = 500 * 1024 * 1024

## Minimum entropy score labeled "Medium", in bits per byte.
var medium_entropy_threshold: float = 6.0

## Minimum entropy score labeled "High", in bits per byte.
var high_entropy_threshold: float = 7.0

## Analyzes a file and returns its size, entropy score, label, and status.
##
## The returned dictionary has `file_path`, `success`, `entropy`,
## `entropy_level`, `file_size`, and `error` keys. On failure, `success` is
## `false` and `error` describes the problem. Empty files succeed with the
## `"Empty"` label and an entropy score of 0.0.
func analyze_file(file_path: String) -> Dictionary:
	var result: Dictionary = {
		"file_path": file_path,
		"success": false,
		"entropy": 0.0,
		"entropy_level": "Unknown",
		"file_size": 0,
		"error": ""
	}

	# Check if file exists.
	if not FileAccess.file_exists(file_path):
		result["error"] = "File does not exist."
		return result

	# Open the file.
	var file := FileAccess.open(file_path, FileAccess.READ)

	if file == null:
		result["error"] = "Unable to open file: " + error_string(FileAccess.get_open_error())
		return result

	# Get file size.
	var file_size: int = file.get_length()
	result["file_size"] = file_size

	# Reject files that are too large.
	if file_size > max_file_size_bytes:
		file.close()
		result["error"] = "File exceeds maximum analysis size."
		return result

	# Handle empty files.
	if file_size == 0:
		file.close()
		result["success"] = true
		result["entropy"] = 0.0
		result["entropy_level"] = "Empty"
		return result

	# Read the file as raw bytes.
	var data: PackedByteArray = file.get_buffer(file_size)

	# Check for read errors.
	var read_error: Error = file.get_error()
	file.close()

	if read_error != OK:
		result["error"] = "Failed to read file: " + error_string(read_error)
		return result

	if data.size() != file_size:
		result["error"] = "Incomplete file read."
		return result

	# Calculate entropy.
	var entropy: float = _calculate_entropy(data)

	result["entropy"] = entropy
	result["entropy_level"] = _classify_entropy(entropy)
	result["success"] = true

	return result

## Calculates Shannon entropy for the byte values in [param data].
##
## Returns a score in bits per byte, from 0 to 8. Empty data returns 0.0.
func _calculate_entropy(data: PackedByteArray) -> float:
	var data_size: int = data.size()

	if data_size == 0:
		return 0.0

	# Count occurrences of each possible byte value (0-255).
	var frequencies: Array[int] = []
	frequencies.resize(256)
	frequencies.fill(0)

	for byte_value: int in data:
		frequencies[byte_value] += 1

	# Calculate Shannon entropy.
	var entropy: float = 0.0

	for frequency: int in frequencies:
		if frequency == 0:
			continue

		var probability: float = float(frequency) / float(data_size)

		entropy -= probability * (log(probability) / log(2.0))

	return entropy

## Labels an entropy score using the configured thresholds.
##
## Returns `"High"` at or above the high threshold, `"Medium"` at or above the
## medium threshold, and `"Low"` otherwise.
func _classify_entropy(entropy: float) -> String:
	if entropy >= high_entropy_threshold:
		return "High"

	if entropy >= medium_entropy_threshold:
		return "Medium"

	return "Low"
	
## Analyzes a file and returns a human-readable randomness summary.
##
## Returns an unavailable message if analysis fails. For successful analysis,
## includes the score and label; high-entropy results also explain that
## compression or encryption can produce high randomness.
func check_entropy(file_path: String) -> String:
	var result: Dictionary = analyze_file(file_path)
	if not result["success"]:
		return "File randomness check unavailable: %s\n" % result["error"]

	if result["entropy_level"] == "Empty":
		return "File randomness: unavailable because the file is empty.\n"

	var msg := "File randomness (entropy): %.2f / 8.00 — %s\n" % [
		result["entropy"], result["entropy_level"]
	]
	msg += "This measures how unpredictable the file's bytes are; it is not a malware verdict.\n"
	if result["entropy_level"] == "High":
		msg += "High randomness is common in compressed or encrypted files and does not confirm malware.\n"
	return msg
