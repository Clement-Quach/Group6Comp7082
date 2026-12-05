class_name QuarantineVault
extends RefCounted

const EXT := ".quarantine"
const VAULT_DIR := "user://quarantine"
const STORE_PATH := "user://quarantine_store.json"

# Unix mode bitmask removing all read, write, and execute permissions (0000 octal).
const PERMS_LOCKED := 0
# Unix mode bitmask granting owner read permission (256 decimal = 0400 octal).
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


## Moves a file across paths using rename first, falling back to copy and delete.
##
## If renaming fails (such as across mount points), copies `src` to `dst` and
## deletes `src`, removing `dst` if deleting `src` fails. Returns `OK` on success
## or a Godot `Error` code on failure.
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


## Applies or removes platform-specific access restrictions on a file.
##
## On Windows, toggles read-only and hidden attributes and reverts read-only if
## hiding fails while locking; on Unix-like systems, sets permissions using
## `PERMS_LOCKED` or `PERMS_READABLE`. Returns `OK` or the `Error` code from
## the attribute or permission call.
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


## Moves a file into the vault and locks its permissions, rolling back on lock
## failure.
##
## Calls `move_file` then `set_locked(..., true)`. If locking fails, unlocks and
## moves the file back to `src` before returning the error.
func move_and_lock(src: String, vault: String) -> Error:
	var err := move_file(src, vault)
	if err != OK:
		return err

	err = set_locked(vault, true)
	if err != OK:
		set_locked(vault, false)
		move_file(vault, src)
	return err


## Atomically writes quarantined item metadata to disk via a temporary file.
##
## Serializes `items.values()` to `STORE_PATH + ".tmp"`, flushes, removes any
## existing store file, and renames the temp file into place, cleaning up `.tmp`
## on write, flush, remove, or rename errors.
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


## Loads and sanitizes quarantined item records from the JSON store.
##
## Backs up malformed JSON to `.corrupt` and returns an empty `items`
## dictionary. Drops invalid records or entries missing their vault file,
## re-locks surviving files, and sets `needs_save` to true when entries are
## pruned.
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


## Validates and normalizes a raw dictionary into a quarantined item record.
##
## Requires `id` to be a 32-character hex string and `original_path` to be
## non-empty; otherwise returns an empty `Dictionary` and coerces remaining
## fields to expected types.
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