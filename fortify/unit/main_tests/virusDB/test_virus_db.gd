extends GutTest

# These are in-memory stores: the tests never call the database's save methods.
func test_classify_uses_whitelist_then_user_then_official_precedence() -> void:
	var database := _new_in_memory_database()
	var whitelist_hash := "a".repeat(64)
	var user_hash := "b".repeat(64)
	var official_hash := "c".repeat(64)

	database._official.add_hash(whitelist_hash, "Official copy", "official", 1)
	database._user.add_hash(whitelist_hash, "User copy", "user", 2)
	database._whitelist.add_hash(whitelist_hash, "Trusted copy", "user", 3)
	database._official.add_hash(user_hash, "Official copy", "official", 1)
	database._user.add_hash(user_hash, "User copy", "user", 2)
	database._official.add_hash(official_hash, "Official only", "official", 1)

	assert_eq(database.classify(whitelist_hash)["verdict"], virusDB.Verdict.WHITELISTED)
	assert_eq(database.classify(user_hash)["verdict"], virusDB.Verdict.USER)
	assert_eq(database.classify(official_hash)["verdict"], virusDB.Verdict.OFFICIAL)
	assert_eq(database.classify("d".repeat(64)), {"verdict": virusDB.Verdict.CLEAN})

	database.free()


func test_add_and_remove_hashes_return_errors_and_emit_db_changed() -> void:
	var database := _new_in_memory_database()
	var user_hash := "1".repeat(64)
	var whitelist_hash := "2".repeat(64)
	var official_hash := "3".repeat(64)

	database._official.add_hash(official_hash, "Official only", "official", 1)
	watch_signals(database)

	assert_eq(database.add_user_hash(user_hash, "PersonalEntry"), OK)
	assert_signal_emit_count(database, "db_changed", 1)

	# Duplicate hash in same store returns ERR_ALREADY_EXISTS and does not emit db_changed
	assert_eq(database.add_user_hash(user_hash, "PersonalEntry"), ERR_ALREADY_EXISTS)
	assert_signal_emit_count(database, "db_changed", 1)

	# Malformed hash returns ERR_INVALID_PARAMETER
	assert_eq(database.add_whitelist_hash("not_a_sha256", "BadHash"), ERR_INVALID_PARAMETER)
	assert_signal_emit_count(database, "db_changed", 1)

	assert_eq(database.add_whitelist_hash(whitelist_hash, "AllowEntry"), OK)
	assert_signal_emit_count(database, "db_changed", 2)

	assert_eq(database.remove_user_hash(user_hash), OK)
	assert_signal_emit_count(database, "db_changed", 3)

	# Removing a missing entry returns ERR_DOES_NOT_EXIST
	assert_eq(database.remove_user_hash(user_hash), ERR_DOES_NOT_EXIST)
	assert_signal_emit_count(database, "db_changed", 3)

	assert_eq(database.remove_whitelist_hash(whitelist_hash), OK)
	assert_signal_emit_count(database, "db_changed", 4)

	# Official entries remain untouched
	assert_eq(database.classify(official_hash)["verdict"], virusDB.Verdict.OFFICIAL)

	database.free()


func test_get_whitelist_and_user_entries_exclude_official() -> void:
	var database := _new_in_memory_database()
	var w_hash := "a".repeat(64)
	var u_hash := "b".repeat(64)
	var o_hash := "c".repeat(64)

	database._official.add_hash(o_hash, "OfficialSig", "official", 100)
	database._whitelist.add_hash(w_hash, "WhitelistSig", "user", 200)
	database._user.add_hash(u_hash, "PersonalSig", "user", 300)

	var whitelist_entries := database.get_whitelist_entries()
	var user_entries := database.get_user_entries()

	assert_eq(whitelist_entries.size(), 1)
	assert_eq(whitelist_entries[0]["hash"], w_hash)
	assert_eq(whitelist_entries[0]["name"], "WhitelistSig")

	assert_eq(user_entries.size(), 1)
	assert_eq(user_entries[0]["hash"], u_hash)
	assert_eq(user_entries[0]["name"], "PersonalSig")

	database.free()


func test_update_rejects_missing_or_detached_host_without_network_access() -> void:
	var database := _new_in_memory_database()
	var result := await database.update_official(null)
	assert_eq(result["error"], ERR_UNCONFIGURED)
	assert_true(result["message"].contains("needs a host node inside the scene tree"))
	assert_false(result["updated"])
	var detached_host := Node.new()
	result = await database.update_official(detached_host)
	assert_eq(result["error"], ERR_UNCONFIGURED)
	assert_true(result["message"].contains("needs a host node inside the scene tree"))
	detached_host.free()
	database.free()


func test_response_validation_distinguishes_success_timeout_and_http_errors() -> void:
	var database := _new_in_memory_database()
	assert_eq(database._check_response(HTTPRequest.RESULT_SUCCESS, 200)["error"], OK)
	assert_eq(database._check_response(HTTPRequest.RESULT_TIMEOUT, 0)["error"], ERR_TIMEOUT)
	assert_eq(database._check_response(HTTPRequest.RESULT_SUCCESS, 404)["error"], ERR_FILE_NOT_FOUND)
	assert_eq(database._check_response(HTTPRequest.RESULT_SUCCESS, 503)["error"], ERR_CANT_CONNECT)
	assert_eq(database._check_response(HTTPRequest.RESULT_CONNECTION_ERROR, 200)["error"], ERR_CANT_CONNECT)
	database.free()


func _new_in_memory_database() -> virusDB:
	var database := virusDB.new()
	database._official = SignatureStore.new(false)
	database._user = SignatureStore.new(false)
	database._whitelist = SignatureStore.new(false)
	return database
