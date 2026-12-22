extends RefCounted
class_name GrowAIConfig
## Local-first AI configuration. Stored only in user://ai_config.json.
## Never serialize tokens/hosts/chat into .grow.json project files.

const CONFIG_PATH := "user://ai_config.json"

const API_MODES := ["lmstudio_auto", "lmstudio_v1", "openai_compat"]

static func default_profile(id: String = "local", label: String = "Local LM Studio") -> Dictionary:
	return {
		"id": id,
		"label": label,
		"api_mode": "lmstudio_auto",
		"host_url": "http://127.0.0.1:1234",
		"api_token": "",
		"use_env_token": true,
	}

static func default_config() -> Dictionary:
	return {
		"enabled": false,
		"active_profile_id": "local",
		"profiles": [default_profile("local", "Local LM Studio")],
		"chat_model": "",
		"vision_model": "",
		"structured_model": "",
		"default_context_length": 8192,
		"flash_attention": true,
		"offload_kv_cache_to_gpu": true,
		"auto_load_on_demand": true,
		"unload_vision_after_use": false,
		"use_stateful_chat": true,
		"temperature_chat": 0.4,
		"temperature_structured": 0.0,
		"timeout_sec": 60.0,
		"health_timeout_sec": 3.0,
		"max_context_tokens": 2200,
		"bridge_enabled": false,
		"bridge_port": 47821,
	}

static func normalize_host_url(raw: String) -> String:
	var u := raw.strip_edges()
	while u.ends_with("/"):
		u = u.substr(0, u.length() - 1)
	# strip accidental suffixes
	for suffix in ["/api/v1", "/api/v0", "/v1"]:
		if u.to_lower().ends_with(suffix):
			u = u.substr(0, u.length() - suffix.length())
			while u.ends_with("/"):
				u = u.substr(0, u.length() - 1)
	return u

static func load() -> Dictionary:
	if not FileAccess.file_exists(CONFIG_PATH):
		return default_config().duplicate(true)
	var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if f == null:
		return default_config().duplicate(true)
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return default_config().duplicate(true)
	var cfg := default_config().duplicate(true)
	for k in parsed.keys():
		cfg[k] = parsed[k]
	# normalize profiles
	if cfg.get("profiles", []) is Array:
		var norm: Array = []
		for p in cfg["profiles"]:
			if not (p is Dictionary):
				continue
			var prof := default_profile(str(p.get("id", "p")), str(p.get("label", "Profile")))
			for k in p.keys():
				prof[k] = p[k]
			prof["host_url"] = normalize_host_url(str(prof.get("host_url", "http://127.0.0.1:1234")))
			norm.append(prof)
		if norm.is_empty():
			norm = [default_profile()]
		cfg["profiles"] = norm
	if str(cfg.get("active_profile_id", "")) == "":
		cfg["active_profile_id"] = str(cfg["profiles"][0].get("id", "local"))
	return cfg

static func save(cfg: Dictionary) -> bool:
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(cfg, "  "))
	f.close()
	return true

static func active_profile(cfg: Dictionary) -> Dictionary:
	var id := str(cfg.get("active_profile_id", ""))
	for p in cfg.get("profiles", []):
		if p is Dictionary and str(p.get("id", "")) == id:
			return p.duplicate(true)
	if cfg.get("profiles", []).size() > 0 and cfg["profiles"][0] is Dictionary:
		return (cfg["profiles"][0] as Dictionary).duplicate(true)
	return default_profile()

static func api_token(profile: Dictionary) -> String:
	var t := str(profile.get("api_token", "")).strip_edges()
	if t != "":
		return t
	if bool(profile.get("use_env_token", true)):
		var env := OS.get_environment("LM_API_TOKEN").strip_edges()
		if env != "":
			return env
	return ""

static func resolve_host(cfg: Dictionary) -> String:
	return normalize_host_url(str(active_profile(cfg).get("host_url", "http://127.0.0.1:1234")))
