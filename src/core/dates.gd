extends RefCounted
class_name GrowDates
## Date-only helpers for G.R.O.W. Planting dates are civil dates (YYYY-MM-DD), never instants.
## All ordinals count days since 1970-01-01. Month lengths and leap years are handled exactly.

const MONTH_NAMES := ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
const MONTH_SHORT := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
const WEEKDAY_NAMES := ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
const WEEKDAY_SHORT := ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

static func is_leap_year(year: int) -> bool:
	return (year % 4 == 0 and year % 100 != 0) or year % 400 == 0

static func days_in_month(year: int, month: int) -> int:
	match month:
		1, 3, 5, 7, 8, 10, 12:
			return 31
		4, 6, 9, 11:
			return 30
		2:
			return 29 if is_leap_year(year) else 28
	return 0

static func is_valid_date(value: String) -> bool:
	if value.length() != 10 or value[4] != "-" or value[7] != "-":
		return false
	if not value.substr(0, 4).is_valid_int() or not value.substr(5, 2).is_valid_int() or not value.substr(8, 2).is_valid_int():
		return false
	var y := int(value.substr(0, 4))
	var m := int(value.substr(5, 2))
	var d := int(value.substr(8, 2))
	if y < 1900 or y > 2200 or m < 1 or m > 12:
		return false
	return d >= 1 and d <= days_in_month(y, m)

static func make_date(year: int, month: int, day: int) -> String:
	return "%04d-%02d-%02d" % [year, month, day]

static func parse_date(value: String) -> Dictionary:
	if not is_valid_date(value):
		return {"year": 0, "month": 0, "day": 0}
	return {"year": int(value.substr(0, 4)), "month": int(value.substr(5, 2)), "day": int(value.substr(8, 2))}

static func to_ordinal(year: int, month: int, day: int) -> int:
	var y := year
	var m := month
	if m <= 2:
		y -= 1
	var era: int = int(floor(float(y) / 400.0))
	var yoe: int = y - era * 400
	var mp: int = m + (-3 if m > 2 else 9)
	var doy: int = int((153 * mp + 2) / 5) + day - 1
	var doe: int = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
	return era * 146097 + doe - 719468

static func date_to_ordinal(value: String) -> int:
	var p := parse_date(value)
	if int(p["year"]) == 0:
		return 0
	return to_ordinal(int(p["year"]), int(p["month"]), int(p["day"]))

static func from_ordinal(ordinal: int) -> String:
	var z: int = ordinal + 719468
	var era: int = int(floor(float(z) / 146097.0))
	var doe: int = z - era * 146097
	var yoe: int = int((doe - int(doe / 1460) + int(doe / 36524) - int(doe / 146096)) / 365)
	var y: int = yoe + era * 400
	var doy: int = doe - (365 * yoe + int(yoe / 4) - int(yoe / 100))
	var mp: int = int((5 * doy + 2) / 153)
	var d: int = doy - int((153 * mp + 2) / 5) + 1
	var m: int = mp + (3 if mp < 10 else -9)
	if m <= 2:
		y += 1
	return make_date(y, m, d)

static func add_days(value: String, days: int) -> String:
	return from_ordinal(date_to_ordinal(value) + days)

static func diff_days(from_value: String, to_value: String) -> int:
	## Number of days from `from_value` to `to_value` (to - from).
	return date_to_ordinal(to_value) - date_to_ordinal(from_value)

static func weekday_index(value: String) -> int:
	## 0 = Sunday ... 6 = Saturday. 1970-01-01 was a Thursday.
	return posmod(date_to_ordinal(value) + 4, 7)

static func weekday_name(value: String, short: bool = false) -> String:
	var idx := weekday_index(value)
	return WEEKDAY_SHORT[idx] if short else WEEKDAY_NAMES[idx]

static func month_name(month: int, short: bool = false) -> String:
	var idx := clampi(month - 1, 0, 11)
	return MONTH_SHORT[idx] if short else MONTH_NAMES[idx]

static func day_of_year(value: String) -> int:
	var p := parse_date(value)
	return date_to_ordinal(value) - to_ordinal(int(p["year"]), 1, 1) + 1

static func from_day_of_year(year: int, doy: int) -> String:
	return from_ordinal(to_ordinal(year, 1, 1) + doy - 1)

static func start_of_week(value: String) -> String:
	## Monday-based week, matching ISO 8601.
	var wd := weekday_index(value) # 0 Sun .. 6 Sat
	var back := 1 if wd == 0 else wd - 1
	return add_days(value, -back)

static func end_of_week(value: String) -> String:
	return add_days(start_of_week(value), 6)

static func week_dates(week_start: String) -> Array:
	var out: Array = []
	for i in 7:
		out.append(add_days(week_start, i))
	return out

static func iso_week(value: String) -> Dictionary:
	var wd := weekday_index(value)
	var monday_offset := 1 if wd == 0 else wd - 1
	var thursday := add_days(value, 3 - monday_offset)
	var tp := parse_date(thursday)
	var iso_year := int(tp["year"])
	var jan4 := make_date(iso_year, 1, 4)
	var week1_monday := start_of_week(jan4)
	var week := int((date_to_ordinal(thursday) - date_to_ordinal(week1_monday)) / 7) + 1
	return {"year": iso_year, "week": week, "start": add_days(thursday, -3), "end": add_days(thursday, 3)}

static func format_week_range(week_start: String) -> String:
	var e := add_days(week_start, 6)
	var sp := parse_date(week_start)
	var ep := parse_date(e)
	if int(sp["month"]) == int(ep["month"]):
		return "%s %d–%d, %d" % [month_name(int(sp["month"]), true), int(sp["day"]), int(ep["day"]), int(ep["year"])]
	if int(sp["year"]) == int(ep["year"]):
		return "%s %d – %s %d, %d" % [month_name(int(sp["month"]), true), int(sp["day"]), month_name(int(ep["month"]), true), int(ep["day"]), int(sp["year"])]
	return "%s %d, %d – %s %d, %d" % [month_name(int(sp["month"]), true), int(sp["day"]), int(sp["year"]), month_name(int(ep["month"]), true), int(ep["day"]), int(ep["year"])]

static func format_short(value: String) -> String:
	var p := parse_date(value)
	if int(p["year"]) == 0:
		return value
	return "%s, %s %d" % [weekday_name(value, true), month_name(int(p["month"]), true), int(p["day"])]

static func format_long(value: String) -> String:
	var p := parse_date(value)
	if int(p["year"]) == 0:
		return value
	return "%s, %s %d, %d" % [weekday_name(value), month_name(int(p["month"])), int(p["day"]), int(p["year"])]

static func format_day_month(value: String) -> String:
	var p := parse_date(value)
	if int(p["year"]) == 0:
		return value
	return "%s %d" % [month_name(int(p["month"]), true), int(p["day"])]

static func format_range(start_value: String, end_value: String, include_year: bool = true) -> String:
	if start_value == end_value:
		return format_short(start_value) + (", %d" % int(parse_date(start_value)["year"]) if include_year else "")
	var sp := parse_date(start_value)
	var ep := parse_date(end_value)
	if int(sp["year"]) == 0 or int(ep["year"]) == 0:
		return "%s – %s" % [start_value, end_value]
	var base := ""
	if int(sp["year"]) == int(ep["year"]):
		if int(sp["month"]) == int(ep["month"]):
			base = "%s %d–%d" % [month_name(int(sp["month"]), true), int(sp["day"]), int(ep["day"])]
		else:
			base = "%s %d – %s %d" % [month_name(int(sp["month"]), true), int(sp["day"]), month_name(int(ep["month"]), true), int(ep["day"])]
		if include_year:
			base += ", %d" % int(sp["year"])
	else:
		base = "%s, %d – %s, %d" % [format_day_month(start_value), int(sp["year"]), format_day_month(end_value), int(ep["year"])]
	return base

static func range_overlap_days(a_start: String, a_end: String, b_start: String, b_end: String) -> int:
	var lo := maxi(date_to_ordinal(a_start), date_to_ordinal(b_start))
	var hi := mini(date_to_ordinal(a_end), date_to_ordinal(b_end))
	return maxi(0, hi - lo + 1)

static func clamp_date(value: String, lo: String, hi: String) -> String:
	if date_to_ordinal(value) < date_to_ordinal(lo):
		return lo
	if date_to_ordinal(value) > date_to_ordinal(hi):
		return hi
	return value

static func today_iso() -> String:
	## Tests and demo captures can pin a day with GROW_TODAY=YYYY-MM-DD. The UI labels a pinned day.
	var env_today := OS.get_environment("GROW_TODAY").strip_edges()
	if is_valid_date(env_today):
		return env_today
	var d := Time.get_date_dict_from_system()
	return make_date(int(d["year"]), int(d["month"]), int(d["day"]))

static func demo_clock_active() -> bool:
	return is_valid_date(OS.get_environment("GROW_TODAY").strip_edges())

static func now_utc_iso() -> String:
	return Time.get_datetime_string_from_system(true, false) + "Z"

static func now_local_iso() -> String:
	var offset_min := int(Time.get_time_zone_from_system().get("bias", 0))
	var sign_str := "+" if offset_min >= 0 else "-"
	var abs_min: int = absi(offset_min)
	return "%s%s%02d:%02d" % [Time.get_datetime_string_from_system(false, false), sign_str, int(abs_min / 60), abs_min % 60]

static func now_local_epoch() -> int:
	return int(Time.get_unix_time_from_system())

static func parse_iso_to_utc(value: String) -> int:
	## Accepts ISO 8601 with offset or Z. Returns 0 when the value cannot be parsed.
	var s := value.strip_edges()
	if s == "":
		return 0
	if s.ends_with("Z"):
		return int(Time.get_unix_time_from_datetime_string(s.substr(0, s.length() - 1)))
	# Split date-time from the trailing offset.
	var t_pos := s.find("T")
	if t_pos < 0:
		t_pos = s.find(" ")
	if t_pos < 0:
		return 0
	var time_part := s.substr(0, t_pos + 9 if s.length() >= t_pos + 9 else s.length())
	var rest := s.substr(t_pos + 1)
	var sign := 1
	var off_h := 0
	var off_m := 0
	var plus := rest.rfind("+")
	var minus := rest.rfind("-")
	var sep := maxi(plus, minus) if maxi(plus, minus) > 7 else -1
	if sep >= 0:
		sign = 1 if rest[sep] == "+" else -1
		var off := rest.substr(sep + 1)
		var pieces := off.split(":")
		if pieces.size() >= 1 and pieces[0].is_valid_int():
			off_h = int(pieces[0])
		if pieces.size() >= 2 and pieces[1].is_valid_int():
			off_m = int(pieces[1])
	elif s.ends_with("Z") or s.ends_with("z"):
		pass
	var base := time_part.replace(" ", "T")
	if base.length() < 19:
		base = s.substr(0, t_pos)
	var epoch := int(Time.get_unix_time_from_datetime_string(base))
	if sep >= 0:
		epoch -= sign * (off_h * 3600 + off_m * 60)
	return epoch

static func format_age(minutes: int) -> String:
	if minutes < 1:
		return "just now"
	if minutes < 60:
		return "%d min ago" % minutes
	if minutes < 48 * 60:
		return "%d h ago" % int(minutes / 60)
	return "%d days ago" % int(minutes / 1440)
