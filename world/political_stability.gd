extends RefCounted

const HISTORY_DAYS := 7
const PRESSURE_THRESHOLD := 70
const SUPPORT_THRESHOLD := 40
const TRIGGER_DAYS := 3
const CRISIS_DAYS := 30
const RECOVERY_PRESSURE_THRESHOLD := 50
const RECOVERY_SUPPORT_THRESHOLD := 50
const NO_POLICE_SUPPORT := -1

var pressure_history: Array[int] = []
var support_history: Array[int] = []
var critical_days := 0
var crisis_deadline := 0


func close_day(next_day: int, wellbeing: int, distress_share: float, police_support: float) -> void:
	pressure_history.append(roundi(0.75 * (100 - wellbeing) + 25.0 * distress_share))
	support_history.append(roundi(police_support))
	if pressure_history.size() > HISTORY_DAYS:
		pressure_history.pop_front()
		support_history.pop_front()
	var current_pressure := pressure()
	var current_support := support()
	if crisis_deadline > 0:
		if next_day <= crisis_deadline and current_pressure < RECOVERY_PRESSURE_THRESHOLD \
				and current_support > RECOVERY_SUPPORT_THRESHOLD:
			crisis_deadline = 0
		return
	var critical := current_pressure > PRESSURE_THRESHOLD and current_support >= 0 \
		and current_support < SUPPORT_THRESHOLD
	critical_days = critical_days + 1 if critical else 0
	if critical_days == TRIGGER_DAYS:
		crisis_deadline = next_day + CRISIS_DAYS
		critical_days = 0


func pressure() -> int:
	return _average(pressure_history, 0)


func support() -> int:
	if support_history.is_empty() or support_history.back() == NO_POLICE_SUPPORT:
		return NO_POLICE_SUPPORT
	return _average(support_history, NO_POLICE_SUPPORT)


func _average(history: Array[int], empty_value: int) -> int:
	var total := 0
	var count := 0
	for value in history:
		if value >= 0:
			total += value
			count += 1
	return roundi(float(total) / count) if count > 0 else empty_value


func save_state() -> Dictionary:
	return {
		"pressure_history": pressure_history.duplicate(),
		"support_history": support_history.duplicate(),
		"critical_days": critical_days,
		"crisis_deadline": crisis_deadline,
	}


func restore(state: Dictionary) -> void:
	pressure_history.assign(state.pressure_history)
	support_history.assign(state.support_history)
	critical_days = int(state.critical_days)
	crisis_deadline = int(state.crisis_deadline)
