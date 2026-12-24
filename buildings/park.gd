extends Polygon2D

const Currency := preload("res://world/economy/currency.gd")
const Building := preload("res://buildings/building.gd")
const CONSTRUCTION_COST := 50 * Currency.UNIT
const COLOR := Color("#829c55")
const SIZE := Vector2(48, 48)
const HALF_SIZE := SIZE * 0.5
const OUTLINE := [
	Vector2(-HALF_SIZE.x, -HALF_SIZE.y),
	Vector2(HALF_SIZE.x, -HALF_SIZE.y),
	Vector2(HALF_SIZE.x, HALF_SIZE.y),
	Vector2(-HALF_SIZE.x, HALF_SIZE.y),
]
const TREE_CORNERS := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
const MAX_OCCUPANTS := 5
const OCCUPANT_MARGIN := Vector2(14.0, 14.0)

var trees: Array[Vector2] = []
var tree_variants: Array[int] = []
var occupant_ids: Array[int] = []


func has_space() -> bool:
	return occupant_ids.size() < MAX_OCCUPANTS


func try_add_occupant(id: int) -> bool:
	if occupant_ids.size() >= MAX_OCCUPANTS:
		return false
	occupant_ids.append(id)
	return true


func remove_occupant(id: int) -> void:
	occupant_ids.erase(id)


func random_point_inside(rng: RandomNumberGenerator) -> Vector2:
	var half := HALF_SIZE - OCCUPANT_MARGIN
	return global_position + Vector2(rng.randf_range(-half.x, half.x), rng.randf_range(-half.y, half.y))


func _init() -> void:
	polygon = PackedVector2Array(OUTLINE)
	hide()


func set_vandalized(damaged: bool) -> void:
	modulate = Color("#b17a69") if damaged else Color.WHITE


static func footprint(center: Vector2) -> Rect2:
	return Rect2(center - HALF_SIZE, SIZE)


static func regenerate(modules: Array[Node]) -> void:
	var parks: Array = []
	parks.assign(modules)
	parks.sort_custom(func(a: Polygon2D, b: Polygon2D) -> bool:
		return a.position.x < b.position.x if a.position.x != b.position.x else a.position.y < b.position.y)

	var neighbors: Array[PackedInt32Array] = []
	var buckets: Dictionary[Vector2i, PackedInt32Array] = {}
	for index in parks.size():
		neighbors.append(PackedInt32Array())
		var area := footprint(parks[index].position)
		var bucket := Vector2i((parks[index].position / (SIZE * 2.0)).floor())
		for x in range(-1, 2):
			for y in range(-1, 2):
				for other in buckets.get(bucket + Vector2i(x, y), PackedInt32Array()):
					var adjacent := footprint(parks[other].position)
					if not Building.shares_edge(area, adjacent):
						continue
					neighbors[index].append(other)
					neighbors[other].append(index)
		var bucket_members: PackedInt32Array = buckets.get(bucket, PackedInt32Array())
		bucket_members.append(index)
		buckets[bucket] = bucket_members

	var visited := PackedByteArray()
	visited.resize(parks.size())
	for index in parks.size():
		if visited[index]:
			continue
		var group := PackedInt32Array([index])
		visited[index] = 1
		var cursor := 0
		while cursor < group.size():
			for other in neighbors[group[cursor]]:
				if not visited[other]:
					group.append(other)
					visited[other] = 1
			cursor += 1
		group.sort()
		var positions := PackedVector2Array()
		for member in group:
			positions.append(parks[member].position)
		var random := RandomNumberGenerator.new()
		random.seed = hash(positions)
		for member in group:
			parks[member]._generate_layout(random)


func _generate_layout(random: RandomNumberGenerator) -> void:
	trees.clear()
	tree_variants.clear()
	for corner: Vector2 in TREE_CORNERS:
		var point := position + corner * Vector2(random.randf_range(10, 15), random.randf_range(10, 15))
		trees.append(point)
		# Variante: modelo (0 = park_tree, 1 = park_tree_b) * 4 + orientación (0-3).
		tree_variants.append(random.randi_range(0, 7))
