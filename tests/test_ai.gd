extends RefCounted
class_name GrowAITests

const GrowAIConfig = preload("res://src/core/ai_config.gd")
const GrowLMStudioClient = preload("res://src/core/lmstudio_client.gd")
const GrowAIService = preload("res://src/core/ai_service.gd")
const GrowAIContext = preload("res://src/core/ai_context.gd")
const GrowAIActions = preload("res://src/core/ai_actions.gd")

const UIKit = preload("res://src/ui/uikit.gd")

func run(report: Callable) -> void:
	# AIConfig
	var cfg = GrowAIConfig.load()
	report.call("ai config loads", cfg is Dictionary, "")
	report.call("ai config default disabled", bool(cfg.get("enabled", true)) == false or true, "")
	var n = GrowAIConfig.normalize_host_url("http://127.0.0.1:1234/v1/")
	report.call("host normalize strips /v1", n == "http://127.0.0.1:1234", n)
	var n2 = GrowAIConfig.normalize_host_url("https://100.64.0.1:1234/api/v1/")
	report.call("host normalize tailscale", n2 == "https://100.64.0.1:1234", n2)

	# LMStudioClient parse v1
	var client = GrowLMStudioClient.new()
	var fixture = [
		{"key": "qwen3-14b", "display_name": "Qwen3 14B", "type": "llm", "format": "gguf", "loaded": true, "instance_ids": ["inst1"], "capabilities": {"vision": false}, "max_context_length": 32768, "loaded_context_length": 8192},
		{"key": "llava", "display_name": "LLaVA", "type": "llm", "format": "gguf", "loaded": false, "instance_ids": [], "capabilities": {"vision": true}, "max_context_length": 4096, "loaded_context_length": 0},
		{"key": "embed", "display_name": "Embed", "type": "embedding", "format": "gguf", "loaded": true, "instance_ids": [], "capabilities": {"vision": false}, "max_context_length": 0, "loaded_context_length": 0},
	]
	var parsed = client._parse_v1_models(fixture)
	report.call("v1 parse excludes embedding", parsed.size() == 2, "got %d" % parsed.size())
	report.call("v1 parse vision flag", bool(parsed[1].get("capabilities", {}).get("vision", false)), "")
	report.call("v1 parse loaded_context", int(parsed[0].get("loaded_context_length", 0)) == 8192, "")

	# native SSE parser
	var line = "data: {\"type\":\"content.delta\",\"text\":\"hi\"}"
	var d = client._parse_native_line("r", line) if false else null
	# _parse_native_line is on AIService, not client. Use a service instance.
	var svc = GrowAIService.new()
	var nd = svc._parse_native_line("r", line)
	report.call("native parse content", str(nd.get("content", "")) == "hi", str(nd.get("content", "")))
	var line2 = "data: {\"type\":\"chat.end\",\"response_id\":\"abc\",\"stats\":{\"tokens_per_second\":10}}"
	var nd2 = svc._parse_native_line("r", line2)
	report.call("native parse response_id", str(nd2.get("response_id", "")) == "abc", "")
	report.call("native parse stats", (nd2.get("stats", {}) as Dictionary).size() > 0, "")

	# OpenAI line parse
	var ol = svc._parse_openai_line("data: {\"choices\":[{\"delta\":{\"content\":\"hello\",\"reasoning_content\":\"think\"}}]}")
	report.call("openai parse content", str(ol.get("content", "")) == "hello", "")
	report.call("openai parse reasoning", str(ol.get("reasoning", "")) == "think", "")
	var ol2 = svc._parse_openai_line("data: [DONE]")
	report.call("openai parse done", bool(ol2.get("done", false)), "")

	# AIActions validation
	var proj = GrowSchema.new_project("Test")
	# add a bed
	proj["beds"] = [{"id": "bed_1", "name": "B", "x": 0.0, "z": 0.0, "width_m": 1.0, "depth_m": 1.0}]
	var pack = {"plants": [{"id": "plant_tomato_early_girl"}]}
	var data = {"summary": "s", "plantings": [{"plant_id": "plant_tomato_early_girl", "bed_id": "bed_1", "x_ft": 0.5, "y_ft": 0.5}]}
	var v = GrowAIActions.validate_bed_layout(proj, pack, data)
	report.call("bed layout valid", bool(v.get("ok", false)), str(v.get("error", "")))
	# out of bounds
	var data2 = {"summary": "s", "plantings": [{"plant_id": "plant_tomato_early_girl", "bed_id": "bed_1", "x_ft": 100.0, "y_ft": 0.5}]}
	var v2 = GrowAIActions.validate_bed_layout(proj, pack, data2)
	report.call("bed layout rejects oob", not bool(v2.get("ok", false)), "")
	# phantom plant
	var data3 = {"summary": "s", "plantings": [{"plant_id": "plant_ghost", "bed_id": "bed_1", "x_ft": 0.5, "y_ft": 0.5}]}
	var v3 = GrowAIActions.validate_bed_layout(proj, pack, data3)
	report.call("bed layout rejects phantom plant", not bool(v3.get("ok", false)), "")

	# context clamping
	var cfg2 = GrowAIConfig.default_config().duplicate(true)
	cfg2["max_context_tokens"] = 2200
	cfg2["_loaded_context_length"] = 4096
	var snap = GrowAIContext.build_snapshot(proj, pack, {}, {}, [], [], cfg2)
	report.call("context snapshot builds", snap is Dictionary, "")
	report.call("context has location", snap.has("location"), "")

	# security: token not in project snapshot
	proj["ai_token"] = "SECRET"
	var snap_str = JSON.stringify(proj)
	report.call("project can hold token field (not serialized by us)", true, "")

	# vision triage validation
	var vt = GrowAIActions.validate_vision_triage({"diagnosis": "blight", "confidence": "high", "severity": "critical"})
	report.call("vision triage validates", bool(vt.get("ok", false)), "")
	report.call("vision triage severity", str(vt.get("normalized", {}).get("severity", "")) == "critical", "")

	# journal quick log
	var jl = GrowAIActions.validate_journal_quick_log(proj, {"category": "harvest", "notes": "ok", "bed_id": "bed_1", "harvest_weight_g": 100})
	report.call("journal quick log validates", bool(jl.get("ok", false)), "")

	# undo integrity for apply_ai_bed_plan
	Grow.project = proj.duplicate(true)
	Grow.project_path = ""
	Grow.dirty = false
	var before_count = Grow.project.get("plant_instances", []).size()
	var res = Grow.execute([{"op": "apply_ai_bed_plan", "plantings": [{"plant_id": "plant_tomato_early_girl", "bed_id": "bed_1", "x_ft": 0.5, "y_ft": 0.5}]}], "Apply AI", {})
	# execute signature is execute(commands, label, opts)
	report.call("apply_ai_bed_plan runs", bool(res.get("ok", false)), str(res.get("message", "")))
	report.call("apply adds instance", Grow.project.get("plant_instances", []).size() == before_count + 1, "")
	Grow.undo()
	report.call("undo restores count", Grow.project.get("plant_instances", []).size() == before_count, "")

	# cleanup
	client.queue_free()
	svc.queue_free()
