extends Node2D

const Inhabitant := preload("res://inhabitants/inhabitant.gd")
const REFRESH_MSEC := 100
const FONT_SIZE := 10
const BADGE_RADIUS := 10.0
const BADGE_PADDING := 1.0
const MIN_GROUP_DISTANCE := 18.0
const MAX_UNGROUPED_COUNT := 4
const COUNT_COLOR := Color.WHITE

var _next_refresh := 0
var _last_scale := Vector2.ZERO
var _last_view := Rect2()
var _groups: Array[Array] = []
var _badges: Dictionary[Vector2, int] = {}
var _font: Font = ThemeDB.fallback_font


func _process(_delta: float) -> void:
	var canvas := get_viewport().get_canvas_transform()
	var scale := canvas.get_scale()
	position = canvas.origin
	var view := get_viewport_rect()
	var now := Time.get_ticks_msec()
	if now >= _next_refresh or scale != _last_scale or view != _last_view:
		_next_refresh = now + REFRESH_MSEC
		_last_view = view
		_last_scale = scale
		_refresh(canvas, view, Inhabitant.RADIUS * scale.x)
	_update_badge_positions(canvas)


func _refresh(canvas: Transform2D, view: Rect2, radius: float) -> void:
	var group_distance := maxf(MIN_GROUP_DISTANCE, radius * 2.0)
	var group_distance_squared := group_distance * group_distance
	view = view.grow(radius)
	var grid: Dictionary[Vector2i, Array] = {}
	var anchors := PackedVector2Array()
	var counts := PackedInt32Array()
	var visible_inhabitants: Array[Inhabitant] = []
	var membership := PackedInt32Array()

	for inhabitant: Inhabitant in get_tree().get_nodes_in_group(Inhabitant.MAP_GROUP):
		if not inhabitant.is_visible_in_tree() or inhabitant.is_queued_for_deletion() or inhabitant.is_leaving_city():
			inhabitant.represented_by_group = false
			continue
		var center := canvas * inhabitant.global_position
		if not view.has_point(center):
			inhabitant.represented_by_group = false
			continue

		var cell := Vector2i((center / group_distance).floor())
		var closest := -1
		var closest_distance := group_distance_squared
		for y in range(cell.y - 1, cell.y + 2):
			for x in range(cell.x - 1, cell.x + 2):
				var neighbor := Vector2i(x, y)
				if not grid.has(neighbor):
					continue
				for index: int in grid[neighbor]:
					var distance := center.distance_squared_to(anchors[index])
					if distance <= closest_distance:
						closest_distance = distance
						closest = index

		if closest == -1:
			closest = anchors.size()
			if not grid.has(cell):
				grid[cell] = []
			grid[cell].append(closest)
			anchors.append(center)
			counts.append(0)

		counts[closest] += 1
		visible_inhabitants.append(inhabitant)
		membership.append(closest)

	var groups_by_anchor: Dictionary[int, Array] = {}
	for index in visible_inhabitants.size():
		var anchor := membership[index]
		var inhabitant := visible_inhabitants[index]
		inhabitant.represented_by_group = counts[anchor] > MAX_UNGROUPED_COUNT
		if inhabitant.represented_by_group:
			if not groups_by_anchor.has(anchor):
				groups_by_anchor[anchor] = []
			groups_by_anchor[anchor].append(inhabitant)

	_groups.assign(groups_by_anchor.values())


func _update_badge_positions(canvas: Transform2D) -> void:
	if _groups.is_empty() and _badges.is_empty():
		return
	var badges: Dictionary[Vector2, int] = {}
	for group in _groups:
		var position_sum := Vector2.ZERO
		var count := 0
		for inhabitant in group:
			if not is_instance_valid(inhabitant) or not inhabitant.is_visible_in_tree() or inhabitant.is_queued_for_deletion() or inhabitant.is_leaving_city():
				continue
			position_sum += inhabitant.global_position
			count += 1
		if count > MAX_UNGROUPED_COUNT:
			badges[canvas.basis_xform(position_sum / count)] = count
		else:
			_next_refresh = 0
			for inhabitant in group:
				if is_instance_valid(inhabitant):
					inhabitant.represented_by_group = false

	if badges != _badges:
		_badges = badges
		queue_redraw()


func _draw() -> void:
	var text_limit := 2.0 * (BADGE_RADIUS - BADGE_PADDING)
	var font_ascent := _font.get_ascent(FONT_SIZE)
	for center in _badges:
		var caption := str(_badges[center])
		var text_size := _font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
		var max_width := sqrt(maxf(1.0, text_limit * text_limit - text_size.y * text_size.y))
		var width_scale := minf(1.0, max_width / text_size.x)
		draw_circle(center, BADGE_RADIUS, Color.RED, true, -1.0, true)
		draw_circle(center, BADGE_RADIUS, Color(1.0, 1.0, 1.0, 1.0), false, 1.0, true)
		var baseline := center + Vector2(-text_size.x * width_scale / 2.0, font_ascent - text_size.y / 2.0)
		draw_set_transform(baseline, 0.0, Vector2(width_scale, 1.0))
		draw_string(_font, Vector2.ZERO, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, COUNT_COLOR)
		draw_set_transform(Vector2.ZERO)
