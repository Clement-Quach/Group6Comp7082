class_name virusDB
extends Node

signal db_changed

enum Verdict { CLEAN, WHITELISTED, USER, OFFICIAL }

const REPO_OWNER := "RyanC1"
const REPO_NAME := "malware-hash-db"
# GitHub release tag hosting the manifest and `.vhdb` artifacts.
const RELEASE_TAG := "db-latest"
# Remote release asset filename describing the latest DB build.
const MANIFEST_NAME := "version.json"

const DB_DIR := "user://dbs"
const OFFICIAL_PATH := "user://dbs/official.vhdb"
const USER_PATH := "user://dbs/user.vhdb"
const WHITELIST_PATH := "user://dbs/whitelist.vhdb"
# Staging path for in-progress official DB downloads.
const TMP_PATH := "user://dbs/official.download"
# ConfigFile path tracking last check time and DB version/count.
const STATE_PATH := "user://dbs/official_state.cfg"

# Request timeout in seconds for fetching the small manifest JSON.
const MANIFEST_TIMEOUT := 30.0
# Request timeout in seconds for downloading the official DB file.
const DOWNLOAD_TIMEOUT := 900.0

var _official := SignatureStore.new()
var _user := SignatureStore.new(false)
var _whitelist := SignatureStore.new(false)
var _busy := false


func _init() -> void:
	_official.read_only = true
	_load(_official, OFFICIAL_PATH, "official")
	_load(_user, USER_PATH, "user")
	_load(_whitelist, WHITELIST_PATH, "whitelist")


## Classifies a hash across whitelist, user, and official databases in priority.
##
## Checks `_whitelist`, then `_user`, then `_official`; returns the matching
## entry dictionary with `verdict` set to `Verdict.WHITELISTED`, `Verdict.USER`,
## or `Verdict.OFFICIAL`, or `{"verdict": Verdict.CLEAN}` when unknown.
func classify(hex: String) -> Dictionary:
	var hit := _whitelist.lookup(hex)
	if not hit.is_empty():
		hit["verdict"] = Verdict.WHITELISTED
		return hit

	hit = _user.lookup(hex)
	if not hit.is_empty():
		hit["verdict"] = Verdict.USER
		return hit

	hit = _official.lookup(hex)
	if not hit.is_empty():
		hit["verdict"] = Verdict.OFFICIAL
		return hit

	return {"verdict": Verdict.CLEAN}


## Adds a hash to the user blacklist store, persists it, and emits `db_changed`.
##
## Returns `ERR_UNAUTHORIZED` if read-only, `ERR_INVALID_PARAMETER` if `hex`
## is malformed, `ERR_ALREADY_EXISTS` if already in `_user`, or `OK` on success;
## only emits `db_changed` when `err == OK`.
func add_user_hash(hex: String, sig_name: String = "Blacklisted") -> Error:
	var err := _add_exclusive(_user, USER_PATH, hex, sig_name)
	if err == OK:
		db_changed.emit()
	return err


## Adds a hash to the whitelist store, persists it, and emits `db_changed`.
##
## Returns `ERR_UNAUTHORIZED` if read-only, `ERR_INVALID_PARAMETER` if `hex`
## is malformed, `ERR_ALREADY_EXISTS` if already in `_whitelist`, or `OK` on
## success; only emits `db_changed` when `err == OK`.
func add_whitelist_hash(hex: String, sig_name: String = "Whitelisted") -> Error:
	var err := _add_exclusive(_whitelist, WHITELIST_PATH, hex, sig_name)
	if err == OK:
		db_changed.emit()
	return err


## Removes a hash from the user blacklist store, saves it, and emits `db_changed`.
##
## Returns `ERR_DOES_NOT_EXIST` if the hash is absent, `ERR_UNAUTHORIZED` if
## read-only, or `OK` on success; only emits `db_changed` when `err == OK`.
func remove_user_hash(hex: String) -> Error:
	var err := _remove_and_save(_user, USER_PATH, hex)
	if err == OK:
		db_changed.emit()
	return err


## Removes a hash from the whitelist store, saves it, and emits `db_changed`.
##
## Returns `ERR_DOES_NOT_EXIST` if the hash is absent, `ERR_UNAUTHORIZED` if
## read-only, or `OK` on success; only emits `db_changed` when `err == OK`.
func remove_whitelist_hash(hex: String) -> Error:
	var err := _remove_and_save(_whitelist, WHITELIST_PATH, hex)
	if err == OK:
		db_changed.emit()
	return err


func _remove_and_save(db: SignatureStore, path: String, hex: String) -> Error:
	if not db.remove_hash(hex):
		return ERR_DOES_NOT_EXIST
	return db.save_db(path)


func _add_exclusive(into: SignatureStore, into_path: String, hex: String, sig_name: String) -> Error:
	var err := into.add_hash(hex, sig_name, "user")
	return into.save_db(into_path) if err == OK else err


func size() -> int:
	return _official.size() + _user.size()


func official_size() -> int:
	return _official.size()


func user_size() -> int:
	return _user.size()


func whitelist_size() -> int:
	return _whitelist.size()


func get_whitelist_entries() -> Array[Dictionary]:
	return _whitelist.get_entries()


func get_user_entries() -> Array[Dictionary]:
	return _user.get_entries()


func get_official_version() -> int:
	return int(_read_state("version", 0))


## Formats the official database version timestamp in UTC or `"never"` if zero.
##
## Reads the stored version unix timestamp; returns `"never"` when `0`,
## otherwise an ISO-like UTC datetime string ending with `" UTC"`.
func get_official_version_string() -> String:
	var v := get_official_version()
	if v == 0:
		return "never"
	return Time.get_datetime_string_from_unix_time(v, true) + " UTC"


func get_last_check_time() -> int:
	return int(_read_state("last_check_unix", 0))


## Downloads, validates, and installs an official database update from GitHub.
##
## Requires a non-null `host` inside the scene tree (`ERR_UNCONFIGURED`) and
## prevents concurrent runs (`ERR_BUSY`). Skips unchanged or suspiciously
## shrunk databases unless `force` is true, verifies size and `.vhdb` integrity,
## and returns a status dictionary with `error`, `message`, `updated`,
## `local_version`, and `remote_version`.
func update_official(host: Node, force: bool = false) -> Dictionary:
	if host == null or not host.is_inside_tree():
		return _result(ERR_UNCONFIGURED, "update_official needs a host node inside the scene tree")
	if _busy:
		return _result(ERR_BUSY, "an update is already running")

	_busy = true
	var r := await _update_impl(host, force)
	_busy = false
	_cleanup_tmp()
	return r


func _update_impl(host: Node, force: bool) -> Dictionary:
	var m := await _fetch_manifest(host)
	if m["error"] != OK:
		return _result(m["error"], m["message"])
	var manifest: Dictionary = m["manifest"]
	var remote: int = manifest["version"]
	_write_state({"last_check_unix": int(Time.get_unix_time_from_system())})


	if not force and _official.size() > 0 and remote == get_official_version():
		return _result(OK, "official database is up to date (%s)" % get_official_version_string(), remote)


	if not force and _official.size() > 1000 and manifest["count"] < _official.size() / 2.0:
		return _result(ERR_INVALID_DATA,
			"remote database has %d signatures but we already have %d, refusing to install it" % [manifest["count"], _official.size()],
			remote)

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DB_DIR))

	var dl := await _http_get(host, _url(manifest["file"]), DOWNLOAD_TIMEOUT, TMP_PATH)
	if dl["error"] != OK:
		return _result(dl["error"], dl["message"], remote)


	if _file_size(TMP_PATH) != manifest["size"]:
		return _result(ERR_FILE_CORRUPT, "downloaded file has the wrong size, try again later", remote)
	var err := _official.load_db(TMP_PATH)
	if err != OK:
		return _result(err, "downloaded database failed validation: %s" % error_string(err), remote)


	err = DirAccess.rename_absolute(
		ProjectSettings.globalize_path(TMP_PATH),
		ProjectSettings.globalize_path(OFFICIAL_PATH))
	if err != OK:
		return _result(err, "database loaded but could not be saved to disk: %s" % error_string(err), remote)

	_write_state({"version": remote, "count": manifest["count"]})
	return _result(OK, "official database updated to %s (%d signatures)" % [get_official_version_string(), _official.size()], remote, true)


## Fetches and validates the remote manifest JSON from the release tag.
##
## Returns `{"error": OK, "message": "", "manifest": Dictionary}` with parsed
## `version`, `file`, `size`, and `count`, or an error dictionary on HTTP/JSON
## failure, missing keys, or unexpected file naming (`mb-<digits>.vhdb`).
func _fetch_manifest(host: Node) -> Dictionary:
	var r := await _http_get(host, _url(MANIFEST_NAME), MANIFEST_TIMEOUT)
	if r["error"] != OK:
		return r

	var parsed = JSON.parse_string(r["body"].get_string_from_utf8())
	if not (parsed is Dictionary) \
			or not ["version", "file", "size", "count"].all(func(k): return parsed.has(k)):
		return {"error": ERR_PARSE_ERROR, "message": "version.json is not valid or is missing fields"}

	var name_re := RegEx.create_from_string("^mb-[0-9]+\\.vhdb$")
	if name_re.search(str(parsed["file"])) == null:
		return {"error": ERR_INVALID_DATA, "message": "version.json has an unexpected file name"}

	return {"error": OK, "message": "", "manifest": {
		"version": int(parsed["version"]),
		"file": str(parsed["file"]),
		"size": int(parsed["size"]),
		"count": int(parsed["count"]),
	}}


## Sends an HTTP GET request via a temporary `HTTPRequest` child of `host`.
##
## Caps response body size to 65536 bytes when `dest` is empty, or streams to
## `dest` with threads enabled; returns a status dictionary containing `error`,
## `message`, and `body`.
func _http_get(host: Node, url: String, timeout: float, dest: String = "") -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = timeout
	if dest.is_empty():
		http.body_size_limit = 65536
	else:
		http.download_file = dest
		http.use_threads = true
	host.add_child(http)

	var err := http.request(url)
	if err != OK:
		http.queue_free()
		return {"error": err, "message": "could not start request: %s" % error_string(err)}

	var resp: Array = await http.request_completed
	http.queue_free()

	var check := _check_response(resp[0], resp[1])
	check["body"] = resp[3]
	return check


## Translates HTTPRequest network results and HTTP status codes into error info.
##
## Returns `ERR_TIMEOUT` on timeout, `ERR_FILE_NOT_FOUND` on HTTP 404,
## `ERR_CANT_CONNECT` on other network/HTTP failures, or `OK` on HTTP 200.
func _check_response(net_result: int, code: int) -> Dictionary:
	if net_result == HTTPRequest.RESULT_TIMEOUT:
		return {"error": ERR_TIMEOUT, "message": "request to GitHub timed out"}
	if net_result != HTTPRequest.RESULT_SUCCESS:
		return {"error": ERR_CANT_CONNECT, "message": "network error (HTTPRequest result %d)" % net_result}
	if code == 404:
		return {"error": ERR_FILE_NOT_FOUND,
			"message": "HTTP 404 from GitHub: check REPO_OWNER / REPO_NAME / RELEASE_TAG and that the repo is public and the Action has run"}
	if code != 200:
		return {"error": ERR_CANT_CONNECT, "message": "GitHub returned HTTP %d" % code}
	return {"error": OK, "message": ""}


## Builds a standardized result dictionary for official update operations.
##
## Includes `error`, `message`, `updated`, current `local_version`, and
## `remote_version` for callers inspecting update outcomes.
func _result(err: Error, msg: String, remote_version: int = 0, updated: bool = false) -> Dictionary:
	return {
		"error": err,
		"message": msg,
		"updated": updated,
		"local_version": get_official_version(),
		"remote_version": remote_version,
	}


func _url(file_name: String) -> String:
	return "https://github.com/%s/%s/releases/download/%s/%s" % [REPO_OWNER, REPO_NAME, RELEASE_TAG, file_name]


func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f != null else -1


func _cleanup_tmp() -> void:
	if FileAccess.file_exists(TMP_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_PATH))


func _read_state(key: String, default: Variant) -> Variant:
	var cfg := ConfigFile.new()
	if cfg.load(STATE_PATH) != OK:
		return default
	return cfg.get_value("official", key, default)


func _write_state(values: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.load(STATE_PATH)
	for key in values:
		cfg.set_value("official", key, values[key])
	var err := cfg.save(STATE_PATH)
	if err != OK:
		push_warning("could not save updater state: %s" % error_string(err))


func _load(db: SignatureStore, path: String, label: String) -> void:
	var err := db.load_db(path)
	match err:
		OK:
			print("Loaded %d %s signatures" % [db.size(), label])
		ERR_FILE_NOT_FOUND:
			print("No %s database yet, starting empty" % label)
		_:
			push_error("Failed to load %s DB: %s" % [label, error_string(err)])