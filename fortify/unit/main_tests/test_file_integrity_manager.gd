extends GutTest

## Tests for the file-integrity check logic (hash_generator.gd + file_integrity_manager.gd).
##
## Isolation: the manager runs in "release mode" (force_release_mode), so only the local DB
## (user://local_hashes.json) is used and the project DB (res://.../trusted_hashes.json) is never read or
## written. The local DB is backed up before the tests and restored afterwards. All test files and logs
## live in a throw-away folder under user://.

const FIM = preload("res://tools/file_integrity_tools/file_integrity_manager.gd")
const HashGen = preload("res://tools/file_integrity_tools/hash_generator.gd")

# SHA-256 / SHA-1 / MD5 of the text "abc" (well-known test vectors)
const ABC_SHA256 := "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
const ABC_SHA1 := "a9993e364706816aba3e25717850c26c9cd0d89d"
const ABC_MD5 := "900150983cd24fb0d6963f7d28e17f72"

var _dir := ""
var _log := ""
var _db_backup := ""
var _db_existed := false


func before_all() -> void:
	_db_existed = FileAccess.file_exists(FIM.LOCAL_DB_PATH)
	if _db_existed:
		_db_backup = FileAccess.get_file_as_string(FIM.LOCAL_DB_PATH)


func after_all() -> void:
	FIM.force_release_mode = false
	if _db_existed:
		var f := FileAccess.open(FIM.LOCAL_DB_PATH, FileAccess.WRITE)
		f.store_string(_db_backup)
		f.close()
	elif FileAccess.file_exists(FIM.LOCAL_DB_PATH):
		DirAccess.remove_absolute(FIM.LOCAL_DB_PATH)


func before_each() -> void:
	FIM.force_release_mode = true
	_dir = "user://gut_integrity_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_log = _dir + "/test.log"
	DirAccess.make_dir_recursive_absolute(_dir)
	if FileAccess.file_exists(FIM.LOCAL_DB_PATH):
		DirAccess.remove_absolute(FIM.LOCAL_DB_PATH)


func after_each() -> void:
	_remove_tree(_dir)


# ───────────────────────── hashing ─────────────────────────

## Checks SHA-256, SHA-1, and MD5 output against known hashes for the text abc.
func test_hash_matches_known_values_for_all_algorithms() -> void:
	var path := _write("abc.txt", "abc")
	assert_eq(HashGen.generate_hash(path, "sha256"), ABC_SHA256)
	assert_eq(HashGen.generate_hash(path, "sha1"), ABC_SHA1)
	assert_eq(HashGen.generate_hash(path, "md5"), ABC_MD5)


## Verifies supported hash algorithm names are normalized before hashing.
func test_algorithm_name_is_normalised() -> void:
	var path := _write("abc.txt", "abc")
	assert_eq(HashGen.generate_hash(path, "SHA-256"), ABC_SHA256)


## Verifies unsupported algorithms and missing files produce an empty hash.
func test_unknown_algorithm_or_missing_file_gives_empty_hash() -> void:
	var path := _write("abc.txt", "abc")
	assert_eq(HashGen.generate_hash(path, "crc32"), "")
	assert_eq(HashGen.generate_hash(_dir + "/nope.txt", "sha256"), "")


# ───────────────────────── verify_file ─────────────────────────

## Verifies a file absent from the trusted-hash database gets the missing-hash status.
func test_unregistered_file_is_reported_as_missing_trusted_hash() -> void:
	var path := _write("a.txt", "abc")
	var result := FIM.verify_file(path, "sha256")
	assert_eq(result.status, FIM.VerificationStatus.MISSING_TRUSTED_HASH)


## Verifies a registered unchanged file passes integrity checking with the expected hash.
func test_registered_file_is_valid() -> void:
	var path := _write("a.txt", "abc")
	FIM.register_files([path], "sha256")
	var result := FIM.verify_file(path, "sha256")
	assert_eq(result.status, FIM.VerificationStatus.VALID)
	assert_eq(result.computed_hash, ABC_SHA256)


## Verifies changing a registered file produces the tampered status and a different computed hash.
func test_changed_file_is_tampered() -> void:
	var path := _write("a.txt", "abc")
	FIM.register_files([path], "sha256")
	_write("a.txt", "abc changed")
	var result := FIM.verify_file(path, "sha256")
	assert_eq(result.status, FIM.VerificationStatus.TAMPERED)
	assert_ne(result.computed_hash, result.expected_hash)


## Verifies deleting a registered file produces the missing-file status.
func test_deleted_file_is_reported_missing() -> void:
	var path := _write("a.txt", "abc")
	FIM.register_files([path], "sha256")
	DirAccess.remove_absolute(path)
	var result := FIM.verify_file(path, "sha256")
	assert_eq(result.status, FIM.VerificationStatus.MISSING_TRUSTED_HASH)


# ───────────────────────── database keys ─────────────────────────

## Verifies res:// paths remain unchanged when converted to database keys.
func test_res_paths_keep_their_key() -> void:
	assert_eq(FIM.to_db_key("res://tools/a.txt"), "res://tools/a.txt")


## Verifies absolute paths inside the project are converted to res:// database keys.
func test_path_inside_project_becomes_res_key() -> void:
	var abs_path := ProjectSettings.globalize_path("res://tools/a.txt")
	assert_eq(FIM.to_db_key(abs_path), "res://tools/a.txt")


## Verifies external paths remain absolute and use forward slashes as database keys.
func test_path_outside_project_stays_absolute_with_forward_slashes() -> void:
	assert_eq(FIM.to_db_key("C:\\Other\\docs\\a.txt"), "C:/Other/docs/a.txt")


## Verifies release mode saves and loads records through the local database.
func test_release_mode_stores_everything_in_the_local_db() -> void:
	var db := {"res://tools/a.txt": {"algorithm": "sha256", "expected_hash": "x", "last_updated": "t"}}
	assert_true(FIM.save_database(db))
	assert_true(FileAccess.file_exists(FIM.LOCAL_DB_PATH))
	var stored = JSON.parse_string(FileAccess.get_file_as_string(FIM.LOCAL_DB_PATH))
	assert_true(stored.has("res://tools/a.txt"))
	assert_eq(FIM.load_database().keys(), ["res://tools/a.txt"])


## Verifies a missing database loads as empty and saving empty data creates no file.
func test_missing_or_empty_database_is_not_an_error() -> void:
	assert_eq(FIM.load_database(), {})
	assert_true(FIM.save_database({}))
	assert_false(FileAccess.file_exists(FIM.LOCAL_DB_PATH), "empty save must not create a file")


# ───────────────────────── registering folders ─────────────────────────

## Verifies folder collection is recursive and excludes hidden entries.
func test_collect_files_is_recursive_and_skips_hidden_entries() -> void:
	_write("top.txt", "1")
	_write("sub/inner.txt", "2")
	_write("sub/deeper/leaf.txt", "3")
	_write(".hidden/secret.txt", "4")
	var names: Array[String] = []
	for p in FIM.collect_files(_dir):
		names.append(p.trim_prefix(_dir + "/"))
	assert_eq(names, ["sub/deeper/leaf.txt", "sub/inner.txt", "top.txt"])


## Verifies registering a folder adds all contained files without failures.
func test_register_folder_registers_every_file() -> void:
	_write("one.txt", "1")
	_write("sub/two.txt", "2")
	var result := FIM.register_folder(_dir, "sha256")
	assert_eq(result.registered.size(), 2)
	assert_eq(result.failed.size(), 0)
	assert_eq(FIM.load_database().size(), 2)


## Verifies registration separates readable files from missing or unreadable paths.
func test_register_files_reports_unreadable_paths_as_failed() -> void:
	var good := _write("ok.txt", "1")
	var result := FIM.register_files([good, _dir + "/nope.txt"], "sha256")
	assert_eq(result.registered.size(), 1)
	assert_eq(result.failed, [_dir + "/nope.txt"])


# ───────────────────────── full check (what the scheduler runs) ─────────────────────────

## Verifies a full check with no registered records succeeds with exit code 0.
func test_full_check_with_no_records_is_exit_0() -> void:
	var summary := FIM.run_full_check("manual", _log)
	assert_eq(summary.exit_code, 0)
	assert_eq(summary.entries.size(), 0)


## Verifies a full check of unchanged registered files succeeds with exit code 0.
func test_full_check_all_valid_is_exit_0() -> void:
	var a := _write("a.txt", "abc")
	var b := _write("b.txt", "xyz")
	FIM.register_files([a, b], "sha256")
	var summary := FIM.run_full_check("manual", _log)
	assert_eq(summary.valid, 2)
	assert_eq(summary.exit_code, 0)


## Verifies a full check reports tampering and returns exit code 1.
func test_full_check_with_tampered_file_is_exit_1() -> void:
	var a := _write("a.txt", "abc")
	var b := _write("b.txt", "xyz")
	FIM.register_files([a, b], "sha256")
	_write("b.txt", "changed")
	var summary := FIM.run_full_check("scheduled", _log)
	assert_eq(summary.valid, 1)
	assert_eq(summary.tampered, 1)
	assert_eq(summary.exit_code, 1)


## Verifies a full check reports a deleted registered file and returns exit code 1.
func test_full_check_with_deleted_file_is_exit_1() -> void:
	var a := _write("a.txt", "abc")
	FIM.register_files([a], "sha256")
	DirAccess.remove_absolute(a)
	var summary := FIM.run_full_check("scheduled", _log)
	assert_eq(summary.missing, 1)
	assert_eq(summary.exit_code, 1)


## Verifies a full check uses the hash algorithm stored with each record.
func test_full_check_uses_each_records_own_algorithm() -> void:
	var a := _write("a.txt", "abc")
	var b := _write("b.txt", "abc")
	FIM.register_files([a], "md5")
	FIM.register_files([b], "sha1")
	var summary := FIM.run_full_check("manual", _log)
	assert_eq(summary.valid, 2)
	assert_eq(summary.exit_code, 0)


## Verifies a full check log includes run boundaries, the valid result, and its exit code.
func test_full_check_writes_the_log() -> void:
	var a := _write("a.txt", "abc")
	FIM.register_files([a], "sha256")
	FIM.run_full_check("scheduled", _log)
	var text := FileAccess.get_file_as_string(_log)
	assert_true(text.contains("RUN START"))
	assert_true(text.contains("VALID"))
	assert_true(text.contains("RUN END"))
	assert_true(text.contains("exit=0"))


# ───────────────────────── helpers ─────────────────────────

## Writes text to <test folder>/<rel> (creating folders) and returns the full path.
func _write(rel: String, text: String) -> String:
	var path := _dir + "/" + rel
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	return path


func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		var full := path + "/" + name
		if dir.current_is_dir():
			_remove_tree(full)
		else:
			DirAccess.remove_absolute(full)
		name = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)
