@tool
extends Node2D

const MapCamera := preload("res://world/map_camera.gd")
const SPRITE := preload("res://world/external_connection.png")
const SPRITE_ANCHOR := Vector2(244.504, 300.377)
const WORLD_PIXELS_PER_METER := 6.0
const SPRITE_PIXELS_PER_METER := 30.0
const DOOR_FROM_CENTER_METERS := Vector2(1.0, 6.75)
const ARRIVAL_OFFSET := Vector2(0.0, 22.0)


func arrival_position() -> Vector2:
	return to_global(ARRIVAL_OFFSET)


func door_position() -> Vector2:
	return global_position


func _draw() -> void:
	# La fachada da al interior del mapa (+Y) y el umbral queda en el eje del acceso.
	var scale_in_world := WORLD_PIXELS_PER_METER / SPRITE_PIXELS_PER_METER
	var sprite_transform := MapCamera.PROJECTION.affine_inverse().scaled_local(Vector2.ONE * scale_in_world)
	sprite_transform.origin = -DOOR_FROM_CENTER_METERS * WORLD_PIXELS_PER_METER
	draw_set_transform_matrix(sprite_transform)
	draw_texture(SPRITE, -SPRITE_ANCHOR)
