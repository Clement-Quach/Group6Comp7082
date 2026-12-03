extends GutTest
## Tests network scan reporting and parsing of Windows and Linux command output.

var _scanner: NetworkScanner


func before_each() -> void:
	_scanner = NetworkScanner.new()
	add_child(_scanner)


func after_each() -> void:
	_scanner.free()


# These smoke tests exercise the OS commands; parser tests below use fixed
# Windows and Linux output so their expectations do not depend on this host.
## Smoke-tests the neighbor-table command and verifies it returns non-empty text or a handled status message.
func test_arp_scan_returns_output_or_a_handled_status_message() -> void:
	var result := _scanner.get_arp_table()
	assert_true(result is String)
	assert_false(result.strip_edges().is_empty())


## Smoke-tests the listening-port command and verifies it returns non-empty text or a handled status message.
func test_port_scan_returns_output_or_a_handled_status_message() -> void:
	var result := _scanner.get_open_ports()
	assert_true(result is String)
	assert_false(result.strip_edges().is_empty())


## Verifies the Windows neighbor parser skips headers and formats recognized entries.
func test_windows_neighbor_parser_ignores_headers_and_normalizes_rows() -> void:
	var raw := "Interface: 192.168.1.10 --- 0xa\n  Internet Address      Physical Address      Type\n  192.168.1.1           aa-bb-cc-dd-ee-ff     dynamic\n"
	var rows := _scanner._parse_neighbors(raw, "Windows")
	assert_eq(rows, PackedStringArray(["192.168.1.1 | aa-bb-cc-dd-ee-ff | dynamic"]))


## Verifies the Linux neighbor parser preserves interface and state, including rows without a MAC address.
func test_linux_neighbor_parser_keeps_interface_and_state() -> void:
	var raw := "192.168.1.1 dev wlan0 lladdr aa:bb:cc:dd:ee:ff REACHABLE\nfe80::1 dev wlan0 STALE\n"
	var rows := _scanner._parse_neighbors(raw, "Linux")
	assert_eq(rows, PackedStringArray([
		"192.168.1.1 | aa:bb:cc:dd:ee:ff | wlan0 | REACHABLE",
		"fe80::1 | not reported | wlan0 | STALE"
	]))


## Verifies Windows port parsing keeps TCP listeners and UDP entries while excluding established TCP connections.
func test_windows_port_parser_keeps_listeners_and_udp_but_skips_connections() -> void:
	var raw := "Proto Local Address Foreign Address State PID\nTCP 0.0.0.0:80 0.0.0.0:0 LISTENING 1234\nTCP 192.0.2.4:443 198.51.100.2:5000 ESTABLISHED 2222\nUDP 0.0.0.0:53 *:* 5678\n"
	var rows := _scanner._parse_listening_ports(raw, "Windows")
	assert_eq(rows, PackedStringArray([
		"TCP | 0.0.0.0:80 | Listening | PID 1234",
		"UDP | 0.0.0.0:53 | Bound to local port | PID 5678"
	]))


## Verifies Linux port parsing keeps TCP listeners and UDP endpoints with available process details.
func test_linux_port_parser_keeps_tcp_listeners_and_udp_endpoints() -> void:
	var raw := "Netid State Recv-Q Send-Q Local Address:Port Peer Address:Port Process\ntcp LISTEN 0 128 0.0.0.0:22 0.0.0.0:* users:((\"sshd\",pid=55,fd=3))\ntcp ESTAB 0 0 192.0.2.5:22 198.51.100.9:50000 users:((\"sshd\",pid=55,fd=3))\nudp UNCONN 0 0 127.0.0.1:53 0.0.0.0:* users:((\"dns\",pid=66,fd=4))\n"
	var rows := _scanner._parse_listening_ports(raw, "Linux")
	assert_eq(rows.size(), 2)
	assert_true(rows[0].contains("TCP | 0.0.0.0:22 | Listening |"))
	assert_true(rows[0].contains("pid=55"))
	assert_true(rows[1].contains("UDP | 127.0.0.1:53 | Bound to local port (UNCONN) |"))
	assert_true(rows[1].contains("pid=66"))


## Verifies both parsers return no rows when command output has no recognized entries.
func test_network_parsers_return_no_rows_for_unrecognized_output() -> void:
	assert_true(_scanner._parse_neighbors("header only\nno neighbor rows", "Linux").is_empty())
	assert_true(_scanner._parse_listening_ports("malformed table\n", "Windows").is_empty())
