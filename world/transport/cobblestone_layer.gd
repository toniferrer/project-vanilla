extends Node2D
## Capa compartida de pavimento. Las posiciones se conservan en el plano del suelo.
## Las baldosas se colocan en la rejilla de 24 px (media baldosa) y pueden
## solaparse parcialmente entre sí. Las uniones se calculan geométricamente:
## la firma de una baldosa son las celdas de 24 px de su entorno ocupadas por
## calles, y de ella se deriva la distancia al vacío que define calzada,
## bordillo y acera. Cada firma se dibuja una sola vez y se cachea.

const Camera := preload("res://world/map_camera.gd")
const Street := preload("res://world/transport/cobblestone_street.gd")
const SIDES := [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]
const TILE_PIXELS := Vector2i(96, 56)
const TILE_SIZE := Vector2(Camera.PROJECTION.x.x, Camera.PROJECTION.x.y) * Street.SIZE * 2.0
const TILE_PADDING := Vector2i(2, 2)
const EDGE_TOLERANCE := 0.001
const DEMOLITION_COLOR := Color(1.0, 0.38, 0.38)
const BLOCKED_COLOR := Color(0.85, 0.43, 0.43)
const PREVIEW_COLOR := Color(1.05, 1.18, 1.28)
const OVERVIEW_COLOR := Color("#6b5d4f")

# Firma de vecindad: las 4 × 4 celdas de media baldosa que rodean el centro
# (de -48 a 48 px en cada eje). Solo las baldosas a ≤ 48 px por eje pueden
# cubrir esas celdas. La segunda máscara registra la cobertura de losas peatonales.
const WINDOW := 4
const PEDESTRIAN_SHIFT := WINDOW * WINDOW
const CELL := 0.5 # Tamaño de celda en unidades de baldosa (24 px / 48 px).
const MAX_CACHED_TEXTURES := 256
# Cada acera, incluido el bordillo, ocupa el 20 % del ancho visible.
# El margen transparente queda fuera de ese ancho.
const RIM_DEPTH := 0.02
const SIDEWALK_SHARE := 0.20
const PAVING_DEPTH := RIM_DEPTH + (1.0 - 2.0 * RIM_DEPTH) * SIDEWALK_SHARE
const CURB_DEPTH := PAVING_DEPTH - 0.02
const PAVING_MORTAR := Color("#625b4f")
const PAVING_STONE := Color("#78746a")
const SIDEWALK_MORTAR := Color("#797465")
const SIDEWALK_STONE := Color("#a49d88")
const CURB_TOP := Color("#b2a992")
const CURB_FACE := Color("#655d50")
const CROSSING_PAINT := Color("#f0eee3")
const CROSSING_STRIPE_PITCH := 5.0
const CROSSING_STRIPE_WIDTH := 2.2
const CROSSING_PAINT_LENGTH := 14.0
const CROSSING_CURB_CLEARANCE := Street.SIZE.x * PAVING_DEPTH - Street.SIDEWALK_INSET + 0.64

static var _texture_cache: Dictionary[int, ImageTexture] = {}

var _modules: Dictionary[Vector2, Street] = {}
var _buckets: Dictionary[Vector2i, Array] = {}
var _tiles: Dictionary[Vector2, RID] = {}
var _crossing_item := RID()
var _dirty: Dictionary[Vector2, bool] = {}
var _preview_tiles: Dictionary[Vector2, RID] = {}
var _preview_signatures: Dictionary[Vector2, int] = {}
var _preview_locations: Array[Vector2] = []
var _preview_allowed := false
var _preview_pedestrian := false
var _demolition: Dictionary[Vector2, bool] = {}
var _overview := false
var _wear := ShaderMaterial.new()


func _ready() -> void:
	_wear.shader = preload("res://world/transport/pavement_wear.gdshader")
	z_index = -1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _exit_tree() -> void:
	if _crossing_item.is_valid():
		RenderingServer.free_rid(_crossing_item)
		_crossing_item = RID()
	for item in _tiles.values():
		RenderingServer.free_rid(item)
	for item in _preview_tiles.values():
		RenderingServer.free_rid(item)
	_tiles.clear()
	_preview_tiles.clear()
	_preview_signatures.clear()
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
	var pedestrian := _preview_pedestrian
	show_preview([], false)
	for center in _dirty:
		if not _modules.has(center):
			if _tiles.has(center):
				RenderingServer.free_rid(_tiles[center])
				_tiles.erase(center)
			continue
		if not _tiles.has(center):
			_tiles[center] = _new_item()
		_draw_tile(_tiles[center], center, _cell_signature(center, {}))
	_dirty.clear()
	show_preview(locations, allowed, pedestrian)


func _mark_neighbors(center: Vector2) -> void:
	_dirty[center] = true
	for other in _nearby_centers(center, _buckets):
		_dirty[other] = true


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
	# Posiciones candidatas alineadas con las calles cercanas: a media baldosa
	# y a baldosa completa en cada dirección ortogonal.
	var candidates: Array[Vector2] = []
	var first := _bucket(point - Street.SIZE - Vector2.ONE * radius)
	var last := _bucket(point + Street.SIZE + Vector2.ONE * radius)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			for center: Vector2 in _buckets.get(Vector2i(x, y), []):
				for side: Vector2 in SIDES:
					for step: float in [Street.SIZE.x * 0.5, Street.SIZE.x]:
						var candidate: Vector2 = center + side * step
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
			if _tiles.has(center):
				RenderingServer.canvas_item_set_self_modulate(_tiles[center], DEMOLITION_COLOR)


func draw_crossings(segments: PackedVector2Array) -> void:
	if not _crossing_item.is_valid():
		_crossing_item = _new_item()
		RenderingServer.canvas_item_set_draw_index(_crossing_item, 1)
	RenderingServer.canvas_item_clear(_crossing_item)
	for index in range(0, segments.size(), 2):
		var first := segments[index]
		var last := segments[index + 1]
		var direction := first.direction_to(last)
		var half_length := direction.orthogonal() * CROSSING_PAINT_LENGTH * 0.5
		var half_width := direction * CROSSING_STRIPE_WIDTH * 0.5
		var available := first.distance_to(last) - CROSSING_CURB_CLEARANCE * 2.0
		var stripe_count := maxi(0, 1 + floori((available - CROSSING_STRIPE_WIDTH) / CROSSING_STRIPE_PITCH))
		var midpoint := first.lerp(last, 0.5)
		for stripe in stripe_count:
			var center := midpoint + direction * (stripe - (stripe_count - 1) * 0.5) * CROSSING_STRIPE_PITCH
			var polygon := PackedVector2Array([
				Camera.PROJECTION * (center - half_length - half_width),
				Camera.PROJECTION * (center + half_length - half_width),
				Camera.PROJECTION * (center + half_length + half_width),
				Camera.PROJECTION * (center - half_length + half_width),
			])
			RenderingServer.canvas_item_add_polygon(_crossing_item, polygon, PackedColorArray([CROSSING_PAINT]))


# En la vista general se dibujan las calles como rectángulos marrones planos
# en lugar de las texturas de adoquines.
func set_overview(enabled: bool) -> void:
	if _overview == enabled:
		return
	_overview = enabled
	for center in _tiles:
		_draw_tile(_tiles[center], center, _cell_signature(center, {}))


func show_preview(locations: Array[Vector2], allowed: bool, pedestrian := false) -> void:
	if allowed == _preview_allowed and pedestrian == _preview_pedestrian and locations == _preview_locations:
		return
	_preview_locations = locations
	_preview_allowed = allowed
	_preview_pedestrian = pedestrian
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
			for other in _nearby_centers(center, _buckets):
				neighbors[other] = true
	for center in _preview_tiles.keys():
		if not pending.has(center) and not neighbors.has(center):
			RenderingServer.free_rid(_preview_tiles[center])
			_preview_tiles.erase(center)
			_preview_signatures.erase(center)
			if _tiles.has(center):
				RenderingServer.canvas_item_set_visible(_tiles[center], true)
	for center in pending:
		_draw_preview(center, _cell_signature(center, pending_buckets, pedestrian),
			PREVIEW_COLOR if allowed else BLOCKED_COLOR)
	for center in neighbors:
		if _tiles.has(center):
			RenderingServer.canvas_item_set_visible(_tiles[center], false)
		_draw_preview(center, _cell_signature(center, pending_buckets, pedestrian), Color.WHITE)


func _draw_preview(center: Vector2, signature: int, tint: Color) -> void:
	if not _preview_tiles.has(center):
		var item := _new_item()
		RenderingServer.canvas_item_set_draw_index(item, 2)
		_preview_tiles[center] = item
	var item := _preview_tiles[center]
	if _preview_signatures.get(center, -1) != signature:
		_draw_tile(item, center, signature)
		_preview_signatures[center] = signature
	RenderingServer.canvas_item_set_self_modulate(item, tint)


# Firmas de vecindad y distancia al vacío.

func _cell_signature(center: Vector2, extra_buckets: Dictionary, pedestrian := false) -> int:
	var cells := _covered_cells(center, center)
	var module: Street = _modules.get(center)
	if (module != null and module.pedestrian) or (pedestrian and _neighbor(center, extra_buckets) != null):
		cells |= cells << PEDESTRIAN_SHIFT
	for other in _nearby_centers(center, _buckets):
		var coverage := _covered_cells(center, other)
		cells |= coverage
		if _modules[other].pedestrian:
			cells |= coverage << PEDESTRIAN_SHIFT
	for other in _nearby_centers(center, extra_buckets):
		var coverage := _covered_cells(center, other)
		cells |= coverage
		if pedestrian:
			cells |= coverage << PEDESTRIAN_SHIFT
	return cells


func _nearby_centers(center: Vector2, buckets: Dictionary) -> Array[Vector2]:
	# Centros a ≤ 48 px por eje (las únicas que pueden tocar su entorno de celdas).
	var result: Array[Vector2] = []
	if buckets.is_empty():
		return result
	var bucket := _bucket(center)
	for y in range(bucket.y - 1, bucket.y + 2):
		for x in range(bucket.x - 1, bucket.x + 2):
			for other: Vector2 in buckets.get(Vector2i(x, y), []):
				if other == center:
					continue
				var offset := (other - center).abs()
				if offset.x <= Street.SIZE.x and offset.y <= Street.SIZE.y:
					result.append(other)
	return result


static func _covered_cells(center: Vector2, other: Vector2) -> int:
	# Celdas de media baldosa que la huella de `other` cubre por completo,
	# en el marco de `center`. Con posiciones en la rejilla de 24 px la
	# cobertura es exacta; fuera de ella solo se marcan celdas enteras.
	var offset := (other - center) / Street.SIZE
	var i_first := maxi(0, ceili(offset.x * 2.0 + 1.0 - EDGE_TOLERANCE))
	var i_last := mini(WINDOW - 1, floori(offset.x * 2.0 + 2.0 + EDGE_TOLERANCE))
	var j_first := maxi(0, ceili(offset.y * 2.0 + 1.0 - EDGE_TOLERANCE))
	var j_last := mini(WINDOW - 1, floori(offset.y * 2.0 + 2.0 + EDGE_TOLERANCE))
	var cells := 0
	for j in range(j_first, j_last + 1):
		for i in range(i_first, i_last + 1):
			cells |= 1 << (j * WINDOW + i)
	return cells


static func _cell_distance(point: Vector2, cells: int) -> float:
	# Distancia euclidiana de `point` (unidades de baldosa, centro en 0) al
	# vacío: la celda no ocupada más cercana. Si todas están ocupadas, INF.
	var best := INF
	for j in WINDOW:
		for i in WINDOW:
			if cells & (1 << (j * WINDOW + i)):
				continue
			var cell := Rect2(Vector2(i - 2, j - 2) * CELL, Vector2(CELL, CELL))
			var dx := maxf(maxf(cell.position.x - point.x, point.x - cell.end.x), 0.0)
			var dy := maxf(maxf(cell.position.y - point.y, point.y - cell.end.y), 0.0)
			best = minf(best, sqrt(dx * dx + dy * dy))
	return best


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


# Dibujo de baldosas con caché de texturas por firma.

func _new_item() -> RID:
	var item := RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(item, get_canvas_item())
	return item


func _draw_tile(item: RID, center: Vector2, cells: int) -> void:
	RenderingServer.canvas_item_set_material(item, RID() if _overview else _wear.get_rid())
	var rect := Rect2(Camera.PROJECTION * center - TILE_SIZE * 0.5, TILE_SIZE)
	RenderingServer.canvas_item_clear(item)
	RenderingServer.canvas_item_set_self_modulate(item, DEMOLITION_COLOR if _demolition.has(center) else Color.WHITE)
	if _overview:
		RenderingServer.canvas_item_add_rect(item, rect, OVERVIEW_COLOR)
	else:
		var padding := Vector2(TILE_PADDING) * TILE_SIZE / Vector2(TILE_PIXELS)
		rect = Rect2(rect.position - padding, rect.size + padding * 2.0)
		RenderingServer.canvas_item_add_texture_rect(item, rect, _texture_for(cells).get_rid())


static func street_thumbnail(pedestrian: bool) -> ImageTexture:
	var cells := _covered_cells(Vector2.ZERO, Vector2.ZERO)
	if pedestrian:
		cells |= cells << PEDESTRIAN_SHIFT
	return _texture_for(cells)


static func _texture_for(cells: int) -> ImageTexture:
	if _texture_cache.has(cells):
		return _texture_cache[cells]
	var texture := _make_tile_texture(cells)
	if _texture_cache.size() >= MAX_CACHED_TEXTURES:
		_texture_cache.clear()
	_texture_cache[cells] = texture
	return texture


static func _make_tile_texture(cells: int) -> ImageTexture:
	var size := TILE_PIXELS + TILE_PADDING * 2
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	for y in size.y:
		for x in size.x:
			var sample := Vector2(Vector2i(x, y) - TILE_PADDING) + Vector2(0.5, 0.5)
			var uv := sample / Vector2(TILE_PIXELS) - Vector2(0.5, 0.5)
			var point := Vector2(uv.y + uv.x, uv.y - uv.x)
			var extent := maxf(absf(point.x), absf(point.y))
			if extent > 0.54:
				continue
			if extent > 0.5:
				# Solapa unos píxeles solo donde la calle continúa. Así el
				# redondeo de la proyección no abre grietas entre rombos.
				var cell := Vector2i((point / CELL).floor()) + Vector2i(2, 2)
				if not (cells & (1 << (cell.y * WINDOW + cell.x))):
					continue
			var color := _pixel_color(point, cells)
			if color.a > 0.0:
				image.set_pixelv(Vector2i(x, y), color)
	return ImageTexture.create_from_image(image)


static func _pixel_color(point: Vector2, cells: int) -> Color:
	var distance := _cell_distance(point, cells)
	var cell := Vector2i((point / CELL).floor()) + Vector2i(2, 2)
	var pedestrian := (cells & (1 << (PEDESTRIAN_SHIFT + cell.y * WINDOW + cell.x))) != 0
	if not pedestrian and distance > PAVING_DEPTH:
		var color := _stone_color(point, Vector2i(12, 16), PAVING_STONE, PAVING_MORTAR, 1.0)
		# Sombra de contacto en el encuentro entre el adoquín y el bordillo.
		return color.darkened(0.18 * (1.0 - smoothstep(PAVING_DEPTH, PAVING_DEPTH + 0.035, distance)))
	if not pedestrian and distance > CURB_DEPTH:
		# El mismo contorno produce el canto en sombra en los lados que
		# miran hacia abajo y una arista iluminada en los opuestos.
		var below := _cell_distance(point + Vector2(0.018, 0.018), cells)
		return CURB_TOP if below < distance else CURB_FACE
	if distance > RIM_DEPTH:
		var color := _stone_color(point, Vector2i(8, 8), SIDEWALK_STONE, SIDEWALK_MORTAR, 0.55)
		return color.darkened(0.22 * (1.0 - smoothstep(RIM_DEPTH, RIM_DEPTH + 0.024, distance)))
	return Color.TRANSPARENT


static func _stone_color(point: Vector2, repeat: Vector2i, stone: Color, mortar: Color, stagger: float) -> Color:
	# Cada media baldosa repite un número par de hiladas para mantener
	# el aparejo y el tono allí donde se solapan las texturas.
	# Desplaza las juntas para que ninguna hilada coincida con el límite
	# de toda una casilla o media casilla.
	var grid := point * Vector2(repeat) + Vector2(0.37, 0.46)
	grid.x += 0.5 * stagger * posmod(floori(grid.y), 2)
	var cell := grid.floor()
	var local := grid - cell
	var piece := Vector2i(posmod(int(cell.x), repeat.x / 2), posmod(int(cell.y), repeat.y / 2))
	var variant := posmod(piece.x * 19 + piece.y * 23 + piece.x * piece.y * 13, 17)
	var joint := minf(local.x, local.y)
	if joint < 0.095:
		return mortar
	var brightness := (float(variant) - 8.0) * 0.009
	brightness += 0.09 * (1.0 - smoothstep(0.095, 0.29, joint))
	brightness -= 0.13 * smoothstep(0.74, 1.0, maxf(local.x, local.y))
	return Color(stone.r * (1.0 + brightness), stone.g * (1.0 + brightness), stone.b * (1.0 + brightness))
