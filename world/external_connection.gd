@tool
extends Node2D

const MARKER_RADIUS := 22.0
const MARKER_COLOR := Color(0.14, 0.45, 0.90)


func arrival_position() -> Vector2:
	return to_global(Vector2(0.0, MARKER_RADIUS))


func _draw() -> void:
	draw_circle(Vector2(0.0, MARKER_RADIUS), MARKER_RADIUS, MARKER_COLOR, true, -1.0, true)
