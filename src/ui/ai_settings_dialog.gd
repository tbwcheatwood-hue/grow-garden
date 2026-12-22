extends Control
class_name GrowAISettingsDialog

const UIKit = preload("res://src/ui/uikit.gd")
const GrowAIConfig = preload("res://src/core/ai_config.gd")
const GrowLMStudioClient = preload("res://src/core/lmstudio_client.gd")

var _enable_toggle: CheckButton
var _profile_list: ItemList
var _host_edit: LineEdit
var _label_edit: LineEdit
var _token_edit: LineEdit
var _use_env: CheckButton
var _mode_dd: OptionButton
var _chat_dd: OptionButton
var _struct_dd: OptionButton
var _vision_dd: OptionButton
var _ctx_dd: OptionButton
var _flash: CheckButton
var _offload: CheckButton
var _unload_vision: CheckButton
var _stateful: CheckButton
var _bridge: CheckButton
var _bridge_port: SpinBox
var _models_box: VBoxContainer
var _status_label: Label

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()

func _build() -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(720, 520)
	var sb := UIKit.stylebox(Color(0.98,0.96,0.92,0.99), 0, Color(0.85,0.65,0.38,0.5), 1, 14, 14)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	panel.add_child(root)

	root.add_child(UIKit.label("LM Studio Settings", 20, UIKit.C_INK, "display"))
	_enable_toggle = CheckButton.new()
	_enable_toggle.text = "Enable AI"
	root.add_child(_enable_toggle)

	# host profiles
	root.add_child(UIKit.section_label("HOST PROFILES"))
	var prow := HBoxContainer.new()
	root.add_child(prow)
	_profile_list = ItemList.new()
	_profile_list.custom_minimum_size = Vector2(200, 120)
	prow.add_child(_profile_list)
	var pform := VBoxContainer.new()
	prow.add_child(pform)
	_label_edit = LineEdit.new(); _label_edit.placeholder_text = "Label"
	pform.add_child(_label_edit)
	_host_edit = LineEdit.new(); _host_edit.placeholder_text = "http://127.0.0.1:1234"
	pform.add_child(_host_edit)
	_mode_dd = OptionButton.new()
	for m in GrowAIConfig.API_MODES:
		_mode_dd.add_item(m)
	pform.add_child(_mode_dd)
	_token_edit = LineEdit.new(); _token_edit.placeholder_text = "LM_API_TOKEN (optional)"; _token_edit.secret = true
	pform.add_child(_token_edit)
	_use_env = CheckButton.new(); _use_env.text = "Use LM_API_TOKEN env var"
	pform.add_child(_use_env)
	var addbtn := UIKit.compact_button("Add/Update Profile", false, true, 160, 10)
	addbtn.pressed.connect(_add_profile)
	pform.add_child(addbtn)
	var testbtn := UIKit.compact_button("Test Connection & Discover", false, true, 200, 10)
	testbtn.pressed.connect(_test_connection)
	pform.add_child(testbtn)

	# models
	root.add_child(UIKit.section_label("MODELS"))
	_models_box = VBoxContainer.new()
	root.add_child(_models_box)
	_status_label = UIKit.label("", 10, UIKit.C_INK_SOFT, "regular")
	root.add_child(_status_label)

	# role dropdowns
	root.add_child(UIKit.section_label("ROLES"))
	var roles := GridContainer.new()
	roles.columns = 2
	root.add_child(roles)
	roles.add_child(UIKit.label("Chat Model", 11, UIKit.C_INK, "bold"))
	_chat_dd = OptionButton.new(); roles.add_child(_chat_dd)
	roles.add_child(UIKit.label("Structured Model", 11, UIKit.C_INK, "bold"))
	_struct_dd = OptionButton.new(); roles.add_child(_struct_dd)
	roles.add_child(UIKit.label("Vision Model", 11, UIKit.C_INK, "bold"))
	_vision_dd = OptionButton.new(); roles.add_child(_vision_dd)

	# load options
	root.add_child(UIKit.section_label("LOAD OPTIONS"))
	_ctx_dd = OptionButton.new()
	for c in [4096, 8192, 16384, 32768]:
		_ctx_dd.add_item(str(c))
	root.add_child(_ctx_dd)
	_flash = CheckButton.new(); _flash.text = "Flash Attention"; root.add_child(_flash)
	_offload = CheckButton.new(); _offload.text = "Offload KV Cache to GPU"; root.add_child(_offload)
	_unload_vision = CheckButton.new(); _unload_vision.text = "Unload Vision After Triage"; root.add_child(_unload_vision)
	_stateful = CheckButton.new(); _stateful.text = "Native Stateful Chat (/api/v1/chat)"; root.add_child(_stateful)

	# bridge
	root.add_child(UIKit.section_label("BRIDGE"))
	_bridge = CheckButton.new(); _bridge.text = "Enable Localhost Bridge"; root.add_child(_bridge)
	_bridge_port = SpinBox.new(); _bridge_port.min_value = 1024; _bridge_port.max_value = 65535; _bridge_port.value = 47821
	root.add_child(_bridge_port)

	var savebtn := UIKit.button("Save", "primary", "sm", 12)
	savebtn.pressed.connect(_save)
	root.add_child(savebtn)
	var closebtn := UIKit.compact_button("Close", false, true, 80, 10)
	closebtn.pressed.connect(func(): visible = false)
	root.add_child(closebtn)

	_load_into_ui()

func _load_into_ui() -> void:
	var cfg := GrowAIConfig.load()
	_enable_toggle.button_pressed = bool(cfg.get("enabled", false))
	_use_env.button_pressed = true
	_flash.button_pressed = bool(cfg.get("flash_attention", true))
	_offload.button_pressed = bool(cfg.get("offload_kv_cache_to_gpu", true))
	_unload_vision.button_pressed = bool(cfg.get("unload_vision_after_use", false))
	_stateful.button_pressed = bool(cfg.get("use_stateful_chat", true))
	_bridge.button_pressed = bool(cfg.get("bridge_enabled", false))
	_bridge_port.value = int(cfg.get("bridge_port", 47821))
	_refresh_profile_list()
	_populate_roles(cfg)
	_refresh_model_table(cfg)

func _refresh_profile_list() -> void:
	_profile_list.clear()
	var cfg := GrowAIConfig.load()
	for p in cfg.get("profiles", []):
		_profile_list.add_item(str(p.get("label", p.get("id",""))))

func _add_profile() -> void:
	var cfg := GrowAIConfig.load()
	var prof := GrowAIConfig.default_profile("p_%d" % Time.get_ticks_msec(), _label_edit.text if _label_edit.text != "" else "Profile")
	prof["host_url"] = GrowAIConfig.normalize_host_url(_host_edit.text if _host_edit.text != "" else "http://127.0.0.1:1234")
	prof["api_mode"] = _mode_dd.get_item_text(_mode_dd.selected)
	prof["api_token"] = _token_edit.text
	prof["use_env_token"] = _use_env.button_pressed
	cfg["profiles"].append(prof)
	cfg["active_profile_id"] = str(prof["id"])
	GrowAIConfig.save(cfg)
	_refresh_profile_list()

func _test_connection() -> void:
	var cfg := GrowAIConfig.load()
	# ensure profile from fields
	_status_label.text = "Testing…"
	var client = GrowLMStudioClient.new()
	add_child(client)
	client.setup(cfg)
	var res = await client.discover_models()
	remove_child(client)
	client.queue_free()
	if bool(res.get("ok", false)):
		_status_label.text = "Connected: %s (%d models)" % [str(res.get("mode","")), (res.get("models",[]) as Array).size()]
		_refresh_model_table_with(res.get("models", []))
	else:
		_status_label.text = "Failed: " + str(res.get("error",""))
	# populate roles from discovered
	_populate_roles_from(res.get("models", []))

func _refresh_model_table(cfg: Dictionary) -> void:
	# placeholder; populated after test
	pass

func _refresh_model_table_with(models: Array) -> void:
	for c in _models_box.get_children():
		c.queue_free()
	for m in models:
		if not (m is Dictionary):
			continue
		var row := HBoxContainer.new()
		var name := str(m.get("display_name", m.get("key","")))
		row.add_child(UIKit.label(name, 11, UIKit.C_INK, "regular"))
		var badges := ""
		if bool(m.get("loaded", false)):
			badges += "Loaded "
		else:
			badges += "OnDisk "
		if bool(m.get("capabilities", {}).get("vision", false)):
			badges += "Vision "
		badges += str(m.get("format","")).to_upper()
		row.add_child(UIKit.label(badges, 9, UIKit.C_INK_FAINT, "regular"))
		var loadbtn := UIKit.compact_button("Load", false, true, 50, 9)
		loadbtn.pressed.connect(func(): _load_model(str(m.get("key",""))))
		row.add_child(loadbtn)
		var unloadbtn := UIKit.compact_button("Unload", false, true, 60, 9)
		unloadbtn.pressed.connect(func(): _unload_model(m))
		row.add_child(unloadbtn)
		_models_box.add_child(row)

func _load_model(key: String) -> void:
	var cfg := GrowAIConfig.load()
	var client = GrowLMStudioClient.new()
	add_child(client)
	client.setup(cfg)
	var res = await client.load_model(key, int(_ctx_dd.get_item_text(_ctx_dd.selected)), _flash.button_pressed, _offload.button_pressed)
	remove_child(client)
	client.queue_free()
	_status_label.text = "Load: " + ("ok" if bool(res.get("ok", false)) else str(res.get("error","")))

func _unload_model(m: Dictionary) -> void:
	var ids = m.get("instance_ids", [])
	if not (ids is Array) or ids.is_empty():
		_status_label.text = "No instance id"
		return
	var cfg := GrowAIConfig.load()
	var client = GrowLMStudioClient.new()
	add_child(client)
	client.setup(cfg)
	var res = await client.unload_model(str(ids[0]))
	remove_child(client)
	client.queue_free()
	_status_label.text = "Unload: " + ("ok" if bool(res.get("ok", false)) else str(res.get("error","")))

func _populate_roles(cfg: Dictionary) -> void:
	_chat_dd.clear(); _struct_dd.clear(); _vision_dd.clear()
	# leave empty until discover

func _populate_roles_from(models: Array) -> void:
	_chat_dd.clear(); _struct_dd.clear(); _vision_dd.clear()
	for m in models:
		if not (m is Dictionary):
			continue
		if str(m.get("type","")) == "embedding":
			continue
		var key := str(m.get("key",""))
		var label := str(m.get("display_name", key))
		_chat_dd.add_item(label)
		_chat_dd.set_item_metadata(_chat_dd.item_count - 1, key)
		_struct_dd.add_item(label)
		_struct_dd.set_item_metadata(_struct_dd.item_count - 1, key)
		if bool(m.get("capabilities", {}).get("vision", false)):
			_vision_dd.add_item(label)
			_vision_dd.set_item_metadata(_vision_dd.item_count - 1, key)
	var cfg := GrowAIConfig.load()
	_select_role(_chat_dd, str(cfg.get("chat_model", "")))
	_select_role(_struct_dd, str(cfg.get("structured_model", "")))
	_select_role(_vision_dd, str(cfg.get("vision_model", "")))

func _select_role(dd: OptionButton, key: String) -> void:
	for i in dd.item_count:
		if str(dd.get_item_metadata(i)) == key:
			dd.selected = i
			return

func _save() -> void:
	var cfg := GrowAIConfig.load()
	cfg["enabled"] = _enable_toggle.button_pressed
	cfg["flash_attention"] = _flash.button_pressed
	cfg["offload_kv_cache_to_gpu"] = _offload.button_pressed
	cfg["unload_vision_after_use"] = _unload_vision.button_pressed
	cfg["use_stateful_chat"] = _stateful.button_pressed
	cfg["bridge_enabled"] = _bridge.button_pressed
	cfg["bridge_port"] = int(_bridge_port.value)
	# roles
	if _chat_dd.selected >= 0:
		cfg["chat_model"] = str(_chat_dd.get_item_metadata(_chat_dd.selected))
	if _struct_dd.selected >= 0:
		cfg["structured_model"] = str(_struct_dd.get_item_metadata(_struct_dd.selected))
	if _vision_dd.selected >= 0:
		cfg["vision_model"] = str(_vision_dd.get_item_metadata(_vision_dd.selected))
	GrowAIConfig.save(cfg)
	var svc = get_node_or_null("/root/AIService")
	if svc != null and svc.has_method("setup"):
		svc.setup(cfg)
	visible = false
