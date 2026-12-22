extends Node
class_name GrowAIBridge

var _server: TCPServer = null
var _port := 47821
var _running := false

func start(port: int = 47821) -> void:
	if _running:
		return
	_port = port
	_server = TCPServer.new()
	var err := _server.listen(port, "127.0.0.1")
	if err != OK:
		_server = null
		return
	_running = true
	set_process(true)

func stop() -> void:
	_running = false
	if _server != null:
		_server.stop()
		_server = null
	set_process(false)

func _process(_delta: float) -> void:
	if not _running or _server == null:
		return
	if _server.is_connection_available():
		var conn := _server.take_connection()
		if conn != null:
			# Minimal: read request, respond 200 with status JSON, close
			var buf := PackedByteArray()
			var deadline := Time.get_ticks_msec() + 2000
			while Time.get_ticks_msec() < deadline:
				var r := conn.get_partial_data(4096)
			if r[0] == OK and r[1].size() > 0:
				buf.append_array(r[1])
				if buf.size() > 0 and "\r\n\r\n" in buf.get_string_from_utf8():
					break
				OS.delay_msec(10)
			var body := "{\"jsonrpc\":\"2.0\",\"result\":{\"status\":\"ok\"},\"id\":1}"
			var resp := "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [body.length(), body]
			conn.put_data(resp.to_utf8_buffer())
			conn.disconnect_from_host()
