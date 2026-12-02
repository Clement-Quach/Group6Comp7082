extends Node
class_name virusCheckTool

@onready var toolMain:tool_main = $".."
@export var database:virusDB
@export var quarantine:virusQuarantineTool
var suspicionDetector := SuspiciousStringDetector.new()
var entropyDetector:= EntropyChecker.new()


func checkVirus(filepaths: PackedStringArray) -> String:
	if filepaths.is_empty():
		return "Virus scan not run.\nNo files were selected.\n"

	var files_checked := 0
	var threat_matches := 0
	var review_recommended := 0
	var no_indicator_files := 0
	var trusted_files := 0
	var no_threat_signature_match := 0
	var not_scanned := 0
	var incomplete_analysis := 0
	var details := PackedStringArray()
	var show_clean_details := filepaths.size() == 1

	for path in filepaths:
		if not FileAccess.file_exists(path):
			not_scanned += 1
			details.append("NOT SCANNED — file not found\nPath: %s" % path)
			continue

		if database == null:
			not_scanned += 1
			details.append("NOT SCANNED — virus database is unavailable\nPath: %s" % path)
			continue

		var file_hash := hash_file(path)
		var res := database.classify(file_hash)
		var suspicion_result := suspicionDetector.scan_file(path)
		var entropy_result := entropyDetector.analyze_file(path)
		var suspicion_ok: bool = suspicion_result["success"]
		var entropy_ok: bool = entropy_result["success"]
		var findings: Array = suspicion_result["findings"] if suspicion_ok else []
		var high_entropy = entropy_ok and entropy_result["entropy_level"] == "High"
		var has_heuristic_flags = not findings.is_empty() or high_entropy
		var analysis_incomplete = not suspicion_ok or not entropy_ok
		var verdict: int = res["verdict"]
		var item_lines := PackedStringArray()
		var show_details = show_clean_details or has_heuristic_flags or analysis_incomplete or verdict != virusDB.Verdict.CLEAN

		files_checked += 1
		if verdict == virusDB.Verdict.CLEAN or verdict == virusDB.Verdict.WHITELISTED:
			no_threat_signature_match += 1
		if analysis_incomplete:
			incomplete_analysis += 1

		match verdict:
			virusDB.Verdict.USER, virusDB.Verdict.OFFICIAL:
				threat_matches += 1
				var source := "your signatures" if verdict == virusDB.Verdict.USER else "Fortify definitions"
				item_lines.append("KNOWN THREAT SIGNATURE MATCH")
				item_lines.append("File: %s" % path)
				item_lines.append("Match: %s" % res.get("name", "Unnamed signature"))
				item_lines.append("Source: %s" % source)
				var quarantine_result := ERR_UNCONFIGURED
				if quarantine != null:
					quarantine_result = quarantine.lockFile(path)
				if quarantine_result == OK:
					item_lines.append("Quarantine: succeeded \n")
				else:
					var quarantine_reason := "quarantine tool is unavailable" if quarantine == null else error_string(quarantine_result)
					item_lines.append("Quarantine: failed — %s (code %d)" % [quarantine_reason, quarantine_result])
				GlobalLogger.InfoLog("Known threat signature match: %s (%s, %s)" % [path, res.get("name", "Unnamed signature"), source])
			virusDB.Verdict.WHITELISTED:
				trusted_files += 1
				item_lines.append("TRUSTED FILE — matched your allow list")
				item_lines.append("File: %s" % path)
				item_lines.append("The allow list takes precedence over malware signatures.")
			_:
				if has_heuristic_flags:
					review_recommended += 1
					item_lines.append("REVIEW RECOMMENDED — no known threat signature matched")
					item_lines.append("File: %s" % path)
				elif analysis_incomplete:
					item_lines.append("PARTIAL ANALYSIS — no known threat signature matched")
					item_lines.append("File: %s" % path)
					item_lines.append("One or more heuristic checks could not be completed.")
				else:
					no_indicator_files += 1
					if show_details:
						item_lines.append("NO KNOWN MATCH OR HEURISTIC FLAGS")
						item_lines.append("File: %s" % path)
						item_lines.append("No malware signature match or heuristic warning was found. This is not a guarantee that the file is safe.")
		if show_details and entropy_ok and entropy_result["entropy_level"] == "Empty":
			item_lines.append("File contents: empty; byte randomness could not be measured.")

		if has_heuristic_flags or analysis_incomplete:
			if not findings.is_empty():
				item_lines.append("Suspicious indicators (heuristic; not proof of malware):")
				for finding: Dictionary in findings:
					item_lines.append("  - %s | potential impact: %s | indicator: %s" % [
						finding["category"], finding["severity"], finding["indicator"]
					])
			if high_entropy:
				item_lines.append("File randomness: %.2f / 8.00 (high)" % entropy_result["entropy"])
				item_lines.append("High randomness is common in compressed or encrypted files; it does not confirm malware.")
			if not suspicion_ok:
				item_lines.append("Suspicious indicator check unavailable: %s" % suspicion_result["error"])
			if not entropy_ok:
				item_lines.append("File randomness check unavailable: %s" % entropy_result["error"])

		if show_details and not item_lines.is_empty():
			details.append("\n".join(item_lines))
		if verdict == virusDB.Verdict.CLEAN:
			var log_status := "review recommended" if has_heuristic_flags else "no known threat found"
			GlobalLogger.InfoLog("%s: %s" % [log_status, path])

	var report := PackedStringArray([
		"Virus scan complete",
		"Files selected: %d" % filepaths.size(),
		"Files checked: %d" % files_checked,
		"Known threat signature matches: %d" % threat_matches,
		"Review recommended: %d" % review_recommended,
		"No heuristic warnings: %d" % no_indicator_files,
		"Trusted by your allow list: %d" % trusted_files,
		"Files with no known threat signature match: %d" % no_threat_signature_match,
		"Not scanned: %d" % not_scanned,
		"Heuristic analysis incomplete: %d" % incomplete_analysis,
	])
	if not details.is_empty():
		report.append("")
		report.append("File details")
		for detail in details:
			report.append(detail)
	var output := "\n".join(report) + "\n"
	GlobalLogger.virusLog(output)
	return output

func checkDirectory(directory: String) -> String:
	var paths := PackedStringArray()
	var folders_not_scanned := PackedStringArray()
	_collect_file_paths(directory, paths, folders_not_scanned)

	var report := PackedStringArray(["Folder scan results", "Folder: %s" % directory])
	if paths.is_empty():
		report.append("Files found: 0")
	else:
		report.append(checkVirus(paths).strip_edges())
	if not folders_not_scanned.is_empty():
		report.append("Folders not scanned: %d" % folders_not_scanned.size())
		for folder_error in folders_not_scanned:
			report.append("  - %s" % folder_error)
	return "\n".join(report) + "\n"


func _collect_file_paths(directory: String, paths: PackedStringArray, folders_not_scanned: PackedStringArray) -> void:
	var dir := DirAccess.open(directory)
	if dir == null:
		folders_not_scanned.append("Could not open folder: %s" % directory)
		return

	dir.list_dir_begin()
	while true:
		var file_name := dir.get_next()
		if file_name.is_empty():
			break
		if file_name == "." or file_name == "..":
			continue
		var full_path := directory.path_join(file_name)
		if dir.current_is_dir():
			_collect_file_paths(full_path, paths, folders_not_scanned)
		else:
			paths.append(full_path)
	dir.list_dir_end()

## TODO: remove this function once hash function location gets sorted out
func addFileAsVirus(filepath: String) -> void:
	if database == null:
		toolMain.printToTerminal("Could not add this file: the signature database is unavailable.\n")
		return
	if not FileAccess.file_exists(filepath):
		toolMain.printToTerminal("Could not add this file: it could not be found.\nFile: %s\n" % filepath)
		return
	var hash := hash_file(filepath)
	if hash == "0":
		toolMain.printToTerminal("Could not add this file: empty files cannot be used as threat signatures.\nFile: %s\n" % filepath)
		return

	match database.add_user_hash(hash, "UserAdded." + filepath.get_file()):
		OK:
			toolMain.printToTerminal("Threat signature added\nFuture scans will match this file against your signatures.\nFile: %s\n" % filepath)
		ERR_ALREADY_EXISTS:
			toolMain.printToTerminal("This file is already in your threat signatures.\nFile: %s\n" % filepath)
		var err:
			toolMain.printToTerminal("Could not add the threat signature.\nFile: %s\nTechnical detail: %s (code %d)\n" % [filepath, error_string(err), err])


## Mark a file as safe, even if the official database says otherwise.
func whitelistFile(filepath: String) -> void:
	if database == null:
		toolMain.printToTerminal("Could not trust this file: the signature database is unavailable.\n")
		return
	if not FileAccess.file_exists(filepath):
		toolMain.printToTerminal("Could not trust this file: it could not be found.\nFile: %s\n" % filepath)
		return
	var hash := hash_file(filepath)
	if hash == "0":
		toolMain.printToTerminal("Could not trust this file: empty files cannot be added to the trusted list.\nFile: %s\n" % filepath)
		return

	match database.add_whitelist_hash(hash, "Whitelisted." + filepath.get_file()):
		OK:
			toolMain.printToTerminal("File added to your trusted list\nFuture scans will mark it as trusted.\nFile: %s\n" % filepath)
		ERR_ALREADY_EXISTS:
			toolMain.printToTerminal("This file is already on your trusted list.\nFile: %s\n" % filepath)
		var err:
			toolMain.printToTerminal("Could not add the file to your trusted list.\nFile: %s\nTechnical detail: %s (code %d)\n" % [filepath, error_string(err), err])

func removeUserHash(hex: String) -> bool:
	return database.remove_user_hash(hex)


func removeWhitelistHash(hex: String) -> bool:
	return database.remove_whitelist_hash(hex)


func hash_file(path: String) -> String:
	var data = FileAccess.get_file_as_bytes(path)

	var ctx = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	if data.size() == 0:
		return "0"
	ctx.update(data)

	return ctx.finish().hex_encode()
