extends Node2D
## Capa compartida de pavimento. Las posiciones se conservan en el plano del suelo.

const Camera := preload("res://world/map_camera.gd")
const Street := preload("res://world/transport/cobblestone_street.gd")
const SIDES := [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]
const TILE_PIXELS := Vector2i(96, 56)
const TILE_SIZE := Vector2(Camera.PROJECTION.x.x, Camera.PROJECTION.x.y) * Street.SIZE * 2.0
const EDGE_TOLERANCE := 0.001
const DEMOLITION_COLOR := Color(1.0, 0.38, 0.38)
const BLOCKED_COLOR := Color(0.85, 0.43, 0.43)
const PREVIEW_COLOR := Color(1.05, 1.18, 1.28)
const OVERVIEW_COLOR := Color("#6b5d4f")

static var _atlas: ImageTexture

var _modules: Dictionary[Vector2, Street] = {}
var _buckets: Dictionary[Vector2i, Array] = {}
var _tiles: Dictionary[Vector2, RID] = {}
var _dirty: Dictionary[Vector2, bool] = {}
var _preview_tiles: Dictionary[Vector2, RID] = {}
var _preview_masks: Dictionary[Vector2, int] = {}
var _preview_locations: Array[Vector2] = []
var _preview_allowed := false
var _demolition: Dictionary[Vector2, bool] = {}
var _overview := false


func _ready() -> void:
	z_index = -1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _atlas == null:
		_atlas = _make_atlas()


func _exit_tree() -> void:
	for item in _tiles.values():
		RenderingServer.free_rid(item)
	for item in _preview_tiles.values():
		RenderingServer.free_rid(item)
	_tiles.clear()
	_preview_tiles.clear()
	_preview_masks.clear()
	_preview_locations = []
	for center in _modules:
		_dirty[center] = true


func add_module(module: Street) -> void:
	var center := module.global_position
	_modules[center] = module
	var bucket := _bucket(center)
	if not _buckets.has(bucket):
		_buckets[bucket] = []
	_buckets[bucket].append(center)
	_mark_neighbors(center)


func remove_module(module: Street) -> void:
	var center := module.global_position
	_mark_neighbors(center)
	_modules.erase(center)
	var bucket := _bucket(center)
	var centers: Array = _buckets[bucket]
	centers.erase(center)
	if centers.is_empty():
		_buckets.erase(bucket)
	_demolition.erase(center)


func refresh() -> void:
	if _dirty.is_empty():
		return
	var locations := _preview_locations
	var allowed := _preview_allowed
	show_preview([], false)
	for center in _dirty:
		if not _modules.has(center):
			RenderingServer.free_rid(_tiles[center])
			_tiles.erase(center)
			continue
		if not _tiles.has(center):
			_tiles[center] = _new_item()
		_draw_tile(_tiles[center], center, _connection_mask(center, {}, {}))
	_dirty.clear()
	show_preview(locations, allowed)


func _mark_neighbors(center: Vector2) -> void:
	_dirty[center] = true
	for side: Vector2 in SIDES:
		var neighbor: Variant = _neighbor(center + side * Street.SIZE, _buckets)
		if neighbor != null:
			_dirty[neighbor] = true


func overlaps(area: Rect2) -> bool:
	var first := _bucket(area.position - Street.HALF_SIZE)
	var last := _bucket(area.end + Street.HALF_SIZE)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			for center: Vector2 in _buckets.get(Vector2i(x, y), []):
				if area.intersects(Street.footprint(center)):
					return true
	return false


func has_module_center(center: Vector2) -> bool:
	return _modules.has(center) or _neighbor(center, _buckets) != null


func module_at(point: Vector2) -> Street:
	var first := _bucket(point - Street.HALF_SIZE)
	var last := _bucket(point + Street.HALF_SIZE)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			for center: Vector2 in _buckets.get(Vector2i(x, y), []):
				if Street.footprint(center).has_point(point):
					return _modules[center]
	return null


func modules_in_area(area: Rect2) -> Array[Node2D]:
	var targets: Array[Node2D] = []
	var first := _bucket(area.position - Street.HALF_SIZE)
	var last := _bucket(area.end + Street.HALF_SIZE)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			for center: Vector2 in _buckets.get(Vector2i(x, y), []):
				if area.intersects(Street.footprint(center)):
					targets.append(_modules[center])
	return targets


func adjacent_centers(point: Vector2, radius: float) -> Array[Vector2]:
	var first := _bucket(point - Street.SIZE - Vector2.ONE * radius)
	var last := _bucket(point + Street.SIZE + Vector2.ONE * radius)
	var candidates: Array[Vector2] = []
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			for center: Vector2 in _buckets.get(Vector2i(x, y), []):
				for side: Vector2 in SIDES:
					var candidate := center + side * Street.SIZE
					if point.distance_squared_to(candidate) < radius * radius:
						candidates.append(candidate)
	return candidates


func set_demolition_targets(targets: Array[Node2D]) -> void:
	for center in _demolition:
		if _tiles.has(center):
			RenderingServer.canvas_item_set_self_modulate(_tiles[center], Color.WHITE)
	_demolition.clear()
	for target in targets:
		if target is Street:
			var center := target.global_position
			_demolition[center] = true
			RenderingServer.canvas_item_set_self_modulate(_tiles[center], DEMOLITION_COLOR)


# En la vista general se dibujan las calles como rectángulos marrones planos
# en lugar del atlas de texturas de adoquines.
func set_overview(enabled: bool) -> void:
	if _overview == enabled:
		return
	_overview = enabled
	for center in _tiles:
		_draw_tile(_tiles[center], center, _connection_mask(center, {}, {}))


func show_preview(locations: Array[Vector2], allowed: bool) -> void:
	if allowed == _preview_allowed and (is_same(locations, _preview_locations) or locations == _preview_locations):
		return
	_preview_locations = locations
	_preview_allowed = allowed
	var pending: Dictionary[Vector2, bool] = {}
	var pending_buckets: Dictionary[Vector2i, Array] = {}
	var neighbors: Dictionary[Vector2, bool] = {}
	for center in locations:
		pending[center] = true
		var bucket := _bucket(center)
		if not pending_buckets.has(bucket):
			pending_buckets[bucket] = []
		pending_buckets[bucket].append(center)
		if allowed:
			for side: Vector2 in SIDES:
				var neighbor: Variant = _neighbor(center + side * Street.SIZE, _buckets)
				if neighbor != null:
					neighbors[neighbor] = true
	for center in _preview_tiles.keys():
		if not pending.has(center) and not neighbors.has(center):
			RenderingServer.free_rid(_preview_tiles[center])
			_preview_tiles.erase(center)
			_preview_masks.erase(center)
			if _tiles.has(center):
				RenderingServer.canvas_item_set_visible(_tiles[center], true)
	for center in pending:
		_draw_preview(center, _connection_mask(center, pending, pending_buckets), PREVIEW_COLOR if allowed else BLOCKED_COLOR)
	for center in neighbors:
		RenderingServer.canvas_item_set_visible(_tiles[center], false)
		_draw_preview(center, _connection_mask(center, pending, pending_buckets), Color.WHITE)


func _draw_preview(center: Vector2, mask: int, tint: Color) -> void:
	if not _preview_tiles.has(center):
		var item := _new_item()
		RenderingServer.canvas_item_set_draw_index(item, 1)
		_preview_tiles[center] = item
	var item := _preview_tiles[center]
	RenderingServer.canvas_item_set_self_modulate(item, tint)
	if _preview_masks.get(center, -1) != mask:
		_draw_tile(item, center, mask)
		_preview_masks[center] = mask


func _connection_mask(center: Vector2, pending: Dictionary, pending_buckets: Dictionary) -> int:
	var mask := 0
	for index in SIDES.size():
		var expected: Vector2 = center + SIDES[index] * Street.SIZE
		if _modules.has(expected) or pending.has(expected) \
				or _neighbor(expected, _buckets) != null or _neighbor(expected, pending_buckets) != null:
			mask |= 1 << index
	return mask


static func _bucket(point: Vector2) -> Vector2i:
	return Vector2i((point / Street.SIZE).floor())


static func _neighbor(point: Vector2, buckets: Dictionary) -> Variant:
	if buckets.is_empty():
		return null
	var first := _bucket(point - Vector2.ONE * EDGE_TOLERANCE)
	var last := _bucket(point + Vector2.ONE * EDGE_TOLERANCE)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			for center: Vector2 in buckets.get(Vector2i(x, y), []):
				if center.distance_squared_to(point) <= EDGE_TOLERANCE * EDGE_TOLERANCE:
					return center
	return null


func _new_item() -> RID:
	var item := RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(item, get_canvas_item())
	return item


func _draw_tile(item: RID, center: Vector2, mask: int) -> void:
	var rect := Rect2(Camera.PROJECTION * center - TILE_SIZE * 0.5, TILE_SIZE)
	RenderingServer.canvas_item_clear(item)
	if _overview:
		RenderingServer.canvas_item_add_rect(item, rect, OVERVIEW_COLOR)
	else:
		var region := Rect2(Vector2(mask % 4, mask >> 2) * Vector2(TILE_PIXELS), Vector2(TILE_PIXELS))
		RenderingServer.canvas_item_add_texture_rect_region(item, rect, _atlas.get_rid(), region)


const PAVING_HALF_WIDTH := 0.36
const SIDEWALK_OUTER := 0.48
const SIDEWALK_COLOR := Color("#9a8f7d")
const SIDEWALK_EDGE_COLOR := Color("#6b6156")
const CURB_COLOR := Color("#5a5248")


static func _make_atlas() -> ImageTexture:
	var image := Image.create_empty(TILE_PIXELS.x * 4, TILE_PIXELS.y * 4, false, Image.FORMAT_RGBA8)
	for mask in 16:
		var origin := Vector2i(mask % 4, mask >> 2) * TILE_PIXELS
		for y in TILE_PIXELS.y:
			for x in TILE_PIXELS.x:
				var uv := (Vector2(x, y) + Vector2(0.5, 0.5)) / Vector2(TILE_PIXELS) - Vector2(0.5, 0.5)
				var point := Vector2(uv.y + uv.x, uv.y - uv.x)
				if maxf(absf(point.x), absf(point.y)) > 0.5:
					continue
				var color := _pixel_color(point, mask)
				if color.a > 0.0:
					image.set_pixelv(origin + Vector2i(x, y), color)
	return ImageTexture.create_from_image(image)


static func _pixel_color(point: Vector2, mask: int) -> Color:
	var paving := _paving_distance(point, mask)
	if paving <= 0.0:
		# Calzada de adoquines
		var color := Color("#4c4438")
		if paving < -0.015:
			var row := floori(point.y * 12.0)
			var stone := Vector2(point.x * 10.0 + 0.5 * posmod(row, 2), point.y * 12.0)
			var joint := stone.x - floorf(stone.x) < 0.11 or stone.y - floorf(stone.y) < 0.14
			var variation := float(posmod(hash(Vector2i(stone.floor())), 19)) / 100.0 - 0.09
			if paving > -0.065:
				color = Color("#948572").lightened(variation * 0.6)
			elif not joint:
				color = Color("#7d7568").lightened(variation)
		return color
	# Aceras en los lados sin conexión de calle
	var sidewalk := _sidewalk_distance(point, mask)
	if sidewalk <= 0.0:
		# Bordillo en el borde interior de la acera (lado de la calzada)
		if _curb_distance(point, mask) <= 0.0:
			return CURB_COLOR
		# Textura de losas de acera
		var row := floori(point.y * 16.0)
		var slab := Vector2(point.x * 14.0 + 0.5 * posmod(row, 2), point.y * 16.0)
		var joint := slab.x - floorf(slab.x) < 0.08 or slab.y - floorf(slab.y) < 0.10
		var variation := float(posmod(hash(Vector2i(slab.floor())), 13)) / 100.0 - 0.06
		if joint:
			return SIDEWALK_EDGE_COLOR.lightened(variation * 0.5)
		return SIDEWALK_COLOR.lightened(variation)
	return Color.TRANSPARENT


static func _curb_distance(point: Vector2, mask: int) -> float:
	# Bordillo: franja estrecha en el borde interior de la acera.
	var distance := INF
	for index in SIDES.size():
		if mask & (1 << index):
			continue
		var side: Vector2 = SIDES[index]
		var along := point.dot(side)
		if along <= 0.0:
			continue
		var across := absf(point.cross(side))
		var d := absf(along - PAVING_HALF_WIDTH) - 0.02
		d = maxf(d, across - 0.5)
		distance = minf(distance, d)
	return distance


static func _paving_distance(point: Vector2, mask: int) -> float:
	var distance := maxf(absf(point.x), absf(point.y)) - PAVING_HALF_WIDTH
	for index in SIDES.size():
		if mask & (1 << index):
			var side: Vector2 = SIDES[index]
			var along := point.dot(side)
			var across := absf(point.cross(side))
			distance = minf(distance, maxf(-along - PAVING_HALF_WIDTH, across - PAVING_HALF_WIDTH))
	for index in SIDES.size():
		var next := (index + 1) % SIDES.size()
		if mask & (1 << index) and mask & (1 << next):
			var corner: Vector2 = (SIDES[index] + SIDES[next]) * (PAVING_HALF_WIDTH + 0.01)
			distance = minf(distance, point.distance_to(corner) - 0.10)
	return distance


static func _sidewalk_distance(point: Vector2, mask: int) -> float:
	# Distancia a la zona de acera. Devuelve <= 0 si el punto está en una acera.
	# La acera es la franja entre PAVING_HALF_WIDTH y SIDEWALK_OUTER medida
	# desde el centro hacia el borde, en los lados sin conexión de calle.
	var distance := INF
	for index in SIDES.size():
		if mask & (1 << index):
			continue
		var side: Vector2 = SIDES[index]
		var along := point.dot(side)
		if along <= 0.0:
			continue
		var across := absf(point.cross(side))
		# Franja en la dirección del lado: entre PAVING_HALF_WIDTH y SIDEWALK_OUTER
		var d := maxf(PAVING_HALF_WIDTH - along, along - SIDEWALK_OUTER)
		# Limitar al ancho de la casilla en la dirección perpendicular
		d = maxf(d, across - 0.5)
		distance = minf(distance, d)
	return distance
