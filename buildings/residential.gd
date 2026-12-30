extends "res://buildings/building.gd"

signal resident_count_changed(delta: int)

const MapCamera := preload("res://world/map_camera.gd")
const CAPACITY := 3
const HIGH_DENSITY_CAPACITY := 30
const INFORMAL_HOME_CAPACITY := 3
const SOCIAL_HOUSING_CAPACITY := 2

enum Slot { FREE, RESERVED, OCCUPIED }

const POLLUTION_WARNING_THRESHOLD := 0.3

var upgraded_to_high_density := false
var _slots: Dictionary[int, Slot] = {}
var _residents := 0
var _vacancy_warning: Node2D
var _pollution_warning: Node2D
var _pollution_level := 0.0


func kind() -> Kind:
	return Kind.HIGH_DENSITY_RESIDENTIAL if upgraded_to_high_density else Kind.RESIDENTIAL


func module_capacity() -> int:
	return family_capacity(kind())


static func family_capacity(building_kind: Kind) -> int:
	match building_kind:
		Kind.LOW_DENSITY_RESIDENTIAL:
			return 1
		Kind.HIGH_DENSITY_RESIDENTIAL:
			return HIGH_DENSITY_CAPACITY
		Kind.INFORMAL_HOME:
			return INFORMAL_HOME_CAPACITY
		Kind.SOCIAL_HOUSING:
			return SOCIAL_HOUSING_CAPACITY
	return CAPACITY


func resident_count() -> int:
	return _residents


func set_group_capacity(capacity: int, residents: int, jobs: int) -> void:
	super.set_group_capacity(capacity, residents, jobs)
	_update_vacancy_warning()


func set_group_resident_count(count: int) -> void:
	_update_occupancy(count)
	_update_vacancy_warning()


func _update_vacancy_warning() -> void:
	var empty_home := kind() != Kind.INFORMAL_HOME and group_capacity() > 0 and group_occupancy() == 0
	if empty_home and _vacancy_warning == null:
		_vacancy_warning = Node2D.new()
		_vacancy_warning.name = "NoResidentsWarning"
		_vacancy_warning.z_index = 2
		_vacancy_warning.transform = MapCamera.UNPROJECT.scaled_local(Vector2.ONE * 0.65)
		_vacancy_warning.position = MapCamera.UNPROJECT * Vector2(0, -42)
		var unshaded := CanvasItemMaterial.new()
		unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		_vacancy_warning.material = unshaded
		_vacancy_warning.draw.connect(_draw_vacancy_warning)
		add_child(_vacancy_warning)
	if _vacancy_warning != null:
		_vacancy_warning.visible = empty_home


func _draw_vacancy_warning() -> void:
	var amber := Color("#ffd48b")
	_vacancy_warning.draw_circle(Vector2.ZERO, 14.0, Color("#24364afa"), true, -1.0, true)
	_vacancy_warning.draw_arc(Vector2.ZERO, 13.0, 0.0, TAU, 32, amber, 2.0, true)
	_vacancy_warning.draw_line(Vector2(0, -6), Vector2(0, 1), amber, 3.0, true)
	_vacancy_warning.draw_circle(Vector2(0, 6), 1.6, amber, true, -1.0, true)


func _update_pollution_warning(pollution: float) -> void:
	_pollution_level = pollution
	var show_warning := pollution > POLLUTION_WARNING_THRESHOLD
	if show_warning and _pollution_warning == null:
		_pollution_warning = Node2D.new()
		_pollution_warning.name = "PollutionWarning"
		_pollution_warning.z_index = 2
		_pollution_warning.transform = MapCamera.UNPROJECT.scaled_local(Vector2.ONE * 0.65)
		_pollution_warning.position = MapCamera.UNPROJECT * Vector2(22, -42)
		var unshaded := CanvasItemMaterial.new()
		unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		_pollution_warning.material = unshaded
		_pollution_warning.draw.connect(_draw_pollution_warning)
		add_child(_pollution_warning)
	if _pollution_warning != null:
		_pollution_warning.visible = show_warning
		if show_warning:
			_pollution_warning.queue_redraw()


func _draw_pollution_warning() -> void:
	var color := Color("#E5A93C")
	if _pollution_level >= 0.7:
		color = Color("#A62C22")
	elif _pollution_level >= 0.5:
		color = Color("#F28C33")
	_pollution_warning.draw_circle(Vector2.ZERO, 12.0, Color("#24364afa"), true, -1.0, true)
	_pollution_warning.draw_arc(Vector2.ZERO, 11.0, 0.0, TAU, 32, color, 2.0, true)
	for i in 3:
		var y := -4.0 + i * 4.0
		var alpha := 1.0 - i * 0.25
		_pollution_warning.draw_arc(Vector2(0, y), 5.0 - i, PI, TAU, 8, Color(color, alpha), 1.5, true)


func vacant_slot() -> int:
	var slot := 0
	while _slots.has(slot):
		slot += 1
	return slot


func move_resident_here(inhabitant: Inhabitant) -> void:
	var previous_home := inhabitant.get_parent() as Polygon2D
	var previous_slot := inhabitant.home_slot
	inhabitant.departed.disconnect(previous_home._release_slot.bind(previous_slot))
	previous_home._release_slot(previous_slot)
	_configure_resident(inhabitant, vacant_slot())
	inhabitant.resettle_family_home(self)


func reserve_slot(slot: int) -> void:
	_set_slot(slot, Slot.RESERVED)


func release_reservation(slot: int) -> void:
	_set_slot(slot, Slot.FREE)


func settle_arrival(inhabitant: Inhabitant, slot: int) -> void:
	_configure_resident(inhabitant, slot)
	inhabitant.reparent(self, false)
	inhabitant.z_index = 0
	inhabitant.settle_at_home()
	inhabitant_spawned.emit(inhabitant)


func restore_resident(state: Dictionary, day: int, working_age: int, retirement_age := -1,
		work_bans := 0) -> Inhabitant:
	var inhabitant := Inhabitant.new()
	inhabitant.minimum_working_age = working_age
	inhabitant.retirement_age = retirement_age
	inhabitant.work_bans = work_bans
	_configure_resident(inhabitant, int(state.slot))
	inhabitant.position = to_local(_entrance.global_position)
	inhabitant.restore_progress(state, day)
	add_child(inhabitant)
	return inhabitant


func _configure_resident(inhabitant: Inhabitant, slot: int) -> void:
	inhabitant.color = color
	inhabitant.routes = routes
	inhabitant.home_building = _entrance
	inhabitant.home_slot = slot
	inhabitant.parking_offset_y = (posmod(slot, 3) - 1) * 6.0
	inhabitant.departed.connect(_release_slot.bind(slot))
	_set_slot(slot, Slot.OCCUPIED)


func _release_slot(slot: int) -> void:
	_set_slot(slot, Slot.FREE)


func _set_slot(slot: int, state: Slot) -> void:
	var delta := int(state == Slot.OCCUPIED) - int(_slots.get(slot) == Slot.OCCUPIED)
	if state == Slot.FREE:
		_slots.erase(slot)
	else:
		_slots[slot] = state
	if delta != 0:
		_residents += delta
		resident_count_changed.emit(delta)
