extends Node
class_name virusQuarantineTool

const EXT := ".quarantine"
const VAULT_DIR := "user://quarantine"
const STORE_PATH := "user://quarantine_store.json"

const PERMS_LOCKED := 0
const PERMS_OWNER_READ := 256
const PERMS_PRIVATE_FILE := 384
const PERMS_PRIVATE_DIR := 448

const DEFAULT_PAGE_SIZE := 25
const MAX_PAGE_SIZE := 200

var _items: Dictionary = {}
var _loaded := false

func _ready() -> void:
	_ensure_loaded()

func get_count() -> int:
	_ensure_loaded()
	return _items.size()


func is_quarantined(path: String) -> bool:
	_ensure_loaded()
	return not _find_id(_normalize(path)).is_empty()


func get_page(page: int = 0, page_size: int = DEFAULT_PAGE_SIZE) -> Dictionary:
	_ensure_loaded()
	page_size = clampi(page_size, 1, MAX_PAGE_SIZE)
	var total := _items.size()
	var page_count := ceili(float(total) / page_size)
	page = clampi(page, 0, maxi(page_count - 1, 0))

	var ids := _items.keys()
	var out: Array[Dictionary] = []
	var start := page * page_size
	for i in range(start, mini(start + page_size, total)):
		out.append(_public_view(_items[ids[total - 1 - i]]))

	return {
		"items": out,
		"page": page,
		"page_size": page_size,
		"total": total,
		"page_count": page_count,
	}


func lockFile(path: String, reason: String = "") -> Error:
	_ensure_loaded()
	var original := _normalize(path)

	if not FileAccess.file_exists(original):
		return ERR_FILE_NOT_FOUND
	if _is_in_vault(original) or _is_symlink(original):
		return ERR_INVALID_PARAMETER
	if not _find_id(original).is_empty():
		return ERR_ALREADY_EXISTS

	var f := FileAccess.open(original, FileAccess.READ)
	if f == null:
		return ERR_FILE_CANT_READ
	var size := f.get_length()
	f.close()

	var sha := FileAccess.get_sha256(original)
	if sha.is_empty():
		return ERR_FILE_CANT_READ

	var err := _ensure_vault()
	if err != OK:
		return err

	var id := Crypto.new().generate_random_bytes(16).hex_encode()
	var vault := _vault_path(id)
	var perms := FileAccess.get_unix_permissions(original) if _supports_unix_perms() else -1

	_items[id] = {
		"id": id,
		"original_path": original,
		"size": size,
		"sha256": sha,
		"unix_permissions": perms,
		"quarantined_at": Time.get_unix_time_from_system(),
		"reason": reason,
	}
	err = _save()
	if err != OK:
		_items.erase(id)
		return err

	err = _move_file(original, vault)
	if err != OK:
		_items.erase(id)
		_save()
		return err

	err = _protect(vault)
	if err != OK:
		_unprotect(vault)
		if _move_file(vault, original) == OK:
			_items.erase(id)
			_save()
		return err

	return OK


func unlockFile(path: String, verify: bool = true) -> Error:
	_ensure_loaded()
	var id := _find_id(path if _items.has(path) else _normalize(path))
	if id.is_empty():
		return ERR_DOES_NOT_EXIST

	var rec: Dictionary = _items[id]
	var vault := _vault_path(id)
	var original: String = rec.original_path

	if not FileAccess.file_exists(vault):
		_forget(id)
		return ERR_FILE_NOT_FOUND
	if FileAccess.file_exists(original):
		return ERR_ALREADY_EXISTS

	var base_dir := original.get_base_dir()
	if not DirAccess.dir_exists_absolute(base_dir):
		var derr := DirAccess.make_dir_recursive_absolute(base_dir)
		if derr != OK:
			return derr

	var err := _unprotect(vault)
	if err != OK:
		_protect(vault)
		return err

	if verify and not str(rec.sha256).is_empty() and FileAccess.get_sha256(vault) != rec.sha256:
		_protect(vault)
		return ERR_FILE_CORRUPT

	err = _move_file(vault, original)
	if err != OK:
		_protect(vault)
		return err

	if _supports_unix_perms() and int(rec.unix_permissions) >= 0:
		FileAccess.set_unix_permissions(original, int(rec.unix_permissions))

	_forget(id)
	return OK


func _protect(vault: String) -> Error:
	if _supports_unix_perms():
		return FileAccess.set_unix_permissions(vault, PERMS_LOCKED)
	var err := FileAccess.set_read_only_attribute(vault, true)
	return err if err != OK else FileAccess.set_hidden_attribute(vault, true)


func _unprotect(vault: String) -> Error:
	if _supports_unix_perms():
		return FileAccess.set_unix_permissions(vault, PERMS_OWNER_READ)
	var err := FileAccess.set_read_only_attribute(vault, false)
	return err if err != OK else FileAccess.set_hidden_attribute(vault, false)


func _move_file(src: String, dst: String) -> Error:
	if DirAccess.rename_absolute(src, dst) == OK:
		return OK
	if DirAccess.copy_absolute(src, dst) != OK:
		return ERR_CANT_CREATE
	if FileAccess.get_sha256(src) != FileAccess.get_sha256(dst):
		DirAccess.remove_absolute(dst)
		return ERR_FILE_CORRUPT
	if DirAccess.remove_absolute(src) != OK:
		DirAccess.remove_absolute(dst)
		return ERR_CANT_CREATE
	return OK


func _ensure_vault() -> Error:
	var dir := _vault_dir()
	if not DirAccess.dir_exists_absolute(dir):
		var err := DirAccess.make_dir_recursive_absolute(dir)
		if err != OK and err != ERR_ALREADY_EXISTS:
			return err
	if _supports_unix_perms():
		FileAccess.set_unix_permissions(dir, PERMS_PRIVATE_DIR)
	else:
		FileAccess.set_hidden_attribute(dir, true)
	return OK


func _vault_dir() -> String:
	return _normalize(VAULT_DIR)


func _vault_path(id: String) -> String:
	return _vault_dir().path_join(id + EXT)


func _is_in_vault(path: String) -> bool:
	return path.begins_with(_vault_dir() + "/")


func _is_symlink(path: String) -> bool:
	var d := DirAccess.open(path.get_base_dir())
	return d != null and d.is_link(path.get_file())


func _supports_unix_perms() -> bool:
	return OS.get_name() != "Windows"


func _normalize(path: String) -> String:
	return ProjectSettings.globalize_path(path).replace("\\", "/").simplify_path()


func _find_id(path_or_id: String) -> String:
	if _items.has(path_or_id):
		return path_or_id
	var vdir := _vault_dir()
	for id in _items:
		var rec: Dictionary = _items[id]
		if rec.original_path == path_or_id or vdir.path_join(id + EXT) == path_or_id:
			return id
	return ""


func _forget(id: String) -> void:
	_items.erase(id)
	_save()


func _public_view(rec: Dictionary) -> Dictionary:
	var v: Dictionary = rec.duplicate()
	v["name"] = str(rec.original_path).get_file()
	v["vault_path"] = _vault_path(rec.id)
	return v


func _save() -> Error:
	var tmp := STORE_PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify({"items": _items.values()}, "\t"))
	var werr := f.get_error()
	f.close()
	if werr != OK:
		return werr
	if _supports_unix_perms():
		FileAccess.set_unix_permissions(tmp, PERMS_PRIVATE_FILE)
	return DirAccess.rename_absolute(tmp, STORE_PATH)


func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(STORE_PATH):
		return

	var parsed = JSON.parse_string(FileAccess.get_file_as_string(STORE_PATH))
	if not (parsed is Dictionary and parsed.get("items") is Array):
		DirAccess.copy_absolute(STORE_PATH, STORE_PATH + ".corrupt")
		return

	var dirty := false
	for raw in parsed["items"]:
		var rec := _sanitize(raw)
		if rec.is_empty():
			dirty = true
			continue
		var vault := _vault_path(rec.id)
		if not FileAccess.file_exists(vault):
			dirty = true
			continue
		_protect(vault)
		_items[rec.id] = rec
	if dirty:
		_save()


func _sanitize(raw) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var id := str(raw.get("id", ""))
	var orig := str(raw.get("original_path", ""))
	if id.length() != 32 or not id.is_valid_hex_number() or orig.is_empty():
		return {}
	return {
		"id": id,
		"original_path": orig,
		"size": int(raw.get("size", 0)),
		"sha256": str(raw.get("sha256", "")),
		"unix_permissions": int(raw.get("unix_permissions", -1)),
		"quarantined_at": float(raw.get("quarantined_at", 0.0)),
		"reason": str(raw.get("reason", "")),
	}
