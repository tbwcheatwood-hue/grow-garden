extends RefCounted
class_name GrowPlanInspector
## Bed inspector helpers: drip-zone tallies and irrigation runtime.

static func drip_zone_stats(zone: Dictionary, project: Dictionary, et0_deficit_mm: float) -> Dictionary:
	# zone: {id,name,emitter_gph,emitter_count,bed_ids:[]}
	var gph := float(zone.get("emitter_gph", 0.0))
	var count := int(zone.get("emitter_count", 0))
	var total_gph := gph * count
	var bed_area_m2 := 0.0
	for bid in zone.get("bed_ids", []):
		var bed := GrowSchema.find_bed(project, str(bid))
		if not bed.is_empty():
			bed_area_m2 += float(bed.get("width_m",0))*float(bed.get("depth_m",0))
	# ET0 deficit mm over area -> liters needed (1 mm over 1 m2 = 1 L)
	var liters_needed := et0_deficit_mm / 1000.0 * bed_area_m2 * 1000.0  # mm->m * m2 = L? 1mm=0.001m; *m2 = m3; *1000=L
	# runtime minutes at total_gph (convert gph to L/min: 1 gal=3.785L)
	var gpm := total_gph * 3.78541 / 60.0
	var runtime_min := 0.0
	if gpm > 0:
		runtime_min = liters_needed / gpm
	return {
		"total_gph": total_gph,
		"bed_area_m2": bed_area_m2,
		"liters_needed": liters_needed,
		"runtime_min": runtime_min,
	}