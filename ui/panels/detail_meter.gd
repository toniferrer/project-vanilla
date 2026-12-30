extends Control
## Shows individual places for small capacities and a continuous bar for larger ones.

@export var fill_color: StringName = &"open"

var _used := 0
var _capacity := 0
var _reserved := 0


func set_counts(used: int, capacity: int, reserved := 0) -> void:
	if _used == used and _capacity == capacity and _reserved == reserved:
		return
	_used = used
	_capacity = capacity
	_reserved = reserved
	queue_redraw()


func _draw() -> void:
	var track := get_theme_stylebox("background", &"DetailMeter")
	draw_style_box(track, Rect2(Vector2.ZERO, size))
	if _capacity <= 0:
		return
	var fill := get_theme_color(fill_color, &"DetailPanel")
	var reserved := get_theme_color(&"restricted", &"DetailPanel")
	var inner := size - Vector2(4, 4)
	if _capacity <= 12:
		var gap := 3.0
		var cell := (inner.x - gap * (_capacity - 1)) / _capacity
		var empty := get_theme_color(&"empty", &"DetailPanel")
		for index in _capacity:
			var color := fill if index < _used else (reserved if index < _used + _reserved else empty)
			draw_rect(Rect2(2.0 + index * (cell + gap), 2.0, cell, inner.y), color)
		return
	var occupied_width := inner.x * clampf(float(_used) / _capacity, 0.0, 1.0)
	var total_width := inner.x * clampf(float(_used + _reserved) / _capacity, 0.0, 1.0)
	draw_rect(Rect2(2.0, 2.0, occupied_width, inner.y), fill)
	draw_rect(Rect2(2.0 + occupied_width, 2.0, total_width - occupied_width, inner.y), reserved)