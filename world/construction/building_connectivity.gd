extends RefCounted

const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const Building := preload("res://buildings/building.gd")


static func components(footprints: Dictionary[Building, Rect2], cell_size: float) -> Array:
	var neighbors := edge_neighbors(footprints, cell_size)
	var visited: Dictionary[Building, bool] = {}
	var components: Array = []
	for start: Building in footprints:
		if visited.has(start):
			continue
		var modules: Array[Building] = [start]
		visited[start] = true
		var index := 0
		while index < modules.size():
			for neighbor: Building in neighbors[modules[index]]:
				if not visited.has(neighbor):
					modules.append(neighbor)
					visited[neighbor] = true
			index += 1
		components.append(modules)
	return components


static func edge_neighbors(footprints: Dictionary[Building, Rect2], cell_size: float) -> Dictionary[Building, Array]:
	var neighbors: Dictionary[Building, Array] = {}
	var cells: Dictionary[Vector2i, Array] = {}
	var tiles := footprints.keys()
	for index in tiles.size():
		var tile: Building = tiles[index]
		neighbors[tile] = []
		var footprint := footprints[tile]
		# Incluye ambos bordes y deja margen para las comparaciones aproximadas.
		var extent := footprint.position.abs().max(footprint.end.abs())
		var padding := maxf(1.0, maxf(extent.x, extent.y) * 0.00002)
		var search := footprint.grow(padding)
		var first := Vector2i((search.position / cell_size).floor())
		var last := Vector2i((search.end / cell_size).floor())
		var candidates: Dictionary[int, bool] = {}
		for y in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				var cell := Vector2i(x, y)
				if not cells.has(cell):
					cells[cell] = []
				for previous: int in cells[cell]:
					candidates[previous] = true
				cells[cell].append(index)
		# Cada lista conserva el orden de entrada, a ambos lados de la pareja.
		var ordered := candidates.keys()
		ordered.sort()
		for previous: int in ordered:
			var neighbor: Building = tiles[previous]
			if Building.shares_edge(footprint, footprints[neighbor]):
				neighbors[tile].append(neighbor)
			if Building.shares_edge(footprints[neighbor], footprint):
				neighbors[neighbor].append(tile)
	return neighbors


static func adjacent_entrances(
	footprint: Rect2, kind: Building.Kind, corner: Vector2, building_entrances: Dictionary[Building, Building]
) -> Array[Building]:
	var entrances: Array[Building] = []
	if kind == Building.Kind.LOW_DENSITY_RESIDENTIAL or kind == Building.Kind.HIGH_DENSITY_RESIDENTIAL:
		return entrances
	for tile: Building in building_entrances:
		if tile.kind() != kind:
			continue
		var occupied := Rect2(tile.position + corner, footprint.size)
		if Building.shares_edge(footprint, occupied):
			var entrance: Building = building_entrances[tile]
			if not entrances.has(entrance):
				entrances.append(entrance)
	return entrances


static func entrance_to_keep(
	entrances: Array[Building], footprint: Rect2, location: Vector2, kind: Building.Kind, turns: int, corner: Vector2,
	prefer_module_entrance: bool, building_entrances: Dictionary[Building, Building]
) -> Building:
	if not entrances.is_empty():
		var module_access := Routes.access_area(location, turns)
		for tile: Building in building_entrances:
			if tile.kind() != kind:
				continue
			var occupied := Rect2(tile.position + corner, footprint.size)
			if module_access.intersects(occupied) and Building.shares_edge(footprint, occupied):
				return building_entrances[tile]
	if prefer_module_entrance:
		return null
	var easternmost: Building
	for entrance: Building in entrances:
		if entrance.position.x >= location.x and (easternmost == null or entrance.position.x > easternmost.position.x):
			easternmost = entrance
	return easternmost
