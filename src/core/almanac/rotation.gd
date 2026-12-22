extends RefCounted
class_name GrowAlmanacRotation
## 3-year botanical family rotation validator.

const FAMILIES := ["Solanaceae", "Brassicaceae", "Cucurbitaceae", "Fabaceae", "Apiaceae", "Alliaceae", "Asteraceae", "Chenopodiaceae"]

static func family_of(plant: Dictionary) -> String:
	var f := str(plant.get("botanical_family", plant.get("family", ""))).strip_edges()
	if f == "":
		return ""
	# normalize capitalization
	return f

static func warnings(project: Dictionary, pack: Dictionary) -> Array:
	## Returns array of {bed_id, family, prior_year, crop, message}.
	var out: Array = []
	var history: Array = project.get("season_history", [])
	var current_year := int(project.get("planning_year", 2027))
	# Map bed_id -> list of (year, family, plant_id)
	var by_bed: Dictionary = {}
	for h in history:
		if not (h is Dictionary):
			continue
		var bed_id := str(h.get("bed_id", ""))
		if bed_id == "":
			continue
		if not by_bed.has(bed_id):
			by_bed[bed_id] = []
		by_bed[bed_id].append(h)
	# Current season: beds with plant instances
	var instances: Array = project.get("plant_instances", [])
	for inst in instances:
		if not (inst is Dictionary):
			continue
		var bed_id := str(inst.get("bed_id", ""))
		var plant_id := str(inst.get("plant_id", ""))
		var plant := {}
		for pl in pack.get("plants", []):
			if str(pl.get("id", "")) == plant_id:
				plant = pl
				break
		# custom plants
		for cp in project.get("custom_plants", []):
			if str(cp.get("id", "")) == plant_id:
				plant = cp
				break
		var fam := family_of(plant)
		if fam == "":
			continue
		# check prior 3 years
		var prior: Array = by_bed.get(bed_id, [])
		for h in prior:
			var py := int(h.get("year", 0))
			if py == 0 or py >= current_year:
				continue
			if current_year - py > 3:
				continue
			if str(h.get("botanical_family", h.get("family", ""))) == fam:
				out.append({
					"bed_id": bed_id,
					"family": fam,
					"prior_year": py,
					"crop": str(h.get("plant_id", "")),
					"message": "Same botanical family (%s) occupied this bed in %d. Consider rotating." % [fam, py],
				})
	return out