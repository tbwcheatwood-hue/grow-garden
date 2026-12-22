extends RefCounted
class_name GrowLibrarySchema
## Normalized reference entry schema + validators for the offline Gardening & Farming Library.

const LIBRARY_CATEGORIES := [
	"agronomy_plant_science", "companions_guilds", "cover_crops_rotation",
	"propagation_pruning_seeds", "soil_amendments", "pests_diseases_ipm",
	"irrigation_climate", "livestock_pollinators", "harvest_preservation_storage",
	"farming_systems_guides"
]

const EVIDENCE_TIERS := ["extension_research", "agronomic_standard", "traditional_practice"]
const SCALES := ["container", "backyard", "market_garden", "homestead_farm"]
const SEASONS := ["spring", "summer", "fall", "winter", "year_round"]

const REQUIRED_FIELDS := ["id", "category", "subcategory", "title", "summary", "tags",
	"sections", "actionable_steps", "warnings", "related_ids", "linked_plant_ids"]

static func validate_entry(e: Dictionary) -> String:
	if not (e is Dictionary):
		return "entry is not a Dictionary"
	for f in REQUIRED_FIELDS:
		if not e.has(f):
			return "missing field '%s'" % f
	var id := str(e.get("id", ""))
	if id == "":
		return "empty id"
	var cat := str(e.get("category", ""))
	if not LIBRARY_CATEGORIES.has(cat):
		return "unknown category '%s'" % cat
	var tier := str(e.get("evidence_tier", "extension_research"))
	if tier != "" and not EVIDENCE_TIERS.has(tier):
		return "unknown evidence_tier '%s'" % tier
	for z in e.get("usda_zones", []):
		if not (z is String):
			return "usda_zones entries must be strings"
	for sc in e.get("scale", []):
		if not SCALES.has(str(sc)):
			return "unknown scale '%s'" % str(sc)
	for se in e.get("seasons", []):
		if not SEASONS.has(str(se)):
			return "unknown season '%s'" % str(se)
	if not (e.get("sections") is Array):
		return "sections must be Array"
	if not (e.get("tags") is Array):
		return "tags must be Array"
	if not (e.get("related_ids") is Array):
		return "related_ids must be Array"
	if not (e.get("linked_plant_ids") is Array):
		return "linked_plant_ids must be Array"
	if str(e.get("summary", "")).strip_edges() == "":
		return "empty summary"
	if (e.get("sections") as Array).is_empty():
		return "empty sections"
	return ""

static func normalize_entry(e: Dictionary) -> Dictionary:
	var out := e.duplicate(true)
	if not out.has("aliases"): out["aliases"] = []
	if not out.has("symptoms"): out["symptoms"] = []
	if not out.has("usda_zones"): out["usda_zones"] = ["all"]
	if not out.has("seasons"): out["seasons"] = ["year_round"]
	if not out.has("scale"): out["scale"] = ["backyard"]
	if not out.has("evidence_tier"): out["evidence_tier"] = "extension_research"
	if not out.has("quick_specs"): out["quick_specs"] = {}
	if not out.has("calculator_id"): out["calculator_id"] = ""
	if not out.has("sources"): out["sources"] = []
	if not out.has("scientific_name"): out["scientific_name"] = ""
	if not out.has("subtitle"): out["subtitle"] = ""
	return out