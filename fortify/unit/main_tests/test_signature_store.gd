extends GutTest

var _store: SignatureStore
var _db_path := ""


func before_each() -> void:
	_store = SignatureStore.new(false)
	_db_path = "user://gut_signature_store_%d_%d.vhdb" % [OS.get_process_id(), Time.get_ticks_usec()]


func after_each() -> void:
	_remove_path(_db_path)
	_remove_path(_db_path + ".tmp")


func test_add_lookup_duplicate_and_remove() -> void:
	var hash := "a".repeat(64)
	assert_eq(_store.add_hash(hash, "Example", "unit-test", 123), OK)
	assert_eq(_store.add_hash(hash, "Duplicate"), ERR_ALREADY_EXISTS)
	assert_true(_store.has_hash(hash))
	assert_eq(_store.lookup(hash), {"name": "Example", "source": "unit-test", "added": 123})

	assert_true(_store.remove_hash(hash))
	assert_false(_store.has_hash(hash))
	assert_eq(_store.size(), 0)


func test_read_only_store_and_malformed_hash_are_rejected() -> void:
	var read_only := SignatureStore.new()
	assert_eq(read_only.add_hash("b".repeat(64), "Example"), ERR_UNAUTHORIZED)
	assert_eq(_store.add_hash("short", "Example"), ERR_INVALID_PARAMETER)
	assert_eq(_store.size(), 0)


func test_save_and_load_round_trip_preserves_entry() -> void:
	var hash := "c".repeat(64)
	assert_eq(_store.add_hash(hash, "Saved signature", "test", 456), OK)
	assert_eq(_store.save_db(_db_path), OK)

	var loaded := SignatureStore.new()
	assert_eq(loaded.load_db(_db_path), OK)
	assert_eq(loaded.lookup(hash), {"name": "Saved signature", "source": "test", "added": 456})


func test_removing_one_hash_preserves_other_entries() -> void:
	var first_hash := "a".repeat(64)
	var middle_hash := "a".repeat(62) + "bb"
	var last_hash := "a".repeat(62) + "cc"
	assert_eq(_store.add_hash(first_hash, "First"), OK)
	assert_eq(_store.add_hash(middle_hash, "Middle"), OK)
	assert_eq(_store.add_hash(last_hash, "Last"), OK)

	assert_true(_store.remove_hash(middle_hash))

	assert_true(_store.has_hash(first_hash))
	assert_true(_store.has_hash(last_hash))
	assert_false(_store.has_hash(middle_hash))
	assert_eq(_store.lookup(last_hash)["name"], "Last")
	assert_eq(_store.size(), 2)


func test_empty_store_can_be_saved_and_loaded() -> void:
	assert_eq(_store.save_db(_db_path), OK)
	var loaded := SignatureStore.new()

	assert_eq(loaded.load_db(_db_path), OK)
	assert_eq(loaded.size(), 0)
	assert_true(loaded.lookup("e".repeat(64)).is_empty())


func test_corrupt_checksum_does_not_replace_loaded_entries() -> void:
	var saved_hash := "f".repeat(64)
	var retained_hash := "d".repeat(64)
	assert_eq(_store.add_hash(saved_hash, "Saved"), OK)
	assert_eq(_store.save_db(_db_path), OK)

	var loaded := SignatureStore.new(false)
	assert_eq(loaded.add_hash(retained_hash, "Keep this entry"), OK)
	var bytes := FileAccess.get_file_as_bytes(_db_path)
	bytes[bytes.size() - 1] = bytes[bytes.size() - 1] ^ 1
	var corrupt_file := FileAccess.open(_db_path, FileAccess.WRITE)
	corrupt_file.store_buffer(bytes)
	corrupt_file.close()

	assert_eq(loaded.load_db(_db_path), ERR_FILE_CORRUPT)
	assert_true(loaded.has_hash(retained_hash))
	assert_false(loaded.has_hash(saved_hash))
	assert_eq(loaded.size(), 1)


func _remove_path(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
