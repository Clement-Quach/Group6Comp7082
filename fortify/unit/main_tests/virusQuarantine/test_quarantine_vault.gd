extends GutTest

var _vault: QuarantineVault
var _src_path := ""
var _dst_path := ""
var _store_path := ""
var _old_store_existed := false
var _old_store_contents := ""


func before_each() -> void:
	_vault = QuarantineVault.new()
	var suffix := "%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_src_path = ProjectSettings.globalize_path("user://gut_vault_src_%s.txt" % suffix).replace("\\", "/").simplify_path()
	_dst_path = ProjectSettings.globalize_path("user://gut_vault_dst_%s.txt" % suffix).replace("\\", "/").simplify_path()
	_store_path = _vault.store_path()

	_old_store_existed = FileAccess.file_exists(_store_path)
	if _old_store_existed:
		_old_store_contents = FileAccess.get_file_as_string(_store_path)


func after_each() -> void:
	_remove_file(_src_path)
	_remove_file(_dst_path)

	var vault_file := _vault.vault_path("gut_test_" + str(OS.get_process_id()))
	if FileAccess.file_exists(vault_file):
		_vault.set_locked(vault_file, false)
		_remove_file(vault_file)

	if _old_store_existed:
		var f := FileAccess.open(_store_path, FileAccess.WRITE)
		if f != null:
			f.store_string(_old_store_contents)
			f.close()
	else:
		_remove_file(_store_path)
		_remove_file(_store_path + ".tmp")
		_remove_file(_store_path + ".corrupt")


func test_ensure_vault_and_paths() -> void:
	assert_eq(_vault.ensure_vault(), OK)
	assert_true(DirAccess.dir_exists_absolute(_vault.vault_dir()))
	assert_true(_vault.vault_path("abc123").ends_with("/abc123" + QuarantineVault.EXT))
	assert_true(_vault.store_path().ends_with("quarantine_store.json"))


func test_move_file_moves_and_removes_source() -> void:
	var f := FileAccess.open(_src_path, FileAccess.WRITE)
	f.store_string("vault payload")
	f.close()

	assert_eq(_vault.move_file(_src_path, _dst_path), OK)
	assert_false(FileAccess.file_exists(_src_path))
	assert_true(FileAccess.file_exists(_dst_path))
	assert_eq(FileAccess.get_file_as_string(_dst_path), "vault payload")


func test_set_locked_and_move_and_lock() -> void:
	assert_eq(_vault.ensure_vault(), OK)
	var f := FileAccess.open(_src_path, FileAccess.WRITE)
	f.store_string("sensitive content")
	f.close()

	var vault_file := _vault.vault_path("gut_test_" + str(OS.get_process_id()))
	assert_eq(_vault.move_and_lock(_src_path, vault_file), OK)
	assert_false(FileAccess.file_exists(_src_path))
	assert_true(FileAccess.file_exists(vault_file))

	assert_eq(_vault.set_locked(vault_file, false), OK)
	assert_eq(FileAccess.get_file_as_string(vault_file), "sensitive content")


func test_save_and_load_items_round_trip() -> void:
	assert_eq(_vault.ensure_vault(), OK)
	var valid_id := "0123456789abcdef0123456789abcdef"
	var vault_file := _vault.vault_path(valid_id)
	var f := FileAccess.open(vault_file, FileAccess.WRITE)
	f.store_string("locked bytes")
	f.close()

	var items := {
		valid_id: {
			"id": valid_id,
			"original_path": _src_path,
			"size": 12,
			"sha256": "a".repeat(64),
			"unix_permissions": 420,
			"quarantined_at": 1700000000,
			"reason": "test",
		}
	}

	assert_eq(_vault.save_items(items), OK)
	var loaded := _vault.load_items()
	assert_false(loaded["needs_save"])
	assert_true(loaded["items"].has(valid_id))
	assert_eq(loaded["items"][valid_id]["original_path"], _src_path)

	_vault.set_locked(vault_file, false)
	_remove_file(vault_file)


func test_load_items_prunes_missing_vault_file_and_invalid_records() -> void:
	var bad_store := FileAccess.open(_store_path, FileAccess.WRITE)
	bad_store.store_string(JSON.stringify({
		"items": [
			{"id": "not-hex", "original_path": _src_path},
			{"id": "fedcba9876543210fedcba9876543210", "original_path": _src_path},
		]
	}))
	bad_store.close()

	var loaded := _vault.load_items()
	assert_eq(loaded["items"].size(), 0)
	assert_true(loaded["needs_save"])


func test_load_items_backs_up_corrupt_json() -> void:
	var bad_store := FileAccess.open(_store_path, FileAccess.WRITE)
	bad_store.store_string("[1, 2, 3]")
	bad_store.close()

	var loaded := _vault.load_items()
	assert_eq(loaded["items"].size(), 0)
	assert_true(FileAccess.file_exists(_store_path + ".corrupt"))

func _remove_file(path: String) -> void:
	if not path.is_empty() and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
