extends RefCounted

const PRIORITY_SPACING_FACTOR := 0.5

var pedestrian_detail_area := Rect2()
var spacing: float
var native_solver: RefCounted
var _pedestrian_cells: Dictionary[Vector2i, Dictionary] = {}
var _pedestrian_positions: Dictionary[int, Vector2] = {}
var _pedestrian_priorities: Dictionary[int, float] = {}
var _pedestrian_blocks: Dictionary[int, PedestrianBlock] = {}


class PedestrianBlock:
	var start: Vector2
	var end: Vector2
	var spacing: float
	var blocker: int
	var center: Vector2


func _init(radius: float, use_native := true) -> void:
	spacing = radius * 2.0
	if use_native and radius > 0.0 and ClassDB.class_exists(&"DistopiaNavigation") \
			and not OS.get_cmdline_user_args().has("--sin-navegacion-nativa"):
		native_solver = ClassDB.instantiate(&"DistopiaNavigation")
		native_solver.set_spacing(spacing)


func update_pedestrian(id: int, point: Vector2, priority := 0.0) -> void:
	if native_solver != null:
		native_solver.update_pedestrian(id, point, priority)
		return
	if point.is_finite():
		_pedestrian_priorities[id] = priority
	else:
		_pedestrian_priorities.erase(id)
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


func set_pedestrian_priority(id: int, priority: float) -> void:
	if native_solver != null:
		native_solver.set_pedestrian_priority(id, priority)
		return
	if _pedestrian_positions.has(id):
		_pedestrian_priorities[id] = priority


func pedestrian_crowding(point: Vector2, radius := -1.0) -> int:
	if native_solver != null:
		return native_solver.pedestrian_crowding(point, radius)
	if radius < 0.0:
		radius = spacing
	var radius_squared := radius * radius
	var margin := Vector2.ONE * radius
	var first := _pedestrian_cell(point - margin)
	var last := _pedestrian_cell(point + margin)
	var count := 0
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var occupants: Variant = _pedestrian_cells.get(Vector2i(x, y))
			if occupants == null:
				continue
			for center: Vector2 in occupants.values():
				if point.distance_squared_to(center) < radius_squared:
					count += 1
	return count


func _has_priority(id: int, other: int, priority_override := INF) -> bool:
	var priority: float = priority_override if is_finite(priority_override) \
		else _pedestrian_priorities.get(id, 0.0)
	var other_priority: float = _pedestrian_priorities.get(other, 0.0)
	if not is_equal_approx(priority, other_priority):
		return priority > other_priority
	return id < other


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


func pedestrian_step_is_clear(id: int, start: Vector2, end: Vector2, spacing_factor := 1.0,
		fair := false, priority_override := INF) -> bool:
	if native_solver != null:
		return native_solver.step_is_clear(id, start, end, spacing_factor, fair, priority_override, pedestrian_detail_area)
	if _pedestrian_cells.is_empty() or not pedestrian_detail_applies(start, end):
		return true
	var step_spacing := spacing * spacing_factor
	var block: PedestrianBlock = _pedestrian_blocks.get(id)
	# El bloqueo cacheado también respeta la prioridad: solo uno de los dos cede.
	if block != null and block.start == start and block.end == end and block.spacing == step_spacing \
			and _pedestrian_positions.get(block.blocker, Vector2.INF) == block.center:
		if not fair or not _has_priority(id, block.blocker, priority_override):
			return false
		_pedestrian_blocks.erase(id)
		block = null
	var lower := start.min(end)
	var upper := start.max(end)
	var margin := Vector2.ONE * step_spacing
	var first := _pedestrian_cell(lower - margin)
	var last := _pedestrian_cell(upper + margin)
	var spacing_squared := step_spacing * step_spacing
	var priority_spacing_squared := spacing_squared * PRIORITY_SPACING_FACTOR * PRIORITY_SPACING_FACTOR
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
				var distance_squared := nearest.distance_squared_to(center)
				if distance_squared < spacing_squared:
					# Quien tiene prioridad pasa con separación reducida, nunca superpuesto.
					if fair and distance_squared >= priority_spacing_squared and _has_priority(id, other, priority_override):
						continue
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
