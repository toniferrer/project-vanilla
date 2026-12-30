extends Node2D

signal day_started(day: int)
signal building_demolished(building: Polygon2D)
signal building_entrance_closed(building: Polygon2D, exit_building: Polygon2D)
signal tram_demolished(line: TramLine, replacement_number: int)

const CitySnapshot := preload("res://saves/city_snapshot.gd")
const Construction := preload("res://world/construction/construction.gd")
const EntranceOccupancy := preload("res://world/entrance_occupancy.gd")
const BuildingConnectivity := preload("res://world/construction/building_connectivity.gd")
const DailyAccounts := preload("res://world/economy/daily_accounts.gd")
const InformalSettlements := preload("res://world/housing/informal_settlements.gd")
const CrimeSystem := preload("res://crime/crime_system.gd")
const PoliceManager := preload("res://crime/police_manager.gd")
const SecurityOverlay := preload("res://ui/security_overlay.gd")
const PollutionManager := preload("res://pollution/pollution_manager.gd")
const PollutionOverlay := preload("res://pollution/pollution_overlay.gd")
const BuildingScene := preload("res://buildings/building_module.tscn")
const Building := preload("res://buildings/building.gd")
const Residential := preload("res://buildings/residential.gd")
const LowDensityResidential := preload("res://buildings/low_density_residential.gd")
const HighDensityResidential := preload("res://buildings/high_density_residential.gd")
const Industry := preload("res://buildings/industrial.gd")
const Commerce := preload("res://buildings/commercial.gd")
const Cemetery := preload("res://buildings/cemetery.gd")
const GovernmentHouse := preload("res://buildings/government_house.gd")
const Prison := preload("res://buildings/prison.gd")
const FuneralService := preload("res://world/funeral_service.gd")
const BUILDING_SCRIPTS := [
	Residential,
	Industry,
	Commerce,
	preload("res://buildings/central_bank.gd"),
	preload("res://buildings/police_station.gd"),
	Prison,
	preload("res://buildings/security_camera.gd"),
	preload("res://buildings/security_fence.gd"),
	preload("res://buildings/security_light.gd"),
	Cemetery,
	LowDensityResidential,
	GovernmentHouse,
	HighDensityResidential,
	preload("res://buildings/informal_home.gd"),
	preload("res://buildings/social_housing.gd"),
]
const WalkShader := preload("res://inhabitants/pedestrian_walk.gdshader")
const WalkAtlas := preload("res://inhabitants/pedestrian_walk_atlas.png")
const WomanAtlas := preload("res://inhabitants/pedestrian_woman_atlas.png")
const PEDESTRIAN_QUAD_SIZE := 14.0
const WALK_FRAME_DURATION := 0.145
const CITIZEN_HIGHLIGHT_COLOR := Color("#8de9ff")
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const Trails := preload("res://world/transport/walking_trails.gd")
const TramLine := preload("res://world/transport/tram_line.gd")
const CobblestoneStreet := preload("res://world/transport/cobblestone_street.gd")
const CityEconomy := preload("res://world/economy/city_economy.gd")
const Currency := preload("res://world/economy/currency.gd")
const HOUSING_UPGRADE_COST := 25 * Currency.UNIT
const HIGH_DENSITY_UPGRADE_COST := 200 * Currency.UNIT
const GlassTheme := preload("res://ui/glass_theme.tres")
const CityLaws := preload("res://laws/city_laws.gd")
const Park := preload("res://buildings/park.gd")
const BuildTool := preload("res://world/construction/build_tool.gd")
const MapCamera := preload("res://world/map_camera.gd")
const IsometricBuildings := preload("res://world/isometric_buildings.gd")
const DemolitionTool := preload("res://world/construction/demolition_tool.gd")
const DAY_DURATION := SaveGames.DAY_DURATION
const DAYS_PER_MONTH := 30
const MONTHS_PER_YEAR := 12
const DAYS_PER_YEAR := CityEconomy.DAYS_PER_YEAR
const BIRTH_RATE_MULTIPLIER := 2.0
const HOURS_PER_DAY := 24
const MINUTES_PER_DAY := HOURS_PER_DAY * 60
const LOADING_ROUTE_WINDOW_HOURS := 0.5
const LOADING_ROUTE_BUDGET_MSEC := 1500
const UI_REFRESH_INTERVAL_USEC := 250000
const DETAILED_WALK_MARGIN := 96.0
const MIN_WALK_BATCH_TICKS := 4
const WALK_BATCH_VARIANTS := 3
const PHYSICS_FRAME_BUDGET_USEC := 7500.0
const TRAIL_SAMPLE_BACKLOG := 2048
const NIGHT_LIGHT := Color(0.38, 0.46, 0.68)
const DAWN_LIGHT := Color(0.98, 0.80, 0.65)
const DUSK_LIGHT := Color(1.0, 0.73, 0.53)
const MIN_LINE_LENGTH := 20.0
const MAX_TRAM_TURN := PI / 6.0
const COURTYARD_TREE_SPACING := 24.0
const COURTYARD_TREE_MARGIN := 8.0
const LINE_NODE_SNAP_RADIUS := 16.0
const LINE_NODE_CELL_SIZE := 64.0
const BUILD_GRID_COLOR := Color(1.0, 1.0, 1.0, 0.7)
const BUILD_GRID_WIDTH := 2.0
const CONSTRUCTION_BORDER := 2.0 * BuildTool.GRID_SPACING

enum LineTool { NONE, TRAM }

enum DeathCause { NATURAL, AGE_LIMIT, HEALTH, MURDER, EXECUTION }
const EXECUTION_WELLBEING_PENALTY := 30
const EXECUTION_SHOT_DURATION := 0.24
const EXECUTION_SHOT_PATH := "res://assets/execution_shot.wav"
const EXECUTION_SHOT_RANGE := 1440.0
const EXECUTION_SHOT_VOLUME_DB := -6.0

class Arrival:
	var home: Residential
	var entrance: Building
	var slot: int
	var admission_day := 0
	var family: Building.Inhabitant.Family
	var members: Array[Building.Inhabitant] = []
	var waiting := {}


class ResidentMovement extends Node:
	var _registered: Dictionary[Building.Inhabitant, bool] = {}
	var _active: Dictionary[Building.Inhabitant, bool] = {}
	var _ordered_residents: Array = []
	var _tick_residents: Array = []
	var _roster_dirty := false
	var _active_order_dirty := false

	func schedule(resident: Building.Inhabitant, enabled: bool, attached := true) -> void:
		if attached != _registered.has(resident):
			if attached:
				_registered[resident] = true
			else:
				_registered.erase(resident)
			_roster_dirty = true
		if enabled == _active.has(resident):
			return
		if enabled:
			_active[resident] = true
		else:
			_active.erase(resident)
		_active_order_dirty = true

	func residents_in_tree_order() -> Array:
		if _roster_dirty:
			_ordered_residents = _registered.keys()
			_ordered_residents.sort_custom(_in_tree_order)
			_roster_dirty = false
		return _ordered_residents

	func prepare_tick() -> void:
		if not _active_order_dirty:
			return
		_tick_residents = _active.keys()
		# El orden del árbol decide quién avanza primero al compartir espacio o una cola.
		_tick_residents.sort_custom(_in_tree_order)
		_active_order_dirty = false

	func _in_tree_order(a: Node, b: Node) -> bool:
		return b.is_greater_than(a)

	func _physics_process(delta: float) -> void:
		for resident in _tick_residents:
			if is_instance_valid(resident) and _active.has(resident) and resident.can_process():
				resident.advance_movement_tick(delta)


class PedestrianBatch:
	# Transform2D (8 valores) y datos personalizados (4 valores).
	const STRIDE := 12
	var mesh := MultiMesh.new()
	var instance := MultiMeshInstance2D.new()
	var buffer := PackedFloat32Array()
	var count := 0
	var interpolated := false
	var _basis: Transform2D
	var _initial_capacity: int


	func _init(quad: Mesh, bounds: Rect2, material: ShaderMaterial, basis: Transform2D,
			initial_capacity := 64) -> void:
		_basis = basis
		_initial_capacity = initial_capacity
		mesh.transform_format = MultiMesh.TRANSFORM_2D
		mesh.use_custom_data = true
		mesh.mesh = quad
		var area := bounds.grow(32.0)
		mesh.custom_aabb = AABB(Vector3(area.position.x, area.position.y, -1.0), Vector3(area.size.x, area.size.y, 2.0))
		instance.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		instance.multimesh = mesh
		instance.material = material


	func append(point: Vector2, age: int, facing: int, phase_and_atlas: int, uniform_variant: int, step := Vector2.ZERO) -> void:
		if count == mesh.instance_count:
			var capacity := maxi(_initial_capacity, count * 2)
			buffer.resize(capacity * STRIDE)
			for index in range(count, capacity):
				var start := index * STRIDE
				buffer[start] = _basis.x.x
				buffer[start + 1] = _basis.y.x
				buffer[start + 4] = _basis.x.y
				buffer[start + 5] = _basis.y.y
			mesh.instance_count = capacity
		var offset := count * STRIDE
		if interpolated:
			buffer[offset] = step.x
			buffer[offset + 4] = step.y
		buffer[offset + 3] = point.x
		buffer[offset + 7] = point.y
		buffer[offset + 8] = age
		buffer[offset + 9] = facing
		buffer[offset + 10] = phase_and_atlas
		buffer[offset + 11] = uniform_variant
		count += 1


	func publish() -> void:
		if count > 0:
			mesh.buffer = buffer
		if mesh.visible_instance_count != count:
			mesh.visible_instance_count = count


var _line_tool := LineTool.NONE
var _zoning_kind := -1
var _removing_zoning := false
var _zoning_preview_location := Vector2.INF
var _zoning_preview_price := -1
var _map_bounds: Rect2
var _construction_bounds: Rect2
var _line_points := PackedVector2Array()
var _line_markers := PackedInt32Array()
var _line_preview_destination := Vector2.ZERO
var _line_preview_revision := -1
var _construction := Construction.new()
var _entrance_occupancy := EntranceOccupancy.new()
var _building_entrances: Dictionary[Building, Building] = {}
var _modules_by_entrance: Dictionary[Building, Dictionary] = {}
var _restoring_resident_slots := false
var _factory_entrances: Array[Industry] = []
var _shop_entrances: Array[Commerce] = []
var _line_node_cells: Dictionary[LineTool, Dictionary] = {}
var _has_central_bank := false
var _has_government_house := false
var _has_shown_central_bank_intro := false
var _has_shown_government_house_intro := false
var _government_house: GovernmentHouse
var _governor_killed := false
var _governor_identity: Dictionary = {}
var _population := 0
var _zoning_unlocked := false
var _housing_cache_revision := 0
var _family_count_cache_revision := -1
var _family_count_cache: Dictionary[Building, int] = {}
var _housing_vacancies_cache_revision := -1
var _housing_vacancies_cache: Dictionary[Building, int] = {}
var _courtyard_lawn: Array[Rect2] = []
var _courtyard_geometry_dirty := true
var _headlight_daylight := -1.0
var _isometric_night := false
var _overview := false
var _walk_material: ShaderMaterial
var _walk_time := 0.0
var _walk_frame := 0
var _pedestrian_batch: PedestrianBatch
var _pedestrian_depth_pool: Array[PedestrianBatch] = []
var _pedestrian_depth_batches: Dictionary[float, PedestrianBatch] = {}
var _pedestrian_depth_bounds: Rect2
var _pedestrian_depth_used := 0
var _general_walk_material: ShaderMaterial
var _pedestrian_batch_view := Rect2()
var _pedestrian_batch_tick := -1
var _pedestrian_view_revision := -1
var _pedestrian_occlusion_revision := -1
var _pedestrian_candidates: Array[Building.Inhabitant] = []
var _pedestrian_near_buildings: Array[Building.Inhabitant] = []
var _pedestrian_in_foreground: Dictionary[Building.Inhabitant, bool] = {}
var _selected_building: Building
var _patrol_overlay := Node2D.new()
var _patrol_editing := false
var _patrol_closed := false
var _patrol_draft := PackedVector2Array()
var _patrol_draft_segments: Array[PackedVector2Array] = []
var _patrol_draft_revision := -1
var _patrol_message := ""
var _selected_citizen: Building.Inhabitant
var _weekly_rest_count := 1
var _day := 1
var _loading_city := false
var _session_menu_open := false
var _day_elapsed := 0.0
var _ui_refresh_last_usec := 0
var _game_speed := 1
var _simulation_paused := false
var _wellbeing := 100
var _political_stability := preload("res://world/political_stability.gd").new()
var _execution_penalty_deadlines: Array[float] = []
var _crime := CrimeSystem.new()
var _police := PoliceManager.new()
var _security_overlay := SecurityOverlay.new()
var _security_overlay_revision := -1
var _pollution := PollutionManager.new()
var _pollution_overlay := PollutionOverlay.new()
var _pollution_overlay_revision := -1
var _pollution_warning_revision := -1
var _terrain_pollution_bounds: Rect2i
var _terrain_pollution_texture: ImageTexture
var _negative_balances_yesterday := 0
var _settlements := InformalSettlements.new()
var _negative_families_yesterday: Array[Dictionary] = []
var _population_breakdown_pending := false
var _admitted_today := 0
var _arrivals: Array[Arrival] = []
var _funerals := FuneralService.new()
var _demographic_history := {}
var _birth_index := 1.0
var _birth_factors := PackedFloat32Array([0, 0, 0, 0, 0])
var _walking_tick := 0
var _resident_wait_deadlines: Dictionary[Building.Inhabitant, float] = {}
var _resident_wait_batches: Dictionary[int, Dictionary] = {}
var _residents_waiting_at_home: Dictionary[Building.Inhabitant, bool] = {}
var _last_home_route_minute := -1
var _walking_step := 0.0
var _walking_batches: Dictionary[int, Dictionary] = {}
var _physics_frame_start := 0
var _physics_frame_ticks := 0
var _estimated_tick_usec := 0.0
var _next_tram_number := 1
var _laws := CityLaws.new()
var _economy := CityEconomy.new(_laws)
var _tram_maintenance_today := 0
var _routes := Routes.new(Building.Inhabitant.RADIUS, 0.1, 8.0 * BuildTool.GRID_SPACING)
var _track_routes := Routes.new(TramLine.CLEARANCE)

@onready var _buildings: Node2D = $Buildings
@onready var _isometric: IsometricBuildings = $IsometricBuildings
@onready var _ui := $GameUI
@onready var _citizen_highlight: Node2D = $CitizenHighlight
@onready var _ground: Polygon2D = $Ground
@onready var _courtyards: Node2D = $Courtyards
@onready var _parks: Node2D = $Courtyards/Parks
@onready var _courtyard_trees: Node2D = $CourtyardTrees
@onready var _zoned_lots_layer: Node2D = $ZonedLots
@onready var _build_grid: Node2D = $BuildGrid
@onready var _demolition_tool: DemolitionTool = $DemolitionPreview
@onready var _daylight: CanvasModulate = $Daylight
var _atmosphere := Polygon2D.new()
var _sky_material := ShaderMaterial.new()
@onready var _trails: Trails = $WalkingTrails
@onready var _tram_lines: Node2D = $TramLines
@onready var _cobblestone_streets: Node2D = $CobblestoneStreets
@onready var _line_draft: Line2D = $LineDraft
@onready var _line_preview: Line2D = $LinePreview
@onready var _line_origin: Polygon2D = $LineOrigin
@onready var _line_snap_marker: Node2D = $LineSnapMarker
var _square: PackedVector2Array
var _building_material: ShaderMaterial
@onready var _build_tool: BuildTool = $Buildings/BuildPreview
@onready var _external_connection := $ExternalConnection
@onready var _base_time_scale := Engine.time_scale
@onready var _resident_movement := ResidentMovement.new()
@onready var _base_physics_ticks := Engine.physics_ticks_per_second
@onready var _resident_wait_step := _base_time_scale / _base_physics_ticks
@onready var _base_physics_steps := Engine.max_physics_steps_per_frame


func _ready() -> void:
	_patrol_overlay.z_index = 4
	var patrol_material := CanvasItemMaterial.new()
	patrol_material.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_patrol_overlay.material = patrol_material
	_patrol_overlay.draw.connect(_draw_patrol_route)
	add_child(_patrol_overlay)
	RenderingServer.global_shader_parameter_set(&"building_calendar_day", float(_day))
	# Último dibujo del mundo antes de las herramientas y de las capas de interfaz.
	_sky_material.shader = preload("res://world/atmosphere.gdshader")
	_atmosphere.material = _sky_material
	_atmosphere.polygon = PackedVector2Array([
		Vector2(-65536, -65536), Vector2(65536, -65536),
		Vector2(65536, 65536), Vector2(-65536, 65536)])
	add_child(_atmosphere)
	# El lote se ejecuta después de TramLines, igual que los habitantes de Buildings.
	_resident_movement.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_resident_movement)
	var building_template := BuildingScene.instantiate() as Building
	_square = building_template.polygon
	_building_material = building_template.material
	_demolition_tool.configure([_buildings, _parks], _isometric.streets.modules_in_area, _tram_lines, $MapCamera,
		_demolishable_module_at, _ui.covers_pointer, _can_demolish_building)
	_demolition_tool.targets_changed.connect(_isometric.set_demolition_targets)
	var ground_corners := _ground.polygon
	var grid_bounds := Rect2(ground_corners[0], ground_corners[2] - ground_corners[0])
	var pollution_cell_size := PollutionManager.CELL_SIZE
	_terrain_pollution_bounds = Rect2i(
		Vector2i((_ground.to_global(grid_bounds.position) / pollution_cell_size).floor()),
		Vector2i((grid_bounds.size / pollution_cell_size).ceil()))
	var ground_material := _ground.material as ShaderMaterial
	ground_material.set_shader_parameter(&"pollution_origin", grid_bounds.position)
	ground_material.set_shader_parameter(&"pollution_size", grid_bounds.size)
	ground_material.set_shader_parameter(&"bare_ground_level", PollutionManager.BARE_GROUND_LEVEL)
	_map_bounds = grid_bounds
	_construction_bounds = grid_bounds.grow(-CONSTRUCTION_BORDER)
	_isometric.add_boundary_fence(grid_bounds, _external_connection.position.x)
	_setup_pedestrian_batch(grid_bounds)
	_zoned_lots_layer.draw.connect(_draw_zoned_lots)
	_build_grid.draw.connect(_draw_build_grid)
	$MapCamera.zoom_changed.connect(_build_grid.queue_redraw)
	_courtyards.draw.connect(_draw_courtyards.bind(grid_bounds))
	_courtyard_trees.draw.connect(_draw_courtyard_trees)
	_line_snap_marker.draw.connect(_draw_line_snap_marker)
	_routes.bounds = Rect2(_ground.to_global(ground_corners[0]), ground_corners[2] - ground_corners[0]).grow(-Building.Inhabitant.RADIUS)
	_police.routes.bounds = _routes.bounds
	_trails.bounds = Rect2(_trails.to_local(_ground.to_global(ground_corners[0])), ground_corners[2] - ground_corners[0])
	_trails.lifetime = DAY_DURATION * Trails.LIFETIME_DAYS
	var world_construction_bounds := _ground.global_transform * _construction_bounds
	_track_routes.bounds = world_construction_bounds.grow(-TramLine.CLEARANCE)
	_economy.money_changed.connect(_ui.update_money)
	_economy.daily_income_changed.connect(_update_daily_balances)
	_economy.population_changed.connect(_update_population)
	_economy.average_wealth_changed.connect(_ui.update_average_wealth)
	_economy.available_jobs_changed.connect(_ui.update_unemployment)
	_ui.bind_laws(_laws, _get_governor)
	_ui.bind_economy(_economy)
	_ui.bind_society(_society_stats)
	_security_overlay.city = self
	_security_overlay.z_index = 5
	_security_overlay.process_priority = 2
	add_child(_security_overlay)
	_ui.bind_views(self, _security_overlay, _pollution_overlay)
	_pollution_overlay.city = self
	_pollution_overlay.z_index = 5
	_pollution_overlay.process_priority = 2
	add_child(_pollution_overlay)
	_laws.changed.connect(_on_law_changed)
	_ui.session_menu_changed.connect(_set_session_menu_open)
	_ui.coup_detainees_action_requested.connect(_resolve_coup_detainees)
	_ui.building_intro_visibility_changed.connect(func(_open: bool) -> void: _update_simulation_pause())
	_ui.game_speed_changed.connect(_set_game_speed)
	_ui.simulation_pause_changed.connect(_set_simulation_paused)
	_ui.save_requested.connect(_save_game)
	_ui.leave_requested.connect(_leave_game)
	_ui.building_panel_closed.connect(_clear_building_selection)
	_ui.exterior_panel_visibility_changed.connect(_external_connection.set_highlighted)
	_ui.housing_upgrade_requested.connect(_upgrade_selected_housing)
	_ui.zoning_requested.connect(_start_zoning)
	_ui.zoning_removal_requested.connect(_start_zoning_removal)
	_ui.zoning_closed.connect(_finish_zoning)
	_ui.property_repurchase_requested.connect(_repurchase_selected_property)
	_ui.building_residents_requested.connect(_load_building_residents)
	_ui.citizen_changed.connect(_select_citizen)
	_ui.citizen_building_requested.connect(_show_citizen_building)
	_ui.configure_citizen_panel(_citizen_household_names, _citizen_businesses, _citizen_properties, _crime.execution_status.bind(self),
		_crime.request_execution.bind(self))
	_ui.negative_family_selected.connect(_show_family_home)
	_ui.informal_family_selected.connect(_show_family_home.bind(Building.Kind.INFORMAL_HOME))
	_ui.social_family_selected.connect(_show_family_home.bind(Building.Kind.SOCIAL_HOUSING))
	_ui.building_warning_activated.connect(_show_warning_building)
	_citizen_highlight.draw.connect(_draw_citizen_highlight)
	var border_street_center := _buildings.to_local(_external_connection.door_position()) \
		+ Vector2(0, CobblestoneStreet.HALF_SIZE.y)
	_construction.configure(_building_entrances, _buildings, _parks, _cobblestone_streets,
		_tram_lines, _isometric, _routes, _track_routes, _map_bounds, _construction_bounds,
		_can_build_kind, _economy.can_afford, _crime.prison_occupancy)
	_build_tool.configure(building_template, _ui.covers_pointer, _construction.can_place, _construction.can_place_park, _parks,
		_construction.can_place_street, _isometric, border_street_center)
	get_tree().node_added.connect(_on_map_node_added)
	get_tree().node_removed.connect(_on_map_node_removed)
	_crime.prison_occupancy_changed.connect(_entrance_occupancy.change_prison_occupancy)
	get_window().focus_exited.connect(_cancel_build_drag)
	get_window().focus_exited.connect(_demolition_tool.clear_preview)
	building_template.free()
	var city := SaveGames.take_pending_city()
	_governor_identity = SaveGames.take_pending_governor_identity()
	if not city.is_empty():
		_loading_city = true
		get_tree().paused = true
		_ui.hide()
		_ui.set_process_unhandled_input(false)
		$LoadingScreen.show()
		$MapCamera.set_process(false)
		$MapCamera.set_process_unhandled_input(false)
		# Dibuja la pantalla antes de restaurar los datos de la ciudad.
		await get_tree().process_frame
		await get_tree().process_frame
		_restore_city(city)
	else:
		var exterior_generator := RandomNumberGenerator.new()
		exterior_generator.randomize()
		_external_connection.assign_profile(exterior_generator)
	_update_overview()
	_ui.refresh_economy()
	_update_notifications()
	_ui_refresh_last_usec = Time.get_ticks_usec()
	_update_tram_maintenance()
	_update_date()
	_refresh_wellbeing_indicator()
	_refresh_political_indicators()
	_ui.update_negative_balances_yesterday(_negative_balances_yesterday, _negative_families_yesterday)
	_update_clock()
	_ui.build_tab_changed.connect(_on_build_tab_changed)
	process_priority = 1
	if _loading_city:
		await _prepare_loading_routes()
		_loading_city = false
		Building.Inhabitant.unwalkable_recoveries = 0
		$LoadingScreen.hide()
		_ui.show()
		_ui.set_process_unhandled_input(true)
		$MapCamera.set_process(true)
		$MapCamera.set_process_unhandled_input(true)
		_update_simulation_pause()


func _prepare_loading_routes() -> void:
	$LoadingScreen/Center/Panel/Padding/Content/Status.text = "Preparando los próximos trayectos…"
	_refresh_street_crossings()
	var hour := _current_hour()
	for arrival in _arrivals:
		var entrance: Building = _building_entrances[arrival.home as Building]
		for member in arrival.members:
			if not arrival.waiting.has(member):
				member.queue_loading_arrival(entrance)
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		resident.queue_loading_trip(hour, hour + LOADING_ROUTE_WINDOW_HOURS)
	var deadline := Time.get_ticks_msec() + LOADING_ROUTE_BUDGET_MSEC
	while _routes.has_pending_route_requests() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		_routes.process_route_requests()


func _exit_tree() -> void:
	if is_node_ready():
		get_tree().node_added.disconnect(_on_map_node_added)
		get_tree().node_removed.disconnect(_on_map_node_removed)
		Engine.time_scale = _base_time_scale
		Engine.physics_ticks_per_second = _base_physics_ticks
		Engine.max_physics_steps_per_frame = _base_physics_steps
	_routes.finish_path_tasks()


func _set_game_speed(multiplier: int) -> void:
	_game_speed = multiplier
	Engine.time_scale = _base_time_scale * multiplier
	# Conserva la duración de cada paso de la simulación.
	Engine.physics_ticks_per_second = _base_physics_ticks * multiplier
	Engine.max_physics_steps_per_frame = _base_physics_steps
	_estimated_tick_usec = 0.0
	_ui.set_game_speed(multiplier)


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	# Las altas durante este paso entran en el siguiente, como en la física de nodos.
	_resident_movement.prepare_tick()
	if _physics_frame_ticks == 0:
		_physics_frame_start = Time.get_ticks_usec()
	_physics_frame_ticks += 1
	_walking_tick += 1
	_walking_step = delta
	var view := get_canvas_transform().affine_inverse() * get_viewport_rect()
	var previous_area := _routes.pedestrian_detail_area
	_routes.pedestrian_detail_area = view.grow(DETAILED_WALK_MARGIN)
	if previous_area.has_area() and not previous_area.encloses(view):
		# Un salto o un cambio de zoom puede revelar peatones con pasos pendientes.
		_flush_walking_batches(_walking_tick)
	var previous_hour := floori(_current_hour())
	_day_elapsed += delta
	_expire_execution_penalties()
	_trails.advance(delta)
	# Los habitantes se actualizan antes y después de avanzar el reloj.
	Building.Inhabitant._invalidate_hour_caches()
	if _day_elapsed >= DAY_DURATION:
		_flush_walking_batches(_walking_tick)
		_day_elapsed -= DAY_DURATION
		_close_wellbeing()
		var output := DailyAccounts.settle_businesses(_economy, _laws, _factory_entrances, _shop_entrances)
		output += _economy.rent_income_today + _economy.private_rent_today + _economy.ticket_income_today
		_close_resident_balances()
		_economy.close_day(_tram_maintenance_today)
		_close_demographic_day()
		_settlements.close_day(self)
		for line: TramLine in _tram_lines.get_children():
			line.close_day()
		_external_connection.close_border_day(_day, _laws.active_value(CityLaws.SUSPEND_ARRIVALS) != null)
		_day += 1
		_refresh_political_indicators()
		if is_instance_valid(_selected_building):
			_refresh_building_condition()
		RenderingServer.global_shader_parameter_set(&"building_calendar_day", float(_day))
		_admitted_today = 0
		_crime.begin_day(_day)
		_courtyards.queue_redraw()
		var starts_year := (_day - 1) % DAYS_PER_YEAR == 0
		_economy.close_monetary_day(output, starts_year)
		if starts_year:
			_update_tram_maintenance()
			_age_inhabitants()
		_update_date()
		_routes.begin_trail_day()
		if _weekday_index() == 0:
			_assign_weekly_rest()
		day_started.emit(_day)
		_close_orphaned_families()
		_sell_zoned_lots()
		_sample_average_wealth()
	_update_arrivals(delta)
	if previous_hour != floori(_current_hour()):
		_settlements.retry_blocked_moves(self)
		_tick_paid_rest()
		_try_spawn_arrival()
		_tick_needs()
		_fill_governor_staff()
	_update_clock()
	_crime.tick(self)
	if _governor_killed:
		return
	_funerals.tick(self, (_day - 1) * MINUTES_PER_DAY + floori(_day_elapsed * MINUTES_PER_DAY / DAY_DURATION))
	_advance_resident_waits()
	_resume_walking_batch(_walking_tick, _walking_tick, true)


func _tick_needs() -> void:
	for person: Building.Inhabitant in _resident_movement.residents_in_tree_order():
		if is_instance_valid(person) and not person.is_queued_for_deletion():
			person.tick_needs()


func _schedule_resident_wait(resident: Building.Inhabitant, duration: float, at_home: bool) -> bool:
	if _resident_wait_deadlines.has(resident):
		return true
	# Conserva la fracción de paso al guardar y vence en el primer paso que la alcanza.
	var deadline := _walking_tick + duration / _resident_wait_step
	if deadline >= 9007199254740991.0:
		return false
	if deadline <= _walking_tick:
		deadline = _walking_tick + 1.0
	var due := ceili(deadline)
	_resident_wait_deadlines[resident] = deadline
	if not _resident_wait_batches.has(due):
		_resident_wait_batches[due] = {}
	_resident_wait_batches[due][resident] = true
	if at_home:
		_residents_waiting_at_home[resident] = true
	return true


func _cancel_resident_wait(resident: Building.Inhabitant) -> bool:
	if not _resident_wait_deadlines.has(resident):
		return false
	var due := ceili(_resident_wait_deadlines[resident])
	_resident_wait_deadlines.erase(resident)
	_residents_waiting_at_home.erase(resident)
	var batch: Dictionary = _resident_wait_batches[due]
	batch.erase(resident)
	if batch.is_empty():
		_resident_wait_batches.erase(due)
	return true


func _resident_wait_remaining(resident: Building.Inhabitant, fallback: float) -> float:
	if not _resident_wait_deadlines.has(resident):
		return fallback
	return maxf(0.0, (_resident_wait_deadlines[resident] - _walking_tick) * _resident_wait_step)


func _advance_resident_waits() -> void:
	# Prepara una vez por minuto los trayectos nocturnos al trabajo.
	var minute := floori(_current_hour() * 60.0)
	if minute != _last_home_route_minute:
		_last_home_route_minute = minute
		if minute < Building.Inhabitant.WORK_ROUTE_NIGHT_MINUTES:
			for resident: Building.Inhabitant in _resident_movement.residents_in_tree_order():
				if is_instance_valid(resident) and not resident.is_queued_for_deletion():
					resident._queue_night_work_route()
	if not _resident_wait_batches.has(_walking_tick):
		return
	var batch: Dictionary = _resident_wait_batches[_walking_tick]
	var residents := batch.keys()
	# Conserva el orden de los cobros simultáneos, incluida la última unidad de comida.
	residents.sort_custom(func(a: Node, b: Node) -> bool: return b.is_greater_than(a))
	for resident: Building.Inhabitant in residents:
		if batch.has(resident):
			_cancel_resident_wait(resident)
			if not resident.is_queued_for_deletion():
				resident.finish_timed_wait()


func _defer_walking(resident: Building.Inhabitant, target: Vector2, delta: float) -> bool:
	var start := resident.global_position
	var ticks := MIN_WALK_BATCH_TICKS * _game_speed + resident.get_instance_id() % WALK_BATCH_VARIANTS
	var duration := ticks * delta
	if _day_elapsed + duration >= DAY_DURATION:
		return false
	var distance := Routes.WALK_SPEED * duration
	if start.distance_squared_to(target) <= distance * distance:
		return false
	var end := start.move_toward(target, distance)
	if _routes.pedestrian_detail_applies(start, end) or not _routes.is_clear_of_street_cells(start, end):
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
	var weekday: String = Building.Inhabitant.WEEKDAYS[_weekday_index()]
	_ui.update_day(weekday, elapsed_days % DAYS_PER_MONTH + 1, month, year)


func _weekday_index() -> int:
	return (_day - 1) % Building.Inhabitant.WEEKDAYS.size()


func _age_inhabitants() -> void:
	var working_age_count := 0
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if not resident.is_queued_for_deletion():
			resident.grow_older()
			if resident.age == 85 and not resident.is_leaving_city() and resident.home_building != null:
				resident.age_limit_day = _day + randi_range(0, 29)
			if resident.home_building != null:
				working_age_count += int(resident.can_work())
	for index in range(_arrivals.size() - 1, -1, -1):
		var arrival := _arrivals[index]
		if arrival.members.any(func(member: Building.Inhabitant) -> bool: return member.age >= 85):
			_cancel_arrival(index)
	_economy.set_working_age_population(working_age_count)
	_queue_population_breakdown()
	_ui.refresh_building_residents()


func _update_population(total: int) -> void:
	_population = total
	if not _zoning_unlocked and total >= Building.ZONING_MIN_POPULATION:
		_unlock_zoning()
	_ui.update_population(total)
	if is_instance_valid(_government_house) and not _loading_city:
		_fill_governor_staff.call_deferred()
	if _build_tool.active and not _build_tool.placing_park and not _build_tool.placing_street:
		var min_population := 0
		if _build_tool.kind == Building.Kind.RESIDENTIAL:
			min_population = Building.MEDIUM_DENSITY_MIN_POPULATION
		elif _build_tool.kind == Building.Kind.HIGH_DENSITY_RESIDENTIAL:
			min_population = Building.HIGH_DENSITY_MIN_POPULATION
		if min_population > 0 and total < min_population:
			_finish_placement()
	_queue_population_breakdown()


func _queue_population_breakdown() -> void:
	if not _population_breakdown_pending:
		_population_breakdown_pending = true
		_update_population_breakdown.call_deferred()


func _update_population_breakdown() -> void:
	_population_breakdown_pending = false
	if not is_inside_tree():
		return
	var counts := PackedInt32Array([0, 0, 0, 0, 0])
	var origins: Dictionary[Building.Inhabitant.Origin, int] = {}
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if resident.home_building == null or resident.is_queued_for_deletion():
			continue
		origins[resident.origin] = origins.get(resident.origin, 0) + 1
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
	_ui.update_population_origin_counts(origins)
	_refresh_housing_families(Building.Kind.INFORMAL_HOME)
	_refresh_housing_families(Building.Kind.SOCIAL_HOUSING)


func _refresh_housing_families(kind: Building.Kind) -> void:
	var entries: Dictionary[Building.Inhabitant.Family, Dictionary] = {}
	for home: Building in _modules_by_entrance:
		if home.kind() != kind:
			continue
		var families := _family_members(home)
		for family: Building.Inhabitant.Family in families:
			var members: Array = families[family]
			var names := PackedStringArray()
			for resident: Building.Inhabitant in members:
				names.append(resident.full_name)
			entries[family] = {"names": ", ".join(names)}
			if kind == Building.Kind.INFORMAL_HOME:
				entries[family].can_pay = _settlements.can_pay_housing_rent(self, family, members)
	if kind == Building.Kind.INFORMAL_HOME:
		_ui.update_informal_families(entries)
	else:
		_ui.update_social_families(entries)


func _close_resident_balances() -> void:
	_negative_families_yesterday = DailyAccounts.close_resident_balances(
		_economy, _laws, _family_members(), _government_house)
	_negative_balances_yesterday = _negative_families_yesterday.size()
	_ui.update_negative_balances_yesterday(_negative_balances_yesterday, _negative_families_yesterday)


func _close_demographic_day() -> void:
	var newborns := _review_births()
	var deaths := {}
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if resident.home_building == null or resident.is_queued_for_deletion() or resident.is_leaving_city():
			continue
		if resident.is_governor:
			var change := 1 if resident.has_eaten_today() else -1
			resident.health = clampi(resident.health + change, 1, 100)
			continue
		if resident.health > 0 and not newborns.has(resident):
			var recovery := int((_day - 1) % 7 == 0)
			resident.health = clampi(resident.health - int(not resident.has_eaten_today()) + recovery, 0, 100)
		if resident.health == 0:
			deaths[resident] = DeathCause.HEALTH
		elif resident.age >= 85:
			if resident.age_limit_day == 0:
				resident.age_limit_day = _day + randi_range(0, 29)
			if _day >= resident.age_limit_day:
				deaths[resident] = DeathCause.AGE_LIMIT
		elif randf() < _annual_mortality(resident.age) / DAYS_PER_YEAR:
			deaths[resident] = DeathCause.NATURAL
	for resident: Building.Inhabitant in deaths:
		_record_death(resident, deaths[resident], false)
	_close_orphaned_families()
	_update_demographic_panel()


func _review_births() -> Dictionary:
	var families := _family_members()
	var homes := 0
	for entrance in _modules_by_entrance:
		homes += int(entrance is Residential)
	var food := 0.0
	var funds := 0.0
	for family: Building.Inhabitant.Family in families:
		food += 1.0 if family.food_stock > 0 else -1.0
		funds += signi(family.balance)
	_birth_factors = PackedFloat32Array([
		float(_housing_vacancies().size()) / homes if homes > 0 else 0.0,
		food / families.size() if not families.is_empty() else 0.0,
		funds / families.size() if not families.is_empty() else 0.0,
		_effective_wellbeing() / 50.0 - 1.0,
		_economy.employment_balance_sign(),
	])
	var total := 0.0
	for factor in _birth_factors:
		total += factor
	_birth_index = clampf(total, 0.0, 5.0)
	var newborns := {}
	if _laws.active_value(CityLaws.BIRTH_CONTROL) != null:
		return newborns
	var selected := []
	for family in families:
		var members: Array = families[family]
		var available := Building.Inhabitant.MAX_FAMILY_SIZE - members.size()
		if available <= 0:
			continue
		for member: Building.Inhabitant in members:
			if member.age >= Building.Inhabitant.ADULT_AGE and not member.is_in_prison() and not member.is_leaving_city():
				var successful_roll := randf() < _birth_index * BIRTH_RATE_MULTIPLIER / (100.0 * DAYS_PER_YEAR)
				if successful_roll and available > 0:
					selected.append(member)
					available -= 1
	for member: Building.Inhabitant in selected:
		var baby := Building.Inhabitant.new()
		baby.origin = Building.Inhabitant.Origin.NATIVE
		baby.age = 0
		baby.family = member.family
		add_child(baby)
		var home := member.get_parent() as Residential
		home.settle_arrival(baby, home.vacant_slot())
		newborns[baby] = true
	if not newborns.is_empty():
		_demographic_history[str(_day)] = int(_demographic_history.get(str(_day), 0)) + newborns.size()
	return newborns


func _update_demographic_panel() -> void:
	var recent := 0
	for day: String in _demographic_history.keys():
		if _day - int(day) < DAYS_PER_YEAR:
			recent += int(_demographic_history[day])
		else:
			_demographic_history.erase(day)
	_ui.update_demography(_birth_index * BIRTH_RATE_MULTIPLIER, _birth_factors, recent)


func _annual_mortality(age: int) -> float:
	if age <= 4:
		return 0.01
	if age <= 13:
		return 0.02
	if age <= 17:
		return 0.05
	if age <= 67:
		return 0.10
	return 0.30


func _record_death(resident: Building.Inhabitant, cause: DeathCause, close_family := true,
		death_position := Vector2.INF, governor_defeat_delay := 0.0) -> void:
	if not is_instance_valid(resident) or resident.is_queued_for_deletion():
		return
	var position := resident.global_position
	if death_position.is_finite():
		position = death_position
	elif resident.is_in_prison() and _crime.imprisoned.has(resident):
		position = Routes.access_point(_crime.imprisoned[resident].prison)
	elif not _routes.is_walkable(position) and is_instance_valid(resident.home_building):
		var entrance := Routes.access_point(resident.home_building)
		position = _routes.snap_to_obstacle_edge(position, entrance, INF)
	var body := {"id": resident.save_id, "position": SaveGames.vector_data(position), "day": _day, "cause": cause}
	_funerals.add_body(self, body)
	_demographic_history[str(_day)] = int(_demographic_history.get(str(_day), 0)) - 1
	resident.remove_from_city()
	if cause == DeathCause.EXECUTION:
		_execution_penalty_deadlines.append(_wellbeing_clock() + SaveGames.EXECUTION_PENALTY_DURATION)
		_refresh_wellbeing_indicator()
	if resident.is_governor:
		_governor_killed = true
		_update_simulation_pause()
		if governor_defeat_delay > 0.0:
			get_tree().create_timer(governor_defeat_delay, true, false, true).timeout.connect(
				_ui.show_governor_defeat, CONNECT_ONE_SHOT)
		else:
			_ui.show_governor_defeat()
	if close_family:
		_close_orphaned_families()
		_update_demographic_panel()


func _show_execution_shot(origin: Vector2, target: Vector2) -> void:
	var projection := get_canvas_transform()
	var height := projection.affine_inverse().basis_xform(Vector2.UP * projection.x.length() * 6.0)
	var tracer := Line2D.new()
	tracer.z_index = 9
	tracer.width = 2.0
	tracer.default_color = Color("#E6DEC8")
	tracer.points = PackedVector2Array([origin + height, target + height])
	add_child(tracer)
	var flash := Polygon2D.new()
	flash.position = origin + height
	flash.color = Color("#F28C33")
	flash.polygon = PackedVector2Array([Vector2(-6, 0), Vector2(0, -6), Vector2(6, 0), Vector2(0, 6)])
	tracer.add_child(flash)
	var effect := tracer.create_tween().set_ignore_time_scale().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	effect.tween_property(tracer, "modulate:a", 0.0, EXECUTION_SHOT_DURATION)
	effect.tween_callback(tracer.queue_free)
	_play_execution_shot(origin)


func _show_coup_defeat(governor: Building.Inhabitant, origin: Vector2, entrance: Vector2) -> void:
	var camera: MapCamera = $MapCamera
	if camera.zoom.x < 1.0:
		camera.zoom = Vector2.ONE
	camera.center_on(entrance)
	_show_execution_shot(origin, governor.global_position)
	_record_death(governor, DeathCause.MURDER, true, entrance, EXECUTION_SHOT_DURATION)


func _play_execution_shot(origin: Vector2) -> void:
	if not ResourceLoader.exists(EXECUTION_SHOT_PATH, "AudioStream"):
		return
	var camera := $MapCamera
	var distance: float = camera.global_position.distance_to(origin)
	var proximity := clampf(1.0 - distance / EXECUTION_SHOT_RANGE, 0.0, 1.0)
	if is_zero_approx(proximity):
		return
	var zoom_gain := minf(camera.zoom.x, 1.0)
	var player := AudioStreamPlayer.new()
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.stream = load(EXECUTION_SHOT_PATH) as AudioStream
	player.volume_db = EXECUTION_SHOT_VOLUME_DB + linear_to_db(proximity * proximity * zoom_gain)
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()


func _draw_body(position: Vector2) -> Polygon2D:
	var marker := Polygon2D.new()
	marker.position = position
	marker.z_index = 1
	marker.color = Color("#c1bdc6")
	marker.polygon = PackedVector2Array([Vector2(-6, -2), Vector2(4, -2), Vector2(6, 0), Vector2(4, 2), Vector2(-6, 2)])
	add_child(marker)
	return marker


func _show_family_home(family: Building.Inhabitant.Family, required_kind := -1) -> void:
	if family != null:
		for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
			var home := resident.home_building as Building
			if resident.family != family or resident.is_queued_for_deletion() or not is_instance_valid(home) \
					or not _building_entrances.has(home):
				continue
			if required_kind >= 0 and home.kind() != required_kind:
				continue
			_show_citizen_building(home, family)
			return
	if required_kind >= 0:
		_queue_population_breakdown()
	else:
		_ui.show_unavailable_family()


func _show_citizen_building(building: Building, family: Building.Inhabitant.Family) -> void:
	var entrance: Building = _building_entrances.get(building)
	if not is_instance_valid(entrance) or entrance.is_queued_for_deletion():
		return
	_ui.close_citizen_panel()
	_clear_building_selection()
	_selected_building = building
	_set_building_highlight(entrance, true)
	$MapCamera.center_on(building.global_position)
	_ui.open_building_panel(family)
	_refresh_building_details()


func _show_warning_building(building: Building) -> void:
	var entrance: Building = _building_entrances.get(building) if is_instance_valid(building) else null
	if entrance == null or entrance.is_queued_for_deletion():
		return
	_ui.close_citizen_panel()
	_clear_building_selection()
	_selected_building = entrance
	_set_building_highlight(entrance, true)
	$MapCamera.center_on(entrance.global_position)
	_ui.open_building_panel()
	_refresh_building_details()


func _society_stats() -> Dictionary:
	var stats := {
		"workers": {"count": 0, "wealth": 0.0},
		"industrial": {"count": 0, "wealth": 0.0},
		"commercial": {"count": 0, "wealth": 0.0},
		"marginal": {"count": 0, "wealth": 0.0},
	}
	var owners := {}
	for entrance: Building in _modules_by_entrance:
		var owner := entrance.business_owner
		if not is_instance_valid(owner) or entrance.is_queued_for_deletion():
			continue
		if entrance is Industry:
			owners[owner] = "industrial"
		elif entrance is Commerce and not owners.has(owner):
			owners[owner] = "commercial"
	var families := _family_members()
	for family: Building.Inhabitant.Family in families:
		var members: Array = families[family]
		var wealth := float(family.balance) / members.size()
		for member: Building.Inhabitant in members:
			var class_id: String = "marginal" if member.home_building.kind() == Building.Kind.INFORMAL_HOME else owners.get(member, "workers")
			var group: Dictionary = stats[class_id]
			group.count += 1
			group.wealth += wealth
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if resident.family == null and resident.home_building != null and not resident.is_queued_for_deletion():
			var class_id := "marginal" if resident.home_building.kind() == Building.Kind.INFORMAL_HOME else "workers"
			var group: Dictionary = stats[class_id]
			group.count += 1
			group.wealth += resident.money
	return stats


func _citizen_businesses(citizen: Building.Inhabitant) -> Array[Building]:
	var businesses: Array[Building] = []
	for entrance: Building in _modules_by_entrance:
		if not entrance.is_queued_for_deletion() and entrance.business_owner == citizen:
			businesses.append(entrance)
	return businesses


func _citizen_properties(citizen: Building.Inhabitant) -> Array[Building]:
	var properties: Array[Building] = []
	for entrance: Building in _modules_by_entrance:
		if entrance.private_property and entrance.property_owner == citizen and not entrance.is_queued_for_deletion():
			properties.append(entrance)
	return properties


func _citizen_household_names(citizen: Building.Inhabitant) -> PackedStringArray:
	var names := PackedStringArray()
	var entrance: Building = _building_entrances.get(citizen.home_building)
	if not is_instance_valid(entrance):
		return names
	for resident in _residents_at_home(entrance):
		if resident.family == citizen.family:
			names.append(resident.full_name)
	return names



func _invalidate_housing_caches() -> void:
	_housing_cache_revision += 1
	_family_count_cache.clear()
	_housing_vacancies_cache.clear()


func _family_members(home: Building = null) -> Dictionary:
	var families := {}
	var residents: Array = get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP) if home == null else _residents_at_home(home)
	for resident: Building.Inhabitant in residents:
		if resident.home_building == null or resident.family == null or resident.is_queued_for_deletion():
			continue
		if not families.has(resident.family):
			families[resident.family] = []
		families[resident.family].append(resident)
	return families


func _residents_at_home(entrance: Building) -> Array[Building.Inhabitant]:
	var residents: Array[Building.Inhabitant] = []
	var modules: Array = _modules_by_entrance.get(entrance, {}).keys()
	# Conserva el orden del árbol que determina qué familia se elige primero.
	modules.sort_custom(_building_added_before)
	for tile: Building in modules:
		for child in tile.get_children():
			if child is Building.Inhabitant and child.home_building == entrance and not child.is_queued_for_deletion():
				residents.append(child)
	return residents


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
	family.food_stock_changed.connect(_ui.refresh_building_residents)
	return family


func _join_family(resident: Building.Inhabitant, families: Dictionary) -> void:
	for family: Building.Inhabitant.Family in families:
		var members: Array = families[family]
		if members.size() < Building.Inhabitant.MAX_FAMILY_SIZE and _has_staying_adult(members):
			resident.join_family(family)
			members.append(resident)
			_invalidate_housing_caches()
			return
	if resident.age >= Building.Inhabitant.ADULT_AGE:
		resident.join_family(_new_family())
		families[resident.family] = [resident]
		_invalidate_housing_caches()
	else:
		resident.start_family_departure()


func _close_wellbeing() -> void:
	var residents := get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP)
	if _police.update_staffing(_modules_by_entrance, _laws.police_patrol_quota()):
		_crime.security.invalidate()
	var report := _crime.close_day(residents, _day, 24.0, _economy, _laws, _police.covers, _crime.schedule)
	_wellbeing = report.wellbeing
	_political_stability.close_day(_day + 1, _effective_wellbeing(), report.distress_share, report.police_support)
	if _day % 7 == 0:
		_crime.security.evaluate_private(self, residents, _crime.recent_attempts)
	_refresh_wellbeing_indicator()


func _wellbeing_clock() -> float:
	return (_day - 1) * DAY_DURATION + _day_elapsed


func _expire_execution_penalties() -> void:
	if _execution_penalty_deadlines.is_empty():
		return
	var now := _wellbeing_clock()
	if _execution_penalty_deadlines.front() > now:
		return
	while not _execution_penalty_deadlines.is_empty() and _execution_penalty_deadlines.front() <= now:
		_execution_penalty_deadlines.pop_front()
	_refresh_wellbeing_indicator()


func _effective_wellbeing() -> int:
	var percent_remaining := maxi(0, 100 - EXECUTION_WELLBEING_PENALTY * _execution_penalty_deadlines.size())
	return floori(_wellbeing * percent_remaining / 100.0)


func _refresh_wellbeing_indicator() -> void:
	var penalty := mini(100, EXECUTION_WELLBEING_PENALTY * _execution_penalty_deadlines.size())
	_ui.update_wellbeing(_effective_wellbeing(), penalty)


func _refresh_political_indicators() -> void:
	_ui.update_political_indicators(_political_stability.pressure(), _political_stability.support(),
		_political_stability.crisis_deadline, _day, _crime.coup_arrival_deadline > 0)
	_ui.update_coup_detainees(_crime.coup_detainees.size())


func _resolve_coup_detainees(execute: bool) -> void:
	var detainees := _crime.coup_detainees.duplicate()
	_crime.coup_detainees.clear()
	for detainee: Building.Inhabitant in detainees:
		if not is_instance_valid(detainee) or detainee.is_queued_for_deletion():
			continue
		if execute:
			_record_death(detainee, DeathCause.EXECUTION, false)
		else:
			detainee.release_from_prison()
			detainee.start_family_departure()
	if execute:
		_close_orphaned_families()
		_update_demographic_panel()
	_refresh_political_indicators()


func _try_spawn_arrival() -> void:
	if _laws.active_value(CityLaws.SUSPEND_ARRIVALS) != null or _effective_wellbeing() <= 50:
		return
	var quota: Variant = _laws.active_value(CityLaws.DAILY_ARRIVAL_QUOTA)
	if quota != null and _admitted_today >= int(quota):
		return
	var origin: Vector2 = _external_connection.arrival_position()
	if not _routes.pedestrian_step_is_clear(0, origin, origin):
		return
	var vacancies := _housing_vacancies()
	for home: Building in vacancies.keys():
		if home.kind() == Building.Kind.SOCIAL_HOUSING:
			vacancies.erase(home)
	if vacancies.is_empty():
		return
	var allowed_sex: Variant = _laws.active_value(CityLaws.ARRIVAL_SEX_RESTRICTION)
	var ages: Array[int] = []
	var sexes: Array[int] = []
	for index in randi_range(1, Building.Inhabitant.MAX_FAMILY_SIZE):
		ages.append(randi_range(0, Building.Inhabitant.MAX_INITIAL_AGE))
		if allowed_sex != null:
			sexes.append(randi_range(Building.Inhabitant.Sex.MAN, Building.Inhabitant.Sex.WOMAN))
	if ages.max() < Building.Inhabitant.ADULT_AGE:
		ages[randi_range(0, ages.size() - 1)] = randi_range(Building.Inhabitant.ADULT_AGE, Building.Inhabitant.MAX_INITIAL_AGE)
	if allowed_sex != null:
		for index in range(ages.size() - 1, -1, -1):
			if sexes[index] != int(allowed_sex):
				ages.remove_at(index)
				sexes.remove_at(index)
		if ages.is_empty() or ages.max() < Building.Inhabitant.ADULT_AGE:
			return
	if quota != null and _admitted_today + ages.size() > int(quota):
		return
	var confiscate := _laws.active_value(CityLaws.ARRIVAL_CONFISCATION) != null
	var starting_balance := 50 * Currency.UNIT
	var fare_budget := 0 if confiscate else TramLine.MAX_FARE
	var preferences := Routes.TransportPreferences.new(Building.Inhabitant.WALK_PREFERENCE, Building.Inhabitant.TRAM_PREFERENCE)
	for entrance: Building in vacancies:
		var home := entrance as Residential
		var trip := _routes.find_visit(origin, home, preferences, fare_budget)
		if trip == null:
			continue
		var arrival := _reserve_arrival(home, home.vacant_slot())
		arrival.admission_day = _day
		arrival.family.balance = 0 if confiscate else starting_balance
		for index in ages.size():
			var member := _add_arriving_member(arrival, origin, trip,
				sexes[index] if allowed_sex != null else null)
			member.age = ages[index]
		_admitted_today += ages.size()
		if confiscate:
			_economy.apply_law_balance(CityLaws.ARRIVAL_CONFISCATION, starting_balance)
			_external_connection.record_confiscation()
		return


func _family_count(home: Building) -> int:
	if _family_count_cache_revision != _housing_cache_revision:
		_family_count_cache.clear()
		_family_count_cache_revision = _housing_cache_revision
	if not _family_count_cache.has(home):
		_family_count_cache[home] = _family_members(home).size()
	return _family_count_cache[home]


func _housing_vacancies() -> Dictionary[Building, int]:
	if _housing_vacancies_cache_revision != _housing_cache_revision:
		var vacancies: Dictionary[Building, int] = {}
		var reserved := _arrival_reservations()
		for entrance: Building in _modules_by_entrance:
			if entrance is Residential and entrance.kind() != Building.Kind.INFORMAL_HOME:
				var free_slots := entrance.group_capacity() - _family_count(entrance) - int(reserved.get(entrance, 0))
				if free_slots > 0:
					vacancies[entrance] = free_slots
		_housing_vacancies_cache = vacancies
		_housing_vacancies_cache_revision = _housing_cache_revision
	return _housing_vacancies_cache.duplicate()


func _arrival_reservations() -> Dictionary:
	var reserved := {}
	for arrival in _arrivals:
		var entrance: Building = _building_entrances.get(arrival.home)
		reserved[entrance] = int(reserved.get(entrance, 0)) + 1
	return reserved


func _reserve_arrival(home: Residential, slot: int) -> Arrival:
	var arrival := Arrival.new()
	arrival.home = home
	arrival.entrance = _building_entrances[home as Building]
	arrival.slot = slot
	arrival.family = _new_family()
	home.reserve_slot(slot)
	_arrivals.append(arrival)
	_invalidate_housing_caches()
	return arrival


func _add_arriving_member(arrival: Arrival, origin: Vector2, trip: Routes.Visit = null,
		forced_sex: Variant = null) -> Building.Inhabitant:
	var member := Building.Inhabitant.new()
	member.origin = Building.Inhabitant.Origin.OUTSIDE
	if forced_sex != null:
		member.assign_sex(int(forced_sex) as Building.Inhabitant.Sex)
	member.family = arrival.family
	member.color = arrival.home.color
	member.walked.connect(_trails.record_walk)
	member.walked_batch.connect(_trails.record_walk_batch)
	tram_demolished.connect(member.on_tram_demolished)
	member.city_exit = _external_connection.arrival_position()
	member.city_door = _external_connection.door_position()
	add_child(member)
	member.start_inbound(_routes, arrival.entrance, trip)
	member.global_position = origin
	if trip != null:
		member.start_border_arrival()
	member.reset_physics_interpolation()
	arrival.members.append(member)
	return member


func _update_arrivals(delta: float) -> void:
	for index in range(_arrivals.size() - 1, -1, -1):
		var arrival := _arrivals[index]
		var entrance: Building = _building_entrances[arrival.home as Building]
		if entrance != arrival.entrance:
			_update_arrival_entrance(arrival, entrance)
		for member in arrival.members:
			if arrival.waiting.has(member):
				continue
			member.update_inbound_entrance(entrance)
			if member.advance_inbound(delta):
				arrival.waiting[member] = true
				member.wait_for_arriving_family()
		if arrival.waiting.size() == arrival.members.size():
			_arrivals.remove_at(index)
			var bonus: Variant = _laws.active_value(CityLaws.WELCOME_BONUS)
			if bonus != null and int(bonus) > 0:
				arrival.family.balance += int(bonus)
				_economy.apply_law_balance(CityLaws.WELCOME_BONUS, -int(bonus))
			for member in arrival.members:
				tram_demolished.disconnect(member.on_tram_demolished)
				member.finish_inbound()
				var slot := arrival.slot if member == arrival.members[0] else arrival.home.vacant_slot()
				arrival.home.settle_arrival(member, slot)
			_invalidate_housing_caches()


func _update_arrival_entrance(arrival: Arrival, entrance: Building) -> void:
	if arrival.entrance == entrance:
		return
	arrival.entrance = entrance
	for member in arrival.members:
		if arrival.waiting.has(member):
			member.start_inbound(_routes, entrance)
			member.show()
		else:
			member.update_inbound_entrance(entrance)
	arrival.waiting.clear()


func _cancel_arrival(index: int) -> void:
	var arrival := _arrivals[index]
	_arrivals.remove_at(index)
	if arrival.admission_day == _day:
		_admitted_today -= arrival.members.size()
	arrival.home.release_reservation(arrival.slot)
	for member in arrival.members:
		member.remove_from_city()
	_invalidate_housing_caches()


func _update_clock() -> void:
	var minute := floori(_day_elapsed * MINUTES_PER_DAY / DAY_DURATION)
	_ui.update_clock(minute, (_day - 1) * MINUTES_PER_DAY + minute)
	var hour := _current_hour()
	var daylight := _daylight_at(hour)
	var dawn := smoothstep(5.0, 6.5, hour) * (1.0 - smoothstep(6.5, 8.0, hour))
	var dusk := smoothstep(18.0, 19.5, hour) * (1.0 - smoothstep(19.5, 21.0, hour))
	_daylight.color = NIGHT_LIGHT.lerp(Color.WHITE, daylight).lerp(DAWN_LIGHT, dawn * 0.65).lerp(DUSK_LIGHT, dusk * 0.68)
	var arc := clampf((hour - 5.0) / 16.0, 0.0, 1.0) * PI
	var direct := smoothstep(0.0, 0.85, daylight)
	var length_factor := 0.28 + 0.74 * (1.0 - sin(arc))
	_isometric.set_sun(Vector3(-cos(arc) * length_factor, -0.75 * length_factor, direct))
	_isometric.set_steam_time(_day_elapsed)
	_sky_material.set_shader_parameter(&"sky", Vector4(_day_elapsed, direct, dawn + dusk, daylight))
	_building_material.set_shader_parameter(&"night_window_light", 1.0 - daylight)
	# Las texturas nocturnas se reservan para la noche completa, de 21:00 a 05:00.
	var night := daylight <= 0.0
	if night != _isometric_night:
		_isometric_night = night
		_isometric.set_night(night)
		_refresh_isometric_night_occupancy()
	if not is_equal_approx(daylight, _headlight_daylight):
		_headlight_daylight = daylight
		for line: TramLine in _tram_lines.get_children():
			line.set_daylight(daylight)


func _current_hour() -> float:
	return _day_elapsed * HOURS_PER_DAY / DAY_DURATION


func _daylight_at(hour: float) -> float:
	return smoothstep(5.0, 8.0, hour) * (1.0 - smoothstep(18.0, 21.0, hour))


func _refresh_isometric_night_occupancy() -> void:
	for id in _entrance_occupancy.take_changed_entrances():
		if not is_instance_id_valid(id):
			continue
		var entrance := instance_from_id(id) as Building
		var occupied := _entrance_occupancy.occupant_count(entrance) > 0
		for tile: Building in _modules_by_entrance.get(entrance, {}):
			if _isometric.has_night_views(tile):
				_isometric.set_module_night_occupied(tile, occupied)


func _on_map_node_added(node: Node) -> void:
	if node is Building.Inhabitant and is_ancestor_of(node):
		_entrance_occupancy.track_resident(node)


func _on_map_node_removed(node: Node) -> void:
	if node is Building.Inhabitant:
		_entrance_occupancy.untrack_resident(node)


func _update_notifications() -> void:
	var warnings: Array[Dictionary] = []
	for shop in _shop_entrances:
		if shop.ran_out_today:
			warnings.append({
				"id": "stock:%d" % shop.get_instance_id(), "building": shop,
				"text": "Un Comercio ya ha vendido todo su stock hoy, eso puede dejar a ciertos habitantes sin la posibilidad de comprar comida o productos.",
			})
	if is_instance_valid(_government_house):
		var staff := _government_house.employment_service()
		if staff != null and staff.has_job_opening():
			var vacant := _government_house.staff_capacity - staff.assigned_jobs()
			warnings.append({
				"id": "governor_staff", "building": _government_house,
				"text": "Casa del gobernador · 1 puesto sin cubrir" if vacant == 1
					else "Casa del gobernador · %d puestos sin cubrir" % vacant,
			})
		var food := _government_house.food_stock
		if food < Building.Inhabitant.GOVERNOR_RESTOCK_THRESHOLD:
			var remaining := "Quedan %d raciones" % food
			if food == 0:
				remaining = "Despensa vacía"
			elif food == 1:
				remaining = "Queda 1 ración"
			warnings.append({
				"id": "governor_food", "building": _government_house,
				"text": "Casa del gobernador · %s" % remaining,
			})
	var housing_vacancies := 0
	for free_slots: int in _housing_vacancies().values():
		housing_vacancies += free_slots
	_ui.update_housing_vacancies(housing_vacancies)
	_ui.update_city_notifications(warnings)


func _process(delta: float) -> void:
	if _loading_city:
		return
	_update_physics_budget()
	_trails.process_pending()
	var suspects := _crime.active.keys()
	var suspect: Variant = suspects.front() if not suspects.is_empty() else null
	$MapCamera.follow_crime_suspect(suspect if is_instance_valid(suspect) else null)
	_update_overview()
	_update_pedestrian_batch(delta)
	_update_citizen_highlight()
	if _security_overlay.visible and _security_overlay_revision != _crime.security.revision:
		prepare_security_overlay()
	if _pollution.revision != _pollution_warning_revision:
		_pollution_warning_revision = _pollution.revision
		_update_pollution_warnings()
		_update_polluted_terrain()
	if _pollution_overlay.visible and _pollution_overlay_revision != _pollution.revision:
		prepare_pollution_overlay()
	if not get_tree().paused:
		_routes.refresh_frequent_visits(_day, _current_hour())
		_routes.process_route_requests()
	_ui.update_development_routes(_routes)
	var now := Time.get_ticks_usec()
	if now - _ui_refresh_last_usec >= UI_REFRESH_INTERVAL_USEC:
		_ui_refresh_last_usec = now
		if _ui.is_informal_families_open():
			_refresh_housing_families(Building.Kind.INFORMAL_HOME)
		_update_notifications()
		_ui.refresh_citizen_panel()
		_ui.refresh_society()
		if _ui.is_exterior_panel_open():
			_refresh_exterior_panel()
		_ui.refresh_security()
		_ui.refresh_pollution()
		if _isometric_night:
			_refresh_isometric_night_occupancy()
		if _selected_building != null:
			_refresh_building_details()
	var pointer := get_viewport().get_mouse_position()
	if _zoning_active():
		_update_zoning_preview(pointer)
	elif _build_tool.active:
		_update_build_preview(pointer)
	else:
		if _line_tool != LineTool.NONE:
			_update_line_preview(pointer)
		if not _show_zoned_lot_preview(pointer):
			_ui.set_build_cost_preview(pointer, -1)
	if _demolition_tool.active and not _session_menu_open:
		_demolition_tool.update_preview(pointer)


func prepare_security_overlay() -> void:
	_security_overlay_revision = _crime.security.revision
	for entrance: Building in _modules_by_entrance:
		_crime.security.building_security(entrance, _modules_by_entrance[entrance],
			_police.covers(entrance.global_position))


func prepare_pollution_overlay() -> void:
	_pollution_overlay_revision = _pollution.revision


func _update_polluted_terrain() -> void:
	var levels := _pollution.terrain_levels(_terrain_pollution_bounds)
	if _terrain_pollution_texture == null:
		_terrain_pollution_texture = ImageTexture.create_from_image(levels)
		_ground.material.set_shader_parameter(&"pollution_levels", _terrain_pollution_texture)
	else:
		_terrain_pollution_texture.update(levels)
	_courtyard_trees.queue_redraw()
	_isometric.update_park_tree_visibility(_pollution.terrain_is_bare)


func _update_pollution_warnings() -> void:
	for entrance: Building in _modules_by_entrance:
		if entrance is Residential:
			var pollution := _pollution.building_pollution(entrance)
			entrance._update_pollution_warning(pollution)


func _update_physics_budget() -> void:
	if _physics_frame_ticks > 0:
		var tick_usec := float(Time.get_ticks_usec() - _physics_frame_start) / _physics_frame_ticks
		_estimated_tick_usec = tick_usec if _estimated_tick_usec == 0.0 else lerpf(_estimated_tick_usec, tick_usec, 0.35)
		_physics_frame_ticks = 0
	if _estimated_tick_usec <= 0.0:
		return
	var steps := clampi(floori(PHYSICS_FRAME_BUDGET_USEC / _estimated_tick_usec), 1, _base_physics_steps)
	# Si se acumulan pisadas, deja más fotogramas para vaciar la cola de senderos.
	if _trails.pending_samples() > TRAIL_SAMPLE_BACKLOG:
		steps = 1
	Engine.max_physics_steps_per_frame = mini(steps, Engine.max_physics_steps_per_frame + 1)


func _update_overview() -> void:
	var overview: bool = $MapCamera.is_overview()
	if _overview == overview:
		return
	_overview = overview
	_atmosphere.visible = not overview
	_ground.material.set_shader_parameter(&"map_overview", overview)
	_building_material.set_shader_parameter(&"map_overview", overview)
	_courtyard_trees.visible = not overview
	_isometric.set_overview(overview)
	_trails.visible = not overview
	for line: TramLine in _tram_lines.get_children():
		line.set_overview(overview)

func _setup_pedestrian_batch(bounds: Rect2) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * PEDESTRIAN_QUAD_SIZE
	_walk_material = ShaderMaterial.new()
	_walk_material.shader = WalkShader
	_walk_material.set_shader_parameter(&"adult_age", float(Building.Inhabitant.ADULT_AGE))
	_walk_material.set_shader_parameter(&"quad_size", PEDESTRIAN_QUAD_SIZE)
	_walk_material.set_shader_parameter(&"walk_atlas", WalkAtlas)
	_walk_material.set_shader_parameter(&"woman_atlas", WomanAtlas)
	var basis := MapCamera.UNPROJECT
	_walk_material.set_shader_parameter(&"billboard_basis", Vector4(basis.x.x, basis.x.y, basis.y.x, basis.y.y))
	_general_walk_material = _walk_material.duplicate() as ShaderMaterial
	_general_walk_material.set_shader_parameter(&"interpolate_position", true)
	_general_walk_material.set_shader_parameter(&"world_billboard_x", global_transform.basis_xform(basis.x))
	_pedestrian_batch = PedestrianBatch.new(quad, bounds, _general_walk_material, basis)
	_pedestrian_batch.interpolated = true
	var instance := _pedestrian_batch.instance
	instance.z_index = _buildings.z_index
	add_child(instance)
	move_child(instance, _buildings.get_index() + 1)
	var projected_bounds := MapCamera.PROJECTION * bounds
	_pedestrian_depth_bounds = projected_bounds.grow(projected_bounds.size.y)


func _update_pedestrian_batch(delta: float) -> void:
	var previously_used := _pedestrian_depth_used
	_pedestrian_depth_used = 0
	_pedestrian_depth_batches.clear()
	if _overview:
		_pedestrian_batch.instance.hide()
	else:
		var paused := get_tree().paused
		if not paused:
			_walk_time = fposmod(_walk_time + delta, WALK_FRAME_DURATION * 4.0)
			var frame := int(_walk_time / WALK_FRAME_DURATION)
			if frame != _walk_frame:
				_walk_frame = frame
				_walk_material.set_shader_parameter(&"walk_frame", float(frame))
				_general_walk_material.set_shader_parameter(&"walk_frame", float(frame))
		var view := (get_canvas_transform().affine_inverse() * get_viewport_rect()).grow(PEDESTRIAN_QUAD_SIZE * 2.0)
		var tick := Engine.get_physics_frames()
		var fraction := 1.0 if paused else Engine.get_physics_interpolation_fraction()
		_general_walk_material.set_shader_parameter(&"step_fraction", fraction)
		if _pedestrian_batch_needs_refresh(view, tick):
			_refresh_pedestrian_batches(view, tick, fraction)
		else:
			var rebuild := false
			for person in _pedestrian_near_buildings:
				var point := person.visual_position(tick, fraction)
				var in_foreground := _append_foreground_pedestrian(person, point, tick)
				if in_foreground and not _pedestrian_in_foreground.has(person):
					_pedestrian_in_foreground[person] = true
					rebuild = true
				elif not in_foreground and _pedestrian_in_foreground.erase(person):
					rebuild = true
			if rebuild:
				_publish_general_pedestrians(tick)
		_pedestrian_batch.instance.show()
	for index in _pedestrian_depth_used:
		var batch := _pedestrian_depth_pool[index]
		batch.publish()
		batch.instance.show()
	for index in range(_pedestrian_depth_used, previously_used):
		_pedestrian_depth_pool[index].instance.hide()


func _pedestrian_batch_needs_refresh(view: Rect2, tick: int) -> bool:
	return tick != _pedestrian_batch_tick or _routes.pedestrian_view.revision != _pedestrian_view_revision \
			or _isometric.pedestrian_occlusion_revision != _pedestrian_occlusion_revision \
			or not _pedestrian_batch_view.encloses(view)


func _refresh_pedestrian_batches(view: Rect2, tick: int, fraction: float) -> void:
	if not _pedestrian_batch_view.encloses(view):
		_pedestrian_batch_view = view.grow(PEDESTRIAN_QUAD_SIZE)
	_pedestrian_batch_tick = tick
	_pedestrian_view_revision = _routes.pedestrian_view.revision
	_pedestrian_occlusion_revision = _isometric.pedestrian_occlusion_revision
	_pedestrian_candidates.clear()
	_pedestrian_near_buildings.clear()
	_pedestrian_in_foreground.clear()
	_pedestrian_batch.count = 0
	var to_map := global_transform.affine_inverse()
	for person: Building.Inhabitant in _routes.pedestrian_view.candidates(_pedestrian_batch_view):
		if person.is_queued_for_deletion():
			continue
		var step := person.visual_positions(tick)
		var start := Vector2(step.x, step.y)
		var end := Vector2(step.z, step.w)
		if not _pedestrian_batch_view.intersects(Rect2(start, end - start).abs(), true):
			continue
		_pedestrian_candidates.append(person)
		if start == end:
			if _append_foreground_pedestrian(person, start, tick):
				_pedestrian_near_buildings.append(person)
				_pedestrian_in_foreground[person] = true
				continue
		elif _isometric.pedestrian_step_may_be_in_foreground(start, end):
			_pedestrian_near_buildings.append(person)
			if _append_foreground_pedestrian(person, start.lerp(end, fraction), tick):
				_pedestrian_in_foreground[person] = true
				continue
		_append_pedestrian(_pedestrian_batch, person, to_map * start, tick, to_map.basis_xform(end - start))
	_pedestrian_batch.publish()


func _append_foreground_pedestrian(person: Building.Inhabitant, point: Vector2, tick: int) -> bool:
	var projected := MapCamera.PROJECTION * point
	var depth := _isometric.pedestrian_foreground_depth(point, projected)
	if depth == -INF:
		return false
	var batch := _pedestrian_depth_batch(depth)
	_append_pedestrian(batch, person, projected - batch.instance.position, tick)
	return true


func _publish_general_pedestrians(tick: int) -> void:
	_pedestrian_batch.count = 0
	var to_map := global_transform.affine_inverse()
	for person in _pedestrian_candidates:
		if _pedestrian_in_foreground.has(person):
			continue
		var step := person.visual_positions(tick)
		var start := Vector2(step.x, step.y)
		var displacement := Vector2(step.z, step.w) - start
		_append_pedestrian(_pedestrian_batch, person, to_map * start, tick, to_map.basis_xform(displacement))
	_pedestrian_batch.publish()


func _append_pedestrian(batch: PedestrianBatch, person: Building.Inhabitant, point: Vector2,
		tick: int, step := Vector2.ZERO) -> void:
	var phase_and_atlas := ((person.get_instance_id() >> 2) & 3) + int(person.sex) * 4
	batch.append(point, person.age, person.visual_facing(tick), phase_and_atlas,
			person.visual_uniform_variant(), step)


func _pedestrian_depth_batch(depth: float) -> PedestrianBatch:
	var batch: PedestrianBatch = _pedestrian_depth_batches.get(depth)
	if batch != null:
		return batch
	if _pedestrian_depth_used == _pedestrian_depth_pool.size():
		batch = PedestrianBatch.new(_pedestrian_batch.mesh.mesh, _pedestrian_depth_bounds,
				_walk_material, Transform2D.IDENTITY, 8)
		_isometric.add_child(batch.instance)
		_pedestrian_depth_pool.append(batch)
	else:
		batch = _pedestrian_depth_pool[_pedestrian_depth_used]
	batch.count = 0
	# Comparte el orden Y de los edificios, justo después del último sprite superpuesto.
	batch.instance.position.y = depth + 0.125
	_pedestrian_depth_batches[depth] = batch
	_pedestrian_depth_used += 1
	return batch


func _draw_courtyards(bounds: Rect2) -> void:
	if _courtyard_geometry_dirty:
		_rebuild_courtyard_lawn(bounds)
		_courtyard_geometry_dirty = false
	_courtyard_trees.queue_redraw()
	for park: Park in _parks.get_children():
		_courtyards.draw_rect(Park.footprint(park.position), park.modulate)
	for strip in _courtyard_lawn:
		_courtyards.draw_rect(strip, Color.WHITE)


func _rebuild_courtyard_lawn(bounds: Rect2) -> void:
	_courtyard_lawn.clear()
	var footprints: Array[Rect2] = []
	# El margen representa el exterior incluso junto al borde del mapa.
	bounds = bounds.grow(1.0)
	var levels: Array[float] = [bounds.position.y, bounds.end.y]
	for tile in _buildings.get_children():
		if tile is Building and not tile.is_queued_for_deletion():
			var footprint := Building.module_footprint(tile.position, tile.kind())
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
			_courtyard_lawn.append(strips[index])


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
				if _courtyard_contains(canopy_bounds) and not _construction.overlaps_park(canopy_bounds) \
						and not _pollution.terrain_is_bare(_courtyard_trees.to_global(center)) \
						and not _construction.overlaps_street(Rect2(
							_courtyard_trees.to_global(canopy_bounds.position), canopy_bounds.size)):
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
	_isometric.draw_courtyard_tree_shadow(_courtyard_trees, center)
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


func _draw_zoned_lots() -> void:
	for location: Vector2 in _construction.zoned_lots:
		var lot: Dictionary = _construction.zoned_lots[location]
		_zoned_lots_layer.draw_rect(Building.module_footprint(location, lot.kind), _zoning_color(lot.kind))


func _draw_build_grid() -> void:
	var bounds := _construction_bounds
	var lines := PackedVector2Array()
	var spacing := BuildTool.GRID_SPACING
	var offset := 0.0
	if _zoning_active():
		spacing = Building.MODULE_SIZE
		offset = spacing * 0.5
		bounds = bounds.grow(-offset)
	elif _build_tool.active:
		if _build_tool.placing_street:
			bounds = _map_bounds
		elif not _build_tool.placing_park:
			bounds = _construction.building_bounds(_build_tool.kind)
			if Building.is_security_module(_build_tool.kind):
				spacing = Building.SECURITY_MODULE_SIZE
	var x := (floorf((bounds.position.x - offset) / spacing) + 1.0) * spacing + offset
	while x < bounds.end.x:
		lines.append(Vector2(x, bounds.position.y))
		lines.append(Vector2(x, bounds.end.y))
		x += spacing
	var y := (floorf((bounds.position.y - offset) / spacing) + 1.0) * spacing + offset
	while y < bounds.end.y:
		lines.append(Vector2(bounds.position.x, y))
		lines.append(Vector2(bounds.end.x, y))
		y += spacing
	var width: float = BUILD_GRID_WIDTH / $MapCamera.zoom.x
	_build_grid.draw_multiline(lines, BUILD_GRID_COLOR, width, true)
	_build_grid.draw_rect(bounds, BUILD_GRID_COLOR, false, width, true)
	if _removing_zoning and _construction.zoned_lots.has(_zoning_preview_location):
		var lot: Dictionary = _construction.zoned_lots[_zoning_preview_location]
		var footprint := Building.module_footprint(_zoning_preview_location, lot.kind)
		_build_grid.draw_rect(footprint, Color("#A62C22"), false, width * 2.0)
	if _zoning_kind >= 0 and _zoning_preview_price >= 0 and not _construction.zoned_lots.has(_zoning_preview_location):
		var kind := _zoning_kind as Building.Kind
		_build_grid.draw_rect(Building.module_footprint(_zoning_preview_location, kind), _zoning_color(kind), false, width * 2.0)


func _update_construction_mode() -> void:
	var active := _is_construction_mode_active()
	_ui.set_construction_mode_active(active)
	_isometric.set_build_mode_dim(_build_tool.active)
	if active:
		_ui.close_building_panel()
		_ui.close_citizen_panel()
	_build_grid.visible = active
	_build_grid.queue_redraw()
	_ui.set_build_capacity_hint(_build_tool.active and not _build_tool.placing_park, _build_tool.kind,
		_build_tool.placing_street, _build_tool.active and _build_tool.placing_park,
		_build_tool.pedestrian_street)
	_update_simulation_pause()


func _set_simulation_paused(paused: bool) -> void:
	_simulation_paused = paused
	_update_simulation_pause()


func _update_simulation_pause() -> void:
	get_tree().paused = _governor_killed or _loading_city or _simulation_paused \
		or _session_menu_open or _ui.is_building_intro_open() or _is_construction_mode_active()


func _is_construction_mode_active() -> bool:
	return _zoning_active() or _build_tool.active or _line_tool != LineTool.NONE or _demolition_tool.active


func _zoning_active() -> bool:
	return _zoning_kind >= 0 or _removing_zoning


func _start_zoning(kind: Building.Kind) -> void:
	if _current_land_price() < 0 or _population < int(Building.HOUSING_MIN_POPULATION.get(kind, 0)):
		_finish_zoning()
		_ui.set_zoning_inactive()
		return
	_activate_zoning(kind, false)


func _start_zoning_removal() -> void:
	_activate_zoning(-1, true)


func _unlock_zoning() -> void:
	_zoning_unlocked = true
	_ui.unlock_zoning()


func _activate_zoning(kind: int, removing: bool) -> void:
	if not _zoning_unlocked:
		return
	_cancel_patrol_edit()
	_set_line_tool(LineTool.NONE)
	_set_bulldozer_mode(false)
	_finish_placement()
	_zoning_kind = kind
	_removing_zoning = removing
	_zoning_preview_location = Vector2.INF
	_zoning_preview_price = -1
	_update_construction_mode()


func _finish_zoning() -> void:
	if not _zoning_active():
		return
	_zoning_kind = -1
	_removing_zoning = false
	_ui.set_zoning_inactive()
	_ui.set_build_cost_preview(Vector2.ZERO, -1)
	_update_construction_mode()


func _zoning_color(kind: Building.Kind) -> Color:
	return Building.ZONING_COLORS[kind]


func _current_land_price() -> int:
	var per_capita := _economy.annual_gdp_per_capita()
	return roundi(3.0 * per_capita) if is_finite(per_capita) else -1


func _zoning_position(pointer: Vector2) -> Vector2:
	return _map_position(pointer).snapped(Vector2.ONE * Building.MODULE_SIZE)


func _show_zoned_lot_preview(pointer: Vector2) -> bool:
	if _construction.zoned_lots.is_empty() or not get_viewport_rect().has_point(pointer):
		return false
	var lot: Dictionary = _construction.zoned_lots.get(_zoning_position(pointer), {})
	if lot.is_empty() or _ui.covers_pointer(pointer):
		return false
	_ui.show_zoned_lot_preview(pointer, lot.kind, lot.price)
	return true


func _update_zoning_preview(pointer: Vector2) -> void:
	if _ui.covers_pointer(pointer):
		if _zoning_preview_location.is_finite():
			_zoning_preview_location = Vector2.INF
			_zoning_preview_price = -1
			_build_grid.queue_redraw()
		_ui.set_build_cost_preview(pointer, -1)
		return
	var location := _zoning_position(pointer)
	if location != _zoning_preview_location:
		_zoning_preview_location = location
		_zoning_preview_price = -1
		var lot: Dictionary = _construction.zoned_lots.get(location, {})
		if not _removing_zoning and lot.is_empty() \
				and _construction.zoned_building_turns(location, _zoning_kind as Building.Kind, false) >= 0:
			_zoning_preview_price = _current_land_price()
		_build_grid.queue_redraw()
	if not _show_zoned_lot_preview(pointer):
		_ui.set_build_cost_preview(pointer, _zoning_preview_price, "Precio de venta")


func _zone_lot(pointer: Vector2) -> void:
	var location := _zoning_position(pointer)
	if _removing_zoning:
		if _construction.zoned_lots.erase(location):
			_zoned_lots_layer.queue_redraw()
			_build_grid.queue_redraw()
		return
	var kind := _zoning_kind as Building.Kind
	var price := _current_land_price()
	if price < 0 or _population < int(Building.HOUSING_MIN_POPULATION.get(kind, 0)) \
			or _construction.zoned_lots.has(location) \
			or _construction.zoned_building_turns(location, kind, false) < 0:
		return
	_construction.zoned_lots[location] = {"kind": kind, "price": price}
	_zoned_lots_layer.queue_redraw()
	_build_grid.queue_redraw()


func _sell_zoned_lots() -> void:
	if _construction.zoned_lots.is_empty():
		return
	var buyers: Array[Building.Inhabitant] = []
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if resident.family != null and resident.age >= Building.Inhabitant.ADULT_AGE and not resident.is_queued_for_deletion() \
				and not resident.is_leaving_city() and not resident.is_in_prison():
			buyers.append(resident)
	for location: Vector2 in _construction.zoned_lots.keys():
		var lot: Dictionary = _construction.zoned_lots[location]
		var buyer: Building.Inhabitant
		for candidate in buyers:
			if candidate.money >= lot.price and (buyer == null or candidate.money > buyer.money):
				buyer = candidate
		if buyer == null:
			continue
		var kind: Building.Kind = lot.kind
		var turns := _construction.zoned_building_turns(location, kind)
		if turns < 0:
			continue
		var variant := randi() % IsometricBuildings.variant_count(kind)
		var building := _instantiate_building(kind, location, turns, variant)
		building.private_property = true
		building.property_owner = buyer
		_register_building(building, true)
		if building is Commerce:
			building.inventory += Commerce.STOCK_PER_MODULE
		_construction.zoned_lots.erase(location)
		_zoned_lots_layer.queue_redraw()
		buyer.money -= int(lot.price)
		_economy.change_money(int(lot.price))


func _repurchase_selected_property() -> void:
	var building := _selected_building
	if not is_instance_valid(building) or not building.private_property:
		return
	var price := _current_land_price()
	if price < 0 or not _economy.can_afford(price):
		return
	building.credit_property_owner(price)
	building.private_property = false
	building.property_owner = null
	building.estate_balance = 0
	_economy.change_money(-price)
	_refresh_building_details()


func _select_build_kind(kind: Building.Kind) -> void:
	if not _can_build_kind(kind):
		return
	_build_tool.start(kind)
	_activate_placement()


func _can_build_kind(kind: Building.Kind) -> bool:
	return kind != Building.Kind.INFORMAL_HOME \
		and (kind != Building.Kind.CENTRAL_BANK or not _has_central_bank) \
		and (kind != Building.Kind.GOVERNMENT_HOUSE or not _has_government_house) \
		and (kind != Building.Kind.RESIDENTIAL or _population >= Building.MEDIUM_DENSITY_MIN_POPULATION) \
		and (kind != Building.Kind.HIGH_DENSITY_RESIDENTIAL or _population >= Building.HIGH_DENSITY_MIN_POPULATION) \
		and _economy.can_afford(_economy.indexed_price(Building.construction_cost(kind)))


func _set_central_bank_built(built: bool) -> void:
	_has_central_bank = built
	_economy.bank_available = built
	if not built:
		_economy.cancel_commitment()
	_ui.set_central_bank_built(built)


func _set_government_house_built(built: bool) -> void:
	_has_government_house = built
	_ui.set_government_house_built(built)


func _select_park() -> void:
	if not _economy.can_afford(_economy.indexed_price(Park.CONSTRUCTION_COST)):
		return
	_build_tool.start_park()
	_activate_placement()


func _select_cobblestone_street(pedestrian := false) -> void:
	if not _economy.can_afford(_economy.indexed_price(CobblestoneStreet.CONSTRUCTION_COST)):
		return
	_build_tool.start_street(pedestrian)
	_activate_placement()


func _activate_placement() -> void:
	_finish_zoning()
	_cancel_patrol_edit()
	_cancel_build_drag()
	_set_line_tool(LineTool.NONE)
	_set_bulldozer_mode(false)
	_build_tool.update_preview(get_viewport().get_mouse_position())


func _map_position(viewport_position: Vector2) -> Vector2:
	return _buildings.get_global_transform_with_canvas().affine_inverse() * viewport_position


func _set_line_tool(tool: LineTool) -> void:
	if tool != LineTool.NONE:
		_finish_zoning()
		_cancel_patrol_edit()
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
	if tool != LineTool.NONE:
		_line_origin.color = TramLine.TRACK_COLOR
		_line_preview.width = TramLine.TRACK_WIDTH
		_line_preview.default_color = Color(TramLine.TRACK_COLOR, 0.65)
		_line_draft.width = TramLine.TRACK_WIDTH
		_line_draft.default_color = Color(TramLine.TRACK_COLOR, 0.85)
		_set_bulldozer_mode(false)
		_finish_placement()
	_update_construction_mode()


func _on_tram_tool_toggled(enabled: bool) -> void:
	_toggle_line_tool(LineTool.TRAM, enabled)


func _toggle_line_tool(tool: LineTool, enabled: bool) -> void:
	if enabled:
		_set_line_tool(tool)
	elif _line_markers.size() >= 2:
		_finish_line()
	else:
		_set_line_tool(LineTool.NONE)


func _on_build_tab_changed(_tab: int) -> void:
	if _line_tool != LineTool.NONE:
		_set_line_tool(LineTool.NONE)
	if _build_tool.active:
		_finish_placement()


func _set_bulldozer_mode(enabled: bool) -> void:
	if enabled:
		_finish_zoning()
		_cancel_patrol_edit()
	_demolition_tool.set_active(enabled)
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
		_set_line_prompt("Añade una parada")
		return
	var points := _line_path_to(point, true)
	if points.is_empty():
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
	_set_line_prompt("Finalizar línea")


func _set_line_prompt(prompt: String) -> void:
	_ui.set_tram_prompt(prompt)


func _finish_line() -> void:
	var container := _tram_lines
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

	if _line_tool == LineTool.TRAM and not connected.is_empty() and not _tram_turns_allowed(points):
		_ui.set_tram_active(true)
		_set_line_prompt("Unión inválida (máx. 30°)")
		return

	_flush_walking_batches(_walking_tick + 1)
	if connected.is_empty():
		if not _tram_platforms_fit(points, _line_markers):
			return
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
	if not _tram_platforms_fit(points, stops):
		return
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


func _tram_platforms_fit(points: PackedVector2Array, stops: PackedInt32Array) -> bool:
	var local_transform := _buildings.global_transform.affine_inverse()
	for platform in TramLine.platform_transforms(points, stops):
		var bounds := local_transform * (platform * TramLine.PLATFORM_BOUNDS)
		if not _construction.overlaps_zoning(bounds):
			continue
		for location: Vector2 in _construction.zoned_lots:
			var footprint := _buildings.global_transform * Building.module_footprint(location, Building.Kind.LOW_DENSITY_RESIDENTIAL)
			if TramLine.platform_intersects(platform, footprint):
				_set_line_prompt("Un andén ocupa un solar en venta")
				return false
	for index in range(1, points.size()):
		var segment_bounds := Rect2(points[index - 1], Vector2.ZERO).expand(points[index]).grow(TramLine.CLEARANCE)
		if not _construction.overlaps_zoning(local_transform * segment_bounds):
			continue
		for location: Vector2 in _construction.zoned_lots:
			var footprint := _buildings.global_transform * Building.module_footprint(location, Building.Kind.LOW_DENSITY_RESIDENTIAL)
			if Routes.segment_intersects_area(points[index - 1], points[index], footprint.grow(TramLine.CLEARANCE)):
				_set_line_prompt("El trazado cruza un solar en venta")
				return false
	if TramLine.platforms_fit(points, stops, _ground.global_transform * _construction_bounds):
		return true
	_ui.set_tram_active(true)
	_set_line_prompt("Aleja las paradas del límite de construcción")
	return false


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


func _add_cobblestone_street(location: Vector2, turns: int, pedestrian := false) -> CobblestoneStreet:
	var module := CobblestoneStreet.new()
	module.pedestrian = pedestrian
	module.position = location
	module.turns = turns
	_cobblestone_streets.add_child(module)
	_isometric.streets.add_module(module)
	var footprint := CobblestoneStreet.footprint(module.global_position)
	_routes.add_street_area(footprint, pedestrian)
	_police.routes.add_street_area(footprint, pedestrian)
	_track_routes.add_building(module, footprint, false)
	return module


func _remove_cobblestone_street(module: CobblestoneStreet) -> void:
	_routes.remove_street_area(CobblestoneStreet.footprint(module.global_position), module.pedestrian)
	_police.routes.remove_street_area(CobblestoneStreet.footprint(module.global_position), module.pedestrian)
	_track_routes.remove_building(module)
	_isometric.streets.remove_module(module)
	_cobblestone_streets.remove_child(module)
	module.queue_free()


func _add_tram(number: int, points: PackedVector2Array, stops: PackedInt32Array) -> TramLine:
	var tram := TramLine.new()
	tram.rider_mesh = _pedestrian_batch.mesh.mesh
	tram.rider_material = _walk_material
	tram.line_number = number
	tram.ticket_sold.connect(_economy.collect_ticket)
	tram.capacity_changed.connect(_update_tram_maintenance)
	_tram_lines.add_child(tram)
	tram.configure(points, stops)
	tram.set_overview(_overview)
	tram.set_daylight(_daylight_at(_current_hour()))
	_routes.add_tram_line(tram)
	_line_node_cells.erase(LineTool.TRAM)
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
		_economy.law_balance_today,
		_economy.law_balance_yesterday,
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
		line_distance = minf(line_distance, line.wagon_distance_squared(point))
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
	return _track_routes


func _line_position(pointer: Vector2) -> Vector2:
	var snapped_node := _nearest_line_node(pointer)
	if snapped_node.is_finite():
		return snapped_node
	return _line_grid_position(pointer)


func _nearest_line_node(pointer: Vector2) -> Vector2:
	if not _line_node_cells.has(_line_tool):
		_rebuild_line_node_cells()
	var cells := _line_node_cells[_line_tool]
	var routes := _active_line_routes()
	var canvas_transform := get_canvas_transform()
	var radius := Vector2.ONE * LINE_NODE_SNAP_RADIUS
	var world_area := canvas_transform.affine_inverse() * Rect2(pointer - radius, radius * 2.0)
	var first := Vector2i((world_area.position / LINE_NODE_CELL_SIZE).floor())
	var last := Vector2i((world_area.end / LINE_NODE_CELL_SIZE).floor())
	var closest := Vector2.INF
	var closest_distance := LINE_NODE_SNAP_RADIUS * LINE_NODE_SNAP_RADIUS
	var closest_order := -1
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var cell := Vector2i(x, y)
			if not cells.has(cell):
				continue
			var points: Dictionary = cells[cell]
			for point: Vector2 in points:
				var distance := pointer.distance_squared_to(canvas_transform * point)
				var order: int = points[point]
				var is_closer := distance < closest_distance
				var wins_tie := distance == closest_distance and closest_order >= 0 and order < closest_order
				if (is_closer or wins_tie) and routes.is_walkable(point):
					closest = point
					closest_distance = distance
					closest_order = order
	return closest


func _rebuild_line_node_cells() -> void:
	var container := _tram_lines
	var cells: Dictionary[Vector2i, Dictionary] = {}
	var order := 0
	for line in container.get_children():
		for point: Vector2 in line.segments():
			var cell := Vector2i((point / LINE_NODE_CELL_SIZE).floor())
			if not cells.has(cell):
				cells[cell] = {}
			if not cells[cell].has(point):
				cells[cell][point] = order
				order += 1
	_line_node_cells[_line_tool] = cells


func _line_grid_position(pointer: Vector2) -> Vector2:
	var map_position := _map_position(pointer)
	return _buildings.to_global(BuildTool.snap_to_grid(map_position))


func _line_path_to(destination: Vector2, show_error := false) -> PackedVector2Array:
	var origin := _line_points[-1]
	var points := PackedVector2Array()
	if origin.distance_to(destination) >= MIN_LINE_LENGTH:
		points = _active_line_routes().find_path(origin, destination)
	if points.is_empty():
		if show_error and _line_markers.size() < 2:
			_set_line_prompt("Elige otra parada")
		return points
	if _line_tool == LineTool.TRAM:
		var incoming := Vector2.ZERO
		for index in range(_line_points.size() - 2, -1, -1):
			incoming = origin - _line_points[index]
			if incoming != Vector2.ZERO:
				break
		if not _tram_turns_allowed(points, incoming):
			if show_error:
				_set_line_prompt("Giro máximo de 30°")
			return PackedVector2Array()
	return points


func _tram_turns_allowed(points: PackedVector2Array, incoming := Vector2.ZERO) -> bool:
	for index in range(1, points.size()):
		var outgoing := points[index] - points[index - 1]
		if outgoing == Vector2.ZERO:
			continue
		if incoming != Vector2.ZERO:
			var turn := absf(incoming.angle_to(outgoing))
			if turn > MAX_TRAM_TURN and not is_equal_approx(turn, MAX_TRAM_TURN):
				return false
		incoming = outgoing
	return true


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
	var color := TramLine.TRACK_COLOR
	_line_snap_marker.draw_arc(Vector2.ZERO, 10.0, 0.0, TAU, 32, color, 2.0, true)


func _input(event: InputEvent) -> void:
	if _loading_city or _session_menu_open or not _is_construction_mode_active():
		return
	if _zoning_active() and event.is_action_pressed("ui_cancel"):
		_finish_zoning()
		get_viewport().set_input_as_handled()
		return
	if _build_tool.dragging and event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_release_build_drag(event.position)
		get_viewport().set_input_as_handled()
		return
	if _demolition_tool.dragging:
		if event is InputEventMouseMotion:
			_demolition_tool.update_preview(event.position)
		elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_demolish_targets(_demolition_tool.release_drag(event.position))
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if _ui.development_panel_covers_pointer(event.position):
			return
		if _zoning_active():
			_finish_zoning()
		elif _build_tool.active:
			_finish_placement()
		elif _demolition_tool.active:
			_set_bulldozer_mode(false)
		else:
			_set_line_tool(LineTool.NONE)
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _loading_city or _session_menu_open:
		return
	if _patrol_editing and event.is_action_pressed("ui_cancel"):
		edit_patrol_route("Cancelar")
		get_viewport().set_input_as_handled()
		return
	if _build_tool.handle_rotation(event):
		get_viewport().set_input_as_handled()
	elif _line_tool != LineTool.NONE and _line_markers.size() >= 2 and event.is_action_pressed("ui_accept"):
		_finish_line()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _ui.covers_pointer(event.position):
			return
		if _patrol_editing:
			_add_patrol_point(_buildings.to_global(_map_position(event.position)))
		elif _line_tool != LineTool.NONE:
			_select_line_point(_line_position(event.position))
		elif _demolition_tool.active:
			_demolition_tool.begin_drag(event.position)
		elif _build_tool.active:
			_build_tool.begin_drag(event.position)
		elif _zoning_active():
			_zone_lot(event.position)
		else:
			var point := _buildings.to_global(_map_position(event.position))
			if _external_connection.contains_point(point):
				_ui.open_exterior_panel()
				_refresh_exterior_panel()
				get_viewport().set_input_as_handled()
				return
			var closed_exterior: bool = _ui.close_exterior_panel()
			var isometric := _isometric.module_at(point)
			var citizen := _citizen_at(event.position) if isometric == null else null
			if citizen != null:
				_ui.open_citizen_panel(citizen)
				get_viewport().set_input_as_handled()
				return
			var closed_citizen: bool = _ui.close_citizen_panel()
			var building := isometric if isometric != null else _building_at(point)
			if building != null:
				_clear_building_selection()
				_selected_building = building
				_set_building_highlight(_building_entrances[building], true)
				_ui.open_building_panel()
				_refresh_building_details()
				if building.kind() == Building.Kind.CENTRAL_BANK:
					_ui.close_tram_panel()
					_ui.open_economy()
				if building.kind() == Building.Kind.GOVERNMENT_HOUSE:
					_ui.close_tram_panel()
			else:
				var line := _tram_line_at(event.position)
				if line == null:
					var closed_building: bool = _ui.close_building_panel()
					var closed_tram: bool = _ui.close_tram_panel()
					if closed_building or closed_tram or closed_citizen or closed_exterior:
						get_viewport().set_input_as_handled()
					return
				_ui.open_tram_panel(line)
		get_viewport().set_input_as_handled()


func _refresh_exterior_panel() -> void:
	_ui.update_exterior_details(_external_connection.profile, _laws, _admitted_today, _arrivals.size())


func _select_citizen(citizen: Building.Inhabitant) -> void:
	_selected_citizen = citizen
	$MapCamera.follow_citizen(citizen)
	_update_citizen_highlight()


func _update_citizen_highlight() -> void:
	var selected := is_instance_valid(_selected_citizen) and not _selected_citizen.is_queued_for_deletion()
	_citizen_highlight.visible = selected
	if not selected:
		return
	var fraction := Engine.get_physics_interpolation_fraction() if not get_tree().paused else 1.0
	_citizen_highlight.global_position = _selected_citizen.visual_position(Engine.get_physics_frames(), fraction)
	_citizen_highlight.scale = Vector2.ONE * maxf(1.0, 1.4 / $MapCamera.zoom.x)


func _draw_citizen_highlight() -> void:
	var center := Vector2(0, -0.5)
	_citizen_highlight.draw_arc(center, 6.0, 0.0, TAU, 32, Color("#24364a"), 2.8, true)
	_citizen_highlight.draw_arc(center, 6.0, 0.0, TAU, 32, CITIZEN_HIGHLIGHT_COLOR, 1.3, true)


func _citizen_at(viewport_position: Vector2) -> Building.Inhabitant:
	if $MapCamera.is_overview():
		return null
	var closest: Building.Inhabitant
	var closest_distance := INF
	var tick := Engine.get_physics_frames()
	var fraction := Engine.get_physics_interpolation_fraction() if not get_tree().paused else 1.0
	var canvas := get_canvas_transform()
	var zoom: float = canvas.x.length()
	for citizen: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if not citizen.is_visible_in_tree() or citizen.is_queued_for_deletion():
			continue
		var feet_screen: Vector2 = canvas * citizen.visual_position(tick, fraction)
		# El sprite se dibuja por encima de los pies: el quad de 14 px se desplaza 6 px hacia arriba
		# en el shader. El área de clic se centra en el cuerpo, no en los pies, y cubre todo el sprite.
		var center := feet_screen + Vector2(0.0, -6.0 * zoom)
		var radius: float = maxf(8.0, 7.0 * zoom)
		var distance := viewport_position.distance_squared_to(center)
		if distance <= radius * radius and distance < closest_distance:
			closest = citizen
			closest_distance = distance
	return closest


func _building_at(point: Vector2) -> Building:
	for candidate in _buildings.get_children():
		if candidate is Building and Geometry2D.is_point_in_polygon(candidate.to_local(point), candidate.polygon):
			return candidate
	return null


func _can_demolish_building(building: Building) -> bool:
	if building.private_property or not building.can_player_demolish():
		return false
	var entrance: Building = _building_entrances.get(building)
	if entrance is Residential:
		for resident: Building.Inhabitant in _residents_at_home(entrance):
			if resident.is_in_prison():
				return false
	return true


func _demolishable_module_at(point: Vector2) -> Polygon2D:
	var building := _isometric.module_at(point)
	if building == null:
		building = _building_at(point)
	if building != null:
		return building if _can_demolish_building(building) else null
	for park: Park in _parks.get_children():
		if Geometry2D.is_point_in_polygon(park.to_local(point), park.polygon):
			return park
	return _isometric.streets.module_at(point)


func _clear_building_selection() -> void:
	var entrance: Building = _building_entrances.get(_selected_building)
	if entrance != null:
		_set_building_highlight(entrance, false)
	_selected_building = null
	_cancel_patrol_edit()


func _selected_police_station() -> PoliceStation:
	return _building_entrances.get(_selected_building) as PoliceStation


func _cancel_patrol_edit() -> void:
	_patrol_editing = false
	_patrol_closed = false
	_patrol_draft.clear()
	_patrol_draft_segments.clear()
	_patrol_draft_revision = -1
	_patrol_message = ""
	_patrol_overlay.queue_redraw()


func edit_patrol_route(action: String) -> void:
	var station := _selected_police_station()
	if station == null:
		return
	_patrol_message = ""
	match action:
		"Trazar ruta", "Editar ruta":
			_finish_zoning()
			_set_line_tool(LineTool.NONE)
			_set_bulldozer_mode(false)
			_finish_placement()
			_patrol_editing = true
			_patrol_draft = station.patrol_points.duplicate()
			_patrol_closed = not _patrol_draft.is_empty()
		"Deshacer punto":
			if not _patrol_draft.is_empty():
				_patrol_closed = false
				_patrol_draft.resize(_patrol_draft.size() - 1)
		"Cerrar circuito":
			if _patrol_draft.size() >= 2:
				_patrol_closed = true
		"Guardar ruta":
			_refresh_patrol_draft()
			if _patrol_closed and _blocked_patrol_segment(_patrol_draft_segments) < 0:
				if _police.patrol_segment(Routes.access_point(station), _patrol_draft[0]).is_empty() \
						and not Routes.access_point(station).is_equal_approx(_patrol_draft[0]):
					_patrol_message = "La comisaría no puede acceder al circuito."
				else:
					_police.set_patrol_circuit(station, _patrol_draft)
					_cancel_patrol_edit()
		"Cancelar":
			_cancel_patrol_edit()
		"Eliminar ruta":
			_police.set_patrol_circuit(station, PackedVector2Array())
			_cancel_patrol_edit()
	_patrol_draft_revision = -1
	_refresh_building_details()


func _add_patrol_point(point: Vector2) -> void:
	var station := _selected_police_station()
	if station == null:
		_cancel_patrol_edit()
		return
	var module := _isometric.module_at(point)
	if module == null:
		module = _building_at(point)
	if module != null and _building_entrances.get(module) == station:
		point = Routes.access_point(station)
	if _patrol_draft.size() >= PoliceStation.MAX_PATROL_POINTS:
		_patrol_message = "Has alcanzado el máximo de puntos. Cierra el circuito o deshaz un punto."
	elif not _police.routes.bounds.has_point(point) or not _police.routes.is_walkable(point):
		_patrol_message = "Elige un punto transitable."
	elif point in _patrol_draft:
		_patrol_message = "Ese punto ya está en el recorrido."
	elif not _patrol_draft.is_empty() and _police.patrol_segment(_patrol_draft[-1], point).is_empty():
		_patrol_message = "No hay camino desde el último punto."
	else:
		_patrol_draft.append(point)
		_patrol_closed = false
		_patrol_message = ""
		_patrol_draft_revision = -1
	_refresh_building_details()


func _refresh_patrol_draft() -> void:
	if _patrol_draft_revision == _police.routes.revision:
		return
	_patrol_draft_revision = _police.routes.revision
	_patrol_draft_segments.clear()
	for index in range(1, _patrol_draft.size()):
		_patrol_draft_segments.append(_police.patrol_segment(_patrol_draft[index - 1], _patrol_draft[index]))
	if _patrol_closed:
		_patrol_draft_segments.append(_police.patrol_segment(_patrol_draft[-1], _patrol_draft[0]))


func _blocked_patrol_segment(segments: Array[PackedVector2Array]) -> int:
	for index in segments.size():
		if segments[index].is_empty():
			return index
	return -1


func patrol_route_controls(station: PoliceStation) -> Dictionary:
	_patrol_overlay.queue_redraw()
	var buttons: Array[String] = []
	var disabled: Array[String] = []
	var status := "Patrulla automática"
	if _patrol_editing:
		_refresh_patrol_draft()
		var blocked := _blocked_patrol_segment(_patrol_draft_segments)
		status = "Marca puntos en el mapa · %d/%d" % [_patrol_draft.size(), PoliceStation.MAX_PATROL_POINTS]
		if blocked >= 0:
			status = "Tramo %d bloqueado. Deshaz puntos para corregirlo." % (blocked + 1)
		elif _patrol_closed:
			status = "Circuito cerrado · %d puntos" % _patrol_draft.size()
		if not _patrol_message.is_empty():
			status = _patrol_message
		buttons = ["Deshacer punto", "Cerrar circuito", "Guardar ruta", "Cancelar"]
		if _patrol_draft.is_empty():
			disabled.append("Deshacer punto")
		if _patrol_draft.size() < 2 or _patrol_closed:
			disabled.append("Cerrar circuito")
		if not _patrol_closed or blocked >= 0:
			disabled.append("Guardar ruta")
	elif station.patrol_points.is_empty():
		buttons = ["Trazar ruta"]
	else:
		var blocked := _blocked_patrol_segment(_police.patrol_circuit(station))
		status = "Circuito de patrulla · %d puntos" % station.patrol_points.size()
		if blocked >= 0:
			status = "Tramo %d bloqueado · Patrulla automática" % (blocked + 1)
		buttons = ["Editar ruta", "Eliminar ruta"]
	return {"status": status, "buttons": buttons, "disabled": disabled}


func _draw_patrol_route() -> void:
	var station := _selected_police_station()
	if station == null:
		return
	var points := _patrol_draft if _patrol_editing else station.patrol_points
	var segments := _patrol_draft_segments if _patrol_editing else _police.patrol_circuit(station)
	var route_color := Color("#F28C33")
	for index in segments.size():
		var segment := segments[index]
		if segment.is_empty():
			_patrol_overlay.draw_dashed_line(_patrol_overlay.to_local(points[index]),
				_patrol_overlay.to_local(points[(index + 1) % points.size()]), Color("#A62C22"), 4.0)
			continue
		var line := PackedVector2Array()
		var arrow_index := 1
		var longest := 0.0
		for step in segment.size():
			line.append(_patrol_overlay.to_local(segment[step]))
			if step > 0 and line[step].distance_squared_to(line[step - 1]) > longest:
				longest = line[step].distance_squared_to(line[step - 1])
				arrow_index = step
		if line.size() < 2:
			continue
		_patrol_overlay.draw_polyline(line, Color("#1C1F1A"), 9.0, true)
		_patrol_overlay.draw_polyline(line, route_color, 5.0, true)
		var direction := line[arrow_index - 1].direction_to(line[arrow_index])
		var center := line[arrow_index - 1].lerp(line[arrow_index], 0.65)
		var wing := direction.orthogonal() * 7.0
		_patrol_overlay.draw_colored_polygon(PackedVector2Array([
			center + direction * 10.0, center - direction * 5.0 + wing, center - direction * 5.0 - wing
		]), Color("#E6DEC8"))
	for point in points:
		var local := _patrol_overlay.to_local(point)
		_patrol_overlay.draw_circle(local, 7.0, Color("#1C1F1A"))
		_patrol_overlay.draw_circle(local, 5.0, route_color)


func _set_building_highlight(entrance: Building, highlighted: bool) -> void:
	for tile: Building in _modules_by_entrance.get(entrance, {}):
		tile.set_instance_shader_parameter(&"highlighted", highlighted)
		_isometric.set_highlighted(tile, highlighted)


func _refresh_building_details() -> void:
	var entrance: Building = _building_entrances.get(_selected_building)
	if entrance == null:
		_ui.close_building_panel()
		return
	var rent_rate := 0
	if entrance is Industry:
		rent_rate = DailyAccounts.business_rent_rate(_laws, CityLaws.INDUSTRIAL_RENT)
	elif entrance is Commerce:
		rent_rate = DailyAccounts.business_rent_rate(_laws, CityLaws.COMMERCIAL_RENT)
	if entrance.private_property and Building.is_business(entrance.kind()) \
			and not DailyAccounts.business_pays_rent(entrance):
		rent_rate = 0
	var texture := _isometric.module_texture(_selected_building)
	var reservations := 0
	if Building.is_residential(entrance.kind()):
		reservations = int(_arrival_reservations().get(entrance, 0))
	_ui.update_building_details(entrance, rent_rate, _shift_wage(entrance), _housing_upgrade_price(entrance),
		texture, reservations)
	_ui.update_property_details(_selected_building, _current_land_price(), rent_rate)
	_refresh_building_condition()


func _refresh_building_condition() -> void:
	_ui.update_building_condition(_day - _selected_building.construction_day, _selected_building.health)


func _housing_upgrade_price(building: Building) -> int:
	if building == null or building.private_property:
		return -1
	if building.kind() == Building.Kind.LOW_DENSITY_RESIDENTIAL:
		if _population < Building.MEDIUM_DENSITY_MIN_POPULATION:
			return -1
		return _economy.indexed_price(HOUSING_UPGRADE_COST)
	if building.kind() == Building.Kind.RESIDENTIAL:
		if _population < Building.HIGH_DENSITY_MIN_POPULATION:
			return -1
		return _economy.indexed_price(HIGH_DENSITY_UPGRADE_COST)
	return -1


func _upgrade_selected_housing() -> void:
	var building := _selected_building
	var cost := _housing_upgrade_price(building)
	if cost < 0 or not _economy.can_afford(cost):
		return
	_flush_walking_batches(_walking_tick + 1)
	if building.kind() == Building.Kind.LOW_DENSITY_RESIDENTIAL:
		_upgrade_to_medium_density(building as LowDensityResidential, cost)
	else:
		_upgrade_to_high_density(building as Residential, cost)


func _upgrade_to_medium_density(building: LowDensityResidential, cost: int) -> void:
	building.upgraded_to_medium_density = true
	_construction.update_module(building)
	building.variant = randi_range(0, IsometricBuildings.variant_count(building.kind()) - 1)
	building.color = Building.COLORS[building.kind()]
	_isometric.update_module(building)
	var footprint := Building.module_footprint(building.global_position, building.kind())
	_update_building_outline(building)
	_update_building_capacity(building)
	_entrance_occupancy.invalidate_entrance(_building_entrances[building as Building])
	if _isometric_night:
		_refresh_isometric_night_occupancy()
	_economy.change_money(-cost)
	_show_construction_cost(cost, Vector2(footprint.get_center().x, footprint.position.y))
	_ui.refresh_building_residents()
	_refresh_building_details()


func _upgrade_to_high_density(building: Residential, cost: int) -> void:
	building.upgraded_to_high_density = true
	_construction.update_module(building)
	building.variant = randi_range(0, IsometricBuildings.variant_count(building.kind()) - 1)
	building.color = Building.COLORS[building.kind()]
	_update_building_outline(building)
	_update_building_capacity(building)
	_isometric.update_module(building)
	_entrance_occupancy.invalidate_entrance(_building_entrances[building as Building])
	if _isometric_night:
		_refresh_isometric_night_occupancy()
	_economy.change_money(-cost)
	var footprint := Building.module_footprint(building.global_position, building.kind())
	_show_construction_cost(cost, Vector2(footprint.get_center().x, footprint.position.y))
	_ui.refresh_building_residents()
	_refresh_building_details()


func _load_building_residents() -> void:
	var entrance: Building = _building_entrances.get(_selected_building)
	if not entrance is Residential:
		return
	_ui.update_building_residents(_residents_at_home(entrance))


func _demolish_targets(targets: Array[Node2D]) -> void:
	if targets.is_empty():
		return
	_flush_walking_batches(_walking_tick + 1)
	var parks_changed := false
	var trams_changed := false
	for target in targets:
		if not is_instance_valid(target) or target.is_queued_for_deletion():
			continue
		if target is Building:
			if _can_demolish_building(target):
				_demolish_module(target)
		elif target is Park:
			_crime.remove_target(target)
			_pollution.unregister_module(target)
			_track_routes.remove_building(target)
			_routes.remove_park(target)
			_evict_park_occupants(target)
			_parks.remove_child(target)
			target.queue_free()
			parks_changed = true
		elif target is CobblestoneStreet:
			_remove_cobblestone_street(target)
		elif target is TramLine:
			_remove_tram(target)
			trams_changed = true
	_isometric.streets.refresh()
	if parks_changed:
		_regenerate_parks()
	if trams_changed:
		_update_tram_maintenance()
	_refresh_street_crossings()


func _evict_park_occupants(park: Park) -> void:
	if park.occupant_ids.is_empty():
		return
	for person in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if person.get_instance_id() in park.occupant_ids:
			person.on_park_demolished()
	park.occupant_ids.clear()


func _demolish_module(module: Building) -> void:
	if not _can_demolish_building(module):
		return
	var old_entrance: Building = _building_entrances[module]
	if Building.is_security_module(module.kind()):
		_unlink_building_module(module, old_entrance)
		_building_entrances.erase(module)
		_entrance_occupancy.set_module_entrance(module, null)
		_construction.remove_module(module)
		_remove_building(module)
		return
	if old_entrance is Cemetery and not _funerals.prepare_demolition(self, old_entrance,
			old_entrance.group_capacity() - module.module_capacity()):
		return
	if old_entrance is Prison and _modules_by_entrance[old_entrance].size() == 1 \
			and _crime.prison_occupancy(old_entrance) > 0:
		return
	var families := _family_members(old_entrance) if module is Residential else {}
	_unlink_building_module(module, old_entrance)
	_building_entrances.erase(module)
	_entrance_occupancy.set_module_entrance(module, null)
	_construction.remove_module(module)
	var components := _remaining_building_components(old_entrance)
	var component_entrances: Array[Building] = []
	var replacement: Building
	var largest_size := 0
	for modules: Array[Building] in components:
		var entrance := old_entrance
		if not modules.has(old_entrance):
			entrance = _open_component_entrance(modules)
		for tile: Building in modules:
			_set_building_entrance(tile, entrance)
			if old_entrance != entrance and tile is Residential:
				for child in tile.get_children():
					if child is Building.Inhabitant and not child.is_queued_for_deletion():
						child.resettle_at_home()
		_update_building_outline(entrance)
		_update_building_capacity(entrance)
		component_entrances.append(entrance)
		if modules.size() > largest_size:
			largest_size = modules.size()
			replacement = entrance
	if module == old_entrance and (module is Industry or module is Commerce):
		if replacement != null:
			replacement.absorb_business(module)
			building_entrance_closed.emit(module, replacement)
		elif module is Industry:
			_economy.demolished_output_today += int(module.today.produced) * _economy.indexed_price(Industry.PRODUCT_PRICE)
		else:
			_economy.demolished_output_today += int(module.today.revenue) - int(module.today.cost)
	elif old_entrance is Prison and module == old_entrance and replacement != null:
		replacement.requested_staff = old_entrance.requested_staff
		replacement.staff_wage = old_entrance.staff_wage
		_economy.change_jobs(replacement.requested_staff)
		_update_building_capacity(replacement)
		building_entrance_closed.emit(module, replacement)
		_crime.transfer_inmates(old_entrance, replacement)
	elif old_entrance.employment_service() != null:
		if module == old_entrance and replacement != null:
			building_entrance_closed.emit(module, replacement)
		for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
			resident.release_excess_job(old_entrance)
	if module == old_entrance and replacement != null:
		if old_entrance is PoliceStation and replacement is PoliceStation:
			_police.set_patrol_circuit(replacement, old_entrance.patrol_points)
		_crime.transfer_building_security(old_entrance, replacement)
	if old_entrance is Cemetery:
		_funerals.redistribute_after_demolition(old_entrance, component_entrances)
	if module is Residential:
		_rehouse_displaced_families(families, module, component_entrances)
		for child in module.get_children():
			if child is Building.Inhabitant:
				child.leave_displaced_home()
	_remove_building(module)
	if module.kind() == Building.Kind.CENTRAL_BANK:
		_set_central_bank_built(false)
	if module.kind() == Building.Kind.GOVERNMENT_HOUSE:
		_set_government_house_built(false)
	for arrival in _arrivals:
		_update_arrival_entrance(arrival, _building_entrances[arrival.home as Building])
	_ui.refresh_building_residents()


func _remaining_building_components(entrance: Building) -> Array:
	var footprints: Dictionary[Building, Rect2] = {}
	var size := _square[2] - _square[0]
	var tiles: Array = _modules_by_entrance.get(entrance, {}).keys()
	tiles.sort_custom(_building_added_before)
	for tile: Building in tiles:
		footprints[tile] = Building.module_footprint(tile.position, tile.kind())
	return BuildingConnectivity.components(footprints, size.x)


func _open_component_entrance(modules: Array[Building]) -> Building:
	modules.sort_custom(func(a: Building, b: Building) -> bool: return a.position.x > b.position.x)
	for tile: Building in modules:
		for offset in 4:
			var turns := (tile.entrance_turns + offset) % 4
			if _construction.module_access_is_clear(tile, turns):
				if turns != tile.entrance_turns:
					_rotate_component_entrance(tile, turns)
				_routes.open_building_entrance(tile)
				return tile
	var entrance := modules[0]
	_routes.open_building_entrance(entrance)
	return entrance


func _rotate_component_entrance(tile: Building, turns: int) -> void:
	var footprint := Building.module_footprint(tile.global_position, tile.kind())
	_track_routes.remove_building(tile)
	tile.set_entrance_turns(turns)
	_isometric.update_module(tile)
	_track_routes.add_building(tile, footprint)


func _rehouse_displaced_families(families: Dictionary, demolished: Residential, components: Array[Building]) -> void:
	var space := {}
	for entrance: Building in _modules_by_entrance:
		if entrance is Residential and entrance.kind() != Building.Kind.INFORMAL_HOME:
			space[entrance] = entrance.group_capacity()
			for family in _family_members(entrance):
				if not families.has(family):
					space[entrance] -= 1
	var displaced_arrivals := {}
	for index in _arrivals.size():
		var arrival := _arrivals[index]
		if arrival.home != demolished:
			var entrance: Building = _building_entrances[arrival.home as Building]
			if space[entrance] > 0:
				space[entrance] -= 1
				continue
		displaced_arrivals[index] = arrival
	for index in range(_arrivals.size() - 1, -1, -1):
		if not displaced_arrivals.has(index):
			continue
		var arrival: Arrival = displaced_arrivals[index]
		var destinations := space.keys().filter(func(entrance: Building) -> bool:
			return space[entrance] > 0 and entrance.kind() != Building.Kind.SOCIAL_HOUSING)
		destinations.shuffle()
		var destination: Residential
		for candidate: Building in destinations:
			var origin: Vector2 = _external_connection.arrival_position()
			if not _routes.find_path(origin, Routes.access_point(candidate)).is_empty():
				destination = candidate
				break
		if destination == null:
			_cancel_arrival(index)
			continue
		arrival.home.release_reservation(arrival.slot)
		arrival.home = destination
		arrival.slot = destination.vacant_slot()
		destination.reserve_slot(arrival.slot)
		space[destination] -= 1
	var displaced := families.values()
	displaced.shuffle()
	for members: Array in displaced:
		var destinations := components.filter(func(entrance: Building) -> bool: return space[entrance] > 0)
		if destinations.is_empty():
			destinations = space.keys().filter(func(entrance: Building) -> bool:
				return space[entrance] > 0 and (entrance.kind() != Building.Kind.SOCIAL_HOUSING
					or demolished.kind() == Building.Kind.SOCIAL_HOUSING))
		if destinations.is_empty():
			for resident: Building.Inhabitant in members:
				resident.leave_displaced_home()
			continue
		var entrance: Building = destinations.pick_random()
		space[entrance] -= 1
		var modules: Array = _modules_by_entrance[entrance].keys()
		for resident: Building.Inhabitant in members:
			if resident.get_parent() != demolished and resident.home_building == entrance:
				continue
			var tile: Residential = modules.pick_random()
			tile.move_resident_here(resident)
	_invalidate_housing_caches()


func _remove_tram(line: TramLine, replacement_number := 0) -> void:
	_ui.close_tram_panel(line)
	_routes.remove_tram_line(line)
	tram_demolished.emit(line, replacement_number)
	_tram_lines.remove_child(line)
	_line_node_cells.erase(LineTool.TRAM)
	line.queue_free()


func _remove_building(building: Building) -> void:
	_crime.remove_target(building)
	_crime.security.unregister_module(building)
	_pollution.unregister_module(building)
	_police.remove_module(building)
	if building is Residential:
		building.resident_count_changed.disconnect(_on_resident_count_changed.bind(building))
	_remove_business_entrance(building)
	for index in range(_arrivals.size() - 1, -1, -1):
		if _arrivals[index].home == building:
			_cancel_arrival(index)
	if building == _selected_building:
		_ui.close_building_panel()
	var jobs := building.module_job_capacity()
	if jobs > 0:
		_economy.change_jobs(-jobs)
	_routes.remove_building(building)
	_track_routes.remove_building(building)
	building_demolished.emit(building)
	_isometric.remove_module(building)
	_buildings.remove_child(building)
	building.queue_free()
	_courtyard_geometry_dirty = true
	_courtyards.queue_redraw()


func _update_building_outline(entrance: Building) -> void:
	var highlighted: bool = _building_entrances.get(_selected_building) == entrance
	var footprints: Dictionary[Building, Rect2] = {}
	for tile: Building in _modules_by_entrance.get(entrance, {}):
		footprints[tile] = Building.module_footprint(tile.position, tile.kind())
	var neighbors := BuildingConnectivity.edge_neighbors(footprints, _square[2].x - _square[0].x)
	for tile: Building in footprints:
		var square_corners := Vector4.ZERO
		var join_start := Vector4(24.0, 24.0, 24.0, 24.0)
		var join_end := join_start
		var second_join_start := join_start
		var second_join_end := join_start
		var footprint := footprints[tile]
		for neighbor: Building in neighbors[tile]:
			var occupied := footprints[neighbor]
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
			var start := (maxf(occupied.position[axis], footprint.position[axis]) - tile.position[axis]) / tile.scale.x
			var end := (minf(occupied.end[axis], footprint.end[axis]) - tile.position[axis]) / tile.scale.x
			if join_start[side] == join_end[side]:
				join_start[side] = start
				join_end[side] = end
			else:
				second_join_start[side] = start
				second_join_end[side] = end
			for index in _square.size():
				var corner := tile.position + _square[index] * tile.scale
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
		tile.set_instance_shader_parameter(&"highlighted", highlighted)
		_isometric.set_highlighted(tile, highlighted)


func _add_park(location: Vector2) -> void:
	var park := Park.new()
	park.position = location
	_parks.add_child(park)
	var footprint := Park.footprint(park.global_position)
	_pollution.register_module(park, footprint)
	_track_routes.add_building(park, footprint, false)
	_routes.add_park(park)


func _regenerate_parks() -> void:
	var parks := _parks.get_children()
	Park.regenerate(parks)
	_isometric.update_park_trees(parks)
	_isometric.update_park_tree_visibility(_pollution.terrain_is_bare)
	_courtyards.queue_redraw()


func _build_module_cost() -> int:
	var base := Building.construction_cost(_build_tool.kind)
	if _build_tool.placing_park:
		base = Park.CONSTRUCTION_COST
	elif _build_tool.placing_street:
		base = CobblestoneStreet.CONSTRUCTION_COST
	return _economy.indexed_price(base)


func _update_build_preview(pointer: Vector2) -> void:
	_build_tool.update_preview(pointer)
	var cost := -1
	if _build_tool.dragging and _build_tool.visible:
		var locations := _build_tool.drag_locations(pointer, _plan_build_drag)
		cost = locations.size() * _build_module_cost()
	if cost >= 0 or not _show_zoned_lot_preview(pointer):
		_ui.set_build_cost_preview(pointer, cost)


func _plan_build_drag(origin: Vector2, module_size: Vector2, end: Vector2) -> Array[Vector2]:
	return _construction.plan_drag(origin, module_size, end, _build_tool.kind, _build_tool.turns,
		_build_tool.prefer_module_entrance, _build_tool.placing_park, _build_tool.placing_street,
		_build_module_cost())


func _cancel_build_drag() -> void:
	_build_tool.cancel_drag()
	_ui.set_build_cost_preview(Vector2.ZERO, -1)


func _release_build_drag(pointer: Vector2) -> void:
	if not _build_tool.pointer_is_on_map(pointer):
		_cancel_build_drag()
		return
	_flush_walking_batches(_walking_tick + 1)
	var locations := _build_tool.drag_locations(pointer, _plan_build_drag, true)
	_cancel_build_drag()
	if locations.is_empty():
		return

	var cost := locations.size() * _build_module_cost()
	var anchor: Vector2
	if _build_tool.placing_park:
		for location in locations:
			_add_park(location)
		_regenerate_parks()
		anchor = _parks.to_global(locations[-1] - Vector2(0, Park.HALF_SIZE.y))
	elif _build_tool.placing_street:
		for location in locations:
			_add_cobblestone_street(location, 0, _build_tool.pedestrian_street)
		_isometric.streets.refresh()
		anchor = _cobblestone_streets.to_global(locations[-1] - Vector2(0, CobblestoneStreet.HALF_SIZE.y))
	else:
		# Al arrastrar varios módulos, cada uno sortea su variante visual al azar;
		# un clic simple conserva la variante sorteada al seleccionar el edificio.
		var roll_variants := locations.size() > 1
		for location in locations:
			var variant := _build_tool.variant
			if roll_variants:
				variant = randi() % IsometricBuildings.variant_count(_build_tool.kind)
			var building := _instantiate_building(_build_tool.kind, location, _build_tool.turns, variant)
			_register_building(building, _build_tool.prefer_module_entrance)
			if building is Commerce:
				var shop := _building_entrances[building] as Commerce
				shop.inventory += Commerce.STOCK_PER_MODULE
		var footprint := Building.module_footprint(locations[-1], _build_tool.kind)
		anchor = _buildings.to_global(Vector2(footprint.get_center().x, footprint.position.y))
	_finish_placement()
	_economy.change_money(-cost)
	_show_construction_cost(cost, anchor)


func _show_construction_cost(cost: int, anchor: Vector2) -> void:
	var label := Label.new()
	label.theme = GlassTheme
	label.text = Currency.format_amount(-cost, true)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.z_index = 3
	label.add_theme_font_size_override("font_size", 24)
	label.add_theme_color_override("font_color", GlassTheme.get_color(&"negative_balance", &"BalanceText"))
	label.add_theme_color_override("font_outline_color", Color(0.110, 0.122, 0.102))
	label.add_theme_constant_override("outline_size", 6)
	var material := CanvasItemMaterial.new()
	material.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	label.material = material
	var billboard := Node2D.new()
	billboard.transform = MapCamera.UNPROJECT.scaled_local(Vector2.ONE / $MapCamera.zoom)
	billboard.position = to_local(anchor)
	add_child(billboard)
	billboard.add_child(label)
	label.position = -label.size * Vector2(0.5, 1.0) - Vector2(0, 6)
	get_tree().create_timer(2.0, true, false, true).timeout.connect(billboard.queue_free)


func _instantiate_building(kind: Building.Kind, location: Vector2, entrance_turns: int,
		variant := 0, construction_day := 0) -> Building:
	var tile := BuildingScene.instantiate() as Building
	tile.set_script(BUILDING_SCRIPTS[kind])
	tile.position = location
	tile.variant = variant
	tile.construction_day = construction_day if construction_day > 0 else _day
	tile.scale = Vector2.ONE * Building.module_size(kind) / Building.MODULE_SIZE
	if Building.is_security_module(kind):
		tile.set_instance_shader_parameter(&"roof_kind", int(kind))
	tile.set_entrance_turns(entrance_turns)
	tile.color = Building.COLORS[kind]
	_buildings.add_child(tile)
	_isometric.add_module(tile)
	_courtyard_geometry_dirty = true
	_courtyards.queue_redraw()
	return tile


func _register_building(building: Building, prefer_module_entrance := false) -> void:
	var footprint := Building.module_footprint(building.global_position, building.kind())
	if Building.is_security_module(building.kind()):
		_routes.add_building(building, footprint, false)
		_set_building_entrance(building, building)
	elif building.private_property:
		_routes.add_building(building, footprint, true)
		_merge_building_entrances(building, building, [])
	else:
		_register_connected_building(building, footprint, prefer_module_entrance)
	_register_building_module(building, footprint)
	if building is GovernmentHouse:
		_install_governor()
		_connect_governor_hiring()
		_fill_governor_staff()


func _register_building_module(building: Building, footprint: Rect2) -> void:
	_crime.security.register_module(building, footprint)
	_pollution.register_module(building, footprint)
	_police.add_module(building, footprint)
	if building.kind() == Building.Kind.CENTRAL_BANK:
		_set_central_bank_built(true)
		if not _loading_city and not _has_shown_central_bank_intro:
			_has_shown_central_bank_intro = true
			_ui.show_building_intro(Building.Kind.CENTRAL_BANK)
	if building is GovernmentHouse:
		_government_house = building
		_set_government_house_built(true)
		if not _loading_city and not _has_shown_government_house_intro:
			_has_shown_government_house_intro = true
			_ui.show_building_intro(Building.Kind.GOVERNMENT_HOUSE)
	var jobs := building.module_job_capacity()
	if jobs > 0:
		_economy.change_jobs(jobs)
	_track_routes.add_building(building, footprint)
	building.routes = _routes
	building.inhabitant_spawned.connect(_on_inhabitant_spawned)
	if building is Residential:
		building.resident_count_changed.connect(_on_resident_count_changed.bind(building))


func _building_added_before(a: Building, b: Building) -> bool:
	return a.get_index() < b.get_index()


func _remove_business_entrance(building: Building) -> void:
	if building is Industry:
		_factory_entrances.erase(building)
	elif building is Commerce:
		_shop_entrances.erase(building)


func _unlink_building_module(tile: Building, entrance: Building) -> void:
	var modules: Dictionary = _modules_by_entrance[entrance]
	modules.erase(tile)
	if modules.is_empty():
		_modules_by_entrance.erase(entrance)
	_invalidate_housing_caches()


func _set_building_entrance(tile: Building, entrance: Building) -> void:
	var previous: Building = _building_entrances.get(tile)
	if previous == entrance:
		return
	if previous != null:
		_unlink_building_module(tile, previous)
	_building_entrances[tile] = entrance
	_entrance_occupancy.set_module_entrance(tile, entrance)
	if previous == null:
		_construction.update_module(tile)
	if not _modules_by_entrance.has(entrance):
		_modules_by_entrance[entrance] = {}
	_modules_by_entrance[entrance][tile] = true
	tile.set_entrance(entrance)
	_invalidate_housing_caches()


func _register_connected_building(building: Building, footprint: Rect2, prefer_module_entrance: bool) -> void:
	var connection := _construction.connection_for(building.position, building.kind(),
		building.entrance_turns, prefer_module_entrance, _building_entrances)
	var entrance := connection.retained_entrance
	if entrance == null:
		entrance = building
	_routes.add_building(building, footprint, entrance == building)
	_merge_building_entrances(building, entrance, connection.joining)


func _merge_building_entrances(building: Building, entrance: Building, joining: Array[Building]) -> void:
	for previous: Building in joining:
		if previous != entrance:
			if entrance is PoliceStation and previous is PoliceStation:
				if entrance.patrol_points.is_empty() and not previous.patrol_points.is_empty():
					_police.set_patrol_circuit(entrance, previous.patrol_points)
				_police.set_patrol_circuit(previous, PackedVector2Array())
			for tile: Building in _modules_by_entrance[previous].keys():
				_set_building_entrance(tile, entrance)
	_set_building_entrance(building, entrance)
	if entrance is Prison:
		var staff: int = entrance.requested_staff
		for previous: Building in joining:
			if previous != entrance:
				staff += previous.requested_staff
				if entrance.staff_wage < 0:
					entrance.staff_wage = previous.staff_wage
				previous.requested_staff = 0
				previous.staff_wage = -1
		entrance.requested_staff = mini(staff, Prison.MAX_STAFF)
		var registered_staff: int = 0 if entrance == building else entrance.requested_staff
		_economy.change_jobs(registered_staff - staff)
	_update_building_outline(entrance)
	_update_building_capacity(entrance)
	for old_entrance: Building in joining:
		if old_entrance != entrance:
			if old_entrance is Prison:
				_crime.transfer_inmates(old_entrance, entrance)
			if entrance is Cemetery:
				_funerals.update_entrance(old_entrance, entrance)
			_crime.transfer_building_security(old_entrance, entrance)
			if entrance is Industry or entrance is Commerce:
				entrance.absorb_business(old_entrance)
			_routes.close_building_entrance(old_entrance)
			_remove_business_entrance(old_entrance)
			building_entrance_closed.emit(old_entrance, entrance)
			old_entrance.set_group_capacity(0, 0, 0)
			_invalidate_housing_caches()


func _update_building_capacity(entrance: Building) -> void:
	var capacity := 0
	var residents := 0
	var jobs := 0
	for tile: Building in _modules_by_entrance.get(entrance, {}):
		capacity += tile.module_capacity()
		residents += tile.resident_count()
		jobs += tile.module_job_capacity()
	entrance.set_group_capacity(capacity, residents, jobs)
	_invalidate_housing_caches()
	if entrance is Industry:
		var update_roofs := _update_industrial_roofs.bind(entrance)
		if not entrance.roof_activity_changed.is_connected(update_roofs):
			entrance.roof_activity_changed.connect(update_roofs)
		_update_industrial_roofs(entrance)
		var index := _factory_entrances.bsearch_custom(entrance, DailyAccounts.business_position_before)
		if index == _factory_entrances.size() or _factory_entrances[index] != entrance:
			_factory_entrances.insert(index, entrance)
	elif entrance is Commerce:
		var index := _shop_entrances.bsearch_custom(entrance, _building_added_before)
		if index == _shop_entrances.size() or _shop_entrances[index] != entrance:
			_shop_entrances.insert(index, entrance)
	if jobs > 0 or entrance is GovernmentHouse or entrance is Prison:
		_routes.refresh_employment_service(entrance)


func _update_industrial_roofs(entrance: Industry) -> void:
	var active := entrance.group_occupancy() > 0
	for tile: Building in _modules_by_entrance.get(entrance, {}):
		tile.set_instance_shader_parameter(&"industrial_roof_active", active)
		_isometric.set_module_industrial_active(tile, active)
	_entrance_occupancy.invalidate_entrance(entrance)


func _on_resident_count_changed(delta: int, module: Residential) -> void:
	_invalidate_housing_caches()
	if _restoring_resident_slots:
		return
	var entrance: Residential = _building_entrances.get(module)
	if entrance != null:
		entrance.set_group_resident_count(entrance.group_occupancy() + delta)
		if entrance.kind() in [Building.Kind.INFORMAL_HOME, Building.Kind.SOCIAL_HOUSING]:
			_queue_population_breakdown()


func _finish_placement() -> void:
	_cancel_build_drag()
	_build_tool.finish()
	_update_construction_mode()
	_refresh_street_crossings()


func _refresh_street_crossings() -> void:
	_isometric.streets.draw_crossings(_routes.intersection_crossing_segments())


func _on_inhabitant_spawned(inhabitant: Building.Inhabitant) -> void:
	inhabitant.minimum_working_age = _laws.working_age()
	inhabitant.retirement_age = _laws.retirement_age()
	inhabitant.work_bans = _laws.work_bans()
	# El recién nacido se inicializa una sola vez con el day_started de este cierre.
	var is_newborn := inhabitant.origin == Building.Inhabitant.Origin.NATIVE and inhabitant.age == 0
	if not is_newborn:
		inhabitant.begin_day(_day)
	_register_resident(inhabitant)
	if inhabitant.family == null:
		_join_family(inhabitant, _family_members(inhabitant.home_building as Building))
	_fill_governor_staff.call_deferred()
	_ui.refresh_building_residents()


func _register_resident(inhabitant: Building.Inhabitant) -> void:
	_invalidate_housing_caches()
	inhabitant.current_hour = _current_hour
	inhabitant.weekly_rest_count = func() -> int: return _weekly_rest_count
	inhabitant.pollution_at = _pollution.pollution_at
	inhabitant.indexed_price = _economy.indexed_price
	inhabitant.governor_house = _get_government_house
	inhabitant.buy_governor_food = _buy_governor_food
	inhabitant.food_subsidy_per_unit = _economy.food_subsidy_per_unit
	inhabitant.food_subsidy_paid.connect(_pay_food_subsidy)
	inhabitant.defer_walking = _defer_walking
	inhabitant.use_movement_scheduler(_resident_movement.schedule)
	inhabitant.schedule_wait = _schedule_resident_wait
	inhabitant.cancel_wait = _cancel_resident_wait
	inhabitant.remaining_wait = _resident_wait_remaining
	inhabitant._schedule_timed_wait()
	inhabitant._refresh_home_wake()
	inhabitant.city_exit = _external_connection.arrival_position()
	inhabitant.city_door = _external_connection.door_position()
	if not inhabitant.walked.is_connected(_trails.record_walk):
		inhabitant.walked.connect(_trails.record_walk)
	if not inhabitant.walked_batch.is_connected(_trails.record_walk_batch):
		inhabitant.walked_batch.connect(_trails.record_walk_batch)
	inhabitant.shift_completed.connect(_on_shift_completed.bind(inhabitant))
	inhabitant.arrived_at_work.connect(_on_arrived_at_work.bind(inhabitant))
	inhabitant.departed.connect(_on_inhabitant_departed.bind(inhabitant))
	day_started.connect(inhabitant.begin_day)
	building_demolished.connect(inhabitant.on_building_demolished)
	building_entrance_closed.connect(inhabitant.on_building_entrance_closed)
	tram_demolished.connect(inhabitant.on_tram_demolished)
	_economy.add_resident(inhabitant)


func _on_law_changed(id: String) -> void:
	if id == CityLaws.SUSPEND_ARRIVALS:
		_external_connection.record_suspension_change(_day)
	if CityLaws.BALANCE_LABELS.has(id):
		_update_daily_balances()
	if id == CityLaws.POLICE_PATROL_QUOTA:
		_police.update_staffing(_modules_by_entrance, _laws.police_patrol_quota())
		_crime.security.invalidate()
	if id not in [CityLaws.WORKING_AGE, CityLaws.RETIREMENT_AGE, CityLaws.MEN_WORK_BAN, CityLaws.WOMEN_WORK_BAN]:
		return
	_flush_walking_batches(_walking_tick + 1)
	var minimum_age := _laws.working_age()
	var retirement_age := _laws.retirement_age()
	var work_bans := _laws.work_bans()
	var working_age_count := 0
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if resident.home_building == null or resident.is_queued_for_deletion():
			continue
		resident.update_working_ages(minimum_age, retirement_age, work_bans)
		working_age_count += int(resident.can_work())
	_economy.set_working_age_population(working_age_count)
	_fill_governor_staff()
	_ui.refresh_building_residents()
	_ui.refresh_citizen_panel()


func set_prison_staff(prison: Prison, count: int) -> void:
	if _building_entrances.get(prison) != prison:
		return
	count = clampi(count, 0, Prison.MAX_STAFF)
	if count < prison.requested_staff and count * Prison.CAPACITY_PER_EMPLOYEE < _crime.prison_occupancy(prison):
		_refresh_building_details()
		return
	_economy.change_jobs(count - prison.requested_staff)
	prison.requested_staff = count
	_update_building_capacity(prison)
	for id in prison.employment_service().employee_ids():
		var worker := instance_from_id(id) as Building.Inhabitant
		if is_instance_valid(worker):
			worker.release_excess_job_after_shift(prison)
	_refresh_building_details()


func _assign_weekly_rest() -> void:
	var law: Variant = _laws.active_value(CityLaws.WEEKLY_REST)
	_weekly_rest_count = 0 if law == null else int(law)
	var workers_by_shift := {}
	for worker: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if worker.is_queued_for_deletion() or worker.work_start_minute() < 0:
			continue
		if worker.rest_job_changed:
			worker.rest_weekdays.clear()
			worker.rest_job_changed = false
		if _weekly_rest_count == 0:
			continue
		if worker.rest_weekdays.size() > _weekly_rest_count:
			worker.rest_weekdays.resize(_weekly_rest_count)
		var key := "%d/%d" % [worker._workplace.get_instance_id(), worker._work_shift]
		if not workers_by_shift.has(key):
			workers_by_shift[key] = []
		workers_by_shift[key].append(worker)

	for workers: Array in workers_by_shift.values():
		var coverage := PackedInt32Array()
		coverage.resize(Building.Inhabitant.WEEKDAYS.size())
		for worker: Building.Inhabitant in workers:
			for weekday in worker.rest_weekdays:
				coverage[weekday] += 1
		for worker: Building.Inhabitant in workers:
			while worker.rest_weekdays.size() < _weekly_rest_count:
				var available: Array[int] = []
				for weekday in coverage.size():
					if not worker.rest_weekdays.has(weekday):
						available.append(weekday)
				available.shuffle()
				var chosen := available[0]
				for weekday in available:
					if coverage[weekday] < coverage[chosen]:
						chosen = weekday
				worker.rest_weekdays.append(chosen)
				coverage[chosen] += 1


func _tick_paid_rest() -> void:
	var day_minute := floori(_current_hour()) * 60
	var now := (_day - 1) * MINUTES_PER_DAY + day_minute
	for worker: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if worker.is_queued_for_deletion():
			continue
		if worker.rest_pay_end >= 0 and worker.rest_pay_end <= now:
			var employer: Polygon2D = worker.rest_pay_workplace if is_instance_valid(worker.rest_pay_workplace) else null
			var wage := _shift_wage(employer) if employer != null else worker.rest_pay_fallback
			worker.rest_pay_end = -1
			worker.rest_pay_workplace = null
			_pay_shift(employer, worker, worker.rest_pay_kind, wage, false)
		if worker.work_start_minute() != day_minute or not worker.is_on_weekly_rest():
			continue
		var workplace := worker._workplace as Building
		worker.rest_pay_end = now + Building.Inhabitant.WORK_SHIFT_MINUTES
		worker.rest_pay_workplace = workplace
		worker.rest_pay_kind = workplace.kind()
		worker.rest_pay_fallback = _shift_wage(workplace)


func _shift_wage(workplace: Polygon2D) -> int:
	if workplace is Prison:
		return _economy.indexed_price(Prison.BASE_WAGE) if workplace.staff_wage < 0 else workplace.staff_wage
	if workplace is GovernmentHouse:
		return _economy.indexed_price(GovernmentHouse.BASE_WAGE) if workplace.staff_wage < 0 else workplace.staff_wage
	var minimum_wage: Variant = _laws.active_value(CityLaws.MINIMUM_WAGE)
	var municipal_wage: Variant = null
	if workplace is PoliceStation:
		municipal_wage = _laws.active_value(CityLaws.POLICE_WAGE)
	elif workplace is Cemetery:
		municipal_wage = _laws.active_value(CityLaws.FUNERAL_WAGE)
	var base_wage := _economy.indexed_price(Building.Inhabitant.BASE_WAGE) if municipal_wage == null else int(municipal_wage)
	return maxi(base_wage, int(minimum_wage) if minimum_wage != null else 0)


func _on_arrived_at_work(workplace: Polygon2D, inhabitant: Building.Inhabitant) -> void:
	if (workplace is Industry or workplace is Commerce) and workplace.business_owner == null and inhabitant.family != null:
		workplace.assign_business_owner(inhabitant)
		_ui.refresh_building_residents()


func _on_shift_completed(workplace: Polygon2D, inhabitant: Building.Inhabitant) -> void:
	_pay_shift(workplace, inhabitant, workplace.kind(), _shift_wage(workplace), true)


func _pay_shift(workplace: Polygon2D, inhabitant: Building.Inhabitant, kind: int, wage: int, worked: bool) -> void:
	# Un descanso privado no puede pagarse sin el empleador que lo financió.
	if workplace == null and kind in [Building.Kind.INDUSTRIAL, Building.Kind.COMMERCIAL]:
		return
	if (workplace is Industry or workplace is Commerce) and workplace.business_owner == inhabitant:
		wage = 0
	var tax := _economy.wage_tax(wage)
	if workplace is Industry:
		workplace.complete_shift(wage, worked)
	elif workplace is Commerce:
		workplace.complete_shift(wage)
	elif kind == Building.Kind.POLICE_STATION:
		_economy.apply_law_balance(CityLaws.POLICE_WAGE, -wage)
	elif kind == Building.Kind.CEMETERY:
		_economy.apply_law_balance(CityLaws.FUNERAL_WAGE, -wage)
	elif kind == Building.Kind.PRISON:
		_economy.apply_law_balance(CityLaws.PRISON_WAGES_BALANCE, -wage)
		inhabitant.release_excess_job.call_deferred(workplace)
	elif kind == Building.Kind.GOVERNMENT_HOUSE:
		_economy.pay_governor_house(wage)
		if worked:
			inhabitant.governor_food_errand = workplace.food_stock < Building.Inhabitant.GOVERNOR_RESTOCK_THRESHOLD
			_fill_governor_staff.call_deferred()
	inhabitant.money += wage - tax
	if tax > 0:
		_economy.apply_law_balance(CityLaws.WAGE_TAX, tax)


func _pay_food_subsidy(amount: int) -> void:
	_economy.apply_law_balance(CityLaws.FOOD_SUBSIDY, -amount)


func _get_governor() -> Building.Inhabitant:
	if is_instance_valid(_government_house) and not _governor_killed:
		return _government_house.governor
	return null


func _get_government_house() -> GovernmentHouse:
	return _government_house


func _connect_governor_hiring() -> void:
	_government_house.employment_service().job_opening_changed.connect(_fill_governor_staff, CONNECT_DEFERRED)


func governor_staff_limit() -> int:
	@warning_ignore("integer_division")
	return _population / 10


func set_governor_staff(count: int) -> void:
	_government_house.requested_staff = clampi(count, 0, governor_staff_limit())
	_fill_governor_staff()


func set_governor_wage(amount: int) -> void:
	_government_house.staff_wage = maxi(0, amount)


func _fill_governor_staff() -> void:
	if not is_inside_tree() or not is_instance_valid(_government_house) or _governor_killed:
		return
	var capacity := mini(_government_house.requested_staff, governor_staff_limit())
	var previous_capacity := _government_house.staff_capacity
	if capacity != previous_capacity:
		_government_house.staff_capacity = capacity
		_update_building_capacity(_government_house)
		_economy.change_jobs(capacity - previous_capacity)
	var service := _government_house.employment_service()
	if service == null:
		return
	for id in service.employee_ids():
		if service.assigned_jobs() <= capacity:
			break
		var worker := instance_from_id(id) as Building.Inhabitant
		if is_instance_valid(worker):
			worker.release_excess_job_after_shift(_government_house)
	if not service.has_job_opening():
		return
	var candidates: Array[Building.Inhabitant] = []
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if resident.can_join_governor_staff():
			candidates.append(resident)
	var center := _government_house.global_position
	candidates.sort_custom(func(a: Building.Inhabitant, b: Building.Inhabitant) -> bool:
		if a.has_job() != b.has_job():
			return not a.has_job()
		return a.home_building.global_position.distance_squared_to(center) \
			< b.home_building.global_position.distance_squared_to(center)
	)
	for resident in candidates:
		resident.join_governor_staff(_government_house)
		if not service.has_job_opening():
			break


func _install_governor() -> void:
	var governor := _government_house.create_governor(_day, _governor_identity)
	governor.begin_day(_day)
	_register_resident(governor)


func _buy_governor_food(shop: Commerce, shopper_id: int, price: int) -> bool:
	if _government_house.food_stock >= Building.Inhabitant.GOVERNOR_RESTOCK_THRESHOLD \
			or not _economy.can_afford(price) \
			or not shop.try_sell_food(Building.Inhabitant.FOOD_PURCHASE_UNITS, price, shopper_id):
		return false
	_economy.pay_governor_house(price)
	return true


func _transfer_departing_businesses(inhabitant: Building.Inhabitant) -> void:
	var businesses: Array[Building] = []
	var properties: Array[Building] = []
	for entrance: Building in _modules_by_entrance:
		if entrance.business_owner == inhabitant:
			businesses.append(entrance)
		if entrance.property_owner == inhabitant:
			properties.append(entrance)
	if businesses.is_empty() and properties.is_empty():
		return
	var heir: Building.Inhabitant
	for resident: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		if resident == inhabitant or resident.family != inhabitant.family \
				or resident.is_queued_for_deletion() or resident.is_leaving_city():
			continue
		if heir == null or resident.age > heir.age:
			heir = resident
	for business in businesses:
		business.assign_business_owner(heir)
	for property in properties:
		property.property_owner = heir


func _on_inhabitant_departed(inhabitant: Building.Inhabitant) -> void:
	_transfer_departing_businesses(inhabitant)
	_invalidate_housing_caches()
	_funerals.release_worker(inhabitant)
	_police.remove_resident(inhabitant)
	var was_coup_detainee := inhabitant in _crime.coup_detainees
	_crime.remove_resident(inhabitant)
	if was_coup_detainee:
		_refresh_political_indicators()
	_economy.remove_resident(inhabitant)
	_ui.refresh_building_residents()

func _set_session_menu_open(open: bool) -> void:
	_session_menu_open = open
	if open:
		_cancel_build_drag()
		_demolition_tool.clear_preview()
	$MapCamera.set_process(not open)
	$MapCamera.set_process_unhandled_input(not open)
	_update_construction_mode()


func _save_game() -> bool:
	if _governor_killed:
		return false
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
	_funerals.reconcile()
	for arrival in _arrivals:
		_update_arrival_entrance(arrival, _building_entrances[arrival.home as Building])
	var city := CitySnapshot.capture_entities(
		_buildings, _cobblestone_streets, _parks, _tram_lines, _arrivals, _routes, _crime, _funerals,
		_negative_families_yesterday
	)
	city.merge({
		"day": _day, "elapsed": _day_elapsed, "balance": _economy.money, "laws": _laws.save_state(),
		"weekly_rest_count": _weekly_rest_count,
		"admitted_today": _admitted_today,
		"exterior_profile": _external_connection.profile.duplicate(),
		"rent_income_today": _economy.rent_income_today, "ticket_income_today": _economy.ticket_income_today,
		"private_rent_today": _economy.private_rent_today,
		"rent_income_yesterday": _economy.rent_income_yesterday,
		"law_balance_today": _economy.law_balance_today.duplicate(),
		"law_balance_yesterday": _economy.law_balance_yesterday.duplicate(),
		"transport_balance_yesterday": _economy.transport_balance_yesterday,
		"average_wealth": _economy.average_wealth,
		"monetary": _economy.save_monetary_state(),
		"negative_balances_yesterday": _negative_balances_yesterday,
		"wellbeing": _wellbeing,
		"political_stability": _political_stability.save_state(),
		"execution_penalty_deadlines": _execution_penalty_deadlines.duplicate(),
		"demographic_history": _demographic_history,
		"birth_index": _birth_index, "birth_factors": Array(_birth_factors),
		"pause_on_crime_alert": _ui.pauses_on_crime_alert(),
		"has_shown_central_bank_intro": _has_shown_central_bank_intro,
		"has_shown_government_house_intro": _has_shown_government_house_intro,
		"walking_marks": _trails.save_state(),
		"walking_texel_size": Trails.TEXEL_SIZE,
		"camera": SaveGames.vector_data($MapCamera.position), "zoom": $MapCamera.zoom.x,
		"next_line": _next_tram_number,
	})
	var lots: Array[Dictionary] = []
	for location: Vector2 in _construction.zoned_lots:
		var lot: Dictionary = _construction.zoned_lots[location]
		lots.append({"position": SaveGames.vector_data(location), "kind": lot.kind, "price": lot.price})
	city["zoned_lots"] = lots
	city["zoning_unlocked"] = _zoning_unlocked
	if not _governor_identity.is_empty():
		city["governor_identity"] = _governor_identity.duplicate()
	return city


func _restore_city(city: Dictionary) -> void:
	if city.zoning_unlocked:
		_unlock_zoning()
	for lot: Dictionary in city.zoned_lots:
		_construction.zoned_lots[SaveGames.read_vector(lot.position)] = {"kind": int(lot.kind), "price": int(lot.price)}
	_zoned_lots_layer.queue_redraw()
	_governor_identity = city.get("governor_identity", {}).duplicate()
	_external_connection.profile = city.exterior_profile.duplicate()
	_day = int(city.day)
	RenderingServer.global_shader_parameter_set(&"building_calendar_day", float(_day))
	_admitted_today = int(city.admitted_today)
	_day_elapsed = float(city.elapsed)
	Building.Inhabitant._invalidate_hour_caches()
	# La velocidad pertenece a la sesión: toda partida carga en x1.
	_set_game_speed(1)
	_wellbeing = int(city.wellbeing)
	_political_stability.restore(city.political_stability)
	_execution_penalty_deadlines.assign(city.execution_penalty_deadlines)
	_demographic_history = city.demographic_history
	_birth_index = float(city.birth_index)
	_birth_factors = PackedFloat32Array(city.birth_factors)
	_update_demographic_panel()
	_ui.restore_crime_alert_setting(city.pause_on_crime_alert)
	_has_shown_central_bank_intro = city.has_shown_central_bank_intro
	_has_shown_government_house_intro = city.has_shown_government_house_intro
	_negative_balances_yesterday = int(city.negative_balances_yesterday)
	_trails.restore_state(city.walking_marks)
	_next_tram_number = int(city.next_line)
	CitySnapshot.restore_accounts(city, _economy)
	_laws.restore_city(city)
	_weekly_rest_count = int(city.weekly_rest_count)
	$MapCamera.position = SaveGames.read_vector(city.camera)
	$MapCamera.zoom = Vector2.ONE * float(city.zoom)
	var tiles: Array[Building] = []
	for state: Dictionary in city.buildings:
		tiles.append(_instantiate_building(
			int(state.kind) as Building.Kind, SaveGames.read_vector(state.position), int(state.entrance_turns),
			0 if state.kind == Building.Kind.INFORMAL_HOME else int(state.variant),
			int(state.construction_day)
		))
	for index in tiles.size():
		var tile := tiles[index]
		var entrance := tiles[int(city.buildings[index].entrance)]
		tile.health = int(city.buildings[index].health)
		tile.private_property = city.buildings[index].private_property
		tile.estate_balance = int(city.buildings[index].estate_balance)
		tile.security_upgrades.restore_state(city.buildings[index].get("security_upgrades", {}))
		if (tile is Industry or tile is Commerce) and tile == entrance:
			tile.restore_business(city.buildings[index].business)
		elif tile is Prison:
			tile.requested_staff = int(city.buildings[index].get("prison_staff", 0))
			tile.staff_wage = int(city.buildings[index].get("prison_wage", -1))
		elif tile is PoliceStation:
			tile.patrol_points = SaveGames.read_points(city.buildings[index].get("patrol_points", []))
		elif tile is GovernmentHouse:
			tile.food_stock = int(city.buildings[index].governor_food)
			tile.requested_staff = int(city.buildings[index].governor_staff)
			tile.staff_wage = int(city.buildings[index].governor_wage)
		var footprint := Building.module_footprint(tile.global_position, tile.kind())
		_routes.add_building(tile, footprint, tile == entrance and not Building.is_security_module(tile.kind()))
		_register_building_module(tile, footprint)
		_set_building_entrance(tile, entrance)
	for tile in tiles:
		if _building_entrances[tile] == tile and not Building.is_security_module(tile.kind()):
			_update_building_outline(tile)
			_update_building_capacity(tile)
	for entry: Dictionary in city.streets:
		_add_cobblestone_street(SaveGames.read_vector(entry.position), int(entry.turns),
			entry.pedestrian)
	_isometric.streets.refresh()
	for park in city.parks:
		_add_park(SaveGames.read_vector(park))
	_regenerate_parks()
	for trail in city.walked_trails:
		var points := SaveGames.read_points(trail)
		_routes.remember_walked_segment(points[0], points[1])
	var trams: Array[TramLine] = []
	for tram: Dictionary in city.trams:
		trams.append(_add_tram(int(tram.number), SaveGames.read_points(tram.points), PackedInt32Array(tram.stops)))
	var residents := {}
	var residents_in_motion := {}
	var resident_commutes := {}
	var families: Array[Building.Inhabitant.Family] = []
	var families_by_id := {}
	for index in city.families.size():
		var family := _new_family()
		family.balance = int(city.families[index])
		family.save_id = city.family_ids[index]
		families_by_id[family.save_id] = family
		family.food_stock = int(city.family_food_stocks[index])
		var settlement: Dictionary = city.family_settlements[index]
		family.settlement_debt_days = int(settlement.days)
		family.settlement_previous_rent = int(settlement.previous_rent)
		families.append(family)
	for entry: Dictionary in city.negative_families_yesterday:
		_negative_families_yesterday.append({
			"family": families_by_id.get(entry.family_id),
			"names": entry.names,
			"balance": int(entry.balance),
		})
	_restoring_resident_slots = true
	var rest_states := {}
	var occupancy: Dictionary[Residential, int] = {}
	for index in tiles.size():
		for state: Dictionary in city.buildings[index].residents:
			var resident := tiles[index].restore_resident(
				state, _day, _laws.working_age(), _laws.retirement_age(), _laws.work_bans())
			if resident.age >= 85 and resident.age_limit_day == 0 and not resident.is_leaving_city():
				resident.age_limit_day = _day + randi_range(0, 29)
			residents[state.id] = resident
			resident.family = families_by_id.get(state.family_id)
			_register_resident(resident)
			rest_states[resident] = state
			var workplace := int(state.workplace)
			if workplace >= 0:
				resident.restore_workplace(tiles[workplace], state.motion, int(state.work_shift))
			residents_in_motion[resident] = state.motion
			if state.has("commute"):
				resident_commutes[resident] = state.commute
		if tiles[index] is Residential:
			var entrance: Residential = _building_entrances[tiles[index]]
			occupancy[entrance] = occupancy.get(entrance, 0) + tiles[index].resident_count()
	for index in tiles.size():
		var state: Dictionary = city.buildings[index]
		if state.property_owner != "":
			tiles[index].property_owner = residents[state.property_owner]
		if state.has("business") and state.business.owner != "":
			tiles[index].assign_business_owner(residents[state.business.owner])
	for resident: Building.Inhabitant in rest_states:
		var state: Dictionary = rest_states[resident]
		resident.rest_weekdays.assign(state.get("rest_weekdays", []))
		resident.rest_job_changed = state.get("rest_job_changed", false)
		resident.rest_skip_day = int(state.get("rest_skip_day", 0))
		if state.has("rest_pay"):
			var pay: Dictionary = state.rest_pay
			var employer := int(pay.workplace)
			resident.rest_pay_workplace = tiles[employer] if employer >= 0 else null
			resident.rest_pay_end = int(pay.end)
			resident.rest_pay_fallback = int(pay.fallback)
			resident.rest_pay_kind = int(pay.kind)
	for entrance: Residential in occupancy:
		entrance.set_group_resident_count(occupancy[entrance])
	_restoring_resident_slots = false
	for arrival: Dictionary in city.arrivals:
		var restored := _reserve_arrival(tiles[int(arrival.home)] as Residential, int(arrival.slot))
		restored.admission_day = int(arrival.admission_day)
		restored.family.save_id = arrival.family_id
		restored.family.balance = int(arrival.balance)
		for state: Dictionary in arrival.members:
			var member := _add_arriving_member(restored, SaveGames.read_vector(state.position))
			member.age = int(state.age)
			member.save_id = state.id
			member.restore_identity(state)
			member.restore_migration_prepaid_line(int(state.prepaid_line))
			residents[member.save_id] = member
			if state.has("motion"):
				residents_in_motion[member] = state.motion
			else:
				restored.waiting[member] = true
				member.wait_for_arriving_family()
	CitySnapshot.restore_routes(city, tiles, trams, _routes, residents, resident_commutes, residents_in_motion,
		_parks.get_children())
	_resolve_park_occupants_after_load(residents)
	_crime.restore_state(city.crime, tiles, _parks.get_children(), residents, self)
	_funerals.restore_state(self, city.bodies, tiles, residents)
	if _government_house != null:
		_connect_governor_hiring()
		_fill_governor_staff()
	_economy.average_wealth = float(city.average_wealth)
	_invalidate_housing_caches()


func _resolve_park_occupants_after_load(residents: Dictionary) -> void:
	var parks := _parks.get_children()
	if parks.is_empty():
		return
	for resident in residents.values():
		resident.resolve_park_after_load(parks)
