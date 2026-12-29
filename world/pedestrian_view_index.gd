extends RefCounted

const CELL_SIZE := 512.0

var revision := 0
var _cells: Dictionary[Vector2i, Dictionary] = {}
var _coverage: Dictionary[Node2D, Rect2i] = {}
var _query_coverage := Rect2i()
var _query_candidates: Array = []


func update(person: Node2D, previous: Vector2, current: Vector2) -> Rect2:
	# Cubre el tramo completo para que la interpolación pueda cruzar una celda.
	var coverage := _cell_rect(previous.min(current), previous.max(current))
	if _coverage.get(person, Rect2i()) != coverage:
		remove(person)
		_coverage[person] = coverage
		revision += 1
		if _query_coverage.intersects(coverage):
			_query_coverage = Rect2i()
		for y in range(coverage.position.y, coverage.end.y):
			for x in range(coverage.position.x, coverage.end.x):
				var key := Vector2i(x, y)
				if not _cells.has(key):
					_cells[key] = {}
				_cells[key][person] = true
	if coverage.size == Vector2i.ONE:
		return Rect2(Vector2(coverage.position) * CELL_SIZE, Vector2.ONE * CELL_SIZE)
	return Rect2()


func remove(person: Node2D) -> void:
	if not _coverage.has(person):
		return
	var coverage := _coverage[person]
	_coverage.erase(person)
	revision += 1
	if _query_coverage.intersects(coverage):
		_query_coverage = Rect2i()
	for y in range(coverage.position.y, coverage.end.y):
		for x in range(coverage.position.x, coverage.end.x):
			var key := Vector2i(x, y)
			var cell := _cells[key]
			cell.erase(person)
			if cell.is_empty():
				_cells.erase(key)


func candidates(view: Rect2) -> Array:
	var coverage := _cell_rect(view.position, view.end)
	if coverage == _query_coverage:
		return _query_candidates
	var result := {}
	for y in range(coverage.position.y, coverage.end.y):
		for x in range(coverage.position.x, coverage.end.x):
			var key := Vector2i(x, y)
			if _cells.has(key):
				result.merge(_cells[key])
	_query_coverage = coverage
	_query_candidates = result.keys()
	# Conserva el orden de dibujo de la escena cuando dos peatones se solapan.
	_query_candidates.sort_custom(func(a: Node, b: Node) -> bool: return b.is_greater_than(a))
	return _query_candidates


func _cell_rect(first: Vector2, last: Vector2) -> Rect2i:
	var start := Vector2i((first / CELL_SIZE).floor())
	var end := Vector2i((last / CELL_SIZE).floor())
	return Rect2i(start, end - start + Vector2i.ONE)
