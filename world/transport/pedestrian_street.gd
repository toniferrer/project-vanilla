extends Line2D

const STREET_WIDTH := 24.0
const STREET_COLOR := Color("#a7977b")
const SPEED_MULTIPLIER := 1.2
const StreetShader := preload("res://world/transport/pedestrian_street.gdshader")

var _street_material: ShaderMaterial
var _overview := false


func _ready() -> void:
	_street_material = ShaderMaterial.new()
	_street_material.shader = StreetShader
	material = null if _overview else _street_material


func set_overview(value: bool) -> void:
	if _overview == value:
		return
	_overview = value
	# En la vista cartográfica la calle se dibuja como una línea marrón plana.
	material = null if value else _street_material


func configure(world_points: PackedVector2Array) -> void:
	var local_points := PackedVector2Array()
	for point in world_points:
		local_points.append(to_local(point))
	points = local_points
	width = STREET_WIDTH
	default_color = STREET_COLOR
	joint_mode = Line2D.LINE_JOINT_ROUND
	begin_cap_mode = Line2D.LINE_CAP_ROUND
	end_cap_mode = Line2D.LINE_CAP_ROUND
	antialiased = true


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
