class_name SecurityUpgrades
extends Resource

const IDS := ["reinforced_door", "alarm_connected", "safe_box", "underground_vault"]

var reinforced_door: bool = false
var alarm_connected: bool = false
var safe_box: bool = false
var underground_vault: bool = false


func get_total_bonus() -> float:
	var bonus := 0.0
	if reinforced_door:
		bonus += 20.0
	if alarm_connected:
		bonus += 25.0
	if safe_box:
		bonus += 15.0
	if underground_vault:
		bonus += 30.0
	return bonus


func has_upgrade(upgrade: String) -> bool:
	match upgrade:
		"reinforced_door":
			return reinforced_door
		"alarm_connected":
			return alarm_connected
		"safe_box":
			return safe_box
		"underground_vault":
			return underground_vault
	return false


func add_upgrade(upgrade: String) -> void:
	match upgrade:
		"reinforced_door":
			reinforced_door = true
		"alarm_connected":
			alarm_connected = true
		"safe_box":
			safe_box = true
		"underground_vault":
			underground_vault = true


func save_state() -> Dictionary:
	var state := {}
	for id in IDS:
		if has_upgrade(id):
			state[id] = true
	return state


func restore_state(state: Dictionary) -> void:
	reinforced_door = state.get("reinforced_door", false)
	alarm_connected = state.get("alarm_connected", false)
	safe_box = state.get("safe_box", false)
	underground_vault = state.get("underground_vault", false)


static func valid_state(state: Variant) -> bool:
	if not state is Dictionary:
		return false
	for id in state:
		if id not in IDS or not state[id] is bool:
			return false
	return true
