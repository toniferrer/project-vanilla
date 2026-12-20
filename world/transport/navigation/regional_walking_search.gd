extends RefCounted

const MAX_WALKING_VISIBILITY_CHECKS := 32768


class WalkingRegion:
	var area: Rect2
	var children: Dictionary[Vector2i, WalkingRegion] = {}
	var corners := PackedVector2Array()

	func _init(region_area: Rect2) -> void:
		area = region_area

	func collect_corners(origin: Vector2, target: Vector2, remaining: float, window: Rect2, result: Array[Vector2]) -> void:
		if not area.intersects(window, true):
			return
		var lower_bound := origin.distance_to(origin.clamp(area.position, area.end)) \
				+ target.distance_to(target.clamp(area.position, area.end))
		if lower_bound > remaining:
			return
		for child in children.values():
			child.collect_corners(origin, target, remaining, window, result)
		for corner in corners:
			if corner == corner.clamp(window.position, window.end) \
					and origin.distance_to(corner) + corner.distance_to(target) <= remaining:
				result.append(corner)

class WalkingFrontier:
	var point: Vector2
	var distance: float
	var estimate: float

	func _init(position: Vector2, cost: float, target: Vector2) -> void:
		point = position
		distance = cost
		estimate = cost + position.distance_to(target)

	static func farther_first(first: WalkingFrontier, second: WalkingFrontier) -> bool:
		if first.estimate == second.estimate:
			return first.distance < second.distance
		return first.estimate > second.estimate


var _walking_region_size: float
var _walking_regions: WalkingRegion
var _walking_visibility: Dictionary[Vector4, bool] = {}


func _init(region_size: float) -> void:
	_walking_region_size = region_size


func reset(bounds: Rect2) -> void:
	_walking_regions = WalkingRegion.new(bounds)


func clear_visibility() -> void:
	_walking_visibility.clear()


func set_corner(point: Vector2, present: bool) -> void:
	_set_region_corner(_walking_regions, point, 16, present)


func find_path(
	start: Vector2, end: Vector2, bounds: Rect2, edge_tolerance: float, is_clear: Callable
) -> PackedVector2Array:
	# Busca primero en la franja entre los extremos mediante conexiones cercanas.
	var corridor := Rect2(start.min(end), (end - start).abs()).grow(_walking_region_size)
	var local_path := _search_walking_regions(start, end, corridor, INF, _walking_region_size * 4.0, is_clear)
	var limit := INF
	if not local_path.is_empty():
		limit = 0.0
		for index in range(1, local_path.size()):
			limit += local_path[index - 1].distance_to(local_path[index])

	# Un segmento visible puede cruzar varias regiones sin girar en sus fronteras.
	# Solo se descartan regiones cuya cota ya supera el recorrido conocido.
	var exact_path := _search_walking_regions(start, end, bounds, limit + edge_tolerance, INF, is_clear)
	return local_path if exact_path.is_empty() else exact_path


func _set_region_corner(region: WalkingRegion, corner: Vector2, scale: int, adding: bool) -> void:
	if scale == 0:
		if adding:
			region.corners.append(corner)
		else:
			region.corners.remove_at(region.corners.find(corner))
		return
	var size := _walking_region_size * scale
	var coordinate := Vector2i((corner / size).floor())
	if not region.children.has(coordinate):
		var area := Rect2(Vector2(coordinate) * size, Vector2.ONE * size)
		region.children[coordinate] = WalkingRegion.new(area)
	var child := region.children[coordinate]
	@warning_ignore("integer_division")
	_set_region_corner(child, corner, scale / 4, adding)
	if child.corners.is_empty() and child.children.is_empty():
		region.children.erase(coordinate)


func _search_walking_regions(start: Vector2, end: Vector2, window: Rect2, limit: float, reach: float, is_clear: Callable) -> PackedVector2Array:
	var frontier: Array[WalkingFrontier] = [WalkingFrontier.new(start, 0.0, end)]
	var best: Dictionary[Vector2, float] = {start: 0.0}
	var previous: Dictionary[Vector2, Vector2] = {}
	while not frontier.is_empty():
		var current: WalkingFrontier = frontier.pop_back()
		if current.estimate > limit:
			break
		if current.distance != best[current.point]:
			continue
		if _walking_segment_is_clear(current.point, end, is_clear):
			# La heurística es la distancia recta: al poder completarla, A* termina.
			var path := PackedVector2Array([end])
			var point := current.point
			while point != start:
				path.append(point)
				point = previous[point]
			path.append(start)
			path.reverse()
			return path
		var local_window := window
		if reach < INF:
			local_window = window.intersection(Rect2(current.point, Vector2.ZERO).grow(reach))
		var corners: Array[Vector2] = []
		_walking_regions.collect_corners(current.point, end, limit - current.distance, local_window, corners)
		for corner in corners:
			var cost := current.distance + current.point.distance_to(corner)
			if cost >= best.get(corner, INF) or not _walking_segment_is_clear(current.point, corner, is_clear):
				continue
			best[corner] = cost
			previous[corner] = current.point
			var next := WalkingFrontier.new(corner, cost, end)
			frontier.insert(frontier.bsearch_custom(next, WalkingFrontier.farther_first), next)
	return PackedVector2Array()


func _walking_segment_is_clear(start: Vector2, end: Vector2, is_clear: Callable) -> bool:
	var key := Vector4(start.x, start.y, end.x, end.y)
	if start.x > end.x or (start.x == end.x and start.y > end.y):
		key = Vector4(end.x, end.y, start.x, start.y)
	if _walking_visibility.has(key):
		return _walking_visibility[key]
	var clear: bool = is_clear.call(start, end)
	if _walking_visibility.size() >= MAX_WALKING_VISIBILITY_CHECKS:
		_walking_visibility.clear()
	_walking_visibility[key] = clear
	return clear
