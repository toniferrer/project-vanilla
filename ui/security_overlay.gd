extends Node2D

const Building := preload("res://buildings/building.gd")
const Camera := preload("res://buildings/security_camera.gd")
const Light := preload("res://buildings/security_light.gd")
const Station := preload("res://buildings/police_station.gd")
const SAFE := Color(0.2, 0.8, 0.2, 0.55)
const MEDIUM := Color(0.9, 0.9, 0.2, 0.55)
const VULNERABLE := Color(0.9, 0.5, 0.1, 0.55)
const DANGER := Color(0.9, 0.1, 0.1, 0.55)
const POLICE := Color(0.2, 0.4, 0.9, 0.23)
const UNKNOWN := Color(0.65, 0.70, 0.76, 0.50)

var city: Node2D
var show_modules := true
var show_police := true
var show_criminals := true
var _cached_revision := -1
var _elapsed := 0.0
var _blink := false
var _radius_markers: Array[Dictionary] = []


func _ready() -> void:
	hide()
	set_process(false)


func set_active(enabled: bool) -> void:
	visible = enabled
	set_process(enabled)
	if enabled:
		_rebuild()
	else:
		for tile: Building in city._building_entrances:
			tile.set_instance_shader_parameter(&"security_tint", Color.TRANSPARENT)
	queue_redraw()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < 0.15:
		return
	_elapsed = 0.0
	_blink = not _blink
	if _cached_revision != city._crime.security.revision:
		_rebuild()
	queue_redraw()


func _rebuild() -> void:
	_cached_revision = city._crime.security.revision
	_radius_markers.clear()
	for entrance: Building in city._modules_by_entrance:
		var kind := entrance.kind()
		if kind == Building.Kind.POLICE_STATION and city._police.has_coverage(entrance):
			_radius_markers.append({"position": entrance.global_position, "radius": Station.COVERAGE_RADIUS * 48.0,
				"color": POLICE, "police": true})
		var modules: Dictionary = city._modules_by_entrance[entrance]
		var security: float = city._crime.security.cached_building_security(entrance)
		var color := _color_for(security)
		for tile: Building in modules:
			tile.set_instance_shader_parameter(&"security_tint",
				Color("#c2ccdbbb") if kind == Building.Kind.SECURITY_FENCE else color)
			if kind == Building.Kind.SECURITY_CAMERA:
				_radius_markers.append({"position": tile.global_position, "radius": Camera.DETECTION_RADIUS * 48.0,
					"color": Color(SAFE, 0.14), "police": false})
			elif kind == Building.Kind.SECURITY_LIGHT:
				_radius_markers.append({"position": tile.global_position, "radius": Light.LIGHT_RADIUS * 48.0,
					"color": Color(MEDIUM, 0.16), "police": false})


func _draw() -> void:
	if not visible or city == null:
		return
	for mark in _radius_markers:
		if (mark.police and show_police) or (not mark.police and show_modules):
			draw_circle(to_local(mark.position), mark.radius, mark.color, true, -1.0, true)
	if not show_criminals:
		return
	for resident: Building.Inhabitant in city._crime.active:
		if is_instance_valid(resident) and resident.visible:
			var point := to_local(resident.global_position) + Vector2(0, -13)
			var color := Color("#ffcf66") if resident.criminal_profile.state == CriminalProfile.State.FLEEING else Color("#ff626a")
			draw_circle(point, 5.0, Color(color, 1.0 if _blink else 0.36), true, -1.0, true)


func _color_for(level: float) -> Color:
	if level < 0.0:
		return UNKNOWN
	if level >= 80.0:
		return SAFE
	if level >= 40.0:
		return MEDIUM
	if level >= 15.0:
		return VULNERABLE
	return DANGER
