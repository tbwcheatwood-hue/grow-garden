extends RefCounted
class_name GrowPlanOverlays
## Overlay helpers: canopy radius, companion/antagonist pairs. Pure functions.

static func canopy_radius_m(plant_def: Dictionary) -> float:
	var mature: Variant = plant_def.get("mature_size", {})
	if not (mature is Dictionary):
		return 0.3
	var spread: Variant = mature.get("spread_in", {})
	if spread is Dictionary:
		var mx := float(spread.get("max", 24))
		return max(0.1, mx * 0.0254 * 0.5)
	return 0.3

static func companion_pairs(project: Dictionary, pack: Dictionary) -> Array:
	# Returns [{"a": inst_id, "b": inst_id, "kind": "companion"|"conflict"}]
	var out: Array = []
	var insts: Array = project.get("plant_instances", [])
	for i in range(insts.size()):
		for j in range(i+1, insts.size()):
			var a: Dictionary = insts[i]
			var b: Dictionary = insts[j]
			var pa: Dictionary = GrowSchema.find_plant_def(pack, str(a.get("plant_id","")))
			var pb: Dictionary = GrowSchema.find_plant_def(pack, str(b.get("plant_id","")))
			var comps_a: Array = pa.get("companions", []) if pa.get("companions") is Array else []
			var confs_a: Array = pa.get("conflicts", []) if pa.get("conflicts") is Array else []
			var pid_b := str(b.get("plant_id",""))
			if comps_a.has(pid_b):
				out.append({"a": str(a.get("id","")), "b": str(b.get("id","")), "kind": "companion"})
			elif confs_a.has(pid_b):
				out.append({"a": str(a.get("id","")), "b": str(b.get("id","")), "kind": "conflict"})
	return out

static func square_foot_max_count(bed_w_m: float, bed_d_m: float, spacing_in: float) -> int:
	if spacing_in <= 0:
		return 0
	var spacing_m := spacing_in * 0.0254
	var cols := int(floor(bed_w_m / spacing_m))
	var rows := int(floor(bed_d_m / spacing_m))
	return max(0, cols * rows)