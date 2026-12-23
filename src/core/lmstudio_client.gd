extends Node
class_name GrowLMStudioClient

const GrowAIConfig = preload("res://src/core/ai_config.gd")
## Non-blocking LM Studio native client. Polls HTTPClient. Targets /api/v1/* first.

signal models_discovered(result: Dictionary)
signal model_loaded(result: Dictionary)
signal model_unloaded(result: Dictionary)
signal request_failed(op: String, error: String)

var config: Dictionary = {}
var profile: Dictionary = {}

func setup(cfg: Dictionary) -> void:
	config = cfg.duplicate(true)
	profile = GrowAIConfig.active_profile(cfg)

func host_url() -> String:
	return GrowAIConfig.resolve_host(config if not config.is_empty() else {"profiles": [profile], "active_profile_id": str(profile.get("id",""))})

func _token() -> String:
	return GrowAIConfig.api_token(profile)

func _headers() -> PackedStringArray:
	var h := PackedStringArray()
	h.append("Content-Type: application/json")
	var t := _token()
	if t != "":
		h.append("Authorization: Bearer " + t)
	h.append("Accept: application/json")
	return h

# ------------------------------------------------------------------
# HTTP helper (non-blocking poll)
# ------------------------------------------------------------------

func _http_request(method: int, path: String, body: String = "", timeout: float = 10.0) -> Dictionary:
	var url := host_url()
	# parse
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
	var client := HTTPClient.new()
	var err := client.connect_to_host(hostpart, port, TLSOptions.client() if use_tls else null)
	if err != OK:
		return {"ok": false, "status": 0, "body": "", "error": "connect failed: %d" % err}
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	var connected := false
	while Time.get_ticks_msec() < deadline:
		client.poll()
		var st := client.get_status()
		if st == HTTPClient.STATUS_CONNECTED:
			connected = true
			break
		if st == HTTPClient.STATUS_CONNECTION_ERROR or st == HTTPClient.STATUS_CANT_CONNECT or st == HTTPClient.STATUS_CANT_RESOLVE:
			return {"ok": false, "status": 0, "body": "", "error": "cannot connect"}
		await get_tree().process_frame
	if not connected:
		client.close()
		return {"ok": false, "status": 0, "body": "", "error": "connect timeout"}
	# request
	var headers := _headers()
	var req_err := client.request(method, path, headers, body)
	if req_err != OK:
		client.close()
		return {"ok": false, "status": 0, "body": "", "error": "request failed: %d" % req_err}
	# wait for response
	var got_response := false
	var response_code := 0
	deadline = Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		client.poll()
		var st := client.get_status()
		if st == HTTPClient.STATUS_BODY:
			got_response = true
			response_code = client.get_response_code()
			break
		if st == HTTPClient.STATUS_REQUESTING or st == HTTPClient.STATUS_CONNECTING:
			pass
		elif st == HTTPClient.STATUS_CONNECTION_ERROR:
			client.close()
			return {"ok": false, "status": 0, "body": "", "error": "connection error"}
		await get_tree().process_frame
	if not got_response:
		client.close()
		return {"ok": false, "status": 0, "body": "", "error": "response timeout"}
	# read body
	var body_bytes := PackedByteArray()
	deadline = Time.get_ticks_msec() + int(timeout * 1000.0)
	while client.get_status() == HTTPClient.STATUS_BODY and Time.get_ticks_msec() < deadline:
		client.poll()
		var chunk := client.read_response_body_chunk()
		if chunk.size() > 0:
			body_bytes.append_array(chunk)
			if body_bytes.size() > 10 * 1024 * 1024:
				client.close()
				return {"ok": false, "status": response_code, "body": "", "error": "response too large"}
		await get_tree().process_frame
	client.close()
	var text := body_bytes.get_string_from_utf8()
	return {"ok": true, "status": response_code, "body": text, "error": ""}

# ------------------------------------------------------------------
# Discovery
# ------------------------------------------------------------------

func discover_models() -> Dictionary:
	# try v1
	var r := await _http_request(HTTPClient.METHOD_GET, "/api/v1/models", "", float(config.get("health_timeout_sec", 3.0)))
	if r["ok"] and int(r["status"]) == 200:
		var parsed = JSON.parse_string(str(r["body"]))
		if parsed is Dictionary and parsed.has("data"):
			var models := _parse_v1_models(parsed["data"])
			var res := {"ok": true, "mode": "lmstudio_v1", "models": models, "error": ""}
			models_discovered.emit(res)
			return res
	if r["ok"] and int(r["status"]) == 401:
		var res := {"ok": false, "mode": "", "models": [], "error": "auth: invalid LM_API_TOKEN"}
		models_discovered.emit(res)
		return res
	# try v0
	r = await _http_request(HTTPClient.METHOD_GET, "/api/v0/models", "", float(config.get("health_timeout_sec", 3.0)))
	if r["ok"] and int(r["status"]) == 200:
		var parsed = JSON.parse_string(str(r["body"]))
		var models: Array = []
		if parsed is Dictionary and parsed.has("data"):
			models = _parse_v0_models(parsed["data"])
		elif parsed is Array:
			models = _parse_v0_models(parsed)
		var res := {"ok": true, "mode": "lmstudio_v0", "models": models, "error": ""}
		models_discovered.emit(res)
		return res
	if r["ok"] and int(r["status"]) == 401:
		var res := {"ok": false, "mode": "", "models": [], "error": "auth: invalid LM_API_TOKEN"}
		models_discovered.emit(res)
		return res
	# try openai compat
	r = await _http_request(HTTPClient.METHOD_GET, "/v1/models", "", float(config.get("health_timeout_sec", 3.0)))
	if r["ok"] and int(r["status"]) == 200:
		var parsed = JSON.parse_string(str(r["body"]))
		var models: Array = []
		if parsed is Dictionary and parsed.has("data"):
			models = _parse_openai_models(parsed["data"])
		var res := {"ok": true, "mode": "openai_compat", "models": models, "error": ""}
		models_discovered.emit(res)
		return res
	if r["ok"] and int(r["status"]) == 401:
		var res := {"ok": false, "mode": "", "models": [], "error": "auth: invalid token"}
		models_discovered.emit(res)
		return res
	var res := {"ok": false, "mode": "", "models": [], "error": str(r.get("error", "unreachable"))}
	models_discovered.emit(res)
	return res

func _parse_v1_models(data) -> Array:
	var out: Array = []
	if not (data is Array):
		return out
	for m in data:
		if not (m is Dictionary):
			continue
		var caps: Dictionary = m.get("capabilities", {}) if m.get("capabilities") is Dictionary else {}
		var vision := bool(caps.get("vision", false))
		var mtype := str(m.get("type", "llm"))
		if mtype == "embedding":
			continue
		var loaded := bool(m.get("loaded", false))
		var instance_ids: Array = m.get("instance_ids", []) if m.get("instance_ids") is Array else []
		var maxctx := int(m.get("max_context_length", 0))
		var loadedctx := int(m.get("loaded_context_length", 0))
		var key := str(m.get("key", m.get("id", "")))
		out.append({
			"key": key,
			"id": key,
			"display_name": str(m.get("display_name", key)),
			"type": mtype,
			"format": str(m.get("format", "")),
			"loaded": loaded,
			"instance_ids": instance_ids,
			"capabilities": {"vision": vision},
			"max_context_length": maxctx,
			"loaded_context_length": loadedctx,
			"quantization": m.get("quantization", null),
		})
	return out

func _parse_v0_models(data) -> Array:
	var out: Array = []
	if not (data is Array):
		return out
	for m in data:
		if not (m is Dictionary):
			continue
		var mtype := str(m.get("type", "llm"))
		if mtype == "embedding":
			continue
		var vision := (mtype == "vlm")
		var key := str(m.get("id", m.get("key", "")))
		out.append({
			"key": key,
			"id": key,
			"display_name": str(m.get("display_name", key)),
			"type": "llm",
			"format": str(m.get("format", "")),
			"loaded": bool(m.get("loaded", false)),
			"instance_ids": m.get("instance_ids", []) if m.get("instance_ids") is Array else [],
			"capabilities": {"vision": vision},
			"max_context_length": int(m.get("max_context_length", 0)),
			"loaded_context_length": int(m.get("loaded_context_length", 0)),
			"quantization": null,
		})
	return out

func _parse_openai_models(data) -> Array:
	var out: Array = []
	if not (data is Array):
		return out
	for m in data:
		if not (m is Dictionary):
			continue
		var key := str(m.get("id", m.get("key", "")))
		out.append({
			"key": key,
			"id": key,
			"display_name": str(m.get("id", key)),
			"type": "llm",
			"format": "",
			"loaded": false,
			"instance_ids": [],
			"capabilities": {"vision": false},
			"max_context_length": 0,
			"loaded_context_length": 0,
			"quantization": null,
		})
	return out

# ------------------------------------------------------------------
# Load / unload
# ------------------------------------------------------------------

func load_model(model_key: String, context_length: int = 8192, flash_attention: bool = true, offload_kv: bool = true) -> Dictionary:
	var body := JSON.stringify({
		"model": model_key,
		"context_length": context_length,
		"flash_attention": flash_attention,
		"offload_kv_cache_to_gpu": offload_kv,
		"echo_load_config": true,
	})
	var r := await _http_request(HTTPClient.METHOD_POST, "/api/v1/models/load", body, float(config.get("timeout_sec", 60.0)))
	if r["ok"] and int(r["status"]) in [200, 201]:
		var parsed = JSON.parse_string(str(r["body"]))
		if not (parsed is Dictionary or parsed is Array):
			parsed = null
		var res := {"ok": true, "data": parsed, "error": ""}
		model_loaded.emit(res)
		return res
	var res := {"ok": false, "data": null, "error": str(r.get("error", "load failed (status %d)" % int(r.get("status",0))))}
	request_failed.emit("load_model", res["error"])
	return res

func unload_model(instance_id: String) -> Dictionary:
	var body := JSON.stringify({"instance_id": instance_id})
	var r := await _http_request(HTTPClient.METHOD_POST, "/api/v1/models/unload", body, float(config.get("timeout_sec", 60.0)))
	if r["ok"] and int(r["status"]) in [200, 201]:
		var parsed = JSON.parse_string(str(r["body"]))
		if not (parsed is Dictionary or parsed is Array):
			parsed = null
		var res := {"ok": true, "data": parsed, "error": ""}
		model_unloaded.emit(res)
		return res
	var res := {"ok": false, "data": null, "error": str(r.get("error", "unload failed"))}
	request_failed.emit("unload_model", res["error"])
	return res
