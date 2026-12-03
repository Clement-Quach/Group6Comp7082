extends Node
## Reports local network neighbors and listening ports using operating system tools.
##
## Supports Windows and Linux. These methods read information already exposed by
## the operating system; they do not actively probe other devices or test whether
## a reported port is reachable from another network.
class_name NetworkScanner

## Returns a formatted report of the operating system's local neighbor table.
##
## Runs `arp -a` on Windows or `ip neigh` on Linux, parses recognized entries,
## and includes the raw command output for reference. This table may omit devices
## the computer has not recently seen. Unsupported platforms and command failures
func get_arp_table() -> String:
	var command: String
	var args: PackedStringArray
	match OS.get_name():
		"Windows":
			command = "arp"
			args = ["-a"]
		"Linux":
			command = "ip"
			args = ["neigh"]
		_:
			return "Local device list is available on Windows and Linux.\n"

	var output: Array = []
	var exit_code := OS.execute(command, args, output)
	if exit_code != 0:
		return "Could not read the local device list.\nTechnical detail: %s exited with code %d.\n" % [command, exit_code]
	if output.is_empty():
		return "The operating system returned no local device data.\n"

	var raw := str(output[0]).strip_edges()
	var rows := _parse_neighbors(raw, OS.get_name())
	var lines := PackedStringArray([
		"Local network devices seen by this computer",
		"This list comes from the operating system's neighbor table. It may omit devices the computer has not recently seen."
	])
	if rows.is_empty():
		lines.append("No devices are currently listed.")
	else:
		if OS.get_name() == "Windows":
			lines.append("IP address | MAC address | Entry type")
		else:
			lines.append("IP address | MAC address | Interface | State")
		for row in rows:
			lines.append(row)
	lines.append("")
	lines.append("Technical details (operating system output):")
	lines.append(raw if not raw.is_empty() else "No raw output was returned.")
	return _finish_result("Local network device scan", lines)

## Returns a formatted report of TCP listening ports and UDP local endpoints.
##
## Runs `netstat -ano` on Windows or `ss -tulnp` on Linux, then includes parsed
## entries and the raw command output. Process details depend on what the operating
## system reports and the permissions available to the command. A listed port
## does not by itself indicate that it is reachable from the internet.
func get_open_ports() -> String:
	var command: String
	var args: PackedStringArray
	match OS.get_name():
		"Windows":
			command = "netstat"
			args = ["-ano"]
		"Linux":
			command = "ss"
			args = ["-tulnp"]
		_:
			return "Listening port details are available on Windows and Linux.\n"

	var output: Array = []
	var exit_code := OS.execute(command, args, output)
	if exit_code != 0:
		return "Could not read listening ports.\nTechnical detail: %s exited with code %d.\n" % [command, exit_code]
	if output.is_empty():
		return "The operating system returned no listening port data.\n"

	var raw := str(output[0]).strip_edges()
	var rows := _parse_listening_ports(raw, OS.get_name())
	var lines := PackedStringArray([
		"Listening services on this computer",
		"TCP entries are waiting for connections. UDP entries are bound to local ports. A listed port alone does not mean it is reachable from the internet."
	])
	if rows.is_empty():
		lines.append("No TCP listening ports or UDP endpoints were reported.")
	else:
		lines.append("Protocol | Local address | State | Process or PID")
		for row in rows:
			lines.append(row)
	lines.append("")
	lines.append("Technical details (operating system output):")
	lines.append(raw if not raw.is_empty() else "No raw output was returned.")
	return _finish_result("Listening port scan", lines)


## Parses Windows ARP or Linux neighbor-table output into display rows.
##
## The returned rows contain IP address and available MAC, interface, state, or
## entry-type information. Lines that do not match the platform-specific format
## are skipped.
func _parse_neighbors(raw: String, os_name: String) -> PackedStringArray:
	var rows := PackedStringArray()
	var row_regex := RegEx.new()
	if os_name == "Windows":
		row_regex.compile(r"^\s*((?:\d{1,3}\.){3}\d{1,3})\s+([0-9A-Fa-f-]{17})\s+(\w+)")
		for line in raw.split("\n"):
			var found := row_regex.search(line)
			if found != null:
				rows.append("%s | %s | %s" % [found.get_string(1), found.get_string(2), found.get_string(3)])
	else:
		row_regex.compile(r"^(\S+)\s+dev\s+(\S+)(?:\s+lladdr\s+([0-9A-Fa-f:]{17}))?\s+(\S+)")
		for line in raw.split("\n"):
			var found := row_regex.search(line.strip_edges())
			if found != null:
				var mac := found.get_string(3) if not found.get_string(3).is_empty() else "not reported"
				rows.append("%s | %s | %s | %s" % [found.get_string(1), mac, found.get_string(2), found.get_string(4)])
	return rows

## Parses Windows `netstat` or Linux `ss` output into display rows.
##
## Keeps TCP entries that are listening and UDP entries bound to local ports.
## Includes process or PID details when present in the command output; unrecognized
## and incomplete rows are skipped.
func _parse_listening_ports(raw: String, os_name: String) -> PackedStringArray:
	var rows := PackedStringArray()
	var whitespace := RegEx.new()
	whitespace.compile(r"\s+")
	for line in raw.split("\n"):
		var cleaned := line.strip_edges()
		if cleaned.is_empty():
			continue
		var columns := whitespace.sub(cleaned, " ", true).split(" ", false)
		if os_name == "Windows":
			if columns.size() < 4:
				continue
			var protocol := columns[0].to_upper()
			if protocol.begins_with("TCP"):
				if columns.size() < 5 or columns[3].to_upper() != "LISTENING":
					continue
				rows.append("%s | %s | Listening | PID %s" % [protocol, columns[1], columns[4]])
			elif protocol.begins_with("UDP"):
				rows.append("%s | %s | Bound to local port | PID %s" % [protocol, columns[1], columns[columns.size() - 1]])
		else:
			if columns.size() < 5:
				continue
			var protocol := columns[0].to_upper()
			var state := columns[1].to_upper()
			if protocol.begins_with("TCP") and state != "LISTEN":
				continue
			if not protocol.begins_with("TCP") and not protocol.begins_with("UDP"):
				continue
			var process_details := "not reported"
			for column in columns:
				if column.begins_with("users:"):
					process_details = column.trim_prefix("users:")
					break
			var display_state := "Listening" if protocol.begins_with("TCP") else "Bound to local port (%s)" % state
			rows.append("%s | %s | %s | %s" % [protocol, columns[4], display_state, process_details])
	return rows

## Joins report lines, writes the titled report to the results log, and returns it.
func _finish_result(log_title: String, lines: PackedStringArray) -> String:
	var result := "\n".join(lines) + "\n"
	GlobalLogger.resultLog(log_title + ":\n" + result)
	return result
