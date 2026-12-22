extends RefCounted
class_name GrowAlmanacGDD
## Growing Degree Day helpers.

static func gdd_daily(tmax_c: float, tmin_c: float, tbase_c: float) -> float:
	var avg := (tmax_c + tmin_c) / 2.0
	return maxf(0.0, avg - tbase_c)

static func accumulate(tmax: Array, tmin: Array, tbase_c: float) -> float:
	var total := 0.0
	var n := mini(tmax.size(), tmin.size())
	for i in n:
		total += gdd_daily(float(tmax[i]), float(tmin[i]), tbase_c)
	return total

static func shift_harvest_days(base_days: int, actual_gdd: float, target_gdd: float) -> int:
	## If actual GDD < target, delay harvest; if more, accelerate.
	if target_gdd <= 0.0:
		return base_days
	var ratio := actual_gdd / target_gdd
	if ratio <= 0.0:
		return base_days
	# days scaled inversely by GDD ratio, clamped to +/- 21 days.
	var delta := int(round((1.0 / ratio - 1.0) * float(base_days)))
	delta = clampi(delta, -21, 21)
	return base_days + delta