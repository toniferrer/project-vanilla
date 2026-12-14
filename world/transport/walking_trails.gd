extends Node2D

const TEXEL_SIZE := 2.0
const CHUNK_SIZE := 32
const BRUSH_RADIUS := 6.0
const MARK_SECONDS := 20.0
const LIFETIME_DAYS := 3
const UPDATE_INTERVAL := 0.5
const MAX_ALPHA := 198.0 / 255.0
const COMPACTED_EARTH := Color("#a7977b")


class TrailChunk:
	var image := Image.create_empty(CHUNK_SIZE, CHUNK_SIZE, false, Image.FORMAT_RGBA8)
	var sprite: Sprite2D
	var visible_pixels := 0


var bounds: Rect2
var lifetime: float
var _clock := 0.0
var _next_update := 0.0
var _usage: Dictionary[Vector2i, float] = {}
var _expires: Dictionary[Vector2i, float] = {}
var _chunks: Dictionary[Vector2i, TrailChunk] = {}
var _dirty: Dictionary[Vector2i, TrailChunk] = {}


func record_walk(world_position: Vector2, duration: float) -> void:
	var center := to_local(world_position)
	var extent := Vector2.ONE * BRUSH_RADIUS
	var first := Vector2i(((center - extent) / TEXEL_SIZE).floor())
	var last := Vector2i(((center + extent) / TEXEL_SIZE).floor())
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var cell := Vector2i(x, y)
			var point := _cell_center(cell)
			if not bounds.has_point(point) or point.distance_squared_to(center) > BRUSH_RADIUS ** 2:
				continue
			if _expires.get(cell, 0.0) > _clock:
				_expires[cell] = _clock + lifetime
				continue
			var usage: float = _usage.get(cell, 0.0) + duration
			if usage < MARK_SECONDS:
				_usage[cell] = usage
			else:
				_usage.erase(cell)
				_expires[cell] = _clock + lifetime
				_paint(cell, MAX_ALPHA)


func advance(delta: float) -> void:
	_clock += delta
	if _clock >= _next_update:
		_next_update = _clock + UPDATE_INTERVAL
		_refresh_marks()
	_upload_dirty()


func save_state() -> Array:
	var state: Array = []
	for cell: Vector2i in _usage:
		state.append([cell.x, cell.y, _usage[cell], 0.0])
	for cell: Vector2i in _expires:
		var remaining := _expires[cell] - _clock
		if remaining > 0.0:
			state.append([cell.x, cell.y, MARK_SECONDS, minf(remaining, lifetime)])
	return state


func restore_state(state: Array) -> void:
	for entry: Array in state:
		var cell := Vector2i(int(entry[0]), int(entry[1]))
		if not bounds.has_point(_cell_center(cell)):
			continue
		if entry[3] > 0.0:
			_expires[cell] = _clock + float(entry[3])
		else:
			_usage[cell] = float(entry[2])
	_refresh_marks()
	_upload_dirty()


func _cell_center(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * TEXEL_SIZE


func _refresh_marks() -> void:
	for cell: Vector2i in _expires.keys():
		var remaining := _expires[cell] - _clock
		if remaining <= 0.0:
			_expires.erase(cell)
		_paint(cell, MAX_ALPHA * clampf(remaining / lifetime, 0.0, 1.0))


func _paint(cell: Vector2i, alpha: float) -> void:
	var chunk_id := Vector2i((Vector2(cell) / CHUNK_SIZE).floor())
	var chunk: TrailChunk = _chunks.get(chunk_id)
	var alpha_byte := ceili(alpha * 255.0)
	if chunk == null:
		if alpha_byte == 0:
			return
		chunk = TrailChunk.new()
		chunk.sprite = Sprite2D.new()
		chunk.sprite.centered = false
		chunk.sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		chunk.sprite.scale = Vector2.ONE * TEXEL_SIZE
		chunk.sprite.position = Vector2(chunk_id * CHUNK_SIZE) * TEXEL_SIZE
		add_child(chunk.sprite)
		_chunks[chunk_id] = chunk

	var pixel := cell - chunk_id * CHUNK_SIZE
	var old_alpha := chunk.image.get_pixelv(pixel).a8
	if old_alpha == alpha_byte:
		return
	chunk.visible_pixels += int(alpha_byte > 0) - int(old_alpha > 0)
	chunk.image.set_pixelv(pixel, Color(COMPACTED_EARTH, float(alpha_byte) / 255.0))
	_dirty[chunk_id] = chunk


func _upload_dirty() -> void:
	for chunk_id: Vector2i in _dirty:
		var chunk := _dirty[chunk_id]
		if chunk.visible_pixels == 0:
			chunk.sprite.hide()
			chunk.sprite.queue_free()
			_chunks.erase(chunk_id)
			continue
		var texture := chunk.sprite.texture as ImageTexture
		if texture == null:
			chunk.sprite.texture = ImageTexture.create_from_image(chunk.image)
		else:
			texture.update(chunk.image)
	_dirty.clear()
