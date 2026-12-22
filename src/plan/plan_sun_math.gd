extends RefCounted
class_name GrowPlanSunMath
## Solar position, shadow polygons and estimated sun hours for the plan editor.
## Pure math helpers; no scene nodes.

const PI2 := TAU

static func day_of_year(year: int, month: int, day: int) -> int:
	var m := [0,31,59,90,120,151,181,212,243,273,304,334]
	var doy: int = m[month-1] + day
	if month > 2 and _is_leap(year):
		doy += 1
	return doy

static func _is_leap(y: int) -> bool:
	return (y % 4 == 0 and y % 100 != 0) or (y % 400 == 0)

static func solar_declination_deg(doy: int) -> float:
	# Spencer approximation.
	var gamma := TAU * (doy - 1) / 365.0
	return (0.006918 - 0.399912 * cos(gamma) + 0.070257 * sin(gamma)
		- 0.006758 * cos(2*gamma) + 0.000907 * sin(2*gamma)) * (180.0 / PI)

static func equation_of_time_min(doy: int) -> float:
	var gamma := TAU * (doy - 1) / 365.0
	return (0.000075 + 0.001868 * cos(gamma) - 0.032077 * sin(gamma)
		- 0.014615 * cos(2*gamma) - 0.040849 * sin(2*gamma)) * 229.18

static func solar_position(lat_deg: float, lon_deg: float, year: int, month: int, day: int, hour: float) -> Dictionary:
	# Returns {"altitude": deg, "azimuth": deg (0=N, 90=E, 180=S, 270=W), "zenith": deg}
	var doy: int = day_of_year(year, month, day)
	var decl := solar_declination_deg(doy)
	var eot := equation_of_time_min(doy)
	var tz_offset_hours := 0.0  # caller may adjust; use local solar time approx
	var lst := hour + (eot / 60.0) + (lon_deg / 15.0) - tz_offset_hours
	var ha_deg := 15.0 * (lst - 12.0)
	var lat := deg_to_rad(lat_deg)
	var declr := deg_to_rad(decl)
	var har := deg_to_rad(ha_deg)
	var sin_alt := sin(lat)*sin(declr) + cos(lat)*cos(declr)*cos(har)
	var alt := rad_to_deg(asin(clamp(sin_alt, -1.0, 1.0)))
	var cos_az := (sin(declr) - sin(deg_to_rad(alt))*sin(lat)) / (cos(deg_to_rad(alt))*cos(lat) + 0.0001)
	cos_az = clamp(cos_az, -1.0, 1.0)
	var az := rad_to_deg(acos(cos_az))
	if ha_deg > 0:
		az = 360.0 - az
	return {"altitude": alt, "azimuth": az, "zenith": 90.0 - alt}

static func shadow_polygon(obstacle_rect: Rect2, height_m: float, sun_alt_deg: float, sun_az_deg: float, scale_px_per_m: float) -> PackedVector2Array:
	# Returns a polygon (screen/world space) of the shadow cast by a rectangular obstacle.
	# obstacle_rect is in world metres (x,z). Shadow extends opposite to sun azimuth.
	var poly := PackedVector2Array()
	if sun_alt_deg <= 2.0:
		return poly
	var shadow_len := height_m / tan(deg_to_rad(sun_alt_deg))
	# direction shadow points (away from sun): opposite azimuth
	var az_rad := deg_to_rad(sun_az_deg + 180.0)
	var dx := cos(az_rad) * shadow_len
	var dz := sin(az_rad) * shadow_len
	var corners := [Vector2(obstacle_rect.position.x, obstacle_rect.position.y),
		Vector2(obstacle_rect.end.x, obstacle_rect.position.y),
		Vector2(obstacle_rect.end.x, obstacle_rect.end.y),
		Vector2(obstacle_rect.position.x, obstacle_rect.end.y)]
	for c in corners:
		poly.append(c)
	for i in range(3, -1, -1):
		var c: Vector2 = corners[i]
		poly.append(c + Vector2(dx, dz))
	return poly

static func estimated_sun_hours(lat_deg: float, year: int, month: int, day: int, obstacles: Array, bed_rect: Rect2) -> float:
	# Approximate by sampling 9 daylight hours; subtract if bed center is in any shadow polygon.
	var bed_center := bed_rect.get_center()
	var hours := 0.0
	for h in range(7, 19):
		var sp := solar_position(lat_deg, 0.0, year, month, day, float(h))
		var alt: float = sp["altitude"]
		if alt <= 0.0:
			continue
		var in_shadow := false
		for obs in obstacles:
			if not (obs is Dictionary):
				continue
			var r := Rect2(Vector2(float(obs.get("x",0)), float(obs.get("z",0))), Vector2(float(obs.get("w",1)), float(obs.get("d",1))))
			var hpoly := shadow_polygon(r, float(obs.get("height_ft", obs.get("height_m",0))*0.3048 if obs.has("height_ft") else float(obs.get("height_m",0))), alt, sp["azimuth"], 1.0)
			if _point_in_polygon(bed_center, hpoly):
				in_shadow = true
				break
		if not in_shadow:
			hours += 1.0
	return hours

static func _point_in_polygon(p: Vector2, poly: PackedVector2Array) -> bool:
	if poly.size() < 3:
		return false
	var inside := false
	var j := poly.size() - 1
	for i in range(poly.size()):
		var pi: Vector2 = poly[i]
		var pj: Vector2 = poly[j]
		if ((pi.y > p.y) != (pj.y > p.y)) and (p.x < (pj.x - pi.x) * (p.y - pi.y) / (pj.y - pi.y) + pi.x):
			inside = not inside
		j = i
	return inside