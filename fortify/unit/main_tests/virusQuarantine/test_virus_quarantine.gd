extends GutTest

var _quarantine: VirusQuarantineTool
var _source_path := ""
var _store_path := ""
var _old_store_existed := false
var _old_store_contents := ""


func before_each() -> void:
	_quarantine = VirusQuarantineTool.new()
	var unique := "gut_quarantine_%d_%d.txt" % [OS.get_process_id(), Time.get_ticks_usec()]
	_source_path = ProjectSettings.globalize_path("user://" + unique)
	_store_path = ProjectSettings.globalize_path(QuarantineVault.STORE_PATH)
	_old_store_existed = FileAccess.file_exists(_store_path)
	if _old_store_existed:
		_old_store_contents = FileAccess.get_file_as_string(_store_path)


func after_each() -> void:
	for id in _quarantine.get_ids():
		var rec: Dictionary = _quarantine.get_record(id)
		if str(rec.get("original_path", "")) == _source_path:
			var ids: Array[String] = [id]
			_quarantine.delete_files(ids)
			var vault_file := str(rec.get("vault_path", ""))
			if not vault_file.is_empty():
				QuarantineVault.new().set_locked(vault_file, false)
				_remove_absolute_file(vault_file)

	_remove_absolute_file(_source_path)
	if _old_store_existed:
		var store_file := FileAccess.open(_store_path, FileAccess.WRITE)
		if store_file != null:
			store_file.store_string(_old_store_contents)
			store_file.close()
	else:
		_remove_absolute_file(_store_path)
	_quarantine.free()


func test_lock_then_unlock_moves_file_and_preserves_contents() -> void:
	var contents := "quarantine fixture"
	var file := FileAccess.open(_source_path, FileAccess.WRITE)
	file.store_string(contents)
	file.close()

	assert_eq(_quarantine.lock_file(_source_path), OK)
	assert_false(FileAccess.file_exists(_source_path))
	assert_eq(_quarantine.lock_file(_source_path), ERR_FILE_NOT_FOUND)

	var ids := _quarantine.get_ids()
	assert_eq(ids.size(), 1)
	var rec: Dictionary = _quarantine.get_record(ids[0])
	assert_true(FileAccess.file_exists(str(rec.get("vault_path", ""))))

	assert_eq(_quarantine.unlock_files(ids, false), OK)
	assert_true(FileAccess.file_exists(_source_path))
	assert_eq(FileAccess.get_file_as_string(_source_path), contents)
	assert_eq(_quarantine.get_count(), 0)


func test_whitelist_restores_file_and_adds_hash_to_virus_db() -> void:
	var db := virusDB.new()
	db._official = SignatureStore.new(false)
	db._user = SignatureStore.new(false)
	db._whitelist = SignatureStore.new(false)
	_quarantine.virus_db = db

	var contents := "whitelisted fixture"
	var file := FileAccess.open(_source_path, FileAccess.WRITE)
	file.store_string(contents)
	file.close()

	var expected_sha256 := FileAccess.get_sha256(_source_path)
	assert_eq(_quarantine.lock_file(_source_path), OK)

	var ids := _quarantine.get_ids()
	assert_eq(_quarantine.whitelist_files(ids, false), OK)
	assert_true(FileAccess.file_exists(_source_path))
	assert_eq(FileAccess.get_file_as_string(_source_path), contents)
	assert_eq(db.classify(expected_sha256)["verdict"], virusDB.Verdict.WHITELISTED)

	db.free()


func test_unlock_reports_already_exists_when_destination_file_present() -> void:
	var file := FileAccess.open(_source_path, FileAccess.WRITE)
	file.store_string("original")
	file.close()

	assert_eq(_quarantine.lock_file(_source_path), OK)

	var blocker := FileAccess.open(_source_path, FileAccess.WRITE)
	blocker.store_string("blocking file")
	blocker.close()

	var ids := _quarantine.get_ids()
	assert_eq(_quarantine.unlock_files(ids, false), ERR_ALREADY_EXISTS)
	assert_eq(_quarantine.unlock_files(ids, true), OK)
	assert_eq(FileAccess.get_file_as_string(_source_path), "original")


func _remove_absolute_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
