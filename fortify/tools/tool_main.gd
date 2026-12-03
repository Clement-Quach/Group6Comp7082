extends Node
##The main controller of system. All tools are children of tool_main and are attatched via export.
##Its primary job is a connector between the GUI and the tool. It takes user input and morphs it into
##something the tool can use.
class_name tool_main

##Establishes a signal for the GUI to listen to.
signal terminal_printed(text: String)

@onready var fileDialogManager: FileDialogManager = $FileDialogManager

@export var aiManager: AIManager
@export var encryptor: Encryptor
@export var fileBackup: fileBackupManager
@export var networkScanner: NetworkScanner
@export var metricsTool: PerformanceMetrics
@export var virusCheck: virusCheckTool
@export var virusDatabase: virusDB
@export var virusQuarantine: VirusQuarantineTool


##prints the input string "text" to the terminal by signal.
func printToTerminal(text: String) -> void:
	terminal_printed.emit(text)


##helper function to hash a file for tools that require it
func hash_file(path: String) -> String:
	var data = FileAccess.get_file_as_bytes(path)

	var ctx = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	if data.size() == 0:
		return "0"
	ctx.update(data)

	return ctx.finish().hex_encode()



#VIRUS CHECK SECTION START ============================
func checkForVirus() -> void:
	var result: Dictionary = await fileDialogManager.openDialog(
		FileDialog.FILE_MODE_OPEN_FILES,
		[""]
	)

	if result["cancelled"]:
		return

	var paths: PackedStringArray = result["paths"]
	printToTerminal(virusCheck.checkVirus(paths))
	
func checkDirForVirus() -> void:
	var result: Dictionary = await fileDialogManager.openDialog(
		FileDialog.FILE_MODE_OPEN_DIR
	)

	if result["cancelled"]:
		return

	var path: String = result["path"]
	printToTerminal(virusCheck.checkDirectory(path))
#VIRUS CHECK SECTION END ============================
	
#VIRUS DATABASE SECTION START ============================
func connectVirusDbChanged(callable: Callable) -> void:
	if virusDatabase != null and not virusDatabase.db_changed.is_connected(callable):
		virusDatabase.db_changed.connect(callable)

func disconnectVirusDbChanged(callable: Callable) -> void:
	if virusDatabase != null and virusDatabase.db_changed.is_connected(callable):
		virusDatabase.db_changed.disconnect(callable)

func getWhitelistEntries() -> Array[Dictionary]:
	return virusDatabase.get_whitelist_entries() if virusDatabase != null else []

func getPersonalDbEntries() -> Array[Dictionary]:
	return virusDatabase.get_user_entries() if virusDatabase != null else []

func addWhitelistHash(hex: String, sig_name: String = "Whitelisted") -> Error:
	return virusDatabase.add_whitelist_hash(hex, sig_name) if virusDatabase != null else ERR_UNCONFIGURED

func addPersonalDbHash(hex: String, sig_name: String = "UserAdded") -> Error:
	return virusDatabase.add_user_hash(hex, sig_name) if virusDatabase != null else ERR_UNCONFIGURED

func removeWhitelistHash(hex: String) -> Error:
	return virusDatabase.remove_whitelist_hash(hex)

func removePersonalDbHash(hex: String) -> Error:
	return virusDatabase.remove_user_hash(hex)
	
func addFileAsVirus() -> Error:
	var result: Dictionary = await fileDialogManager.openDialog(
		FileDialog.FILE_MODE_OPEN_FILE,
		[""]
	)

	if result.get("cancelled", true):
		return ERR_SKIP

	var path := str(result.get("path", ""))
	if path.is_empty():
		return ERR_FILE_NOT_FOUND
	if virusDatabase == null:
		return ERR_UNCONFIGURED

	return virusDatabase.add_user_hash(hash_file(path))


func addFileAsException() -> Error:
	var result: Dictionary = await fileDialogManager.openDialog(
		FileDialog.FILE_MODE_OPEN_FILE,
		[""]
	)

	if result.get("cancelled", true):
		return ERR_SKIP

	var path := str(result.get("path", ""))
	if path.is_empty():
		return ERR_FILE_NOT_FOUND
	if virusDatabase == null:
		return ERR_UNCONFIGURED

	return virusDatabase.add_whitelist_hash(hash_file(path))

func updateDefinitions() -> void:
	printToTerminal("Attempting to pull definition updates\n")
	var r: Dictionary = await virusDatabase.update_official(self, false)
	if r["error"] != OK:
		GlobalLogger.InfoLog("database update failed: " + r["message"] + "\n")
		printToTerminal("database update failed: " + r["message"] + "\n")
	else:
		GlobalLogger.InfoLog(r["message"] + "\n")
		printToTerminal(r["message"] + "\n")
#VIRUS DATABASE SECTION END ============================

#VIRUS QUARANTINE SECTION START ============================
func connectQuarantineChanged(callable: Callable) -> void:
	if not virusQuarantine.changed.is_connected(callable):
		virusQuarantine.changed.connect(callable)
		
func disconnectQuarantineChanged(callable: Callable) -> void:
	if virusQuarantine.changed.is_connected(callable):
		virusQuarantine.changed.disconnect(callable)

func getQuarantineCount() -> int:
	return virusQuarantine.get_count()

func getQuarantineIds() -> Array[String]:
	return virusQuarantine.get_ids()

func getQuarantineRecord(id: String) -> Dictionary:
	return virusQuarantine.get_record(id)

func lockQuarantineFile(path: String, reason: String = "") -> Error:
	return virusQuarantine.lock_file(path, reason)

func unlockQuarantineFiles(ids: Array[String], force_overwrite: bool = false) -> Error:
	return virusQuarantine.unlock_files(ids, force_overwrite)

func deleteQuarantineFiles(ids: Array[String]) -> Error:
	return virusQuarantine.delete_files(ids)

func whitelistQuarantineFiles(ids: Array[String], force_overwrite: bool = false) -> Error:
	return virusQuarantine.whitelist_files(ids, force_overwrite)


func lockFile() -> void:
	if fileDialogManager == null:
		return
	var result: Dictionary = await fileDialogManager.openDialog(
		FileDialog.FILE_MODE_OPEN_FILE,
		[""]
	)
	if result.get("cancelled", true):
		return
	var path := str(result.get("path", ""))
	if not path.is_empty():
		lockQuarantineFile(path)

#VIRUS QUARANTINE SECTION END ============================

#PERFORMANCE METRICS SECTION START ============================
func connectMetricsUpdated(cb: Callable) -> void:
	if not metricsTool.updated.is_connected(cb):
		metricsTool.updated.connect(cb)

func disconnectMetricsUpdated(cb: Callable) -> void:
	if metricsTool.updated.is_connected(cb):
		metricsTool.updated.disconnect(cb)

func isMetricsUnavailable() -> bool:
	return metricsTool.is_unavailable()

func acceptMetricsAsNormal() -> void:
		metricsTool.accept_current_as_normal()

func getShortMetricSamples() -> Array[Dictionary]:
	return metricsTool.short_samples

func getLongMetricSamples() -> Array[Dictionary]:
	return metricsTool.long_samples

func getMetricStatus() -> Dictionary:
	return metricsTool.status
#PERFORMANCE METRICS SECTION END ============================


#AI SECTION START ========================
# sends the prompt to the ai manager, and prints the results
func askAI(prompt: String) -> void:
	if prompt.strip_edges().is_empty():
		printToTerminal("type a question first\n")
		return

	printToTerminal("you: " + prompt + "\nthinking...\n")
	var answer: String = await aiManager.ask(prompt)
	printToTerminal("AI: " + answer + "\n\n")
	
# runs the runFullScan 
# then sends the reuslts to the generateReport function of the aiManager
# then prints the ai generated to the terminal
func generateReport() -> void:
	var results: Dictionary = runFullScan()

	var scan_results := """
	Network Scan:
	%s

	Port Scan:
	%s
	""" % [results["network"], results["ports"]]

	scan_results = scan_results.strip_edges()

	var report = await aiManager.generateReport(scan_results)

	printToTerminal("--- Scan report ---\n" + report + "\n\n")
	

# Calls the generateVirusReport from the ai manager, and prints the results to the terminal
func generateVirusReport() -> void:
	printToTerminal("generating virus scan report...\n")
	var report: String = await aiManager.generateVirusReport()
	printToTerminal("--- Virus scan report ---\n" + report + "\n\n")

#FILE BACKUP SECTION START =======================
func compressFile():
	var result: Dictionary = await fileDialogManager.openDialog(
		FileDialog.FILE_MODE_OPEN_FILE
	)

	if result["cancelled"]:
		printToTerminal("file backup cancelled")
		return

	fileBackup.create_backup(result["path"])
	
#restores a file
func decompressFile():
	var result: Dictionary = await fileDialogManager.openDialog(
		FileDialog.FILE_MODE_OPEN_FILE
	)

	if result["cancelled"]:
		return

	var path: String = result["path"]

	if path.get_extension().to_lower() == "bak":
		printToTerminal("Cannot select .bak files for this operation.\n")
		return

	fileBackup.restore_by_backup(path)

#takes a backup and unzips it into a new copy of the backup. used for if you have a backup and no original
func unpackFile():
	var result: Dictionary = await fileDialogManager.openDialog(
		FileDialog.FILE_MODE_OPEN_FILE,
		["*.bak_*"]
	)

	if result["cancelled"]:
		return

	fileBackup.restore_from_backup(result["path"])


#FILE BACKUP SECTION END =========================

#NETWORK SCAN SECTION START
func networkScan():
	printToTerminal(networkScanner.get_arp_table())
	
func portScan():
	printToTerminal(networkScanner.get_open_ports())
	
# runs a full scan, including the network and port scans, to use for ai scan summary
func runFullScan() -> Dictionary:
	var port_results = networkScanner.get_open_ports()
	var network_results = networkScanner.get_arp_table()

	return {
		"network": network_results,
		"ports": port_results
	}

#NETWORK SCAN SECTION END


#ENCRYPTION SECTION START
##function to encrypt a file and make a copy with the same name in the same directory but ending in .fencrypt
##password:String, the password key to lock the file
func encrypt(password: String):
	var result: Dictionary = await fileDialogManager.openDialog(
		FileDialog.FILE_MODE_OPEN_FILE
	)

	if result["cancelled"]:
		return

	var path: String = result["path"]
	encryptor.encrypt_file(path, password, path + ".fencrypt")
	
##function to decrypt a file and move the decrypted content to a file of the same name in the same directory but ending in .dat
##password:String, the password key to unlock the file
func decrypt(password: String):
	var result: Dictionary = await fileDialogManager.openDialog(
		FileDialog.FILE_MODE_OPEN_FILE
	)

	if result["cancelled"]:
		return

	var path: String = result["path"]
	encryptor.decrypt_file(path, password, path + ".dat")

##function to encrypt a file and replace the contents of that file with the encrypted messaged
##password:String, the password key to lock the file
func encrypt_in_place(password: String):
	var result: Dictionary = await fileDialogManager.openDialog(
		FileDialog.FILE_MODE_OPEN_FILE
	)

	if result["cancelled"]:
		return

	encryptor.encrypt_file(result["path"], password)
##function to decrypt a file and replace the contents of that file with the decrypted message
##password:String, the password key to unlock the file
func decrypt_in_place(password: String):
	var result: Dictionary = await fileDialogManager.openDialog(
		FileDialog.FILE_MODE_OPEN_FILE
	)

	if result["cancelled"]:
		return

	encryptor.decrypt_file(result["path"], password)
