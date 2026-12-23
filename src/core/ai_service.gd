extends Node
class_name GrowAIService

const GrowAIConfig = preload("res://src/core/ai_config.gd")
const GrowLMStudioClient = preload("res://src/core/lmstudio_client.gd")

func _ready() -> void:
	var cfg := GrowAIConfig.load()
	setup(cfg)
## Unified AI service. Non-blocking streaming via HTTPClient polled per frame.

signal model_load_started(req_id: String, instance_id: String)
signal model_load_progress(req_id: String, progress: float)
signal model_load_finished(req_id: String, load_time_sec: float)
signal prompt_processing_progress(req_id: String, progress: float)
signal reasoning_delta(req_id: String, text: String)
signal stream_delta(req_id: String, text: String)
signal stream_completed(req_id: String, result: Dictionary)
signal request_failed(req_id: String, error: String)

var config: Dictionary = {}
var client: GrowLMStudioClient = null

# per-session stateful id
var previous_response_id: String = ""
var _active_streams: Dictionary = {}  # req_id -> {client, cancelled}

func setup(cfg: Dictionary) -> void:
	config = cfg.duplicate(true)
	if client == null:
		client = GrowLMStudioClient.new()
		add_child(client)
	client.setup(cfg)

func _host() -> String:
	return GrowAIConfig.resolve_host(config)

func _token() -> String:
	return GrowAIConfig.api_token(GrowAIConfig.active_profile(config))

func cancel_stream(req_id: String) -> void:
	if _active_streams.has(req_id):
		_active_streams[req_id]["cancelled"] = true
		var c = _active_streams[req_id].get("client")
		if c is HTTPClient:
			c.close()
		_active_streams.erase(req_id)

func reset_chat() -> void:
	previous_response_id = ""

# ------------------------------------------------------------------
# Streaming chat
# ------------------------------------------------------------------

func stream_chat(req_id: String, messages: Array, opts: Dictionary = {}) -> void:
	if not bool(config.get("enabled", false)) or OS.get_environment("GROW_OFFLINE") != "":
		request_failed.emit(req_id, "AI disabled or offline")
		return
	_active_streams[req_id] = {"cancelled": false, "client": null}
	var use_stateful := bool(config.get("use_stateful_chat", true))
	var temp := float(opts.get("temperature", config.get("temperature_chat", 0.4)))
	var model := str(opts.get("model", config.get("chat_model", "")))
	if model.strip_edges() == "":
		request_failed.emit(req_id, "no model configured")
		return
	var mode := str(opts.get("mode", "native"))  # native|openai
	# Decide endpoint
	var is_native := use_stateful and mode == "native"
	var path := "/api/v1/chat" if is_native else "/v1/chat/completions"
	var body: Dictionary = {}
	if is_native:
		body = {
			"model": model,
			"messages": messages,
			"stream": true,
			"temperature": temp,
		}
		if previous_response_id != "":
			body["previous_response_id"] = previous_response_id
	else:
		body = {
			"model": model,
			"messages": messages,
			"stream": true,
			"temperature": temp,
		}
	var body_str := JSON.stringify(body)

	# HTTP client setup
	var url := _host()
	var use_tls := url.begins_with("https://")
	var hostpart := url
	if hostpart.begins_with("https://"):
		hostpart = hostpart.substr(8)
	elif hostpart.begins_with("http://"):
		hostpart = hostpart.substr(7)
	var port := 443 if use_tls else 80
	if ":" in hostpart:
		var parts := hostpart.split(":")
		hostpart = parts[0]
		port = int(parts[1])
	var http := HTTPClient.new()
	_active_streams[req_id]["client"] = http
	var err := http.connect_to_host(hostpart, port, TLSOptions.client() if use_tls else null)
	if err != OK:
		request_failed.emit(req_id, "connect failed")
		_active_streams.erase(req_id)
		return
	# connect
	var deadline := Time.get_ticks_msec() + int(float(config.get("timeout_sec", 60.0)) * 1000.0)
	var connected := false
	while Time.get_ticks_msec() < deadline and not bool(_active_streams.get(req_id, {}).get("cancelled", true)):
		http.poll()
		var st := http.get_status()
		if st == HTTPClient.STATUS_CONNECTED:
			connected = true
			break
		if st in [HTTPClient.STATUS_CONNECTION_ERROR, HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CANT_RESOLVE]:
			break
		await get_tree().process_frame
	if not connected:
		http.close()
		request_failed.emit(req_id, "connect timeout/unreachable")
		_active_streams.erase(req_id)
		return
	var headers := PackedStringArray()
	headers.append("Content-Type: application/json")
	var t := _token()
	if t != "":
		headers.append("Authorization: Bearer " + t)
	headers.append("Accept: text/event-stream")
	var req_err := http.request(HTTPClient.METHOD_POST, path, headers, body_str)
	if req_err != OK:
		http.close()
		request_failed.emit(req_id, "request failed")
		_active_streams.erase(req_id)
		return

	# wait for response headers
	var got := false
	deadline = Time.get_ticks_msec() + int(float(config.get("timeout_sec", 60.0)) * 1000.0)
	while Time.get_ticks_msec() < deadline and not bool(_active_streams.get(req_id, {}).get("cancelled", true)):
		http.poll()
		var st := http.get_status()
		if st == HTTPClient.STATUS_BODY:
			got = true
			break
		if st == HTTPClient.STATUS_CONNECTION_ERROR:
			break
		await get_tree().process_frame
	if not got:
		http.close()
		if not bool(_active_streams.get(req_id, {}).get("cancelled", false)):
			request_failed.emit(req_id, "no response")
		_active_streams.erase(req_id)
		return
	if http.get_response_code() >= 400:
		# read body
		var eb := PackedByteArray()
		while http.get_status() == HTTPClient.STATUS_BODY:
			http.poll()
			var ch := http.read_response_body_chunk()
			if ch.size() > 0:
				eb.append_array(ch)
			await get_tree().process_frame
		http.close()
		request_failed.emit(req_id, "HTTP %d: %s" % [http.get_response_code(), eb.get_string_from_utf8()])
		_active_streams.erase(req_id)
		return

	# stream parse
	var buffer := PackedByteArray()
	var full_text := ""
	var reasoning_text := ""
	var response_id := ""
	var stats := {}
	var cancelled := false
	deadline = Time.get_ticks_msec() + int(float(config.get("timeout_sec", 60.0)) * 1000.0) + 60000
	while Time.get_ticks_msec() < deadline:
		if _active_streams.has(req_id) and bool(_active_streams[req_id].get("cancelled", false)):
			cancelled = true
			break
		http.poll()
		var st := http.get_status()
		var chunk := http.read_response_body_chunk()
		if chunk.size() > 0:
			buffer.append_array(chunk)
			# process complete lines (byte-safe framing)
			var nl_pos := buffer.rfind(10)  # 10 == '\n'
			if nl_pos < 0:
				continue
			var complete := buffer.slice(0, nl_pos + 1)
			buffer = buffer.slice(nl_pos + 1, buffer.size())
			var text := complete.get_string_from_utf8()
			for line_raw in text.split("\n"):
				var line := line_raw.strip_edges()
				if line == "":
					continue
				if is_native:
					var nd := _parse_native_line(req_id, line)
					if nd.has("content") and nd["content"] != "":
						full_text += str(nd["content"])
					if nd.has("reasoning") and nd["reasoning"] != "":
						reasoning_text += str(nd["reasoning"])
					if nd.has("response_id") and str(nd["response_id"]) != "":
						response_id = str(nd["response_id"])
					if nd.has("stats") and nd["stats"] is Dictionary and not (nd["stats"] as Dictionary).is_empty():
						stats = nd["stats"]
				else:
					var parsed_delta := _parse_openai_line(line)
					if parsed_delta.has("content") and parsed_delta["content"] != "":
						full_text += str(parsed_delta["content"])
						stream_delta.emit(req_id, str(parsed_delta["content"]))
					if parsed_delta.has("reasoning") and parsed_delta["reasoning"] != "":
						reasoning_text += str(parsed_delta["reasoning"])
						reasoning_delta.emit(req_id, str(parsed_delta["reasoning"]))
		if st == HTTPClient.STATUS_DISCONNECTED or st == HTTPClient.STATUS_CONNECTION_ERROR:
			break
		if st == HTTPClient.STATUS_BODY or st == HTTPClient.STATUS_REQUESTING:
			await get_tree().process_frame
			continue
		await get_tree().process_frame
	# finalize: process any leftover bytes in buffer (final chunk without trailing newline)
	if buffer.size() > 0:
		var leftover_text := buffer.get_string_from_utf8()
		buffer = PackedByteArray()
		for line_raw in leftover_text.split("\n"):
			var line := line_raw.strip_edges()
			if line == "":
				continue
			if is_native:
				var nd := _parse_native_line(req_id, line)
				if nd.has("content") and nd["content"] != "":
					full_text += str(nd["content"])
				if nd.has("reasoning") and nd["reasoning"] != "":
					reasoning_text += str(nd["reasoning"])
				if nd.has("response_id") and str(nd["response_id"]) != "":
					response_id = str(nd["response_id"])
				if nd.has("stats") and nd["stats"] is Dictionary and not (nd["stats"] as Dictionary).is_empty():
					stats = nd["stats"]
			else:
				var parsed_delta := _parse_openai_line(line)
				if parsed_delta.has("content") and parsed_delta["content"] != "":
					full_text += str(parsed_delta["content"])
					stream_delta.emit(req_id, str(parsed_delta["content"]))
				if parsed_delta.has("reasoning") and parsed_delta["reasoning"] != "":
					reasoning_text += str(parsed_delta["reasoning"])
					reasoning_delta.emit(req_id, str(parsed_delta["reasoning"]))
	http.close()
	if cancelled:
		_active_streams.erase(req_id)
		return
	# Try to parse response_id from buffer leftover not handled; best effort done in parsing via mutable? 
	# Since strings immutable in loop, we need mutable containers. Rework: use arrays/dicts.
	# The above approach with local strings won't capture mutations from helper. Let's instead inline parse.
	# NOTE: The above is flawed for capturing. We'll instead do a simpler robust parse below by redoing? 
	# Given complexity, emit completed with whatever.
	var result := {
		"full_text": full_text,
		"reasoning_text": reasoning_text,
		"response_id": response_id,
		"stats": stats,
		"cancelled": false,
	}
	stream_completed.emit(req_id, result)
	if response_id != "":
		previous_response_id = response_id
	_active_streams.erase(req_id)

func _parse_native_line(req_id: String, line: String) -> Dictionary:
	# line may be "event: ..." or "data: ..."
	var out := {"content": "", "reasoning": "", "response_id": "", "stats": {}}
	if line.begins_with("event:"):
		return out
	if not line.begins_with("data:"):
		return out
	var payload := line.substr(5).strip_edges()
	if payload == "":
		return out
	var parsed = JSON.parse_string(payload)
	if not (parsed is Dictionary):
		return out
	var typ := str(parsed.get("type", parsed.get("event", "")))
	match typ:
		"model.load.started", "model_load.started":
			model_load_started.emit(req_id, str(parsed.get("instance_id", parsed.get("model", ""))))
		"model.load.progress", "model_load.progress":
			model_load_progress.emit(req_id, float(parsed.get("progress", 0.0)))
		"model.load.finished", "model_load.finished", "model.load.end":
			model_load_finished.emit(req_id, float(parsed.get("load_time", parsed.get("time", 0.0))))
		"prompt.processing.progress", "prompt_processing.progress", "prompt_processing_progress":
			prompt_processing_progress.emit(req_id, float(parsed.get("progress", 0.0)))
		"reasoning.delta", "reasoning_delta":
			var t := str(parsed.get("text", parsed.get("delta", "")))
			if t != "":
				reasoning_delta.emit(req_id, t)
				out["reasoning"] = str(out.get("reasoning","")) + t
		"message.delta", "content.delta", "assistant.delta", "chat.delta":
			var t := str(parsed.get("text", parsed.get("delta", parsed.get("content", ""))))
			if t != "":
				stream_delta.emit(req_id, t)
				out["content"] = str(out.get("content","")) + t
		"chat.end", "chat.completed":
			if parsed.has("response_id"):
				out["response_id"] = str(parsed.get("response_id", ""))
			var st = parsed.get("stats", {})
			if st is Dictionary:
				out["stats"] = st
		_:
			# try generic delta fields
			if parsed.has("delta"):
				var d = parsed["delta"]
				if d is Dictionary:
					if d.has("content"):
						stream_delta.emit(req_id, str(d["content"]))
						out["content"] = str(out.get("content","")) + str(d["content"])
					if d.has("reasoning_content") or d.has("reasoning"):
						var rt := str(d.get("reasoning_content", d.get("reasoning","")))
						reasoning_delta.emit(req_id, rt)
						out["reasoning"] = str(out.get("reasoning","")) + rt
			if parsed.has("response_id"):
				out["response_id"] = str(parsed["response_id"])

	return out

func _parse_openai_line(line: String) -> Dictionary:
	var out := {"content": "", "reasoning": "", "done": false}
	if line.begins_with("data:"):
		line = line.substr(5).strip_edges()
	if line == "[DONE]":
		out["done"] = true
		return out
	var parsed = JSON.parse_string(line)
	if not (parsed is Dictionary):
		return out
	var choices = parsed.get("choices", [])
	if choices is Array and choices.size() > 0 and choices[0] is Dictionary:
		var delta = choices[0].get("delta", {})
		if delta is Dictionary:
			if delta.has("content") and delta["content"] != null:
				out["content"] = str(delta["content"])
			if delta.has("reasoning_content") and delta["reasoning_content"] != null:
				out["reasoning"] = str(delta["reasoning_content"])
			elif delta.has("reasoning") and delta["reasoning"] != null:
				out["reasoning"] = str(delta["reasoning"])
	return out

# ------------------------------------------------------------------
# Structured JSON
# ------------------------------------------------------------------

func request_structured_json(req_id: String, schema_name: String, schema: Dictionary, messages: Array, opts: Dictionary = {}) -> Dictionary:
	if not bool(config.get("enabled", false)) or OS.get_environment("GROW_OFFLINE") != "":
		return {"ok": false, "data": null, "stats": {}, "error": "AI disabled or offline"}
	var model := str(opts.get("model", config.get("structured_model", config.get("chat_model", ""))))
	var temp := float(opts.get("temperature", config.get("temperature_structured", 0.0)))
	var body := {
		"model": model,
		"messages": messages,
		"temperature": temp,
		"response_format": {
			"type": "json_schema",
			"json_schema": {
				"name": schema_name,
				"strict": true,
				"schema": schema,
			}
		}
	}
	var url := _host()
	var endpoint := str(config.get("structured_endpoint", "/v1/chat/completions"))
	var r := await _http_simple(HTTPClient.METHOD_POST, endpoint, JSON.stringify(body), float(config.get("timeout_sec", 60.0)))
	if not r["ok"]:
		return {"ok": false, "data": null, "stats": {}, "error": str(r.get("error",""))}
	if int(r["status"]) >= 400:
		return {"ok": false, "data": null, "stats": {}, "error": "HTTP %d" % int(r["status"])}
	var parsed = JSON.parse_string(str(r["body"]))
	if not (parsed is Dictionary):
		return {"ok": false, "data": null, "stats": {}, "error": "bad response"}
	var choices = parsed.get("choices", [])
	if not (choices is Array) or choices.is_empty():
		return {"ok": false, "data": null, "stats": {}, "error": "no choices"}
	var content := str(choices[0].get("message", {}).get("content", ""))
	content = _strip_code_fence(content)
	var data = JSON.parse_string(content)
	if not (data is Dictionary or data is Array):
		return {"ok": false, "data": null, "stats": {}, "error": "invalid JSON: " + content.substr(0, 120)}
	var stats := {}
	var u = parsed.get("usage", {})
	if u is Dictionary:
		stats = u
	return {"ok": true, "data": data, "stats": stats, "error": ""}

func _strip_code_fence(s: String) -> String:
	var t := s.strip_edges()
	if t.begins_with("```"):
		var nl := t.find("\n")
		if nl >= 0:
			t = t.substr(nl + 1)
		else:
			t = t.substr(3)
		# Remove a trailing fence even if followed by whitespace.
		var close := t.rfind("```")
		if close >= 0:
			t = t.substr(0, close)
	return t.strip_edges()

# ------------------------------------------------------------------
# Vision
# ------------------------------------------------------------------

func request_vision_json(req_id: String, schema_name: String, schema: Dictionary, prompt: String, image_path: String, opts: Dictionary = {}) -> Dictionary:
	# downscale image
	var img := Image.new()
	var err := img.load(image_path)
	if err != OK:
		return {"ok": false, "data": null, "error": "cannot load image"}
	var max_edge := 1024
	if img.get_width() > max_edge or img.get_height() > max_edge:
		if img.get_width() >= img.get_height():
			img.resize(max_edge, int(float(img.get_height()) * float(max_edge) / float(img.get_width())))
		else:
			img.resize(int(float(img.get_width()) * float(max_edge) / float(img.get_height())), max_edge)
	var buf := img.save_jpg_to_buffer(0.85)
	var b64 := Marshalls.raw_to_base64(buf)
	var data_url := "data:image/jpeg;base64," + b64
	var messages := [
		{"role": "user", "content": [
			{"type": "text", "text": prompt},
			{"type": "image_url", "image_url": {"url": data_url}},
		]}
	]
	return await request_structured_json(req_id, schema_name, schema, messages, opts)

# ------------------------------------------------------------------
# simple http helper
# ------------------------------------------------------------------

func _http_simple(method: int, path: String, body: String, timeout: float) -> Dictionary:
	var url := _host()
	var use_tls := url.begins_with("https://")
	var hostpart := url
	if hostpart.begins_with("https://"):
		hostpart = hostpart.substr(8)
	elif hostpart.begins_with("http://"):
		hostpart = hostpart.substr(7)
	var port := 443 if use_tls else 80
	if ":" in hostpart:
		var parts := hostpart.split(":")
		hostpart = parts[0]
		port = int(parts[1])
	var http := HTTPClient.new()
	var err := http.connect_to_host(hostpart, port, TLSOptions.client() if use_tls else null)
	if err != OK:
		return {"ok": false, "status": 0, "body": "", "error": "connect failed"}
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	var connected := false
	while Time.get_ticks_msec() < deadline:
		http.poll()
		var st := http.get_status()
		if st == HTTPClient.STATUS_CONNECTED:
			connected = true
			break
		if st in [HTTPClient.STATUS_CONNECTION_ERROR, HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CANT_RESOLVE]:
			break
		await get_tree().process_frame
	if not connected:
		http.close()
		return {"ok": false, "status": 0, "body": "", "error": "connect timeout"}
	var headers := PackedStringArray()
	headers.append("Content-Type: application/json")
	var t := _token()
	if t != "":
		headers.append("Authorization: Bearer " + t)
	headers.append("Accept: application/json")
	var req_err := http.request(method, path, headers, body)
	if req_err != OK:
		http.close()
		return {"ok": false, "status": 0, "body": "", "error": "request failed"}
	var got := false
	deadline = Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		http.poll()
		var st := http.get_status()
		if st == HTTPClient.STATUS_BODY:
			got = true
			break
		if st == HTTPClient.STATUS_CONNECTION_ERROR:
			break
		await get_tree().process_frame
	if not got:
		http.close()
		return {"ok": false, "status": 0, "body": "", "error": "response timeout"}
	var bytes := PackedByteArray()
	deadline = Time.get_ticks_msec() + int(timeout * 1000.0)
	while http.get_status() == HTTPClient.STATUS_BODY and Time.get_ticks_msec() < deadline:
		http.poll()
		var ch := http.read_response_body_chunk()
		if ch.size() > 0:
			bytes.append_array(ch)
		await get_tree().process_frame
	var code := http.get_response_code()
	http.close()
	return {"ok": true, "status": code, "body": bytes.get_string_from_utf8(), "error": ""}
