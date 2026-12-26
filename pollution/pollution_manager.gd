extends RefCounted

const Building := preload("res://buildings/building.gd")
const Park := preload("res://buildings/park.gd")
const CELL_SIZE := 48.0

# Radio de dispersión en casillas. Las industrias emiten contaminación que
# cae con el cuadrado de la distancia; los parques la absorben en su área cercana.
const INDUSTRIAL_RADIUS := 8.0
const PARK_RADIUS := 4.0
const INDUSTRIAL_EMISSION := 0.8
const PARK_REDUCTION := 0.5
const MAX_SEARCH_RADIUS := 10
const BARE_GROUND_LEVEL := 0.05
const TERRAIN_EDGE_OFFSET := 105.0
const TERRAIN_EDGE_FREQUENCY := 0.009

var _industries: Dictionary[Node2D, Vector2] = {}
var _parks: Dictionary[Node2D, Vector2] = {}
var _source_cells := {}
var _pollution_cache: Dictionary[Vector2i, float] = {}
var _terrain_edge_noise := FastNoiseLite.new()
var revision := 0


func _init() -> void:
	_terrain_edge_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_terrain_edge_noise.frequency = TERRAIN_EDGE_FREQUENCY
	_terrain_edge_noise.fractal_octaves = 2


func register_module(module: Node2D, footprint: Rect2) -> void:
	var is_industry: bool = false
	var is_park: bool = module is Park
	if module is Building:
		is_industry = module.kind() == Building.Kind.INDUSTRIAL
	if not is_industry and not is_park:
		return
	var center := footprint.get_center()
	var cell := _cell(center)
	if not _source_cells.has(cell):
		_source_cells[cell] = {"industries": [], "parks": []}
	if is_industry:
		_industries[module] = center
		_source_cells[cell]["industries"].append(module)
	else:
		_parks[module] = center
		_source_cells[cell]["parks"].append(module)
	invalidate()


func unregister_module(module: Node2D) -> void:
	if _industries.has(module):
		_remove_source(_industries, _source_cells, module, "industries")
	elif _parks.has(module):
		_remove_source(_parks, _source_cells, module, "parks")


func _remove_source(sources: Dictionary, cells: Dictionary, module: Node2D, key: String) -> void:
	var cell := _cell(sources[module])
	sources.erase(module)
	if cells.has(cell):
		cells[cell][key].erase(module)
		if cells[cell]["industries"].is_empty() and cells[cell]["parks"].is_empty():
			cells.erase(cell)
	invalidate()


func invalidate() -> void:
	_pollution_cache.clear()
	revision += 1


# Contaminación neta en una posición del mapa (0.0 = limpio, 1.0 = muy contaminado).
# Suma las emisiones de las industrias cercanas y resta la absorción de los parques.
func pollution_at(position: Vector2) -> float:
	var cell := _cell(position)
	if _pollution_cache.has(cell):
		return _pollution_cache[cell]
	var result := _sample_pollution(position)
	_pollution_cache[cell] = result
	return result


func terrain_levels(bounds: Rect2i) -> Image:
	var levels := Image.create_empty(bounds.size.x, bounds.size.y, false, Image.FORMAT_RF)
	var affected := {}
	var radius := Vector2i.ONE * int(ceilf(INDUSTRIAL_RADIUS + TERRAIN_EDGE_OFFSET / CELL_SIZE))
	for industry: Node2D in _industries:
		if not is_instance_valid(industry):
			continue
		var area := Rect2i(_cell(industry.global_position) - radius, radius * 2 + Vector2i.ONE)
		area = area.intersection(bounds)
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				affected[Vector2i(x, y)] = true
	for cell: Vector2i in affected:
		var center := (Vector2(cell) + Vector2(0.5, 0.5)) * CELL_SIZE
		levels.set_pixelv(cell - bounds.position, Color(_terrain_pollution(center), 0.0, 0.0))
	return levels


func terrain_is_bare(position: Vector2) -> bool:
	return _terrain_pollution(position) >= BARE_GROUND_LEVEL


func _terrain_pollution(position: Vector2) -> float:
	if _industries.is_empty():
		return 0.0
	var offset := Vector2(
		_terrain_edge_noise.get_noise_2d(position.x, position.y),
		_terrain_edge_noise.get_noise_2d(position.x + 1137.0, position.y + 821.0))
	return _sample_pollution(position + offset * TERRAIN_EDGE_OFFSET)


func _sample_pollution(position: Vector2) -> float:
	var total := 0.0
	var nearby := _nearby_sources(position)
	for industry: Node2D in nearby["industries"]:
		if not is_instance_valid(industry):
			continue
		var dist := industry.global_position.distance_to(position)
		var radius := INDUSTRIAL_RADIUS * CELL_SIZE
		if dist <= radius:
			var falloff := 1.0 - (dist / radius)
			total += INDUSTRIAL_EMISSION * falloff * falloff
	for park: Node2D in nearby["parks"]:
		if not is_instance_valid(park):
			continue
		var dist := park.global_position.distance_to(position)
		var radius := PARK_RADIUS * CELL_SIZE
		if dist <= radius:
			var falloff := 1.0 - (dist / radius)
			total -= PARK_REDUCTION * falloff * falloff
	return clampf(total, 0.0, 1.0)


func building_pollution(entrance: Node2D) -> float:
	if not is_instance_valid(entrance):
		return 0.0
	return pollution_at(entrance.global_position)


func industry_count() -> int:
	return _industries.size()


func park_count() -> int:
	return _parks.size()


func _nearby_sources(position: Vector2) -> Dictionary:
	var result := {"industries": [], "parks": []}
	if _source_cells.is_empty():
		return result
	var center := _cell(position)
	for dy in range(-MAX_SEARCH_RADIUS, MAX_SEARCH_RADIUS + 1):
		for dx in range(-MAX_SEARCH_RADIUS, MAX_SEARCH_RADIUS + 1):
			var cell := center + Vector2i(dx, dy)
			if _source_cells.has(cell):
				result["industries"].append_array(_source_cells[cell]["industries"])
				result["parks"].append_array(_source_cells[cell]["parks"])
	return result


func _cell(position: Vector2) -> Vector2i:
	return Vector2i((position / CELL_SIZE).floor())
