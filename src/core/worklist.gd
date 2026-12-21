extends RefCounted
class_name GrowWorklist
## Lightweight worklist helpers for Today and the almanac. The rules engine is GrowAlmanac.

static func empty() -> Dictionary:
\treturn {"items": [], "generated_at": "", "region_label": "", "units": "imperial"}
