@tool
extends Node2D

const ARRIVAL_OFFSET := Vector2(0.0, 22.0)
const PAVING := Color("#b5b39a")
const PAVING_JOINT := Color("#8f927b")
const FENCE_FRAME := Color("#45595a")
const FENCE_MESH := Color("#87968a")


func arrival_position() -> Vector2:
	return to_global(ARRIVAL_OFFSET)


func _draw() -> void:
	draw_rect(Rect2(-23, 0, 46, 38), Color("#626e5b"))
	draw_rect(Rect2(-20, 0, 40, 36), PAVING)
	for row in range(3):
		var y := row * 12.0
		draw_line(Vector2(-20, y), Vector2(20, y), PAVING_JOINT, 1.0)
		var joint_x := -5.0 if row % 2 == 0 else 5.0
		draw_line(Vector2(joint_x, y), Vector2(joint_x, y + 12), PAVING_JOINT, 1.0)

	_draw_fence(-94.0, -22.0)
	_draw_fence(22.0, 94.0)
	# The two open leaves leave the middle of the footpath clear.
	for side in [-1, 1]:
		var hinge := Vector2(side * 21, 12)
		var tip := Vector2(side * 15, 29)
		draw_line(hinge, tip, FENCE_FRAME, 4.0, true)
		draw_line(hinge, tip, FENCE_MESH, 1.0, true)
		draw_rect(Rect2(hinge - Vector2(2.5, 6), Vector2(5, 12)), FENCE_FRAME)

func _draw_fence(left: float, right: float) -> void:
	for segment in range(9):
		var x := left + segment * 8.0
		draw_line(Vector2(x, 6), Vector2(x + 8, 15), FENCE_MESH, 1.0, true)
		draw_line(Vector2(x, 15), Vector2(x + 8, 6), FENCE_MESH, 1.0, true)
	draw_line(Vector2(left, 6), Vector2(right, 6), FENCE_FRAME, 2.0)
	draw_line(Vector2(left, 15), Vector2(right, 15), FENCE_FRAME, 2.0)
	for x in [left, (left + right) * 0.5, right]:
		draw_rect(Rect2(x - 1.5, 3, 3, 15), FENCE_FRAME)
