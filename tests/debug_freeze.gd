extends SceneTree

func _initialize() -> void:
	var region := GrowAlmanac.load_region()
	var fn: Dictionary = region.get("freeze_normals", {})
	print("freeze_normals spring:", fn.get("spring", {}))
	print("freeze_normals fall:", fn.get("fall", {}))
	var spring_md : String = str(fn.get("spring", {}).get(".50", "04-23"))
	var fall_md : String = str(fn.get("fall", {}).get(".50", "10-18"))
	print("spring_md:", spring_md)
	print("fall_md:", fall_md)
	var spring : String = GrowAlmanac._date(spring_md, 2027)
	var fall : String = GrowAlmanac._date(fall_md, 2027)
	print("spring:", spring)
	print("fall:", fall)
	Engine.get_singleton("SceneTree").quit(0)
