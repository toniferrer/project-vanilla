extends Node2D

signal day_started(day: int)
signal building_demolished(building: Polygon2D)
signal building_entrance_closed(building: Polygon2D, exit_building: Polygon2D)
signal tram_demolished(line: TramLine, replacement_number: int)

const BuildingScene := preload("res://buildings/building_module.tscn")
const Building := preload("res://buildings/building.gd")
const Residential := preload("res://buildings/residential.gd")
const Industry := preload("res://buildings/industrial.gd")
const Commerce := preload("res://buildings/commercial.gd")
const BUILDING_SCRIPTS := [
	Residential,
	Industry,
	Commerce,
]
const Routes := preload("res://inhabitants/resident_routes.gd")
const Trails := preload("res://world/transport/walking_trails.gd")
const TramLine := preload("res://world/transport/tram_line.gd")
const PedestrianStreet := preload("res://world/transport/pedestrian_street.gd")
const CityEconomy := preload("res://world/economy/city_economy.gd")
const Currency := preload("res://world/economy/currency.gd")
const GlassTheme := preload("res://ui/glass_theme.tres")
const CityLaws := preload("res://laws/city_laws.gd")
const PREVIEW_OPACITY := 0.45
const BLOCKED_PREVIEW_COLOR := Color(0.25, 0.25, 0.25, PREVIEW_OPACITY)
const DAY_DURATION := SaveGames.DAY_DURATION
const DAYS_PER_MONTH := 30
const MONTHS_PER_YEAR := 12
const DAYS_PER_YEAR := CityEconomy.DAYS_PER_YEAR
const HOURS_PER_DAY := 24
const MINUTES_PER_DAY := HOURS_PER_DAY * 60
const DETAILED_WALK_MARGIN := 96.0
const MIN_WALK_BATCH_TICKS := 4
const WALK_BATCH_VARIANTS := 3
const NIGHT_LIGHT := Color(0.52, 0.61, 0.82)
const DAWN_LIGHT := Color(0.98, 0.80, 0.65)
const DUSK_LIGHT := Color(1.0, 0.73, 0.53)
const MIN_LINE_LENGTH := 20.0
const BUILD_GRID_SPACING := 24.0
const COURTYARD_TREE_SPACING := 24.0
const COURTYARD_TREE_MARGIN := 8.0
const BUILD_GRID_SNAP_DISTANCE := 6.0
const LINE_NODE_SNAP_RADIUS := 16.0
const BUILD_GRID_COLOR := Color(0.24, 0.31, 0.40, 0.28)

enum LineTool { NONE, TRAM, STREET }

class Arrival:
	var inhabitant: Building.Inhabitant
	var home: Residential
	var slot: int
	var revision := -1
	var path := PackedVector2Array()
	var waypoint := 1

var _build_kind := Building.Kind.RESIDENTIAL
var _placing := false
var _build_turns := 0
var _prefer_module_entrance := false

var _line_tool := LineTool.NONE
var _line_points := PackedVector2Array()
var _line_markers := PackedInt32Array()
var _line_preview_destination := Vector2.ZERO
var _line_preview_revision := -1
var _bulldozer_active := false
var _building_entrances: Dictionary[Building, Building] = {}
var _courtyard_lawn: Array[Rect2] = []
var _selected_building: Building
var _day := 1
var _session_menu_open := false
var _day_elapsed := 0.0
var _game_speed := 1
var _wellbeing := 100
var _negative_balances_yesterday := 0
var _age_counts_pending := false
var _arrivals: Array[Arrival] = []
var _walking_tick := 0
var _walking_step := 0.0
var _detailed_walk_area := Rect2()
var _walking_batches: Dictionary[int, Dictionary] = {}
var _next_tram_number := 1
var _laws := CityLaws.new()
var _economy := CityEconomy.new(_laws)
var _tram_maintenance_today := 0
var _routes := Routes.new(Building.Inhabitant.RADIUS)
var _track_routes := Routes.new(TramLine.CLEARANCE)
var _street_routes := Routes.new(PedestrianStreet.STREET_WIDTH / 2.0, 0.0)

@onready var _buildings: Node2D = $Buildings
@onready var _ui := $GameUI
@onready var _ground: Polygon2D = $Ground
@onready var _courtyards: Node2D = $Courtyards
@onready var _courtyard_trees: Node2D = $Courtyards/CourtyardTrees
@onready var _build_grid: Node2D = $BuildGrid
@onready var _daylight: CanvasModulate = $Daylight
@onready var _trails: Trails = $WalkingTrails
@onready var _tram_lines: Node2D = $TramLines
@onready var _pedestrian_streets: Node2D = $PedestrianStreets
@onready var _line_draft: Line2D = $LineDraft
@onready var _line_preview: Line2D = $LinePreview
@onready var _line_origin: Polygon2D = $LineOrigin
@onready var _line_snap_marker: Node2D = $LineSnapMarker
@onready var _square: PackedVector2Array = $Buildings/InitialResidence.polygon
@onready var _preview: Polygon2D = $Buildings/BuildPreview
var _preview_entrance: Polygon2D
@onready var _external_connection := $ExternalConnection
@onready var _base_time_scale := Engine.time_scale
@onready var _base_physics_ticks := Engine.physics_ticks_per_second
@onready var _base_physics_steps := Engine.max_physics_steps_per_frame


func _ready() -> void:
	var initial_building: Building = $Buildings/InitialResidence
	var ground_corners := _ground.polygon
	var grid_bounds := Rect2(ground_corners[0], ground_corners[2] - ground_corners[0])
	_build_grid.draw.connect(_draw_build_grid.bind(grid_bounds))
	_courtyards.draw.connect(_draw_courtyards.bind(grid_bounds))
	_courtyard_trees.draw.connect(_draw_courtyard_trees)
	_line_snap_marker.draw.connect(_draw_line_snap_marker)
	_routes.bounds = Rect2(_ground.to_global(ground_corners[0]), ground_corners[2] - ground_corners[0]).grow(-Building.Inhabitant.RADIUS)
	_trails.bounds = Rect2(_trails.to_local(_ground.to_global(ground_corners[0])), ground_corners[2] - ground_corners[0])
	_trails.lifetime = DAY_DURATION * Trails.LIFETIME_DAYS
	_track_routes.bounds = Rect2(_ground.to_global(ground_corners[0]), ground_corners[2] - ground_corners[0]).grow(-TramLine.CLEARANCE)
	_street_routes.bounds = Rect2(_ground.to_global(ground_corners[0]), ground_corners[2] - ground_corners[0]).grow(-PedestrianStreet.STREET_WIDTH / 2.0)
	_economy.money_changed.connect(_ui.update_money)
	_economy.daily_income_changed.connect(_update_daily_balances)
	_economy.population_changed.connect(_update_population)
	_economy.average_wealth_changed.connect(_ui.update_average_wealth)
	_economy.available_jobs_changed.connect(_ui.update_unemployment)
	_ui.bind_laws(_laws)
	_ui.bind_economy(_economy)
	_laws.changed.connect(_on_law_changed)
	_ui.session_menu_changed.connect(_set_session_menu_open)
	_ui.game_speed_changed.connect(_set_game_speed)
	_ui.save_requested.connect(_save_game)
	_ui.leave_requested.connect(_leave_game)
	_ui.building_panel_closed.connect(_clear_building_selection)
	_ui.building_residents_requested.connect(_load_building_residents)
	_preview.polygon = _square
	_preview.material = initial_building.material
	_preview_entrance = initial_building.get_node("Entrance").duplicate() as Polygon2D
	_preview_entrance.color = Color(0.12, 0.19, 0.26)
	_preview_entrance.show()
	_preview.add_child(_preview_entrance)
	var city := SaveGames.take_pending_city()
	if city.is_empty():
		_register_building(initial_building)
	else:
		_buildings.remove_child(initial_building)
		initial_building.queue_free()
		_restore_city(city)
	_ui.refresh_economy()
	_update_tram_maintenance()
	_update_date()
	_ui.update_wellbeing(_wellbeing)
	_ui.update_negative_balances_yesterday(_negative_balances_yesterday)
	_update_clock()
	_ui.build_tab_changed.connect(_on_build_tab_changed)
	process_priority = 1


func _exit_tree() -> void:
	if is_node_ready():
		Engine.time_scale = _base_time_scale
		Engine.physics_ticks_per_second = _base_physics_ticks
		Engine.max_physics_steps_per_frame = _base_physics_steps
	_routes.finish_path_tasks()


func _set_game_speed(multiplier: int) -> void:
	_game_speed = multiplier
	Engine.time_scale = _base_time_scale * multiplier
	# Conserva la duración de cada paso de la simulación.
	Engine.physics_ticks_per_second = _base_physics_ticks * multiplier
	Engine.max_physics_steps_per_frame = _base_physics_steps * multiplier
	_ui.set_game_speed(multiplier)


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	_walking_tick += 1
	_walking_step = delta
	_detailed_walk_area = (get_canvas_transform().affine_inverse() * get_viewport_rect()).grow(DETAILED_WALK_MARGIN)
	var previous_hour := floori(_current_hour())
	_day_elapsed += delta
	_trails.advance(delta)
	if _day_elapsed >= DAY_DURATION:
		_flush_walking_batches(_walking_tick)
		_day_elapsed -= DAY_DURATION
		_close_wellbeing()
		var output := _settle_businesses() + _economy.rent_income_today + _economy.ticket_income_today
		_economy.close_day(_tram_maintenance_today)
		for line: TramLine in _tram_lines.get_children():
			line.close_day()
		_close_resident_balances()
		_day += 1
		var starts_year := (_day - 1) % DAYS_PER_YEAR == 0
		_economy.close_monetary_day(output, starts_year)
		if starts_year:
			_update_tram_maintenance()
			_age_inhabitants()
		_update_date()
		_routes.begin_trail_day()
		day_started.emit(_day)
		_close_orphaned_families()
		_sample_average_wealth()
	_update_arrivals(delta)
	if previous_hour != floori(_current_hour()):
		_try_spawn_arrival()
	_update_clock()
	_resume_walking_batch(_walking_tick, _walking_tick, true)


func _defer_walking(resident: Building.Inhabitant, target: Vector2, delta: float, bedtime: float) -> bool:
	var start := resident.global_position
	if _detailed_walk_area.has_point(start):
		return false
	var ticks := MIN_WALK_BATCH_TICKS + resident.get_instance_id() % WALK_BATCH_VARIANTS
	var duration := ticks * delta
	if _day_elapsed + duration >= DAY_DURATION \
			or (_current_hour() < bedtime and _current_hour() + duration * HOURS_PER_DAY / DAY_DURATION >= bedtime):
		return false
	var distance := Routes.WALK_SPEED * duration
	if start.distance_squared_to(target) <= distance * distance:
		return false
	var end := start.move_toward(target, distance)
	if not _routes.is_clear_of_street_cells(start, end):
		return false
	var due := _walking_tick + ticks
	if not _walking_batches.has(due):
		_walking_batches[due] = {}
	_walking_batches[due][resident] = _walking_tick
	return true


func _resume_walking_batch(due: int, end_tick: int, advance_current_tick := false) -> void:
	if not _walking_batches.has(due):
		return
	var batch: Dictionary = _walking_batches[due]
	_walking_batches.erase(due)
	for resident in batch:
		if is_instance_valid(resident):
			resident.resume_walking(end_tick - int(batch[resident]), _walking_step, advance_current_tick)


func _flush_walking_batches(end_tick: int) -> void:
	for due: int in _walking_batches.keys():
		_resume_walking_batch(due, end_tick)


func _update_date() -> void:
	var elapsed_days := _day - 1
	@warning_ignore("integer_division")
	var year := elapsed_days / DAYS_PER_YEAR + 1
	@warning_ignore("integer_division")
	var month := elapsed_days / DAYS_PER_MONTH % MONTHS_PER_YEAR + 1
	_ui.update_day(elapsed_days % DAYS_PER_MONTH + 1, month, year)


func _age_inhabitants() -> void:
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if not resident.is_queued_for_deletion():
			resident.age += 1
			if resident.home_building != null and resident.age == resident.minimum_working_age:
				_economy.add_working_age_resident()
	_queue_population_age_counts()
	_ui.refresh_building_residents()


func _update_population(total: int) -> void:
	_ui.update_population(total)
	_queue_population_age_counts()


func _queue_population_age_counts() -> void:
	if not _age_counts_pending:
		_age_counts_pending = true
		_update_population_age_counts.call_deferred()


func _update_population_age_counts() -> void:
	_age_counts_pending = false
	if not is_inside_tree():
		return
	var counts := PackedInt32Array([0, 0, 0, 0, 0])
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if resident.home_building == null or resident.is_queued_for_deletion():
			continue
		if resident.age < 5:
			counts[0] += 1
		elif resident.age <= 13:
			counts[1] += 1
		elif resident.age < Building.Inhabitant.ADULT_AGE:
			counts[2] += 1
		elif resident.age <= 67:
			counts[3] += 1
		else:
			counts[4] += 1
	_ui.update_population_age_counts(counts)


func _close_resident_balances() -> void:
	_negative_balances_yesterday = 0
	for family: Building.Inhabitant.Family in _family_members():
		if family.balance < 0:
			_negative_balances_yesterday += 1
	_ui.update_negative_balances_yesterday(_negative_balances_yesterday)


func _family_members(home: Building = null) -> Dictionary:
	var families := {}
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if resident.family == null or resident.is_queued_for_deletion():
			continue
		if home == null or resident.home_building == home:
			if not families.has(resident.family):
				families[resident.family] = []
			families[resident.family].append(resident)
	return families


func _has_staying_adult(members: Array) -> bool:
	for resident: Building.Inhabitant in members:
		if resident.age >= Building.Inhabitant.ADULT_AGE and not resident.is_leaving_city():
			return true
	return false


func _close_orphaned_families() -> void:
	var families := _family_members()
	for members: Array in families.values():
		if not _has_staying_adult(members):
			for resident: Building.Inhabitant in members:
				resident.start_family_departure()
	_ui.refresh_building_residents()


func _sample_average_wealth() -> void:
	var total := 0
	for family: Building.Inhabitant.Family in _family_members():
		total += family.balance
	_economy.sample_average_wealth(total)


func _new_family() -> Building.Inhabitant.Family:
	var family := Building.Inhabitant.Family.new()
	family.balance_changed.connect(_ui.refresh_building_residents)
	return family


func _join_family(resident: Building.Inhabitant, families: Dictionary) -> void:
	for family: Building.Inhabitant.Family in families:
		var members: Array = families[family]
		if members.size() < Building.Inhabitant.MAX_FAMILY_SIZE and _has_staying_adult(members):
			resident.family = family
			members.append(resident)
			return
	if resident.age >= Building.Inhabitant.ADULT_AGE:
		resident.family = _new_family()
		families[resident.family] = [resident]
	else:
		resident.start_family_departure()


func _close_wellbeing() -> void:
	var possible := 0
	var covered := 0
	var free_rent := _economy.housing_rent() == 0
	for member in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		var resident := member as Building.Inhabitant
		if resident.is_queued_for_deletion() or not resident.has_completed_full_day():
			continue
		possible += 3
		covered += resident.needs_met(free_rent)
	_wellbeing = floori(100.0 * covered / possible) if possible > 0 else 100
	_ui.update_wellbeing(_wellbeing)


func _try_spawn_arrival() -> void:
	if _wellbeing <= 50:
		return
	var origin: Vector2 = _external_connection.arrival_position()
	for child in _buildings.get_children():
		var home := child as Residential
		if home == null:
			continue
		var slot := home.vacant_slot()
		if slot < 0:
			continue
		var path := _arrival_path(home, origin)
		if not path.is_empty():
			var arrival := _create_arrival(home, slot, origin)
			arrival.path = path
			arrival.revision = _routes.revision
			return


func _create_arrival(home: Residential, slot: int, origin: Vector2) -> Arrival:
	var arrival := Arrival.new()
	arrival.home = home
	arrival.slot = slot
	arrival.inhabitant = Building.Inhabitant.new()
	arrival.inhabitant.color = home.color
	arrival.inhabitant.z_index = _external_connection.z_index + 1
	home.reserve_slot(slot)
	arrival.inhabitant.walked.connect(_trails.record_walk)
	add_child(arrival.inhabitant)
	arrival.inhabitant.global_position = origin
	_arrivals.append(arrival)
	return arrival


func _arrival_path(home: Residential, origin: Vector2) -> PackedVector2Array:
	var entrance := _building_entrances[home as Building]
	return _routes.find_path(origin, Routes.access_point(entrance))


func _update_arrivals(delta: float) -> void:
	for index in range(_arrivals.size() - 1, -1, -1):
		var arrival := _arrivals[index]
		var inhabitant := arrival.inhabitant
		if arrival.revision != _routes.revision:
			arrival.path = _arrival_path(arrival.home, inhabitant.global_position)
			arrival.waypoint = 1
			arrival.revision = _routes.revision
		if arrival.path.is_empty():
			continue
		var remaining := delta
		while arrival.waypoint < arrival.path.size() and remaining > 0.0:
			var start := inhabitant.global_position
			var target := arrival.path[arrival.waypoint]
			var speed := _routes.walking_speed(start)
			var duration := minf(remaining, start.distance_to(target) / speed)
			inhabitant.walk_inbound(start.move_toward(target, speed * duration), duration)
			remaining -= duration
			if not inhabitant.global_position.is_equal_approx(target):
				break
			inhabitant.global_position = target
			arrival.waypoint += 1
		if arrival.waypoint >= arrival.path.size():
			_arrivals.remove_at(index)
			arrival.home.settle_arrival(inhabitant, arrival.slot)


func _update_clock() -> void:
	_ui.update_clock(floori(_day_elapsed * MINUTES_PER_DAY / DAY_DURATION))
	var hour := _current_hour()
	var daylight := smoothstep(5.0, 8.0, hour) * (1.0 - smoothstep(18.0, 21.0, hour))
	var dawn := smoothstep(5.0, 6.5, hour) * (1.0 - smoothstep(6.5, 8.0, hour))
	var dusk := smoothstep(18.0, 19.5, hour) * (1.0 - smoothstep(19.5, 21.0, hour))
	_daylight.color = NIGHT_LIGHT.lerp(Color.WHITE, daylight).lerp(DAWN_LIGHT, dawn * 0.65).lerp(DUSK_LIGHT, dusk * 0.68)
	var building_material := _preview.material as ShaderMaterial
	building_material.set_shader_parameter(&"night_window_light", 1.0 - daylight)


func _settle_businesses() -> int:
	var product_price := _economy.indexed_price(Industry.PRODUCT_PRICE)
	var import_price := _economy.indexed_price(Commerce.IMPORT_PRICE)
	var factories: Array[Industry] = []
	var shops: Array[Commerce] = []
	var total_stock := 0
	var total_orders := 0
	for tile: Building in _building_entrances:
		if _building_entrances[tile] != tile:
			continue
		if tile is Industry:
			factories.append(tile)
			total_stock += tile.inventory
		elif tile is Commerce:
			shops.append(tile)
			total_orders += tile.order_size()

	var local_stock := mini(total_stock, total_orders)
	var deliveries: Array[Dictionary] = []
	var unassigned := local_stock
	if total_orders > 0:
		for shop in shops:
			var share := shop.order_size() * local_stock
			var units := share / total_orders
			deliveries.append({"shop": shop, "units": units, "remainder": share % total_orders})
			unassigned -= units
		deliveries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if a.remainder != b.remainder:
				return a.remainder > b.remainder
			return _business_position_before(a.shop, b.shop)
		)
		for index in deliveries.size():
			var delivery := deliveries[index]
			var units: int = delivery.units + int(index < unassigned)
			delivery.shop.settle_day(units, product_price, import_price)
	else:
		for shop in shops:
			shop.settle_day(0, product_price, import_price)

	factories.sort_custom(_business_position_before)
	var remaining_local := local_stock
	var total_rent := 0
	var output := 0
	var commerce_rate := _business_rent_rate(CityLaws.COMMERCIAL_RENT)
	for shop in shops:
		output += int(shop.yesterday.revenue) - int(shop.yesterday.cost)
		var rent := shop.daily_rent(commerce_rate)
		shop.balance -= rent
		total_rent += rent
	var industry_rate := _business_rent_rate(CityLaws.INDUSTRIAL_RENT)
	for factory in factories:
		output += int(factory.today.produced) * product_price
		var supplied := mini(factory.inventory, remaining_local)
		remaining_local -= supplied
		var rent := factory.daily_rent(industry_rate)
		factory.settle_day(rent, supplied, product_price)
		total_rent += rent
	if total_rent > 0:
		_economy.collect_rent(total_rent)
	return output


func _business_rent_rate(id: String) -> int:
	var amount: Variant = _laws.active_value(id)
	return 0 if amount == null else int(amount)


func _business_position_before(a: Building, b: Building) -> bool:
	return a.position.y < b.position.y or (a.position.y == b.position.y and a.position.x < b.position.x)


func _current_hour() -> float:
	return _day_elapsed * HOURS_PER_DAY / DAY_DURATION


func _process(_delta: float) -> void:
	if not get_tree().paused:
		_routes.process_route_requests()
	if _selected_building != null:
		_refresh_building_details()
	if _placing:
		_update_build_preview(get_viewport().get_mouse_position())
	elif _line_tool != LineTool.NONE:
		_update_line_preview(get_viewport().get_mouse_position())


func _draw_courtyards(bounds: Rect2) -> void:
	_courtyard_lawn.clear()
	_courtyard_trees.queue_redraw()
	var footprints: Array[Rect2] = []
	# El margen representa el exterior incluso junto al borde del mapa.
	bounds = bounds.grow(1.0)
	var levels: Array[float] = [bounds.position.y, bounds.end.y]
	for tile in _buildings.get_children():
		if tile is Building and not tile.is_queued_for_deletion():
			var footprint := Rect2(tile.position + _square[0], _square[2] - _square[0])
			footprints.append(footprint)
			levels.append(footprint.position.y)
			levels.append(footprint.end.y)
	if footprints.size() < 4:
		return
	levels.sort()
	footprints.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.x < b.position.x)

	var strips: Array[Rect2] = []
	var neighbors: Array[Array] = []
	var exterior: Array[int] = []
	var visited := PackedByteArray()
	var previous_start := 0
	for row in range(levels.size() - 1):
		var top := levels[row]
		var bottom := levels[row + 1]
		if bottom == top:
			continue
		var row_start := strips.size()
		var left := bounds.position.x
		for footprint in footprints:
			if footprint.position.y >= bottom or footprint.end.y <= top:
				continue
			if footprint.position.x > left:
				strips.append(Rect2(left, top, footprint.position.x - left, bottom - top))
			left = maxf(left, footprint.end.x)
		if left < bounds.end.x:
			strips.append(Rect2(left, top, bounds.end.x - left, bottom - top))
		for index in range(row_start, strips.size()):
			neighbors.append([])
			var strip := strips[index]
			var touches_outside := strip.position.x == bounds.position.x or strip.end.x == bounds.end.x \
				or top == bounds.position.y or bottom == bounds.end.y
			visited.append(int(touches_outside))
			if touches_outside:
				exterior.append(index)
		# Solo hay paso entre franjas si comparten un tramo de ancho positivo.
		var above := previous_start
		var below := row_start
		while above < row_start and below < strips.size():
			var upper := strips[above]
			var lower := strips[below]
			if upper.position.x < lower.end.x and lower.position.x < upper.end.x:
				neighbors[above].append(below)
				neighbors[below].append(above)
			if upper.end.x <= lower.end.x:
				above += 1
			else:
				below += 1
		previous_start = row_start

	var cursor := 0
	while cursor < exterior.size():
		for neighbor: int in neighbors[exterior[cursor]]:
			if visited[neighbor] == 0:
				visited[neighbor] = 1
				exterior.append(neighbor)
		cursor += 1
	for index in strips.size():
		if visited[index] == 0:
			var strip := strips[index]
			_courtyard_lawn.append(strip)
			_courtyards.draw_rect(strip, Color.WHITE)


func _draw_courtyard_trees() -> void:
	var spacing := COURTYARD_TREE_SPACING
	var margin := Vector2.ONE * COURTYARD_TREE_MARGIN
	for strip in _courtyard_lawn:
		var y := ceilf(strip.position.y / spacing) * spacing
		while y < strip.end.y:
			var x := ceilf(strip.position.x / spacing) * spacing
			while x < strip.end.x:
				var center := Vector2(x, y)
				var canopy_bounds := Rect2(center - margin, margin * 2.0)
				if _courtyard_contains(canopy_bounds):
					_draw_courtyard_planting(center, posmod(hash(center), 3))
				x += spacing
			y += spacing


func _draw_courtyard_planting(center: Vector2, variant: int) -> void:
	if variant == 2:
		var bed := Rect2(center - Vector2(7, 5), Vector2(14, 10))
		_courtyard_trees.draw_rect(Rect2(bed.position + Vector2(1, 2), bed.size), Color("#293f2859"))
		_courtyard_trees.draw_rect(bed, Color("#9e9673"))
		_courtyard_trees.draw_rect(bed.grow(-1.0), Color("#4c5838"))
		for offset in [-4.0, 0.0, 4.0]:
			var flower := center + Vector2(offset, 0)
			_courtyard_trees.draw_circle(flower, 1.7, Color("#d6a175"), true, -1.0, true)
		return

	var foliage := Color("#30552d") if variant == 0 else Color("#526931")
	var highlights := Color("#568440") if variant == 0 else Color("#919847")
	_courtyard_trees.draw_circle(center + Vector2(2, 2), 6.0, Color("#24382259"), true, -1.0, true)
	_courtyard_trees.draw_circle(center, 6.0, foliage, true, -1.0, true)
	_courtyard_trees.draw_circle(center + Vector2(-2, -2), 4.0, foliage.lerp(highlights, 0.7), true, -1.0, true)
	_courtyard_trees.draw_circle(center + Vector2(2, -1), 3.0, highlights, true, -1.0, true)


func _courtyard_contains(area: Rect2) -> bool:
	var covered := 0.0
	for strip in _courtyard_lawn:
		if strip.position.y >= area.end.y:
			break
		covered += strip.intersection(area).get_area()
	return is_equal_approx(covered, area.get_area())


func _draw_build_grid(bounds: Rect2) -> void:
	var lines := PackedVector2Array()
	var x := ceilf(bounds.position.x / BUILD_GRID_SPACING) * BUILD_GRID_SPACING
	while x < bounds.end.x:
		lines.append(Vector2(x, bounds.position.y))
		lines.append(Vector2(x, bounds.end.y))
		x += BUILD_GRID_SPACING
	var y := ceilf(bounds.position.y / BUILD_GRID_SPACING) * BUILD_GRID_SPACING
	while y < bounds.end.y:
		lines.append(Vector2(bounds.position.x, y))
		lines.append(Vector2(bounds.end.x, y))
		y += BUILD_GRID_SPACING
	_build_grid.draw_multiline(lines, BUILD_GRID_COLOR)


func _update_construction_mode() -> void:
	var active := _placing or _line_tool != LineTool.NONE or _bulldozer_active
	if active:
		_ui.close_building_panel()
	_build_grid.visible = active
	_ui.set_build_capacity_hint(_placing, _build_kind)
	get_tree().paused = active or _session_menu_open


func _select_build_kind(kind: Building.Kind) -> void:
	if not _economy.can_afford(_economy.indexed_price(Building.CONSTRUCTION_COST)):
		return
	_build_kind = kind
	_build_turns = 0
	_prefer_module_entrance = false
	_placing = true
	_set_line_tool(LineTool.NONE)
	_set_bulldozer_mode(false)
	_update_build_preview(get_viewport().get_mouse_position())


func _update_build_preview(pointer: Vector2) -> void:
	_preview.visible = get_viewport_rect().has_point(pointer) and not _ui.covers_pointer(pointer)
	if not _preview.visible:
		return

	_preview.position = _construction_position(pointer)
	_preview_entrance.rotation = _build_turns * PI / 2.0
	if _can_place(_preview.position):
		_preview.color = Color(Building.COLORS[_build_kind], PREVIEW_OPACITY)
	else:
		_preview.color = BLOCKED_PREVIEW_COLOR


func _map_position(viewport_position: Vector2) -> Vector2:
	return _buildings.get_global_transform_with_canvas().affine_inverse() * viewport_position


func _construction_position(pointer: Vector2) -> Vector2:
	var position_on_map := _map_position(pointer)
	var grid_position := position_on_map.snapped(Vector2.ONE * BUILD_GRID_SPACING)
	if absf(position_on_map.x - grid_position.x) <= BUILD_GRID_SNAP_DISTANCE:
		position_on_map.x = grid_position.x
	if absf(position_on_map.y - grid_position.y) <= BUILD_GRID_SNAP_DISTANCE:
		position_on_map.y = grid_position.y
	return position_on_map


func _set_line_tool(tool: LineTool) -> void:
	_line_tool = tool
	_line_origin.hide()
	_line_snap_marker.hide()
	_line_snap_marker.queue_redraw()
	for marker in _line_origin.get_children():
		_line_origin.remove_child(marker)
		marker.queue_free()
	_line_draft.clear_points()
	_line_points = PackedVector2Array()
	_line_markers = PackedInt32Array()
	_line_preview.hide()
	_line_preview_revision = -1
	_ui.set_tram_active(tool == LineTool.TRAM)
	_ui.set_street_active(tool == LineTool.STREET)
	if tool != LineTool.NONE:
		var color := PedestrianStreet.STREET_COLOR if tool == LineTool.STREET else TramLine.TRACK_COLOR
		var width := PedestrianStreet.STREET_WIDTH if tool == LineTool.STREET else TramLine.TRACK_WIDTH
		_line_origin.color = color
		_line_preview.width = width
		_line_preview.default_color = Color(color, 0.65)
		_line_draft.width = width
		_line_draft.default_color = Color(color, 0.85)
		_set_bulldozer_mode(false)
		_finish_placement()
	_update_construction_mode()


func _on_tram_tool_toggled(enabled: bool) -> void:
	_toggle_line_tool(LineTool.TRAM, enabled)


func _on_street_tool_toggled(enabled: bool) -> void:
	_toggle_line_tool(LineTool.STREET, enabled)


func _toggle_line_tool(tool: LineTool, enabled: bool) -> void:
	if enabled:
		_set_line_tool(tool)
	elif _line_markers.size() >= 2:
		_finish_line()
	else:
		_set_line_tool(LineTool.NONE)


func _on_build_tab_changed(tab: int) -> void:
	if tab == 0:
		_set_line_tool(LineTool.NONE)
	else:
		_finish_placement()


func _set_bulldozer_mode(enabled: bool) -> void:
	_bulldozer_active = enabled
	_ui.set_bulldozer_active(enabled)
	if enabled:
		_set_line_tool(LineTool.NONE)
		_finish_placement()
	_update_construction_mode()


func _select_line_point(point: Vector2) -> void:
	if not _active_line_routes().is_walkable(point):
		if _line_markers.size() < 2:
			_set_line_prompt("Elige un punto libre")
		return
	if _line_points.is_empty():
		_line_points.append(point)
		_line_markers.append(0)
		_line_draft.add_point(_line_draft.to_local(point))
		_line_origin.global_position = point
		_line_origin.show()
		_set_line_prompt("Añade una parada", "Añade un punto")
		return
	var points := _line_path_to(point)
	if points.is_empty():
		if _line_markers.size() < 2:
			_set_line_prompt("Elige otra parada", "Elige otro punto")
		return
	for next_point in points.slice(1):
		_line_points.append(next_point)
		_line_draft.add_point(_line_draft.to_local(next_point))
	_line_markers.append(_line_points.size() - 1)
	var marker := Polygon2D.new()
	marker.polygon = _line_origin.polygon
	marker.color = _line_origin.color
	_line_origin.add_child(marker)
	marker.global_position = point
	_line_preview.hide()
	_line_preview_revision = -1
	_set_line_prompt("Finalizar línea", "Finalizar calle")


func _set_line_prompt(tram_prompt: String, street_prompt := "") -> void:
	if _line_tool == LineTool.STREET:
		_ui.set_street_prompt(tram_prompt if street_prompt.is_empty() else street_prompt)
	else:
		_ui.set_tram_prompt(tram_prompt)


func _finish_line() -> void:
	_flush_walking_batches(_walking_tick + 1)
	var container := _pedestrian_streets if _line_tool == LineTool.STREET else _tram_lines
	var connected: Array[Node] = []
	var points := _line_points.duplicate()
	var stop_positions: Dictionary[Vector2, bool] = {}
	for index in _line_markers:
		stop_positions[points[index]] = true

	# A connection can bring in further lines through nodes in the absorbed route.
	var remaining := container.get_children()
	while not remaining.is_empty():
		var merged := false
		for line in remaining:
			var joined := _join_line_points(points, line.segments())
			if joined.is_empty():
				continue
			points = joined
			connected.append(line)
			remaining.erase(line)
			merged = true
			break
		if not merged:
			break

	if _line_tool == LineTool.STREET:
		for street: PedestrianStreet in connected:
			_routes.remove_street(street)
			container.remove_child(street)
			street.queue_free()
		_add_street(points)
		_set_line_tool(LineTool.NONE)
		return
	if connected.is_empty():
		_add_tram(_next_tram_number, points, _line_markers)
		_next_tram_number += 1
		_update_tram_maintenance()
		_set_line_tool(LineTool.NONE)
		return

	var primary: TramLine
	for line: TramLine in connected:
		if primary == null or line.line_number < primary.line_number:
			primary = line
		for stop in line.stop_count():
			stop_positions[line.stop_position(stop)] = true

	var stops := PackedInt32Array([0])
	stop_positions.erase(points[0])
	stop_positions.erase(points[-1])
	for index in range(1, points.size() - 1):
		if stop_positions.erase(points[index]):
			stops.append(index)
	stops.append(points.size() - 1)
	var number := primary.line_number
	var tram := _add_tram(number, points, stops)
	tram.set_fare(primary.fare)
	tram.set_wagon_count(primary.wagon_count)
	var trains := 0
	for line: TramLine in connected:
		trains += line.train_count()
		tram.absorb_service_totals(line)
		_remove_tram(line, number)
	tram.set_train_count(trains)
	_update_tram_maintenance()
	_set_line_tool(LineTool.NONE)


func _join_line_points(points: PackedVector2Array, other: PackedVector2Array) -> PackedVector2Array:
	var indices: Dictionary[Vector2, int] = {}
	for index in points.size():
		indices[points[index]] = index
	var junction := -1
	var other_junction := -1
	var best_score := -1
	for index in other.size():
		var match_index := indices.get(other[index], -1) as int
		if match_index == -1:
			continue
		var score := int(match_index == 0 or match_index == points.size() - 1)
		score += int(index == 0 or index == other.size() - 1)
		if score > best_score:
			best_score = score
			junction = match_index
			other_junction = index
	if junction == -1:
		return PackedVector2Array()

	points = points.duplicate()
	other = other.duplicate()
	if junction == 0:
		points.reverse()
		junction = points.size() - 1
	if other_junction == other.size() - 1:
		other.reverse()
		other_junction = 0

	var joined := points.slice(0, junction + 1)
	# A branch needs a return along its track when the route continues past the junction.
	var branch := other.slice(0, other_junction)
	branch.reverse()
	joined.append_array(branch)
	if other_junction > 0:
		joined.append_array(other.slice(1, other_junction + 1))
	joined.append_array(other.slice(other_junction + 1))
	if junction < points.size() - 1:
		var return_path := other.slice(other_junction, other.size() - 1)
		return_path.reverse()
		joined.append_array(return_path)
		joined.append_array(points.slice(junction + 1))
	return joined


func _add_street(points: PackedVector2Array) -> void:
	var street := PedestrianStreet.new()
	_pedestrian_streets.add_child(street)
	street.configure(points)
	_routes.add_street(street)


func _add_tram(number: int, points: PackedVector2Array, stops: PackedInt32Array) -> TramLine:
	var tram := TramLine.new()
	tram.line_number = number
	tram.ticket_sold.connect(_economy.collect_ticket)
	tram.capacity_changed.connect(_update_tram_maintenance)
	_tram_lines.add_child(tram)
	tram.configure(points, stops)
	_routes.add_tram_line(tram)
	return tram


func _update_tram_maintenance() -> void:
	_tram_maintenance_today = 0
	for line: TramLine in _tram_lines.get_children():
		_tram_maintenance_today += line.maintenance_cost(
			_economy.indexed_price(TramLine.STOP_MAINTENANCE), _economy.indexed_price(TramLine.WAGON_MAINTENANCE)
		)
	_update_daily_balances()


func _update_daily_balances() -> void:
	_ui.update_daily_balances(
		_economy.ticket_income_today - _tram_maintenance_today,
		_economy.rent_income_today,
		_economy.transport_balance_yesterday,
		_economy.rent_income_yesterday,
	)


func _tram_line_at(pointer: Vector2) -> TramLine:
	var canvas_transform := get_canvas_transform()
	var zoom := canvas_transform.x.length()
	var hit_radius := maxf(8.0 / zoom, TramLine.STOP_RADIUS)
	var point := canvas_transform.affine_inverse() * pointer
	var closest_distance := INF
	var closest_lines: Array[TramLine] = []
	for line: TramLine in _tram_lines.get_children():
		var line_distance := line.platform_distance_squared(point, 3.0 / zoom)
		for stop in line.stop_count():
			var stop_distance := point.distance_squared_to(line.stop_position(stop))
			if stop_distance <= hit_radius * hit_radius:
				line_distance = minf(line_distance, stop_distance)
		if is_inf(line_distance) or line_distance > closest_distance:
			continue
		if line_distance < closest_distance:
			closest_lines.clear()
			closest_distance = line_distance
		closest_lines.append(line)
	if closest_lines.is_empty():
		return null
	var selected := closest_lines.find(_ui.selected_tram())
	return closest_lines[(selected + 1) % closest_lines.size()]


func _active_line_routes() -> Routes:
	return _street_routes if _line_tool == LineTool.STREET else _track_routes


func _line_position(pointer: Vector2) -> Vector2:
	var snapped_node := _nearest_line_node(pointer)
	if snapped_node.is_finite():
		return snapped_node
	return _line_grid_position(pointer)


func _nearest_line_node(pointer: Vector2) -> Vector2:
	var container := _pedestrian_streets if _line_tool == LineTool.STREET else _tram_lines
	var routes := _active_line_routes()
	var canvas_transform := get_canvas_transform()
	var closest := Vector2.INF
	var closest_distance := LINE_NODE_SNAP_RADIUS * LINE_NODE_SNAP_RADIUS
	for line in container.get_children():
		var points: PackedVector2Array = line.segments()
		for point in points:
			var distance := pointer.distance_squared_to(canvas_transform * point)
			if distance < closest_distance and routes.is_walkable(point):
				closest = point
				closest_distance = distance
	return closest


func _line_grid_position(pointer: Vector2) -> Vector2:
	var grid_position := _buildings.to_global(_construction_position(pointer))
	if _line_tool == LineTool.STREET:
		var world_pointer := _buildings.to_global(_map_position(pointer))
		return _street_routes.snap_to_obstacle_edge(world_pointer, grid_position, BUILD_GRID_SNAP_DISTANCE)
	return grid_position


func _line_path_to(destination: Vector2) -> PackedVector2Array:
	var origin := _line_points[-1]
	if origin.distance_to(destination) < MIN_LINE_LENGTH:
		return PackedVector2Array()
	return _active_line_routes().find_path(origin, destination)


func _update_line_preview(pointer: Vector2) -> void:
	if not get_viewport_rect().has_point(pointer) or _ui.covers_pointer(pointer):
		_line_preview.hide()
		_line_snap_marker.hide()
		return
	var snapped_node := _nearest_line_node(pointer)
	_line_snap_marker.visible = snapped_node.is_finite()
	if _line_snap_marker.visible:
		_line_snap_marker.global_position = snapped_node
		_line_snap_marker.scale = Vector2.ONE / get_canvas_transform().get_scale()
	if _line_points.is_empty():
		return
	var destination := snapped_node if snapped_node.is_finite() else _line_grid_position(pointer)
	var revision := _active_line_routes().revision
	if destination != _line_preview_destination or _line_preview_revision != revision:
		var local_points := PackedVector2Array()
		for point in _line_path_to(destination):
			local_points.append(_line_preview.to_local(point))
		_line_preview.points = local_points
		_line_preview_destination = destination
		_line_preview_revision = revision
	_line_preview.visible = _line_preview.get_point_count() > 1


func _draw_line_snap_marker() -> void:
	_line_snap_marker.draw_arc(Vector2.ZERO, 10.0, 0.0, TAU, 32, Color("#1e293b"), 4.0, true)
	var color := Color("#e2e8f0") if _line_tool == LineTool.STREET else TramLine.TRACK_COLOR
	_line_snap_marker.draw_arc(Vector2.ZERO, 10.0, 0.0, TAU, 32, color, 2.0, true)


func _unhandled_input(event: InputEvent) -> void:
	if _session_menu_open:
		return
	if _placing and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		_build_turns = (_build_turns + 1) % 4
		_prefer_module_entrance = true
		_update_build_preview(get_viewport().get_mouse_position())
		get_viewport().set_input_as_handled()
	elif _line_tool != LineTool.NONE and _line_markers.size() >= 2 and event.is_action_pressed("ui_accept"):
		_finish_line()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _ui.covers_pointer(event.position):
			return
		if _line_tool != LineTool.NONE:
			_select_line_point(_line_position(event.position))
		elif _bulldozer_active:
			_demolish_at(_buildings.to_global(_map_position(event.position)))
		elif _placing:
			_place_building(_construction_position(event.position))
		else:
			var building := _building_at(_buildings.to_global(_map_position(event.position)))
			if building != null:
				_selected_building = building
				_ui.open_building_panel()
				_refresh_building_details()
			else:
				var line := _tram_line_at(event.position)
				if line == null:
					return
				_ui.open_tram_panel(line)
		get_viewport().set_input_as_handled()


func _building_at(point: Vector2) -> Building:
	for candidate in _buildings.get_children():
		if candidate is Building and Geometry2D.is_point_in_polygon(candidate.to_local(point), candidate.polygon):
			return candidate
	return null


func _clear_building_selection() -> void:
	_selected_building = null


func _refresh_building_details() -> void:
	var entrance: Building = _building_entrances.get(_selected_building)
	if entrance == null:
		_ui.close_building_panel()
		return
	var rent_rate := 0
	if entrance is Industry:
		rent_rate = _business_rent_rate(CityLaws.INDUSTRIAL_RENT)
	elif entrance is Commerce:
		rent_rate = _business_rent_rate(CityLaws.COMMERCIAL_RENT)
	_ui.update_building_details(entrance, rent_rate, _shift_wage())


func _load_building_residents() -> void:
	var entrance: Building = _building_entrances.get(_selected_building)
	if not entrance is Residential:
		return
	var residents: Array[Building.Inhabitant] = []
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if resident.home_building == entrance and not resident.is_queued_for_deletion():
			residents.append(resident)
	_ui.update_building_residents(residents)


func _demolish_at(point: Vector2) -> void:
	_flush_walking_batches(_walking_tick + 1)
	var candidate := _building_at(point)
	if candidate != null:
		if _building_entrances.has(candidate):
			var entrance: Building = _building_entrances[candidate]
			if entrance is Industry:
				_economy.demolished_output_today += int(entrance.today.produced) * _economy.indexed_price(Industry.PRODUCT_PRICE)
			elif entrance is Commerce:
				_economy.demolished_output_today += int(entrance.today.revenue) - int(entrance.today.cost)
			for tile: Building in _building_entrances.keys():
				if _building_entrances[tile] == entrance:
					_building_entrances.erase(tile)
					_remove_building(tile)
		else:
			_remove_building(candidate)
		_courtyards.queue_redraw()
		return

	var closest: Node2D
	var distance_limit := maxf(6.0, 8.0 / $Camera2D.zoom.x)
	for line: TramLine in _tram_lines.get_children():
		var distance := line.distance_to_track(point)
		if distance < distance_limit:
			distance_limit = distance
			closest = line
	var street := _routes.street_near(point, distance_limit)
	if street != null:
		_routes.remove_street(street)
		street.get_parent().remove_child(street)
		street.queue_free()
	elif closest != null:
		_remove_tram(closest)
		_update_tram_maintenance()


func _remove_tram(line: TramLine, replacement_number := 0) -> void:
	_ui.close_tram_panel(line)
	_routes.remove_tram_line(line)
	tram_demolished.emit(line, replacement_number)
	_tram_lines.remove_child(line)
	line.queue_free()


func _remove_building(building: Building) -> void:
	for index in range(_arrivals.size() - 1, -1, -1):
		if _arrivals[index].home == building:
			_arrivals[index].inhabitant.queue_free()
			_arrivals.remove_at(index)
	if building == _selected_building:
		_ui.close_building_panel()
	var jobs := building.module_job_capacity()
	if jobs > 0:
		_economy.change_jobs(-jobs)
	_routes.remove_building(building)
	_track_routes.remove_building(building)
	_street_routes.remove_building(building)
	building_demolished.emit(building)
	_buildings.remove_child(building)
	building.queue_free()


func _adjacent_building_entrances(footprint: Rect2, kind: Building.Kind) -> Array[Building]:
	var entrances: Array[Building] = []
	for tile: Building in _building_entrances:
		if tile.kind() != kind:
			continue
		var occupied := Rect2(tile.position + _square[0], footprint.size)
		if Building.shares_edge(footprint, occupied):
			var entrance: Building = _building_entrances[tile]
			if not entrances.has(entrance):
				entrances.append(entrance)
	return entrances


func _update_building_outline(entrance: Building) -> void:
	var footprints: Dictionary[Building, Rect2] = {}
	for tile: Building in _building_entrances:
		if _building_entrances[tile] == entrance:
			footprints[tile] = Rect2(tile.position + _square[0], _square[2] - _square[0])
	for tile: Building in footprints:
		var square_corners := Vector4.ZERO
		var join_start := Vector4(24.0, 24.0, 24.0, 24.0)
		var join_end := join_start
		var second_join_start := join_start
		var second_join_end := join_start
		var footprint := footprints[tile]
		for neighbor: Building in footprints:
			var occupied := footprints[neighbor]
			if neighbor == tile or not Building.shares_edge(footprint, occupied):
				continue
			var side: int
			var axis: int
			if is_equal_approx(occupied.end.y, footprint.position.y):
				side = 0
				axis = 0
			elif is_equal_approx(occupied.position.x, footprint.end.x):
				side = 1
				axis = 1
			elif is_equal_approx(occupied.position.y, footprint.end.y):
				side = 2
				axis = 0
			else:
				side = 3
				axis = 1
			var start := maxf(occupied.position[axis], footprint.position[axis]) - tile.position[axis]
			var end := minf(occupied.end[axis], footprint.end[axis]) - tile.position[axis]
			if join_start[side] == join_end[side]:
				join_start[side] = start
				join_end[side] = end
			else:
				second_join_start[side] = start
				second_join_end[side] = end
			for index in _square.size():
				var corner := tile.position + _square[index]
				if corner.is_equal_approx(corner.clamp(occupied.position, occupied.end)):
					square_corners[index] = 1.0
		tile.set_instance_shader_parameter(&"square_corners", square_corners)
		tile.set_instance_shader_parameter(&"join_start", join_start)
		tile.set_instance_shader_parameter(&"join_end", join_end)
		tile.set_instance_shader_parameter(&"second_join_start", second_join_start)
		tile.set_instance_shader_parameter(&"second_join_end", second_join_end)
		tile.set_instance_shader_parameter(&"roof_kind", int(tile.kind()))
		tile.set_instance_shader_parameter(&"roof_offset", tile.position - entrance.position)
		tile.set_instance_shader_parameter(&"roof_variant", float(posmod(hash(entrance.position), 101)) / 100.0)


func _entrance_to_keep(entrances: Array[Building], location: Vector2) -> Building:
	if _prefer_module_entrance:
		return null
	var easternmost: Building
	for entrance: Building in entrances:
		if entrance.position.x >= location.x and (easternmost == null or entrance.position.x > easternmost.position.x):
			easternmost = entrance
	return easternmost


func _can_place(location: Vector2) -> bool:
	var footprint := Rect2(location + _square[0], _square[2] - _square[0])
	var clearance := _routes.clearance_rect(footprint)
	var joining := _adjacent_building_entrances(footprint, _build_kind)
	var retained_entrance := _entrance_to_keep(joining, location)
	var access := Routes.access_area(location, _build_turns)
	if retained_entrance != null:
		access = Routes.access_area(retained_entrance.position, retained_entrance.entrance_turns)
	var world_access := Rect2(_buildings.to_global(access.position), access.size)
	if not _routes.bounds.encloses(world_access):
		return false
	for corner in _square:
		if not Geometry2D.is_point_in_polygon(location + corner, _ground.polygon):
			return false
	var track_clearance := _track_routes.clearance_rect(Rect2(_buildings.to_global(footprint.position), footprint.size))
	for tram: TramLine in _tram_lines.get_children():
		var points := tram.segments()
		for index in range(1, points.size()):
			if Routes.segment_intersects_area(points[index - 1], points[index], track_clearance):
				return false
	var street_clearance := _street_routes.clearance_rect(Rect2(_buildings.to_global(footprint.position), footprint.size))
	if _routes.street_intersects(street_clearance):
		return false
	for building: Node2D in _buildings.get_children():
		if building == _preview:
			continue
		var occupied := Rect2(building.position + _square[0], footprint.size)
		if footprint.intersects(occupied):
			return false
		var occupied_clearance := _routes.clearance_rect(occupied)
		var entrance_owner: Building = _building_entrances.get(building, building)
		var entrance_stays_open := entrance_owner == building and not joining.has(entrance_owner)
		if entrance_stays_open and clearance.intersects(Routes.access_area(building.position, entrance_owner.entrance_turns)):
			return false
		if building != retained_entrance and occupied_clearance.intersects(access):
			return false
		for child in building.get_children():
			if child is Building.Inhabitant:
				var resident_position := _buildings.to_local(child.global_position)
				if clearance.has_point(resident_position):
					var entrance_will_move := joining.any(
						func(entrance: Building) -> bool:
							return entrance != retained_entrance and child.is_using_entrance(entrance)
					)
					if not entrance_will_move:
						return false
	return true


func _place_building(location: Vector2) -> void:
	_flush_walking_batches(_walking_tick + 1)
	var cost := _economy.indexed_price(Building.CONSTRUCTION_COST)
	if not _placing or not _economy.can_afford(cost) or not _can_place(location):
		return

	var building := _instantiate_building(_build_kind, location, _build_turns)
	_register_building(building)
	_finish_placement()
	_economy.change_money(-cost)
	_show_construction_cost(cost, building.to_global(Vector2(0, _square[0].y)))


func _show_construction_cost(cost: int, anchor: Vector2) -> void:
	var label := Label.new()
	label.theme = GlassTheme
	label.text = Currency.format_amount(-cost, true)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.z_index = 3
	label.add_theme_font_size_override("font_size", 24)
	label.add_theme_color_override("font_color", GlassTheme.get_color(&"negative_balance", &"BalanceText"))
	label.add_theme_color_override("font_outline_color", Color(0.07, 0.11, 0.17))
	label.add_theme_constant_override("outline_size", 6)
	var material := CanvasItemMaterial.new()
	material.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	label.material = material
	add_child(label)
	label.scale = Vector2.ONE / $Camera2D.zoom
	label.global_position = anchor - (label.size * Vector2(0.5, 1.0) + Vector2(0, 6)) * label.scale
	get_tree().create_timer(2.0, true, false, true).timeout.connect(label.queue_free)


func _instantiate_building(kind: Building.Kind, location: Vector2, entrance_turns: int) -> Building:
	var tile := BuildingScene.instantiate() as Building
	tile.set_script(BUILDING_SCRIPTS[kind])
	tile.position = location
	tile.set_entrance_turns(entrance_turns)
	tile.color = Building.COLORS[kind]
	_buildings.add_child(tile)
	return tile


func _register_building(building: Building) -> void:
	var footprint := Rect2(building.to_global(_square[0]), _square[2] - _square[0])
	_register_connected_building(building, footprint)
	_register_building_module(building, footprint)
	_courtyards.queue_redraw()


func _register_building_module(building: Building, footprint: Rect2) -> void:
	var jobs := building.module_job_capacity()
	if jobs > 0:
		_economy.change_jobs(jobs)
	_track_routes.add_building(building, footprint)
	_street_routes.add_building(building, footprint)
	building.routes = _routes
	building.inhabitant_spawned.connect(_on_inhabitant_spawned)


func _register_connected_building(building: Building, footprint: Rect2) -> void:
	var local_footprint := Rect2(building.position + _square[0], footprint.size)
	var joining := _adjacent_building_entrances(local_footprint, building.kind())
	var entrance := _entrance_to_keep(joining, building.position)
	if entrance == null:
		entrance = building
		if building.kind() != Building.Kind.RESIDENTIAL:
			building.restore_opening_minute({})
	_routes.add_building(building, footprint, entrance == building)
	for tile: Building in _building_entrances:
		if joining.has(_building_entrances[tile]):
			_building_entrances[tile] = entrance
			tile.set_entrance(entrance)
	_building_entrances[building] = entrance
	building.set_entrance(entrance)
	_update_building_outline(entrance)
	_update_building_capacity(entrance)
	for old_entrance: Building in joining:
		if old_entrance != entrance:
			if entrance is Industry or entrance is Commerce:
				entrance.absorb_business(old_entrance)
			_routes.close_building_entrance(old_entrance)
			building_entrance_closed.emit(old_entrance, entrance)
			old_entrance.set_group_capacity(0, 0, 0)


func _update_building_capacity(entrance: Building) -> void:
	var capacity := 0
	var residents := 0
	var jobs := 0
	for tile: Building in _building_entrances:
		if _building_entrances[tile] == entrance:
			capacity += tile.module_capacity()
			residents += tile.resident_count()
			jobs += tile.module_job_capacity()
	entrance.set_group_capacity(capacity, residents, jobs)


func _update_home_capacity(inhabitant: Building.Inhabitant) -> void:
	var entrance := inhabitant.home_building as Building
	if _building_entrances.has(entrance):
		_update_building_capacity(entrance)


func _finish_placement() -> void:
	_placing = false
	_preview.hide()
	_update_construction_mode()


func _on_inhabitant_spawned(inhabitant: Building.Inhabitant) -> void:
	inhabitant.minimum_working_age = _laws.working_age()
	inhabitant.begin_day(_day)
	_register_resident(inhabitant)
	_join_family(inhabitant, _family_members(inhabitant.home_building as Building))
	_ui.refresh_building_residents()


func _register_resident(inhabitant: Building.Inhabitant) -> void:
	inhabitant.current_hour = _current_hour
	inhabitant.indexed_price = _economy.indexed_price
	inhabitant.defer_walking = _defer_walking
	inhabitant.city_exit = _external_connection.arrival_position()
	if not inhabitant.walked.is_connected(_trails.record_walk):
		inhabitant.walked.connect(_trails.record_walk)
	inhabitant.shift_completed.connect(_on_shift_completed.bind(inhabitant))
	inhabitant.departed.connect(_on_inhabitant_departed.bind(inhabitant))
	day_started.connect(inhabitant.begin_day)
	building_demolished.connect(inhabitant.on_building_demolished)
	building_entrance_closed.connect(inhabitant.on_building_entrance_closed)
	tram_demolished.connect(inhabitant.on_tram_demolished)
	_update_home_capacity(inhabitant)
	_economy.add_resident(inhabitant)


func _on_law_changed(id: String) -> void:
	if id != CityLaws.WORKING_AGE:
		return
	_flush_walking_batches(_walking_tick + 1)
	var minimum_age := _laws.working_age()
	var working_age_count := 0
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if resident.home_building == null or resident.is_queued_for_deletion():
			continue
		resident.update_working_age(minimum_age)
		working_age_count += int(resident.can_work())
	_economy.set_working_age_population(working_age_count)


func _shift_wage() -> int:
	var minimum_wage: Variant = _laws.active_value(CityLaws.MINIMUM_WAGE)
	return maxi(_economy.indexed_price(Building.Inhabitant.BASE_WAGE), int(minimum_wage) if minimum_wage != null else 0)


func _on_shift_completed(workplace: Polygon2D, inhabitant: Building.Inhabitant) -> void:
	var wage := _shift_wage()
	if workplace is Industry or workplace is Commerce:
		workplace.complete_shift(wage)
	inhabitant.money += wage


func _on_inhabitant_departed(inhabitant: Building.Inhabitant) -> void:
	_update_home_capacity(inhabitant)
	_economy.remove_resident(inhabitant)
	_ui.refresh_building_residents()

func _set_session_menu_open(open: bool) -> void:
	_session_menu_open = open
	$Camera2D.set_process(not open)
	$Camera2D.set_process_unhandled_input(not open)
	_update_construction_mode()


func _save_game() -> bool:
	var error := SaveGames.save_city(_capture_city())
	_ui.show_save_result(error)
	return error == OK


func _leave_game(save_first: bool) -> void:
	if save_first and not _save_game():
		return
	var tree := get_tree()
	var error := tree.change_scene_to_file(SaveGames.MENU_SCENE)
	if error == OK:
		tree.paused = false
	else:
		_ui.show_session_message("No se pudo abrir el menú principal.")


func _capture_city() -> Dictionary:
	_flush_walking_batches(_walking_tick + 1)
	var tiles: Array[Building] = []
	var indices := {}
	for child in _buildings.get_children():
		if child is Building and not child.is_queued_for_deletion():
			indices[child] = tiles.size()
			tiles.append(child)
	var buildings: Array = []
	var resident_keys := {}
	var family_ids := {}
	for tile in tiles:
		buildings.append(tile.save_state(indices, resident_keys, family_ids))
	var families: Array[int] = []
	families.resize(family_ids.size())
	for family: Building.Inhabitant.Family in family_ids:
		families[family_ids[family]] = family.balance
	var streets: Array = []
	for street: PedestrianStreet in _pedestrian_streets.get_children():
		if not street.is_queued_for_deletion():
			streets.append(SaveGames.points_data(street.segments()))
	var trams: Array = []
	for tram: TramLine in _tram_lines.get_children():
		if not tram.is_queued_for_deletion():
			var state := tram.save_state(resident_keys)
			state["points"] = SaveGames.points_data(tram.segments())
			trams.append(state)
	var walked_trails: Array = []
	for trail in _routes.remembered_trails():
		walked_trails.append(SaveGames.points_data(trail))
	var arrivals: Array = []
	for arrival in _arrivals:
		arrivals.append({
			"home": indices[arrival.home], "slot": arrival.slot,
			"age": arrival.inhabitant.age,
			"full_name": arrival.inhabitant.full_name,
			"position": SaveGames.vector_data(arrival.inhabitant.global_position),
		})
	return {
		"day": _day, "elapsed": _day_elapsed, "balance": _economy.money, "laws": _laws.save_state(),
		"game_speed": _game_speed,
		"rent_income_today": _economy.rent_income_today, "ticket_income_today": _economy.ticket_income_today,
		"rent_income_yesterday": _economy.rent_income_yesterday,
		"transport_balance_yesterday": _economy.transport_balance_yesterday,
		"average_wealth": _economy.average_wealth,
		"monetary": _economy.save_monetary_state(),
		"negative_balances_yesterday": _negative_balances_yesterday,
		"wellbeing": _wellbeing, "arrivals": arrivals, "families": families,
		"walked_trails": walked_trails,
		"walking_marks": _trails.save_state(),
		"camera": SaveGames.vector_data($Camera2D.position), "zoom": $Camera2D.zoom.x,
		"next_line": _next_tram_number, "buildings": buildings, "streets": streets, "trams": trams,
	}


func _restore_city(city: Dictionary) -> void:
	_courtyards.queue_redraw()
	_day = int(city.day)
	_day_elapsed = float(city.elapsed)
	_set_game_speed(int(city.get("game_speed", 1)))
	_wellbeing = int(city.get("wellbeing", 100))
	_negative_balances_yesterday = int(city.get("negative_balances_yesterday", 0)) if city.has("families") else -1
	_trails.restore_state(city.get("walking_marks", []))
	_next_tram_number = int(city.next_line)
	_economy.money = int(city.balance)
	_economy.restore_monetary_state(city.get("monetary", {}))
	_economy.rent_income_today = int(city.get("rent_income_today", 0))
	_economy.rent_income_yesterday = int(city.get("rent_income_yesterday", 0))
	_economy.transport_balance_yesterday = int(city.get("transport_balance_yesterday", 0))
	if city.has("ticket_income_today"):
		_economy.ticket_income_today = int(city.ticket_income_today)
	else:
		for tram: Dictionary in city.trams:
			_economy.ticket_income_today += int(tram.today_revenue)
	_laws.restore_city(city)
	$Camera2D.position = SaveGames.read_vector(city.camera)
	$Camera2D.zoom = Vector2.ONE * float(city.zoom)
	var tiles: Array[Building] = []
	for state: Dictionary in city.buildings:
		tiles.append(_instantiate_building(
			int(state.kind) as Building.Kind, SaveGames.read_vector(state.position), int(state.get("entrance_turns", 0))
		))
	for index in tiles.size():
		var tile := tiles[index]
		var entrance := tiles[int(city.buildings[index].entrance)]
		if (tile is Industry or tile is Commerce) and tile == entrance:
			tile.restore_opening_minute(city.buildings[index])
			tile.restore_business(city.buildings[index].get("business", {}))
		var footprint := Rect2(tile.to_global(_square[0]), _square[2] - _square[0])
		_routes.add_building(tile, footprint, tile == entrance)
		_register_building_module(tile, footprint)
		_building_entrances[tile] = entrance
		tile.set_entrance(entrance)
	for tile in tiles:
		if _building_entrances[tile] == tile:
			_update_building_outline(tile)
			_update_building_capacity(tile)
	for street in city.streets:
		_add_street(SaveGames.read_points(street))
	for trail in city.get("walked_trails", []):
		var points := SaveGames.read_points(trail)
		_routes.remember_walked_segment(points[0], points[1])
	var trams: Array[TramLine] = []
	for tram: Dictionary in city.trams:
		trams.append(_add_tram(int(tram.number), SaveGames.read_points(tram.points), PackedInt32Array(tram.stops)))
	var residents := {}
	var residents_in_motion := {}
	var legacy_balances := {}
	var families: Array[Building.Inhabitant.Family] = []
	for balance in city.get("families", []):
		var family := _new_family()
		family.balance = int(balance)
		families.append(family)
	for index in tiles.size():
		for state: Dictionary in city.buildings[index].residents:
			var resident := tiles[index].restore_resident(state, _day, _laws.working_age())
			residents["%d/%d" % [index, int(state.slot)]] = resident
			if city.has("families"):
				var family_id := int(state.family)
				if family_id >= 0:
					resident.family = families[family_id]
			else:
				legacy_balances[resident] = int(state.money)
			_register_resident(resident)
			var workplace := int(state.get("workplace", -1))
			if workplace >= 0:
				resident.restore_workplace(tiles[workplace])
			if state.has("motion"):
				residents_in_motion[resident] = state.motion
	for arrival: Dictionary in city.get("arrivals", []):
		var restored := _create_arrival(tiles[int(arrival.home)] as Residential, int(arrival.slot),
			SaveGames.read_vector(arrival.position))
		restored.inhabitant.age = int(arrival.get("age", restored.inhabitant.age))
		restored.inhabitant.full_name = arrival.get("full_name", restored.inhabitant.full_name)
	for index in trams.size():
		trams[index].restore_state(city.trams[index], residents)
	var trams_by_number := {}
	for tram in trams:
		trams_by_number[tram.line_number] = tram
	for resident in residents_in_motion:
		resident.restore_motion(residents_in_motion[resident], tiles, trams_by_number)
	if not city.has("families"):
		_restore_legacy_families(legacy_balances)
	if city.has("families") and city.has("average_wealth"):
		_economy.average_wealth = float(city.average_wealth)
	else:
		_sample_average_wealth()


func _restore_legacy_families(balances: Dictionary) -> void:
	var residents_by_home := {}
	for resident: Building.Inhabitant in balances:
		if not residents_by_home.has(resident.home_building):
			residents_by_home[resident.home_building] = []
		residents_by_home[resident.home_building].append(resident)
	for residents: Array in residents_by_home.values():
		_restore_legacy_home_families(residents, balances)


func _restore_legacy_home_families(residents: Array, balances: Dictionary) -> void:
	var adults: Array[Building.Inhabitant] = []
	var minors: Array[Building.Inhabitant] = []
	var leaving_minors: Array[Building.Inhabitant] = []
	for resident: Building.Inhabitant in residents:
		if resident.age >= Building.Inhabitant.ADULT_AGE:
			if resident.is_leaving_city():
				resident.family = _new_family()
				resident.family.balance = int(balances[resident])
			else:
				adults.append(resident)
		elif resident.is_leaving_city():
			leaving_minors.append(resident)
		else:
			minors.append(resident)

	# Reserva un adulto por familia antes de ocupar el resto de plazas.
	var size := Building.Inhabitant.MAX_FAMILY_SIZE
	var family_count := mini(adults.size(), ceili(float(adults.size() + minors.size()) / size))
	var families := {}
	for index in family_count:
		var adult := adults[index]
		adult.family = _new_family()
		adult.family.balance = int(balances[adult])
		families[adult.family] = [adult]

	var remaining := minors + adults.slice(family_count) + leaving_minors
	for resident: Building.Inhabitant in remaining:
		_join_family(resident, families)
		if resident.family != null:
			resident.family.balance += int(balances[resident])
