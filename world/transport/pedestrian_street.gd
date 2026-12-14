extends Line2D

const STREET_WIDTH := 24.0
const STREET_COLOR := Color("#b2ada5")
const SHOULDER_COLOR := Color("#928c82")
const SHOULDER_WIDTH := 2.5
const SPEED_MULTIPLIER := 1.2

var _asphalt: Line2D


func configure(world_points: PackedVector2Array) -> void:
	var local_points := PackedVector2Array()
	for point in world_points:
		local_points.append(to_local(point))
	points = local_points
	_style_surface(self, STREET_WIDTH, SHOULDER_COLOR)

	if _asphalt == null:
		_asphalt = Line2D.new()
		add_child(_asphalt)
	_asphalt.points = local_points
	_style_surface(_asphalt, STREET_WIDTH - 2.0 * SHOULDER_WIDTH, STREET_COLOR)


func _style_surface(line: Line2D, surface_width: float, surface_color: Color) -> void:
	line.width = surface_width
	line.default_color = surface_color
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	line.antialiased = true


func segments() -> PackedVector2Array:
	var world_points := PackedVector2Array()
	for point in points:
		world_points.append(to_global(point))
	return world_points


func distance_to_street(point: Vector2) -> float:
	var world_points := segments()
	var distance := INF
	for index in range(1, world_points.size()):
		var nearest := Geometry2D.get_closest_point_to_segment(point, world_points[index - 1], world_points[index])
		distance = minf(distance, point.distance_to(nearest))
	return maxf(0.0, distance - STREET_WIDTH / 2.0)
