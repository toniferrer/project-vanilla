@tool
extends Node2D

const MapCamera := preload("res://world/map_camera.gd")
const SPRITE := preload("res://world/external_connection.png")
const SPRITE_ANCHOR := Vector2(244.504, 300.377)
const WORLD_PIXELS_PER_METER := 6.0
const SPRITE_PIXELS_PER_METER := 30.0
const DOOR_FROM_CENTER_METERS := Vector2(1.0, 6.75)
const ARRIVAL_OFFSET := Vector2(0.0, 22.0)
const TERRITORY_NAMES := ["Valdoria", "Montelumbre", "Sierra Clara", "Costa de Bruma"]
const REGIMES := ["Democracia", "Dictadura"]
const DEFAULT_STABILITY := 100
const CONFISCATION_PENALTY := 2
const SUSPENSION_PENALTY := 3
const OPEN_BORDER_RECOVERY := 1
const SUSPENSION_GRACE_DAYS := 1
const STABILITY_REASONS := {
	"confiscation": "Expropiación en frontera",
	"suspension": "Suspensión prolongada de entradas",
	"reopening": "Entradas abiertas durante todo el día",
}

var profile: Dictionary


func assign_profile(generator: RandomNumberGenerator) -> void:
	profile = {
		"name": TERRITORY_NAMES[generator.randi_range(0, TERRITORY_NAMES.size() - 1)],
		"regime": REGIMES[generator.randi_range(0, REGIMES.size() - 1)],
		"stability": DEFAULT_STABILITY,
	}


func record_suspension_change(day: int) -> void:
	profile["suspension_changed_day"] = day


func close_border_day(day: int, suspended: bool) -> void:
	var full_days := day - int(profile.get("suspension_changed_day", 0))
	if suspended and full_days > SUSPENSION_GRACE_DAYS:
		_change_stability(-SUSPENSION_PENALTY, "suspension")
	elif not suspended and full_days > 0:
		_change_stability(OPEN_BORDER_RECOVERY, "reopening")


func record_confiscation() -> void:
	_change_stability(-CONFISCATION_PENALTY, "confiscation")


func _change_stability(points: int, reason: String) -> void:
	var previous := int(profile.stability)
	var current := clampi(previous + points, 0, DEFAULT_STABILITY)
	if previous != current:
		profile.stability = current
		profile["stability_change"] = current - previous
		profile["stability_reason"] = reason


func contains_point(point: Vector2) -> bool:
	var sprite_position := _sprite_transform().affine_inverse() * to_local(point)
	return Rect2(-SPRITE_ANCHOR, SPRITE.get_size()).has_point(sprite_position)


func set_highlighted(highlighted: bool) -> void:
	self_modulate = Color(0.75, 0.93, 1.25) if highlighted else Color.WHITE


func arrival_position() -> Vector2:
	return to_global(ARRIVAL_OFFSET)


func door_position() -> Vector2:
	return global_position


func _draw() -> void:
	draw_set_transform_matrix(_sprite_transform())
	draw_texture(SPRITE, -SPRITE_ANCHOR)


func _sprite_transform() -> Transform2D:
	# La fachada da al interior del mapa (+Y) y el umbral queda en el eje del acceso.
	var scale_in_world := WORLD_PIXELS_PER_METER / SPRITE_PIXELS_PER_METER
	var sprite_transform := MapCamera.PROJECTION.affine_inverse().scaled_local(Vector2.ONE * scale_in_world)
	sprite_transform.origin = -DOOR_FROM_CENTER_METERS * WORLD_PIXELS_PER_METER
	return sprite_transform
