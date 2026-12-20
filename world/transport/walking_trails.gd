extends Node2D

const LEGACY_TEXEL_SIZE := 2.0
const TEXEL_SIZE := 3.0
const CHUNK_SIZE := 32
const BRUSH_RADIUS := 4.0
const MARK_SECONDS := 20.0
const LIFETIME_DAYS := 3
const UPDATE_INTERVAL := 0.5
const MAX_ALPHA := 198.0 / 255.0
const COMPACTED_EARTH := Color("#a7977b")
const SAMPLE_BUDGET_USEC := 2200
const REFRESH_BUDGET_USEC := 1000
const UPLOAD_BUDGET_USEC := 600


class TrailChunk:
	var image := Image.create_empty(CHUNK_SIZE, CHUNK_SIZE, false, Image.FORMAT_RGBA8)
	var sprite: Sprite2D
	var marks: Dictionary[Vector2i, bool] = {}


var bounds: Rect2
var lifetime: float
var _clock := 0.0
var _next_update := 0.0
var _usage: Dictionary[Vector2i, float] = {}
var _expires: Dictionary[Vector2i, float] = {}
var _chunks: Dictionary[Vector2i, TrailChunk] = {}
var _dirty: Dictionary[Vector2i, TrailChunk] = {}
var _samples := PackedVector2Array()
var _durations := PackedFloat64Array()
var _sample_times := PackedFloat64Array()
var _next_sample := 0
var _refresh_chunks: Array[Vector2i] = []


func record_walk(world_position: Vector2, duration: float) -> void:
	_samples.append(to_local(world_position))
	_durations.append(duration)
	_sample_times.append(_clock)


func record_walk_batch(start: Vector2, stride: Vector2, steps: int, step_delta: float) -> void:
	var center := to_local(start + stride * 0.5)
	var local_stride := to_local(start + stride) - to_local(start)
	for step in steps:
		_samples.append(center + local_stride * step)
		_durations.append(step_delta)
		_sample_times.append(_clock)


func pending_samples() -> int:
	return _samples.size() - _next_sample


func _apply_sample(center: Vector2, duration: float, recorded_at: float) -> void:
	var extent := Vector2.ONE * BRUSH_RADIUS
	var first := Vector2i(((center - extent) / TEXEL_SIZE).floor())
	var last := Vector2i(((center + extent) / TEXEL_SIZE).floor())
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var cell := Vector2i(x, y)
			var point := _cell_center(cell)
			if not bounds.has_point(point) or point.distance_squared_to(center) > BRUSH_RADIUS ** 2:
				continue
			if _expires.get(cell, 0.0) > recorded_at:
				_expires[cell] = recorded_at + lifetime
				continue
			var usage: float = _usage.get(cell, 0.0) + duration
			if usage < MARK_SECONDS:
				_usage[cell] = usage
			else:
				_usage.erase(cell)
				_add_mark(cell, recorded_at + lifetime)


func advance(delta: float) -> void:
	_clock += delta


func process_pending() -> void:
	_process_samples(Time.get_ticks_usec() + SAMPLE_BUDGET_USEC)
	if _refresh_chunks.is_empty() and _clock >= _next_update:
		_next_update = _clock + UPDATE_INTERVAL
		_refresh_chunks = _chunks.keys()
	var deadline := Time.get_ticks_usec() + REFRESH_BUDGET_USEC
	while not _refresh_chunks.is_empty() and Time.get_ticks_usec() < deadline:
		_refresh_chunk(_refresh_chunks.pop_back())
	deadline = Time.get_ticks_usec() + UPLOAD_BUDGET_USEC
	while not _dirty.is_empty() and Time.get_ticks_usec() < deadline:
		var chunk_id := Vector2i.ZERO
		for dirty_id: Vector2i in _dirty:
			chunk_id = dirty_id
			break
		_upload_chunk(chunk_id)


func _process_samples(deadline: int) -> void:
	while _next_sample < _samples.size() and Time.get_ticks_usec() < deadline:
		_apply_sample(_samples[_next_sample], _durations[_next_sample], _sample_times[_next_sample])
		_next_sample += 1
	if _next_sample == _samples.size():
		if _next_sample > 0:
			_samples.clear()
			_durations.clear()
			_sample_times.clear()
			_next_sample = 0
	elif _next_sample >= 8192 and _next_sample >= pending_samples():
		_samples = _samples.slice(_next_sample)
		_durations = _durations.slice(_next_sample)
		_sample_times = _sample_times.slice(_next_sample)
		_next_sample = 0


func save_state() -> Array:
	_process_samples(9223372036854775807)
	var state: Array = []
	for cell: Vector2i in _usage:
		state.append([cell.x, cell.y, _usage[cell], 0.0])
	for cell: Vector2i in _expires:
		var remaining := _expires[cell] - _clock
		if remaining > 0.0:
			state.append([cell.x, cell.y, MARK_SECONDS, minf(remaining, lifetime)])
	return state


func restore_state(state: Array, saved_texel_size := LEGACY_TEXEL_SIZE) -> void:
	var migrated := saved_texel_size != TEXEL_SIZE
	for entry: Array in state:
		var cell := Vector2i(int(entry[0]), int(entry[1]))
		if migrated:
			var old_center := (Vector2(cell) + Vector2.ONE * 0.5) * saved_texel_size
			cell = Vector2i((old_center / TEXEL_SIZE).floor())
		if not bounds.has_point(_cell_center(cell)):
			continue
		if entry[3] > 0.0:
			var expiration := _clock + float(entry[3])
			if expiration > _expires.get(cell, 0.0):
				_usage.erase(cell)
				_add_mark(cell, expiration)
		elif not _expires.has(cell):
			_usage[cell] = maxf(_usage.get(cell, 0.0), float(entry[2]))


func _cell_center(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2.ONE * 0.5) * TEXEL_SIZE


func _add_mark(cell: Vector2i, expiration: float) -> void:
	_expires[cell] = expiration
	var chunk_id := Vector2i((Vector2(cell) / CHUNK_SIZE).floor())
	var chunk: TrailChunk = _chunks.get(chunk_id)
	if chunk == null:
		chunk = TrailChunk.new()
		chunk.sprite = Sprite2D.new()
		chunk.sprite.centered = false
		chunk.sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		chunk.sprite.scale = Vector2.ONE * TEXEL_SIZE
		chunk.sprite.position = Vector2(chunk_id * CHUNK_SIZE) * TEXEL_SIZE
		add_child(chunk.sprite)
		_chunks[chunk_id] = chunk
	chunk.marks[cell] = true
	_paint(chunk_id, chunk, cell, expiration - _clock)


func _refresh_chunk(chunk_id: Vector2i) -> void:
	var chunk: TrailChunk = _chunks.get(chunk_id)
	if chunk == null:
		return
	# Las pisadas pendientes aún pueden renovar una marca en su instante original.
	var processed_until := _clock if pending_samples() == 0 else _sample_times[_next_sample]
	for cell: Vector2i in chunk.marks.keys():
		var expiration := _expires[cell]
		if expiration <= processed_until:
			_expires.erase(cell)
			chunk.marks.erase(cell)
			_dirty[chunk_id] = chunk
		_paint(chunk_id, chunk, cell, expiration - _clock)


func _paint(chunk_id: Vector2i, chunk: TrailChunk, cell: Vector2i, remaining: float) -> void:
	var alpha_byte := ceili(MAX_ALPHA * clampf(remaining / lifetime, 0.0, 1.0) * 255.0)
	var pixel := cell - chunk_id * CHUNK_SIZE
	if chunk.image.get_pixelv(pixel).a8 == alpha_byte:
		return
	chunk.image.set_pixelv(pixel, Color(COMPACTED_EARTH, float(alpha_byte) / 255.0))
	_dirty[chunk_id] = chunk


func _upload_chunk(chunk_id: Vector2i) -> void:
	var chunk := _dirty[chunk_id]
	_dirty.erase(chunk_id)
	if chunk.marks.is_empty():
		chunk.sprite.hide()
		chunk.sprite.queue_free()
		_chunks.erase(chunk_id)
		return
	var texture := chunk.sprite.texture as ImageTexture
	if texture == null:
		chunk.sprite.texture = ImageTexture.create_from_image(chunk.image)
	else:
		texture.update(chunk.image)
