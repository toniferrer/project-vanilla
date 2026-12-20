extends RefCounted

var pedestrian_detail_area := Rect2()
var spacing: float
var _pedestrian_cells: Dictionary[Vector2i, Dictionary] = {}
var _pedestrian_positions: Dictionary[int, Vector2] = {}
var _pedestrian_blocks: Dictionary[int, PedestrianBlock] = {}


class PedestrianBlock:
	var start: Vector2
	var end: Vector2
	var spacing: float
	var blocker: int
	var center: Vector2


func _init(radius: float) -> void:
	spacing = radius * 2.0


func update_pedestrian(id: int, point: Vector2) -> void:
	if not point.is_finite():
		_pedestrian_blocks.erase(id)
	var previous: Vector2 = _pedestrian_positions.get(id, Vector2.INF)
	if point == previous:
		return
	var cell := _pedestrian_cell(point) if point.is_finite() else Vector2i.ZERO
	if previous.is_finite():
		var old_cell := _pedestrian_cell(previous)
		var occupants := _pedestrian_cells[old_cell]
		if point.is_finite() and cell == old_cell:
			occupants[id] = point
			_pedestrian_positions[id] = point
			return
		occupants.erase(id)
		if occupants.is_empty():
			_pedestrian_cells.erase(old_cell)
	if not point.is_finite():
		_pedestrian_positions.erase(id)
		return
	if not _pedestrian_cells.has(cell):
		_pedestrian_cells[cell] = {}
	_pedestrian_cells[cell][id] = point
	_pedestrian_positions[id] = point


func _pedestrian_cell(point: Vector2) -> Vector2i:
	return Vector2i((point / spacing).floor())


func pedestrian_detail_applies(start: Vector2, end: Vector2) -> bool:
	if not pedestrian_detail_area.has_area():
		return true
	# El rectángulo recorrido también cubre los pasos que cruzan el borde.
	var first := start.min(end)
	var last := start.max(end)
	return last.x >= pedestrian_detail_area.position.x and first.x <= pedestrian_detail_area.end.x \
		and last.y >= pedestrian_detail_area.position.y and first.y <= pedestrian_detail_area.end.y


func pedestrian_step_is_clear(id: int, start: Vector2, end: Vector2, spacing_factor := 1.0) -> bool:
	if _pedestrian_cells.is_empty() or not pedestrian_detail_applies(start, end):
		return true
	var step_spacing := spacing * spacing_factor
	var block: PedestrianBlock = _pedestrian_blocks.get(id)
	# El mismo peatón sigue bloqueando el mismo paso mientras conserve su posición.
	if block != null and block.start == start and block.end == end and block.spacing == step_spacing \
			and _pedestrian_positions.get(block.blocker, Vector2.INF) == block.center:
		return false
	var lower := start.min(end)
	var upper := start.max(end)
	var margin := Vector2.ONE * step_spacing
	var first := _pedestrian_cell(lower - margin)
	var last := _pedestrian_cell(upper + margin)
	var spacing_squared := step_spacing * step_spacing
	var step := end - start
	var stationary := start == end
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var occupants: Variant = _pedestrian_cells.get(Vector2i(x, y))
			if occupants == null or (occupants.size() == 1 and occupants.has(id)):
				continue
			for other: int in occupants:
				if other == id:
					continue
				var center: Vector2 = occupants[other]
				# Descarta las esquinas del rectángulo de búsqueda antes de proyectar.
				var outside := (lower - center).max(center - upper).max(Vector2.ZERO)
				if outside.length_squared() >= spacing_squared:
					continue
				# Permite separar a los habitantes ya superpuestos al cargar.
				if not stationary and start.distance_squared_to(center) < spacing_squared \
						and step.dot(start - center) >= 0.0:
					continue
				var nearest := start if stationary else Geometry2D.get_closest_point_to_segment(center, start, end)
				if nearest.distance_squared_to(center) < spacing_squared:
					if block == null:
						block = PedestrianBlock.new()
						_pedestrian_blocks[id] = block
					block.start = start
					block.end = end
					block.spacing = step_spacing
					block.blocker = other
					block.center = center
					return false
	return true
