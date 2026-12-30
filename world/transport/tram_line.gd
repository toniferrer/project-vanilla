extends Node2D

signal details_changed
signal capacity_changed
signal fare_changed
signal ticket_sold(amount: int)

const Currency := preload("res://world/economy/currency.gd")
const SPEED := 860.0
const STOP_TIME := 1.0
const SEATS_PER_WAGON := 24
const TramWagonTexture := preload("res://world/transport/tram_wagon.png")
const TramWagonSide := preload("res://world/transport/tram_wagon_side.png")
const WAGON_DECK_HEIGHT := 8.0
const SEATS_PER_SIDE := 12
const MAX_WAGONS := 4
const MAX_FARE := Currency.UNIT
const STOP_MAINTENANCE := Currency.UNIT
const WAGON_MAINTENANCE := 50
const TRAM_SCALE := 0.75
const CAR_HALF_SIZE := Vector2(60, 20) * TRAM_SCALE
const CAR_BODY := Rect2(-CAR_HALF_SIZE, CAR_HALF_SIZE * 2.0)
const WAGON_SPACING := CAR_BODY.size.x + 4.0
const HEADLIGHT_X := CAR_HALF_SIZE.x * 0.9
const HEADLIGHT_COLOR := Color("#ffb35c")
const HEADLIGHT_RANGE := 120.0
const HEADLIGHT_ENERGY := 1.8
const HEADLIGHT_TEXTURE_RADIUS := 64.0
const CLEARANCE := 20.0
const TRACK_COLOR := Color("#526b80")
const SELECTED_LINE_COLOR := Color("#8de9ff")
const TRACK_WIDTH := 8.0
const TRACK_BED_WIDTH := 15.0
const TramTrackTexture := preload("res://world/transport/tram_track.png")
const TramRailsShader := preload("res://world/transport/tram_rails.gdshader")
const RAIL_COLOR := Color("#3b4955")
const TRIM_COLOR := Color("#e7f1f8")
const OVERVIEW_COLOR := Color("#8d939b")
const STOP_RADIUS := 11.0
const TramPlatformTexture := preload("res://world/transport/tram_platform_deck.png")
const TramPlatformSide := preload("res://world/transport/tram_platform_side.png")
const TramCanopyTexture := preload("res://world/transport/tram_canopy.png")
const TramCanopySide := preload("res://world/transport/tram_canopy_side.png")
const PLATFORM_HEIGHT := 2.0
const CANOPY_HEIGHT := 15.0
const CANOPY_UV := Rect2(73.0 / 320.0, 35.0 / 75.0, 173.0 / 320.0, 39.0 / 75.0)
const BODY_OUTLINE: Array[Vector2] = [
	Vector2(0.10, 0.09), Vector2(0.90, 0.09), Vector2(0.96, 0.19),
	Vector2(0.99, 0.36), Vector2(0.99, 0.64), Vector2(0.96, 0.81),
	Vector2(0.90, 0.91), Vector2(0.10, 0.91), Vector2(0.04, 0.81),
	Vector2(0.01, 0.64), Vector2(0.01, 0.36), Vector2(0.04, 0.19),
]
const CANOPY_OUTLINE: Array[Vector2] = [
	Vector2(0.04, 0.04), Vector2(0.96, 0.04), Vector2(0.99, 0.20),
	Vector2(0.98, 0.96), Vector2(0.02, 0.96), Vector2(0.01, 0.20),
]
# MapCamera proyecta los dos ejes del suelo con una componente vertical de 1/sqrt(6).
const MAP_UP := Vector2(-1.22474487, -1.22474487)
const PLATFORM_BOUNDS := Rect2(Vector2(-52, -7) * TRAM_SCALE, Vector2(104, 36) * TRAM_SCALE)
const PLATFORM_OFFSET := CAR_HALF_SIZE.y + 8.0 * TRAM_SCALE
const PLATFORM_QUEUE_COLUMNS := 12
const PLATFORM_QUEUE_ROWS := 2
const PLATFORM_SIDE_ROWS := 4
const PLATFORM_QUEUE_SPACING := Vector2(6.5, 8.0)
const PLATFORM_FRONT_ROW_Y := -1.5 * TRAM_SCALE
const PLATFORM_SHELTER_CENTER := Vector2(0, 19) * TRAM_SCALE
const GlassTheme := preload("res://ui/glass_theme.tres")

static var _headlight_texture: ImageTexture


class StopEvent:
	var stop: int
	var distance: float
	var arrival: float

class Wagon extends Node2D:
	var riders: MultiMesh
	var riders_node: MultiMeshInstance2D
	var headlight: PointLight2D

class Train:
	var phase := 0.0
	var delay := 0.0
	var holding := false
	var boarding_stop := -1
	var direction := 1
	var distance := -1.0
	var position := Vector2.ZERO
	var wagons: Array[Wagon] = []
	var passengers: Dictionary[int, Color] = {}
	var destinations: Dictionary[int, int] = {}

class Platform extends Node2D:
	var waiting: Dictionary[int, Color] = {}
	var waiting_tickets: Dictionary[int, int] = {}
	var access_slots: Dictionary[int, int] = {}
	var figures: MultiMesh
	var figures_node: MultiMeshInstance2D
	var access_points: PackedVector2Array
	var count: Label
	var displayed_count := 0

var length := 0.0
var line_number := 0
var fare := 0
var rider_mesh: Mesh
var rider_material: ShaderMaterial
var wagon_count := 1
var transported_yesterday := 0
var ticket_revenue_yesterday := 0
var _points := PackedVector2Array()
var _distances := PackedFloat32Array()
var _stop_indices := PackedInt32Array()
var _schedule: Array[StopEvent] = []
var _cycle_duration := 0.0
var _half_cycle := 0.0
var _time := 0.0
var _daylight := 1.0
var _trains: Array[Train] = []
var _boarding_trains: Dictionary[Vector2i, Array] = {}
var _passengers: Dictionary[int, Train] = {}
var _transported_today: Dictionary[int, bool] = {}
var _departed_riders_today := 0
var _ticket_revenue_today := 0
var _platforms: Dictionary[Vector2i, Platform] = {}
var _dirty_platforms: Dictionary[Platform, bool] = {}
var _next_queue_ticket := 0
var _access_assignments: Dictionary[int, Vector3i] = {}
var _restoring_passengers := false
var _selection: Line2D
var _bed: Line2D
var _rails: Line2D
var _overview_track: Line2D
var _overview := false


func configure(points: PackedVector2Array, stop_indices: PackedInt32Array) -> void:
	set_process(false)
	_points = points
	_stop_indices = stop_indices
	_distances.append(0.0)
	for index in range(1, points.size()):
		length += points[index - 1].distance_to(points[index])
		_distances.append(length)
	_build_schedule()

	var local_points := PackedVector2Array()
	for point in points:
		local_points.append(to_local(point))
	var texture_points := PackedVector2Array([local_points[0]])
	for index in range(1, local_points.size()):
		var start := local_points[index - 1]
		var finish := local_points[index]
		# Limita el sesgo de las traviesas a la zona próxima a cada curva.
		if start.distance_squared_to(finish) > 4.0 * TRACK_BED_WIDTH * TRACK_BED_WIDTH:
			var inset := start.direction_to(finish) * TRACK_BED_WIDTH
			texture_points.append(start + inset)
			texture_points.append(finish - inset)
		texture_points.append(finish)
	var bed := _add_textured_track(texture_points)
	# El pavimento cubre la base de la vía en los cruces.
	bed.z_index = -1
	_bed = bed
	var rails := _add_textured_track(texture_points)
	_rails = rails
	var rails_material := ShaderMaterial.new()
	rails_material.shader = TramRailsShader
	rails.material = rails_material
	_selection = _add_track_layer(local_points, 4.0, SELECTED_LINE_COLOR)
	_selection.z_index = 1
	_selection.draw.connect(_draw_selected_stops)
	_selection.hide()
	_overview_track = _add_track_layer(local_points, TRACK_WIDTH, OVERVIEW_COLOR)
	_overview_track.hide()

	for stop in stop_count():
		if stop > 0:
			_add_platform(stop, -1)
		if stop < stop_count() - 1:
			_add_platform(stop, 1)

	_add_train(0.0)
	_update_schedule()
	_apply_overview()


static func _platform_transform(points: PackedVector2Array, stops: PackedInt32Array,
		stop: int, direction: int) -> Transform2D:
	var index := stops[stop]
	var center := points[index]
	var adjacent := points[index + direction]
	var forward := (adjacent - center).normalized()
	var right := Vector2(-forward.y, forward.x)
	var along_track := 0.0
	if stop > 0 and stop < stops.size() - 1:
		var other_leg := points[index - direction] - center
		var lateral := other_leg.dot(right)
		var clearance := TRACK_BED_WIDTH * 0.5
		var near_edge := PLATFORM_OFFSET + PLATFORM_BOUNDS.position.y - clearance
		if lateral > near_edge:
			# En el interior de un giro, deja libre la vía del otro tramo.
			var far_edge := PLATFORM_OFFSET + PLATFORM_BOUNDS.end.y + clearance
			var along_other := other_leg.dot(forward)
			var nearest := along_other * near_edge / lateral
			var farthest := along_other * minf(far_edge / lateral, 1.0)
			var half_length := PLATFORM_BOUNDS.size.x * 0.5 + clearance
			if minf(nearest, farthest) < half_length:
				along_track = maxf(0.0, maxf(nearest, farthest) + half_length)
	return Transform2D(forward.angle(), center + right * PLATFORM_OFFSET + forward * along_track)


static func platforms_fit(points: PackedVector2Array, stops: PackedInt32Array, bounds: Rect2) -> bool:
	for stop in stops.size():
		if stop > 0 and not bounds.encloses(_platform_transform(points, stops, stop, -1) * PLATFORM_BOUNDS):
			return false
		if stop < stops.size() - 1 and not bounds.encloses(_platform_transform(points, stops, stop, 1) * PLATFORM_BOUNDS):
			return false
	return true


static func platform_transforms(points: PackedVector2Array, stops: PackedInt32Array) -> Array[Transform2D]:
	var transforms: Array[Transform2D] = []
	for stop in stops.size():
		if stop > 0:
			transforms.append(_platform_transform(points, stops, stop, -1))
		if stop < stops.size() - 1:
			transforms.append(_platform_transform(points, stops, stop, 1))
	return transforms


static func platform_intersects(transform: Transform2D, world_rect: Rect2) -> bool:
	# Comprueba los ejes de ambos rectángulos para los andenes en diagonal.
	return world_rect.intersects(transform * PLATFORM_BOUNDS) \
		and PLATFORM_BOUNDS.intersects(transform.affine_inverse() * world_rect)


func _add_platform(stop: int, direction: int) -> void:
	var placement := _platform_transform(_points, _stop_indices, stop, direction)
	var platform := Platform.new()
	platform.position = to_local(placement.origin)
	platform.rotation = placement.get_rotation()
	platform.z_index = 2
	platform.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	platform.draw.connect(_draw_platform.bind(platform))
	add_child(platform)
	platform.figures_node = _add_passenger_figures(platform, PLATFORM_BOUNDS, PLATFORM_QUEUE_COLUMNS)
	platform.figures_node.position = _visual_lift(platform, PLATFORM_HEIGHT)
	platform.figures = platform.figures_node.multimesh
	# El borde exterior mantiene libre el lado junto a la vía.
	platform.access_points = PackedVector2Array([
		platform.to_global(Vector2(0, 5) * TRAM_SCALE),
		platform.to_global(Vector2(-9, 5) * TRAM_SCALE),
		platform.to_global(Vector2(9, 5) * TRAM_SCALE),
	])
	_platforms[Vector2i(stop, direction)] = platform

	var label := Label.new()
	label.theme = GlassTheme
	label.rotation = -platform.rotation
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", TRIM_COLOR)
	platform.add_child(label)
	platform.count = label
	label.hide()


func set_selected(selected: bool) -> void:
	_selection.visible = selected


func set_overview(value: bool) -> void:
	if _overview == value:
		return
	_overview = value
	_apply_overview()


func _apply_overview() -> void:
	if _overview_track == null:
		return
	_bed.visible = not _overview
	_rails.visible = not _overview
	_overview_track.visible = _overview
	for platform in _platforms.values():
		platform.figures_node.visible = not _overview
		platform.count.visible = platform.displayed_count > 0 and not _overview
		platform.queue_redraw()
	for train in _trains:
		for wagon in train.wagons:
			wagon.riders_node.visible = not _overview
			wagon.queue_redraw()
	_update_headlights()


func set_daylight(value: float) -> void:
	var updated := clampf(value, 0.0, 1.0)
	if is_equal_approx(updated, _daylight):
		return
	_daylight = updated
	_update_headlights()


func _draw_selected_stops() -> void:
	for stop in stop_count():
		var center := _selection.to_local(stop_position(stop))
		_selection.draw_arc(center, STOP_RADIUS + 1.0, 0.0, TAU, 32, RAIL_COLOR, 4.0, true)
		_selection.draw_arc(center, STOP_RADIUS + 1.0, 0.0, TAU, 32, SELECTED_LINE_COLOR, 2.0, true)


func stop_position(stop: int) -> Vector2:
	return _points[_stop_indices[stop]]


func boarding_access_points(stop: int, destination: int) -> PackedVector2Array:
	var platform: Platform = _platforms.get(Vector2i(stop, signi(destination - stop)))
	if platform == null:
		return PackedVector2Array()
	return platform.access_points


func boarding_access_point(passenger_id: int, stop: int, destination: int, preferred: int,
		from: Vector2, crowding: Callable) -> Vector2:
	var direction := signi(destination - stop)
	var platform: Platform = _platforms.get(Vector2i(stop, direction))
	if platform == null:
		return Vector2.INF
	var assignment: Vector3i = _access_assignments.get(passenger_id, Vector3i(-1, -1, -1))
	if assignment.x == stop and assignment.y == direction and assignment.z >= 0:
		return platform.access_points[assignment.z]
	release_boarding_access(passenger_id)
	var chosen := -1
	var best_score := INF
	for index in platform.access_points.size():
		if platform.access_slots.has(index):
			continue
		var point := platform.access_points[index]
		var score := from.distance_squared_to(point) + float(absi(index - preferred)) * 4.0 \
			+ float(crowding.call(point)) * 100.0
		if score < best_score:
			best_score = score
			chosen = index
	if chosen < 0:
		return Vector2.INF
	platform.access_slots[chosen] = passenger_id
	_access_assignments[passenger_id] = Vector3i(stop, direction, chosen)
	return platform.access_points[chosen]


func release_boarding_access(passenger_id: int) -> void:
	var assignment: Vector3i = _access_assignments.get(passenger_id, Vector3i(-1, -1, -1))
	if assignment.x < 0:
		return
	var platform: Platform = _platforms.get(Vector2i(assignment.x, assignment.y))
	if platform != null and platform.access_slots.get(assignment.z, 0) == passenger_id:
		platform.access_slots.erase(assignment.z)
	_access_assignments.erase(passenger_id)


func platform_distance_squared(point: Vector2, padding: float) -> float:
	var distance := INF
	for platform in _platforms.values():
		if PLATFORM_BOUNDS.grow(padding).has_point(platform.to_local(point)):
			distance = minf(distance, point.distance_squared_to(platform.global_position))
	return distance


func wagon_distance_squared(point: Vector2) -> float:
	var distance := INF
	for train in _trains:
		for wagon in train.wagons:
			if CAR_BODY.has_point(wagon.to_local(point)):
				distance = minf(distance, point.distance_squared_to(wagon.global_position))
	return distance


func overlaps_platforms(world_rect: Rect2) -> bool:
	for platform: Platform in _platforms.values():
		if platform_intersects(platform.global_transform, world_rect):
			return true
	return false


func stop_count() -> int:
	return _stop_indices.size()


func car_position(passenger_id: int) -> Vector2:
	return _passengers[passenger_id].position


func train_count() -> int:
	return _trains.size()


func passenger_train_index(passenger_id: int) -> int:
	return _trains.find(_passengers[passenger_id])


func set_fare(amount: int) -> void:
	var previous := fare
	fare = clampi(amount, 0, MAX_FARE)
	if fare != previous:
		fare_changed.emit()
	details_changed.emit()


func set_wagon_count(count: int) -> void:
	var updated := clampi(count, 1, MAX_WAGONS)
	if updated == wagon_count:
		return
	for train in _trains:
		if train.passengers.size() > updated * SEATS_PER_WAGON:
			return
	wagon_count = updated
	for train in _trains:
		_resize_wagons(train)
	_update_schedule()
	capacity_changed.emit()
	details_changed.emit()


func capacity() -> int:
	return train_count() * wagon_count * SEATS_PER_WAGON


func set_train_count(count: int) -> void:
	var target := clampi(count, 1, stop_count())
	var previous := train_count()
	while train_count() < target:
		_add_train(_next_train_phase())
	for index in range(train_count() - 1, -1, -1):
		if train_count() <= target:
			break
		var train := _trains[index]
		if not train.passengers.is_empty():
			continue
		_trains.remove_at(index)
		for wagon in train.wagons:
			remove_child(wagon)
			wagon.queue_free()
	if train_count() != previous:
		_update_schedule()
		capacity_changed.emit()
	details_changed.emit()


func _next_train_phase() -> float:
	# Coloca el nuevo tranvía entre los dos más separados sin mover los que ya circulan.
	var phases: Array[float] = []
	for train in _trains:
		phases.append(train.phase)
	phases.sort()
	var phase := 0.0
	var widest := -1.0
	for index in phases.size():
		var end := phases[index + 1] if index + 1 < phases.size() else phases[0] + _cycle_duration
		var gap := end - phases[index]
		if gap > widest:
			widest = gap
			phase = phases[index] + gap / 2.0
	return fposmod(phase, _cycle_duration)


func _add_train(phase: float) -> void:
	var train := Train.new()
	train.phase = phase
	_trains.append(train)
	_resize_wagons(train)


func _resize_wagons(train: Train) -> void:
	while train.wagons.size() < wagon_count:
		var wagon := Wagon.new()
		wagon.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
		wagon.z_index = 1
		wagon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		wagon.draw.connect(_draw_wagon.bind(wagon, train, train.wagons.size()))
		add_child(wagon)
		if train.wagons.is_empty():
			wagon.headlight = _create_headlight()
			wagon.add_child(wagon.headlight)
		wagon.riders_node = _add_passenger_figures(wagon, CAR_BODY, SEATS_PER_WAGON)
		wagon.riders = wagon.riders_node.multimesh
		train.wagons.append(wagon)
	while train.wagons.size() > wagon_count:
		var wagon: Node2D = train.wagons.pop_back()
		remove_child(wagon)
		wagon.queue_free()
	for wagon in train.wagons:
		wagon.queue_redraw()
	_apply_overview()


func transported_today() -> int:
	return _transported_today.size() + _departed_riders_today


func absorb_service_totals(line: Node) -> void:
	_transported_today.merge(line._transported_today)
	_departed_riders_today += line._departed_riders_today
	transported_yesterday += line.transported_yesterday
	_ticket_revenue_today += line._ticket_revenue_today
	ticket_revenue_yesterday += line.ticket_revenue_yesterday


func close_day() -> void:
	transported_yesterday = transported_today()
	ticket_revenue_yesterday = _ticket_revenue_today
	_transported_today.clear()
	_departed_riders_today = 0
	_ticket_revenue_today = 0
	details_changed.emit()


func maintenance_cost(stop_price := STOP_MAINTENANCE, wagon_price := WAGON_MAINTENANCE) -> int:
	return stop_count() * stop_price + train_count() * wagon_count * wagon_price


func travel_time(from_stop: int, to_stop: int) -> float:
	var distance := absf(_stop_distance(to_stop) - _stop_distance(from_stop))
	var intermediate_stops := maxi(0, absi(to_stop - from_stop) - 1)
	return distance / SPEED + intermediate_stops * STOP_TIME


func is_boarding(stop: int, passenger_id: int) -> bool:
	return _passengers[passenger_id].boarding_stop == stop


func add_waiting_passenger(stop: int, destination: int, passenger_id: int, appearance: Color,
		ticket := -1) -> void:
	var platform := _platforms[Vector2i(stop, signi(destination - stop))]
	if platform.waiting.has(passenger_id):
		return
	if ticket < 0:
		ticket = _next_queue_ticket
	_next_queue_ticket = maxi(_next_queue_ticket, ticket + 1)
	platform.waiting[passenger_id] = appearance
	platform.waiting_tickets[passenger_id] = ticket
	_mark_platform_dirty(platform)


func waiting_ticket(stop: int, destination: int, passenger_id: int) -> int:
	var platform: Platform = _platforms.get(Vector2i(stop, signi(destination - stop)))
	if platform == null:
		return -1
	return platform.waiting_tickets.get(passenger_id, -1)


func remove_waiting_passenger(stop: int, destination: int, passenger_id: int) -> void:
	var platform := _platforms[Vector2i(stop, signi(destination - stop))]
	platform.waiting_tickets.erase(passenger_id)
	if platform.waiting.erase(passenger_id):
		_mark_platform_dirty(platform)


func _first_waiting(platform: Platform) -> int:
	var first := -1
	var best_ticket := 0
	for passenger_id in platform.waiting:
		var ticket: int = platform.waiting_tickets.get(passenger_id, 0)
		if first == -1 or ticket < best_ticket or (ticket == best_ticket and passenger_id < first):
			first = passenger_id
			best_ticket = ticket
	return first


func _mark_platform_dirty(platform: Platform) -> void:
	if _dirty_platforms.is_empty():
		set_process(true)
	_dirty_platforms[platform] = true


func _process(_delta: float) -> void:
	for platform in _dirty_platforms:
		_update_platform_figures(platform)
		_update_platform_count(platform)
	_dirty_platforms.clear()
	set_process(false)


func _update_platform_count(platform: Platform) -> void:
	var waiting := platform.waiting.size()
	if waiting == platform.displayed_count:
		return
	platform.displayed_count = waiting
	var label := platform.count
	label.visible = waiting > 0 and not _overview
	if not label.visible:
		return
	label.text = str(waiting)
	label.add_theme_font_size_override("font_size", mini(10, floori(30.0 / label.text.length())))
	label.reset_size()
	label.pivot_offset = label.size / 2.0
	label.position = PLATFORM_SHELTER_CENTER + _visual_lift(platform, CANOPY_HEIGHT) - label.pivot_offset


func _update_platform_figures(platform: Platform) -> void:
	var visible_count := platform.waiting.size()
	var figures := platform.figures
	if visible_count > figures.instance_count:
		figures.instance_count = maxi(visible_count, figures.instance_count * 2)
	var slot := 0
	var bounds := PLATFORM_BOUNDS
	var passengers := platform.waiting.keys()
	passengers.sort_custom(func(a: int, b: int) -> bool:
		var first_ticket: int = platform.waiting_tickets.get(a, 0)
		var second_ticket: int = platform.waiting_tickets.get(b, 0)
		return first_ticket < second_ticket or (first_ticket == second_ticket and a < b)
	)
	for passenger in passengers:
		var point := _platform_queue_position(slot, visible_count)
		figures.set_instance_transform_2d(slot, Transform2D(0.0, point))
		figures.set_instance_custom_data(slot, platform.waiting[passenger])
		bounds = bounds.expand(point)
		slot += 1
	_set_passenger_bounds(figures, bounds)
	figures.visible_instance_count = visible_count


func _platform_queue_position(slot: int, count: int) -> Vector2:
	var inside_capacity := PLATFORM_QUEUE_COLUMNS * PLATFORM_QUEUE_ROWS
	if slot >= inside_capacity:
		return _platform_side_position(slot - inside_capacity, count - inside_capacity)
	@warning_ignore("integer_division")
	var row := slot / PLATFORM_QUEUE_COLUMNS
	var row_count := mini(count - row * PLATFORM_QUEUE_COLUMNS, PLATFORM_QUEUE_COLUMNS)
	var column := slot % PLATFORM_QUEUE_COLUMNS
	var x := (column - (row_count - 1) * 0.5) * PLATFORM_QUEUE_SPACING.x
	return Vector2(x, PLATFORM_FRONT_ROW_Y + row * PLATFORM_QUEUE_SPACING.y)


func _platform_side_position(slot: int, count: int) -> Vector2:
	var side := slot % 2
	var side_slot := slot >> 1
	var side_count := (count + 1 - side) >> 1
	@warning_ignore("integer_division")
	var column := side_slot / PLATFORM_SIDE_ROWS
	var column_count := mini(side_count - column * PLATFORM_SIDE_ROWS, PLATFORM_SIDE_ROWS)
	var row := side_slot % PLATFORM_SIDE_ROWS
	var distance := PLATFORM_BOUNDS.size.x * 0.5 + (column + 1) * PLATFORM_QUEUE_SPACING.x
	var y := PLATFORM_BOUNDS.get_center().y + (row - (column_count - 1) * 0.5) * PLATFORM_QUEUE_SPACING.y
	return Vector2(-distance if side == 0 else distance, y)


func try_board(from_stop: int, to_stop: int, passenger_id: int, appearance: Color,
		balance: int, prepaid := false, allow_debt := false) -> bool:
	var direction := 1 if to_stop > from_stop else -1
	if (not prepaid and not allow_debt and fare > maxi(0, balance)) or _passengers.has(passenger_id):
		return false
	var platform_key := Vector2i(from_stop, direction)
	var platform: Platform = _platforms.get(platform_key)
	if platform == null or _first_waiting(platform) != passenger_id or not _boarding_trains.has(platform_key):
		return false
	for train: Train in _boarding_trains[platform_key]:
		if _train_has_alighting(train, from_stop) or train.passengers.size() >= wagon_count * SEATS_PER_WAGON:
			continue
		_add_passenger(train, passenger_id, appearance, to_stop)
		_transported_today[passenger_id] = true
		if not prepaid and fare > 0:
			_ticket_revenue_today += fare
			ticket_sold.emit(fare)
		details_changed.emit()
		return true
	return false


func restore_passenger(passenger_id: int, train_index: int, appearance: Color, alighting_stop := -1) -> void:
	var train := _trains[train_index]
	if train.passengers.size() == wagon_count * SEATS_PER_WAGON:
		# Las partidas anteriores podían retirar vagones con pasajeros a bordo.
		set_wagon_count(wagon_count + 1)
	_add_passenger(train, passenger_id, appearance, alighting_stop)


func _add_passenger(train: Train, passenger_id: int, appearance: Color, destination := -1) -> void:
	var seat_index := train.passengers.size()
	_passengers[passenger_id] = train
	train.passengers[passenger_id] = appearance
	if destination >= 0:
		train.destinations[passenger_id] = destination
	_update_wagon_riders(train, seat_index)


func _train_has_alighting(train: Train, stop: int) -> bool:
	for destination in train.destinations.values():
		if destination == stop:
			return true
	return false


func alight(passenger_id: int) -> void:
	var train: Train = _passengers.get(passenger_id)
	if train != null:
		var seat_index := train.passengers.keys().find(passenger_id)
		_passengers.erase(passenger_id)
		train.passengers.erase(passenger_id)
		train.destinations.erase(passenger_id)
		_update_wagon_riders(train, seat_index)


func _update_wagon_riders(train: Train, seat_index: int) -> void:
	@warning_ignore("integer_division")
	var first_wagon := seat_index / SEATS_PER_WAGON
	var appearances := train.passengers.values()
	for wagon_index in range(first_wagon, train.wagons.size()):
		var riders := train.wagons[wagon_index].riders
		var first_seat := wagon_index * SEATS_PER_WAGON
		var occupied := clampi(appearances.size() - first_seat, 0, SEATS_PER_WAGON)
		for seat in occupied:
			# Cada pareja de cojines está separada de la siguiente por un reposabrazos.
			var cushion := SEATS_PER_SIDE - 1 - (seat >> 1)
			var pair := cushion >> 1
			var upper_side := seat % 2 == 0
			var uv := Vector2(0.168 + pair * 0.1255 + (cushion % 2) * 0.048,
					0.304 if upper_side else 0.667)
			var center := CAR_BODY.position + CAR_BODY.size * uv
			riders.set_instance_transform_2d(seat,
					Transform2D(0.0, Vector2.ONE * TRAM_SCALE, 0.0, center))
			var appearance: Color = appearances[first_seat + seat]
			appearance.g = 12.0 if upper_side else 14.0
			riders.set_instance_custom_data(seat, appearance)
		riders.visible_instance_count = occupied


func _stop_distance(stop: int) -> float:
	return _distances[_stop_indices[stop]]


func _stop_arrival(stop: int, direction: int) -> float:
	var distance := _stop_distance(stop)
	if direction > 0:
		return distance / SPEED + stop * STOP_TIME
	return _half_cycle + (length - distance) / SPEED + (stop_count() - 1 - stop) * STOP_TIME


func _build_schedule() -> void:
	_half_cycle = length / SPEED + (stop_count() - 1) * STOP_TIME
	_cycle_duration = 2.0 * _half_cycle
	for stop in range(stop_count() - 1):
		_add_stop_event(stop, 1)
	for stop in range(stop_count() - 1, 0, -1):
		_add_stop_event(stop, -1)


func _add_stop_event(stop: int, direction: int) -> void:
	var entry := StopEvent.new()
	entry.stop = stop
	entry.distance = _stop_distance(stop)
	entry.arrival = _stop_arrival(stop, direction)
	_schedule.append(entry)


func segments() -> PackedVector2Array:
	return _points


func distance_to_track(point: Vector2) -> float:
	for train in _trains:
		for wagon in train.wagons:
			if CAR_BODY.has_point(wagon.to_local(point)):
				return 0.0
	var distance := INF
	for index in range(1, _points.size()):
		var closest := Geometry2D.get_closest_point_to_segment(point, _points[index - 1], _points[index])
		distance = minf(distance, point.distance_to(closest))
	return distance


func _physics_process(delta: float) -> void:
	_time = fposmod(_time + delta, _cycle_duration)
	for train in _trains:
		if train.holding:
			train.delay += delta
	_update_schedule(false)


func _update_schedule(reset_wagons := true) -> void:
	_boarding_trains.clear()
	if _restoring_passengers:
		return
	for train in _trains:
		_update_train(train, fposmod(_time + train.phase, _cycle_duration), reset_wagons)
		if train.boarding_stop >= 0:
			var key := Vector2i(train.boarding_stop, train.direction)
			if not _boarding_trains.has(key):
				_boarding_trains[key] = []
			_boarding_trains[key].append(train)


func _update_train(train: Train, time: float, reset_wagons: bool) -> void:
	time = fposmod(time - train.delay, _cycle_duration)
	var low := 0
	var high := _schedule.size()
	while low + 1 < high:
		var middle := (low + high) >> 1
		if _schedule[middle].arrival <= time:
			low = middle
		else:
			high = middle
	var current := _schedule[low]
	var next := _schedule[(low + 1) % _schedule.size()]
	var direction := 1 if next.stop > current.stop else -1
	var elapsed := time - current.arrival
	var was_boarding := train.boarding_stop
	var was_holding := train.holding
	var alighting := _train_has_alighting(train, current.stop)
	train.holding = alighting and (was_holding or elapsed >= STOP_TIME)
	train.boarding_stop = current.stop if elapsed < STOP_TIME or train.holding else -1
	var travelled := 0.0 if train.holding else maxf(0.0, elapsed - STOP_TIME) * SPEED
	var distance := move_toward(current.distance, next.distance, travelled)
	# La interpolación de Godot necesita una posición nueva al entrar y salir de cada parada.
	# En los ticks intermedios de la parada la posición no cambia y se omite la actualización.
	if not reset_wagons and train.boarding_stop == was_boarding and train.holding == was_holding \
			and distance == train.distance and direction == train.direction:
		return
	var direction_changed := direction != train.direction
	train.distance = distance
	train.direction = direction
	_update_car(train, distance)
	if reset_wagons or direction_changed:
		# Al cambiar de sentido en una terminal el giro es instantáneo: no se interpola.
		for wagon in train.wagons:
			wagon.reset_physics_interpolation()


func _update_car(train: Train, distance: float) -> void:
	train.position = _track_transform(distance).origin
	var span := WAGON_SPACING * (wagon_count - 1)
	var first := distance - span / 2.0
	if span <= length:
		first = clampf(first, 0.0, length - span)
	# En líneas cortas la composición puede sobresalir por las terminales.
	var rotation_offset := PI if train.direction < 0 else 0.0
	for index in wagon_count:
		var offset := wagon_count - 1 - index if train.direction > 0 else index
		var wagon := train.wagons[index]
		var previous_rotation := wagon.global_rotation
		wagon.global_transform = _track_transform(first + offset * WAGON_SPACING, rotation_offset)
		if not is_equal_approx(previous_rotation, wagon.global_rotation):
			wagon.queue_redraw()
		wagon.riders_node.position = _visual_lift(wagon, WAGON_DECK_HEIGHT)


func _track_transform(distance: float, rotation_offset := 0.0) -> Transform2D:
	var index := clampi(_distances.bsearch(distance), 1, _points.size() - 1)
	var start := _points[index - 1]
	var finish := _points[index]
	var position_on_segment := inverse_lerp(_distances[index - 1], _distances[index], distance)
	var angle := (finish - start).angle() + rotation_offset
	return Transform2D(angle, start.lerp(finish, position_on_segment))


func _add_textured_track(points: PackedVector2Array) -> Line2D:
	var track := _add_track_layer(points, TRACK_BED_WIDTH, Color.WHITE)
	track.begin_cap_mode = Line2D.LINE_CAP_NONE
	track.end_cap_mode = Line2D.LINE_CAP_NONE
	track.texture = TramTrackTexture
	track.texture_mode = Line2D.LINE_TEXTURE_TILE
	track.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	track.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return track


func _add_track_layer(points: PackedVector2Array, width: float, color: Color) -> Line2D:
	var layer := Line2D.new()
	layer.points = points
	layer.width = width
	layer.default_color = color
	layer.joint_mode = Line2D.LINE_JOINT_ROUND
	layer.begin_cap_mode = Line2D.LINE_CAP_ROUND
	layer.end_cap_mode = Line2D.LINE_CAP_ROUND
	layer.antialiased = true
	add_child(layer)
	return layer


func _draw_platform(platform: Platform) -> void:
	if _overview:
		platform.draw_rect(PLATFORM_BOUNDS, OVERVIEW_COLOR)
		return
	var deck_lift := _visual_lift(platform, PLATFORM_HEIGHT)
	_draw_raised_sides(platform, PLATFORM_BOUNDS, BODY_OUTLINE, Vector2.ZERO, deck_lift, TramPlatformSide)
	platform.draw_texture_rect(TramPlatformTexture, Rect2(PLATFORM_BOUNDS.position + deck_lift,
			PLATFORM_BOUNDS.size), false)
	var canopy := Rect2(PLATFORM_BOUNDS.position + PLATFORM_BOUNDS.size * CANOPY_UV.position,
			PLATFORM_BOUNDS.size * CANOPY_UV.size)
	var roof_lift := _visual_lift(platform, CANOPY_HEIGHT)
	for fraction in [0.07, 0.93]:
		for row in [0.18, 0.88]:
			var post := canopy.position + canopy.size * Vector2(fraction, row)
			platform.draw_line(post + deck_lift, post + roof_lift, Color("#624838"), 1.5, true)
	_draw_raised_sides(platform, canopy, CANOPY_OUTLINE, _visual_lift(platform, CANOPY_HEIGHT - 2.0),
			roof_lift, TramCanopySide)
	platform.draw_texture_rect(TramCanopyTexture, Rect2(canopy.position + roof_lift, canopy.size), false)


func _draw_wagon(wagon: Node2D, train: Train, wagon_index: int) -> void:
	if _overview:
		wagon.draw_rect(CAR_BODY, OVERVIEW_COLOR)
		return
	var deck_lift := _visual_lift(wagon, WAGON_DECK_HEIGHT)
	_draw_raised_sides(wagon, CAR_BODY, BODY_OUTLINE, Vector2.ZERO, deck_lift, TramWagonSide)
	wagon.draw_texture_rect(TramWagonTexture, Rect2(CAR_BODY.position + deck_lift, CAR_BODY.size), false)
	if wagon_index == 0:
		var headlight := Vector2(HEADLIGHT_X, 0.0) + deck_lift
		wagon.draw_circle(headlight, 3.4, Color(HEADLIGHT_COLOR, 0.22), true, -1.0, true)
		wagon.draw_circle(headlight, 1.6, HEADLIGHT_COLOR, true, -1.0, true)
	if wagon_index == train.wagons.size() - 1:
		wagon.draw_circle(Vector2(-HEADLIGHT_X, 0.0) + deck_lift, 1.6, Color("#ff737f"), true, -1.0, true)


func _visual_lift(item: Node2D, height: float) -> Vector2:
	return item.global_transform.basis_xform_inv(MAP_UP * height)


func _draw_raised_sides(item: Node2D, bounds: Rect2, outline: Array[Vector2],
		base: Vector2, top: Vector2, texture: Texture2D) -> void:
	for index in outline.size():
		var first := bounds.position + bounds.size * outline[index]
		var last := bounds.position + bounds.size * outline[(index + 1) % outline.size()]
		var edge := last - first
		if edge.cross(top - base) <= 0.001:
			continue
		var shade := lerpf(0.70, 1.0, (edge.normalized().rotated(item.global_rotation).x + 1.0) * 0.5)
		var u := clampf(edge.length() / (bounds.size.x * 0.8), 0.04, 1.0)
		var quad := PackedVector2Array([first + top, last + top, last + base, first + base])
		var uvs := PackedVector2Array([Vector2.ZERO, Vector2(u, 0), Vector2(u, 1), Vector2(0, 1)])
		item.draw_colored_polygon(quad, Color(shade, shade, shade), uvs, texture)


func _create_headlight() -> PointLight2D:
	var light := PointLight2D.new()
	light.name = "Headlight"
	light.position = Vector2(HEADLIGHT_X, 0.0)
	light.texture = _get_headlight_texture()
	light.texture_scale = HEADLIGHT_RANGE / HEADLIGHT_TEXTURE_RADIUS
	light.color = HEADLIGHT_COLOR
	var energy := HEADLIGHT_ENERGY * (1.0 - _daylight)
	light.enabled = energy > 0.001 and not _overview
	light.energy = energy if light.enabled else 0.0
	light.blend_mode = Light2D.BLEND_MODE_ADD
	light.shadow_enabled = false
	return light


func _update_headlights() -> void:
	var darkness := 1.0 - _daylight
	for train in _trains:
		if train.wagons.is_empty():
			continue
		var headlight: PointLight2D = train.wagons[0].headlight
		if headlight == null:
			continue
		headlight.enabled = darkness > 0.001 and not _overview
		headlight.energy = HEADLIGHT_ENERGY * darkness if headlight.enabled else 0.0


static func _get_headlight_texture() -> ImageTexture:
	if _headlight_texture != null:
		return _headlight_texture
	var size := int(HEADLIGHT_TEXTURE_RADIUS * 2.0 + 1.0)
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(1.0, 1.0, 1.0, 0.0))
	# La textura se centra en el faro; la mitad izquierda queda transparente.
	# Estas anchuras conservan la apertura del haz anterior al aumentar su alcance.
	var source_half_width := HEADLIGHT_TEXTURE_RADIUS / HEADLIGHT_RANGE
	var end_half_width := HEADLIGHT_TEXTURE_RADIUS * 6.0 / 39.0
	for y in range(size):
		for x in range(size):
			var dx := float(x) - HEADLIGHT_TEXTURE_RADIUS
			if dx < 0.0 or dx > HEADLIGHT_TEXTURE_RADIUS:
				continue
			var dy := float(y) - HEADLIGHT_TEXTURE_RADIUS
			var along := dx / HEADLIGHT_TEXTURE_RADIUS
			var half_width := lerpf(source_half_width, end_half_width, along)
			var feather := maxf(1.0, half_width * 0.35)
			var lateral := 1.0 - smoothstep(maxf(0.0, half_width - feather), half_width + feather, absf(dy))
			var longitudinal := 1.0 - smoothstep(0.1, 1.0, along)
			var alpha := longitudinal * lateral
			if alpha > 0.001:
				image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_headlight_texture = ImageTexture.create_from_image(image)
	return _headlight_texture


func _add_passenger_figures(parent: Node2D, area: Rect2, capacity: int) -> MultiMeshInstance2D:
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_2D
	instances.use_custom_data = true
	instances.mesh = rider_mesh
	instances.instance_count = capacity
	instances.visible_instance_count = 0
	_set_passenger_bounds(instances, area)
	var figures := MultiMeshInstance2D.new()
	figures.multimesh = instances
	figures.material = rider_material
	parent.add_child(figures)
	return figures


func _set_passenger_bounds(instances: MultiMesh, area: Rect2) -> void:
	var bounds := area.grow(instances.mesh.get_aabb().size.x * 2.0)
	instances.custom_aabb = AABB(Vector3(bounds.position.x, bounds.position.y, -1),
			Vector3(bounds.size.x, bounds.size.y, 2))


func save_state(resident_keys: Dictionary) -> Dictionary:
	var riders: Array[String] = []
	var past_riders := _departed_riders_today
	for rider in _transported_today:
		if resident_keys.has(rider):
			riders.append(resident_keys[rider])
		else:
			past_riders += 1
	var phases: Array[float] = []
	var delays: Array[float] = []
	for train in _trains:
		phases.append(train.phase)
		delays.append(train.delay)
	return {
		"number": line_number, "fare": fare, "wagons": wagon_count,
		"stops": Array(_stop_indices),
		"train_phases": phases, "train_delays": delays, "next_queue_ticket": _next_queue_ticket,
		"time": _time, "riders": riders, "past_riders": past_riders,
		"yesterday_riders": transported_yesterday, "today_revenue": _ticket_revenue_today,
		"yesterday_revenue": ticket_revenue_yesterday,
	}


func restore_state(state: Dictionary, residents: Dictionary) -> void:
	_restoring_passengers = true
	set_fare(int(state.fare))
	set_wagon_count(int(state.wagons))
	var phases: Array = state.get("train_phases", [0.0])
	_trains[0].phase = fposmod(float(phases[0]), _cycle_duration)
	for index in range(1, phases.size()):
		_add_train(fposmod(float(phases[index]), _cycle_duration))
	var delays: Array = state.get("train_delays", [])
	for index in mini(delays.size(), _trains.size()):
		_trains[index].delay = maxf(0.0, float(delays[index]))
	_next_queue_ticket = maxi(0, int(state.get("next_queue_ticket", 0)))
	_time = fposmod(float(state.time), _cycle_duration)
	_departed_riders_today = int(state.past_riders)
	for key in state.riders:
		var resident: Node = residents.get(key)
		if resident == null:
			_departed_riders_today += 1
		else:
			_transported_today[resident.get_instance_id()] = true
	transported_yesterday = int(state.yesterday_riders)
	_ticket_revenue_today = int(state.today_revenue)
	ticket_revenue_yesterday = int(state.yesterday_revenue)
	# El horario se recalcula en finish_restore(), ya con los pasajeros y destinos restaurados.


func finish_restore() -> void:
	_restoring_passengers = false
	_update_schedule()
