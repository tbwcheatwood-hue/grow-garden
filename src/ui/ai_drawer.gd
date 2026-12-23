extends Control
class_name GrowAIDrawer
## Slide-over AI advisor drawer. Built in code.

const UIKit = preload("res://src/ui/uikit.gd")
const GrowAIConfig = preload("res://src/core/ai_config.gd")
const GrowAIContext = preload("res://src/core/ai_context.gd")

var _visible_drawer := false
var _host_label: Label
var _model_label: Label
var _status_pill: PanelContainer
var _transcript: VBoxContainer
var _scroll: ScrollContainer
var _input: LineEdit
var _send_btn: Button
var _stop_btn: Button
var _progress: ProgressBar
var _progress_label: Label
var _context_view: TextEdit
var _context_panel: PanelContainer
var _profile_dd: OptionButton
var _thinking_box: VBoxContainer

var _current_req := ""
var _assistant_bubble: RichTextLabel = null
var _reasoning_bubble: RichTextLabel = null
var _reasoning_accordion: Button = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()

func _build() -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var sb := UIKit.stylebox(Color(0.98, 0.96, 0.92, 0.98), 0, Color(0.85, 0.65, 0.38, 0.4), 1, 12, 12)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	panel.add_child(root)

	# header
	var hdr := HBoxContainer.new()
	root.add_child(hdr)
	hdr.add_child(UIKit.label("AI Advisor", 18, UIKit.C_INK, "display"))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(sp)
	var newchat := UIKit.compact_button("New chat", false, true, 80, 10)
	newchat.pressed.connect(func(): _new_chat())
	hdr.add_child(newchat)
	var ctxbtn := UIKit.compact_button("Context", false, true, 70, 10)
	ctxbtn.pressed.connect(func(): _toggle_context())
	hdr.add_child(ctxbtn)
	var closebtn := UIKit.compact_button("×", false, true, 36, 12)
	closebtn.pressed.connect(func(): hide_drawer())
	hdr.add_child(closebtn)

	# status pill
	_status_pill = PanelContainer.new()
	root.add_child(_status_pill)
	var pillbox := HBoxContainer.new()
	_status_pill.add_child(pillbox)
	_host_label = UIKit.label("Offline", 11, UIKit.C_INK_SOFT, "bold")
	pillbox.add_child(_host_label)
	_model_label = UIKit.label("", 11, UIKit.C_INK_FAINT, "regular")
	pillbox.add_child(_model_label)

	# profile switcher
	_profile_dd = OptionButton.new()
	_profile_dd.custom_minimum_size = Vector2(200, 28)
	root.add_child(_profile_dd)
	_profile_dd.item_selected.connect(_on_profile_switch)

	# progress
	_progress = ProgressBar.new()
	_progress.custom_minimum_size = Vector2(0, 12)
	_progress.visible = false
	root.add_child(_progress)
	_progress_label = UIKit.label("", 9, UIKit.C_INK_FAINT, "regular")
	_progress_label.visible = false
	root.add_child(_progress_label)

	# transcript scroll
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size = Vector2(0, 200)
	root.add_child(_scroll)
	_transcript = VBoxContainer.new()
	_transcript.add_theme_constant_override("separation", 6)
	_scroll.add_child(_transcript)

	# context viewer
	_context_panel = PanelContainer.new()
	_context_panel.visible = false
	_context_panel.custom_minimum_size = Vector2(0, 120)
	root.add_child(_context_panel)
	_context_view = TextEdit.new()
	_context_view.editable = false
	_context_view.custom_minimum_size = Vector2(0, 120)
	_context_panel.add_child(_context_view)

	# quick chips
	var chips := HBoxContainer.new()
	root.add_child(chips)
	for q in ["What can I sow this week?", "Audit my beds for spacing/companions", "Weather & frost prep", "Summarize morning priorities"]:
		var b := UIKit.compact_button(q, false, true, 0, 9)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func(txt=q): _send(txt))
		chips.add_child(b)

	# input row
	var inrow := HBoxContainer.new()
	root.add_child(inrow)
	_input = LineEdit.new()
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.placeholder_text = "Ask about your garden…"
	_input.text_submitted.connect(func(_t): _send(_input.text))
	inrow.add_child(_input)
	_send_btn = UIKit.button("Send", "primary", "sm", 11)
	_send_btn.pressed.connect(func(): _send(_input.text))
	inrow.add_child(_send_btn)
	_stop_btn = UIKit.compact_button("Stop", false, true, 50, 10)
	_stop_btn.visible = false
	_stop_btn.pressed.connect(func(): _cancel())
	inrow.add_child(_stop_btn)

	# wire AIService signals
	var svc = _svc()
	if svc != null:
		svc.stream_delta.connect(_on_delta)
		svc.reasoning_delta.connect(_on_reasoning)
		svc.stream_completed.connect(_on_completed)
		svc.model_load_progress.connect(_on_load_progress)
		svc.prompt_processing_progress.connect(_on_prompt_progress)
		svc.model_load_started.connect(_on_load_started)
		svc.model_load_finished.connect(_on_load_finished)

func _svc():
	return get_node_or_null("/root/AIService")

func show_drawer() -> void:
	visible = true
	_refresh_status()
	_refresh_profiles()

func hide_drawer() -> void:
	visible = false

func toggle() -> void:
	visible = not visible
	if visible:
		show_drawer()

func _refresh_profiles() -> void:
	_profile_dd.clear()
	var cfg := GrowAIConfig.load()
	for p in cfg.get("profiles", []):
		_profile_dd.add_item(str(p.get("label", p.get("id", ""))))
	# select active
	var active := str(cfg.get("active_profile_id", ""))
	var i := 0
	for p in cfg.get("profiles", []):
		if str(p.get("id","")) == active:
			_profile_dd.selected = i
		i += 1

func _on_profile_switch(idx: int) -> void:
	var cfg := GrowAIConfig.load()
	if idx < cfg.get("profiles", []).size():
		cfg["active_profile_id"] = str(cfg["profiles"][idx].get("id",""))
		GrowAIConfig.save(cfg)
		var svc = _svc()
		if svc != null and svc.has_method("setup"):
			svc.setup(cfg)
		if svc != null and svc.has_method("reset_chat"):
			svc.reset_chat()
		_refresh_status()

func _refresh_status() -> void:
	var cfg := GrowAIConfig.load()
	if not bool(cfg.get("enabled", false)):
		_host_label.text = "AI disabled"
		_model_label.text = ""
		return
	var svc = _svc()
	# discover lazily
	if svc != null and svc.has_method("client") == false:
		pass
	# We'll just show configured model
	var chat_model := str(cfg.get("chat_model", ""))
	_host_label.text = "LM Studio"
	_model_label.text = chat_model if chat_model != "" else "no model selected"

func _new_chat() -> void:
	var svc = _svc()
	if svc != null and svc.has_method("reset_chat"):
		svc.reset_chat()
	_clear_transcript()

func _clear_transcript() -> void:
	for c in _transcript.get_children():
		c.queue_free()
	_assistant_bubble = null
	_reasoning_bubble = null

func _toggle_context() -> void:
	_context_panel.visible = not _context_panel.visible
	if _context_panel.visible:
		_update_context()

func _update_context() -> void:
	var project := Grow.project
	var weather := WeatherService.snapshot if has_node("/root/WeatherService") else {}
	var snap := GrowAIContext.build_snapshot(project, Grow.pack, Grow.region, weather, [], project.get("journal_entries", []), GrowAIConfig.load())
	_context_view.text = JSON.stringify(snap, "  ") + "\n\n~%d tokens" % GrowAIContext._estimate_tokens(snap)

func _send(text: String) -> void:
	text = text.strip_edges()
	if text == "":
		return
	_input.text = ""
	# user bubble
	var ub := _bubble("You", text, Color(0.85, 0.9, 0.85))
	_transcript.add_child(ub)
	# assistant placeholder
	var ab := _bubble("Assistant", "", Color(0.95, 0.94, 0.9))
	_transcript.add_child(ab)
	_assistant_bubble = ab.get_node("Body") as RichTextLabel
	_reasoning_bubble = null
	_stop_btn.visible = true
	_send_btn.disabled = true
	_current_req = "req_%d" % Time.get_ticks_msec()
	var svc = _svc()
	if svc == null:
		_assistant_bubble.text = "AI service unavailable."
		_finish()
		return
	# build messages
	var messages := [{"role": "user", "content": text}]
	# run discover first if needed? skip
	svc.stream_chat(_current_req, messages)

func _bubble(who: String, text: String, bg: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UIKit.stylebox(bg, 8, Color(0.8,0.75,0.65,0.4), 1, 8, 6)
	p.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	p.add_child(v)
	v.add_child(UIKit.label(who, 10, UIKit.C_INK, "bold"))
	var body := RichTextLabel.new()
	body.name = "Body"
	body.bbcode_enabled = true
	body.fit_content = true
	body.scroll_active = false
	body.text = text
	v.add_child(body)
	return p

func _on_delta(req_id: String, t: String) -> void:
	if req_id != _current_req or _assistant_bubble == null:
		return
	_assistant_bubble.text += t

func _on_reasoning(req_id: String, t: String) -> void:
	if req_id != _current_req:
		return
	if _reasoning_bubble == null:
		# create accordion
		var acc := Button.new()
		acc.text = "Thinking…"
		acc.toggle_mode = true
		_transcript.add_child(acc)
		var rb := RichTextLabel.new()
		rb.bbcode_enabled = true
		rb.fit_content = true
		rb.visible = false
		_transcript.add_child(rb)
		acc.toggled.connect(func(on): rb.visible = on)
		_reasoning_bubble = rb
		_reasoning_accordion = acc
	if _reasoning_bubble != null:
		_reasoning_bubble.text += t

func _on_completed(req_id: String, result: Dictionary) -> void:
	if req_id != _current_req:
		return
	_stop_btn.visible = false
	_send_btn.disabled = false
	# telemetry footer
	var stats = result.get("stats", {})
	if stats is Dictionary and not (stats as Dictionary).is_empty():
		var footer := UIKit.label("tok/s: %s  TTFT: %s  out: %s" % [str(stats.get("tokens_per_second","")), str(stats.get("time_to_first_token","")), str(stats.get("total_output_tokens",""))], 9, UIKit.C_INK_FAINT, "regular")
		_transcript.add_child(footer)
	_finish()

func _finish() -> void:
	_stop_btn.visible = false
	_send_btn.disabled = false
	_current_req = ""

func _cancel() -> void:
	var svc = _svc()
	if svc != null and _current_req != "":
		svc.cancel_stream(_current_req)
	_stop_btn.visible = false
	_send_btn.disabled = false

func _on_load_started(req_id: String, instance_id: String) -> void:
	_progress.visible = true
	_progress_label.visible = true
	_progress_label.text = "Loading model into VRAM…"

func _on_load_progress(req_id: String, progress: float) -> void:
	_progress.value = progress * 100.0

func _on_load_finished(req_id: String, load_time_sec: float) -> void:
	_progress.visible = false
	_progress_label.visible = false

func _on_prompt_progress(req_id: String, progress: float) -> void:
	_progress.visible = true
	_progress_label.visible = true
	_progress_label.text = "Reading garden context… %d%%" % int(progress * 100)
	_progress.value = progress * 100.0
	if progress >= 1.0:
		_progress.visible = false
		_progress_label.visible = false
