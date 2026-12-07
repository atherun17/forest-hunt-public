extends RefCounted
## All times are simulation seconds; raid slots use their own authored order.

const RULES = preload("res://data/run_rules.json").data


static func day(elapsed: float) -> int:
	return 1 + floori((elapsed + 0.000001) / float(RULES.day_clock.day_sec))


static func local_time(elapsed: float) -> float:
	return maxf(0.0, elapsed - (day(elapsed) - 1) * float(RULES.day_clock.day_sec))


static func phase(elapsed: float) -> String:
	var seconds := local_time(elapsed)
	if seconds + 0.000001 >= float(RULES.day_clock.dawn_at_sec):
		return "dawn"
	if seconds + 0.000001 >= float(RULES.day_clock.night_at_sec):
		return "night"
	return "day"


static func daylight_slots() -> int:
	return int(RULES.timeline.daylight_raids_per_cycle)


static func raid_slot(number: int) -> int:
	return posmod(number - 1, daylight_slots() + 1)


static func raid_day(number: int) -> int:
	return 1 + floori(float(number - 1) / (daylight_slots() + 1))
