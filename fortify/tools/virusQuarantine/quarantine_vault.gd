class_name QuarantineVault
extends RefCounted

const EXT := ".quarantine"
const VAULT_DIR := "user://quarantine"
const STORE_PATH := "user://quarantine_store.json"

const PERMS_LOCKED := 0
const PERMS_READABLE := 256

func vault_dir() -> String:
	return normalize(VAULT_DIR)

func vault_path(id: String) -> String:
	return vault_dir().path_join(id + EXT)

func store_path() -> String:
	return normalize(STORE_PATH)

func normalize(path: String) -> String:
	return ProjectSettings.globalize_path(path).replace("\\", "/").simplify_path()

func is_windows() -> bool:
	return OS.get_name() == "Windows"

func is_symlink(path: String) -> bool:
	var dir := DirAccess.open(path.get_base_dir())
	return dir != null and dir.is_link(path.get_file())


func ensure_vault() -> Error:
	var dir := vault_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	return OK if DirAccess.dir_exists_absolute(dir) else ERR_CANT_CREATE


func move_file(src: String, dst: String) -> Error:
	if DirAccess.rename_absolute(src, dst) == OK:
		return OK

	var err := DirAccess.copy_absolute(src, dst)
	if err != OK:
		return err
	err = DirAccess.remove_absolute(src)
	if err != OK:
		DirAccess.remove_absolute(dst)
	return err


func set_locked(path: String, locked: bool) -> Error:
	if is_windows():
		var ro_err := FileAccess.set_read_only_attribute(path, locked)
		if ro_err != OK:
			return ro_err
		var hid_err := FileAccess.set_hidden_attribute(path, locked)
		if hid_err != OK and locked:
			FileAccess.set_read_only_attribute(path, false)
		return hid_err
	return FileAccess.set_unix_permissions(path, PERMS_LOCKED if locked else PERMS_READABLE)


func move_and_lock(src: String, vault: String) -> Error:
	var err := move_file(src, vault)
	if err != OK:
		return err

	err = set_locked(vault, true)
	if err != OK:
		set_locked(vault, false)
		move_file(vault, src)
	return err


func save_items(items: Dictionary) -> Error:
	var store := store_path()
	var tmp := store + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()

	f.store_string(JSON.stringify({"items": items.values()}, "\t"))
	f.flush()
	var err := f.get_error()
	f.close()
	if err != OK:
		DirAccess.remove_absolute(tmp)
		return err

	if FileAccess.file_exists(store):
		var rm_err := DirAccess.remove_absolute(store)
		if rm_err != OK:
			DirAccess.remove_absolute(tmp)
			return rm_err

	var rename_err := DirAccess.rename_absolute(tmp, store)
	if rename_err != OK:
		DirAccess.remove_absolute(tmp)
	return rename_err


# Returns {"items": Dictionary, "needs_save": bool}
func load_items() -> Dictionary:
	var result := {"items": {}, "needs_save": false}
	var store := store_path()
	if not FileAccess.file_exists(store):
		return result

	var parsed = JSON.parse_string(FileAccess.get_file_as_string(store))
	if not (parsed is Dictionary and parsed.get("items") is Array):
		DirAccess.copy_absolute(store, store + ".corrupt")
		return result

	var items: Dictionary = {}
	var pruned := false
	for raw in parsed["items"]:
		var rec := _sanitize_record(raw)
		if rec.is_empty():
			pruned = true
			continue
		var vault := vault_path(rec.id)
		if not FileAccess.file_exists(vault):
			pruned = true
			continue
		set_locked(vault, true)
		items[rec.id] = rec

	result["items"] = items
	result["needs_save"] = pruned
	return result


func _sanitize_record(raw) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var id := str(raw.get("id", ""))
	var original := str(raw.get("original_path", ""))
	if id.length() != 32 or not id.is_valid_hex_number() or original.is_empty():
		return {}
	return {
		"id": id,
		"original_path": original,
		"size": int(raw.get("size", 0)),
		"sha256": str(raw.get("sha256", "")),
		"unix_permissions": int(raw.get("unix_permissions", -1)),
		"quarantined_at": float(raw.get("quarantined_at", 0.0)),
		"reason": str(raw.get("reason", "")),
	}
