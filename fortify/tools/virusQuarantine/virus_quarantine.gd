extends Node
class_name VirusQuarantineTool

signal changed

@export var virus_db: virusDB

var _vault := QuarantineVault.new()
var _items: Dictionary = {}
var _loaded := false

func _ready() -> void:
	_ensure_loaded()

func get_count() -> int:
	_ensure_loaded()
	return _items.size()

func get_ids() -> Array[String]:
	_ensure_loaded()
	var ids: Array[String] = []
	ids.assign(_items.keys())
	return ids

func get_record(id: String) -> Dictionary:
	_ensure_loaded()
	if not _items.has(id):
		return {}
	var view: Dictionary = _items[id].duplicate()
	view["name"] = view.original_path.get_file()
	view["vault_path"] = _vault.vault_path(id)
	return view


func lock_file(path: String, reason: String = "") -> Error:
	_ensure_loaded()
	var original := _vault.normalize(path)

	if not FileAccess.file_exists(original):
		return ERR_FILE_NOT_FOUND
	if original.begins_with(_vault.vault_dir() + "/") or _vault.is_symlink(original) or _is_quarantined(original):
		return ERR_INVALID_PARAMETER

	var f := FileAccess.open(original, FileAccess.READ)
	if f == null:
		return ERR_FILE_CANT_READ
	var size := f.get_length()
	f.close()

	var sha256 := FileAccess.get_sha256(original)
	if sha256.is_empty():
		return ERR_FILE_CANT_READ

	var err := _vault.ensure_vault()
	if err != OK:
		return err

	var id := Crypto.new().generate_random_bytes(16).hex_encode()
	_items[id] = {
		"id": id,
		"original_path": original,
		"size": size,
		"sha256": sha256,
		"unix_permissions": -1 if _vault.is_windows() else FileAccess.get_unix_permissions(original),
		"quarantined_at": Time.get_unix_time_from_system(),
		"reason": reason,
	}

	err = _vault.save_items(_items)
	if err == OK:
		err = _vault.move_and_lock(original, _vault.vault_path(id))
	if err != OK:
		_items.erase(id)
		_vault.save_items(_items)
		return err

	changed.emit()
	return OK


func unlock_files(ids: Array[String], force_overwrite: bool = false) -> Error:
	return _process_batch(ids, func(id: String) -> Error:
		return _unlock_single(id, force_overwrite)
	)


func whitelist_files(ids: Array[String], force_overwrite: bool = false) -> Error:
	return _process_batch(ids, func(id: String) -> Error:
		return _whitelist_single(id, force_overwrite)
	)


func delete_files(ids: Array[String]) -> Error:
	return _process_batch(ids, _delete_single)


func _process_batch(ids: Array[String], action: Callable) -> Error:
	_ensure_loaded()
	var first_err := OK
	var count_before := _items.size()
	var seen: Dictionary = {}

	for id in ids:
		if seen.has(id):
			continue
		seen[id] = true

		var err: Error = action.call(id) if _items.has(id) else ERR_DOES_NOT_EXIST
		if err != OK and first_err == OK:
			first_err = err

	if _items.size() != count_before:
		var save_err := _vault.save_items(_items)
		if save_err != OK and first_err == OK:
			first_err = save_err
		changed.emit()

	return first_err


func _whitelist_single(id: String, force_overwrite: bool = false) -> Error:
	var rec: Dictionary = _items[id].duplicate()
	var err := _unlock_single(id, force_overwrite)
	if err != OK:
		return err

	var file_hash := str(rec.get("sha256", ""))
	if virus_db != null and not file_hash.is_empty():
		var file_name := str(rec.get("original_path", "")).get_file()
		var sig_name := "Whitelist:%s" % file_name if not file_name.is_empty() else "Whitelisted"
		var db_err: Error = virus_db.add_whitelist_hash(file_hash, sig_name)
		if db_err != OK and db_err != ERR_ALREADY_EXISTS:
			push_warning("VirusQuarantineTool: Failed to add whitelist hash: %s" % error_string(db_err))
			return db_err

	return OK

func _unlock_single(id: String, force_overwrite: bool = false) -> Error:
	var rec: Dictionary = _items[id]
	var vault := _vault.vault_path(id)
	var original: String = rec.original_path

	if not FileAccess.file_exists(vault):
		_items.erase(id) # stale record
		return ERR_FILE_NOT_FOUND

	var exists_at_dest := FileAccess.file_exists(original)
	if exists_at_dest and not force_overwrite:
		return ERR_ALREADY_EXISTS

	var err := _vault.set_locked(vault, false)
	if err == OK:
		var current_hash := FileAccess.get_sha256(vault)
		if current_hash.is_empty() or current_hash != rec.sha256:
			err = ERR_FILE_CORRUPT

	if err != OK:
		_vault.set_locked(vault, true)
		return err

	DirAccess.make_dir_recursive_absolute(original.get_base_dir())

	if exists_at_dest and force_overwrite:
		var rm_err := DirAccess.remove_absolute(original)
		if rm_err != OK:
			_vault.set_locked(vault, true)
			return rm_err

	err = _vault.move_file(vault, original)
	if err != OK:
		_vault.set_locked(vault, true)
		return err

	if not _vault.is_windows() and int(rec.unix_permissions) >= 0:
		FileAccess.set_unix_permissions(original, int(rec.unix_permissions))

	_items.erase(id)
	return OK


func _delete_single(id: String) -> Error:
	var vault := _vault.vault_path(id)
	if FileAccess.file_exists(vault):
		var err := _vault.set_locked(vault, false)
		if err == OK:
			err = DirAccess.remove_absolute(vault)
		if err != OK:
			_vault.set_locked(vault, true)
			return err

	_items.erase(id)
	return OK


func _is_quarantined(path: String) -> bool:
	for rec in _items.values():
		if rec.original_path == path:
			return true
	return false


func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true

	var loaded := _vault.load_items()
	_items = loaded["items"]
	if loaded["needs_save"]:
		_vault.save_items(_items)
