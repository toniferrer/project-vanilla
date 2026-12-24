extends Polygon2D

const Currency := preload("res://world/economy/currency.gd")
const CONSTRUCTION_COST := 10 * Currency.UNIT
const SPEED_MULTIPLIER := 1.2
const COLOR := Color("#8a857c")
const SIZE := Vector2(48, 48)
const HALF_SIZE := SIZE * 0.5
const OUTLINE := [
	Vector2(-HALF_SIZE.x, -HALF_SIZE.y),
	Vector2(HALF_SIZE.x, -HALF_SIZE.y),
	Vector2(HALF_SIZE.x, HALF_SIZE.y),
	Vector2(-HALF_SIZE.x, HALF_SIZE.y),
]

# Campo histórico de guardado. El pavimento deriva sus conexiones de la posición.
var turns := 0


func _init() -> void:
	polygon = PackedVector2Array(OUTLINE)
	hide()


static func footprint(center: Vector2) -> Rect2:
	return Rect2(center - HALF_SIZE, SIZE)
