extends RefCounted

const Building := preload("res://buildings/building.gd")
const BuildingConnectivity := preload("res://world/construction/building_connectivity.gd")
const CobblestoneStreet := preload("res://world/transport/cobblestone_street.gd")
const IsometricBuildings := preload("res://world/isometric_buildings.gd")
const Park := preload("res://buildings/park.gd")
const Prison := preload("res://buildings/prison.gd")
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const TramLine := preload("res://world/transport/tram_line.gd")


class SpatialIndex:
	const CELL_SIZE := 96.0
	var _cells: Dictionary[Vector2i, Dictionary] = {}
	var _coverage: Dictionary[Node2D, Rect2i] = {}
	var _order: Dictionary[Node2D, int] = {}
	var _next_order := 0

	func update(item: Node2D, area: Rect2) -> void:
		var cells := _cell_rect(area)
		if _coverage.has(item):
			if _coverage[item] == cells:
				return
			_remove_coverage(item)
		else:
			_order[item] = _next_order
			_next_order += 1
		_coverage[item] = cells
		for y in range(cells.position.y, cells.end.y):
			for x in range(cells.position.x, cells.end.x):
				var cell := Vector2i(x, y)
				if not _cells.has(cell):
					_cells[cell] = {}
				_cells[cell][item] = true

	func remove(item: Node2D) -> void:
		_remove_coverage(item)
		_order.erase(item)

	func candidates(area: Rect2) -> Array:
		var cells := _cell_rect(area)
		var found := {}
		for y in range(cells.position.y, cells.end.y):
			for x in range(cells.position.x, cells.end.x):
				var bucket: Dictionary = _cells.get(Vector2i(x, y), {})
				found.merge(bucket)
		var items := found.keys()
		items.sort_custom(func(a: Node2D, b: Node2D) -> bool: return _order[a] < _order[b])
		return items

	func _remove_coverage(item: Node2D) -> void:
		var cells: Rect2i = _coverage[item]
		for y in range(cells.position.y, cells.end.y):
			for x in range(cells.position.x, cells.end.x):
				var cell := Vector2i(x, y)
				var bucket: Dictionary = _cells[cell]
				bucket.erase(item)
				if bucket.is_empty():
					_cells.erase(cell)
		_coverage.erase(item)

	static func _cell_rect(area: Rect2) -> Rect2i:
		var first := Vector2i((area.position / CELL_SIZE).floor())
		var last := Vector2i((area.end / CELL_SIZE).floor())
		return Rect2i(first, last - first + Vector2i.ONE)


class Placement:
	var joining: Array[Building] = []
	var retained_entrance: Building
	var business_owner: Building.Inhabitant


class PlannedModule extends Building:
	var _kind: Building.Kind

	func _init(building_kind: Building.Kind, location: Vector2, turns: int) -> void:
		_kind = building_kind
		position = location
		entrance_turns = turns

	func kind() -> Building.Kind:
		return _kind


var _module_index := SpatialIndex.new()
var _building_entrances: Dictionary[Building, Building]
var _buildings: Node2D
var _parks: Node2D
var _cobblestone_streets: Node2D
var _tram_lines: Node2D
var _isometric: IsometricBuildings
var _routes: Routes
var _track_routes: Routes
var _map_bounds: Rect2
var _construction_bounds: Rect2
var _can_build_kind: Callable
var _can_afford: Callable
var _prison_occupancy: Callable
var zoned_lots: Dictionary[Vector2, Dictionary]


func configure(layout: Dictionary[Building, Building], buildings: Node2D, parks: Node2D,
		streets: Node2D, tram_lines: Node2D, isometric: IsometricBuildings, routes: Routes,
		track_routes: Routes, map_bounds: Rect2, construction_bounds: Rect2,
		can_build_kind: Callable, can_afford: Callable, prison_occupancy: Callable) -> void:
	_building_entrances = layout
	_buildings = buildings
	_parks = parks
	_cobblestone_streets = streets
	_tram_lines = tram_lines
	_isometric = isometric
	_routes = routes
	_track_routes = track_routes
	_map_bounds = map_bounds
	_construction_bounds = construction_bounds
	_can_build_kind = can_build_kind
	_can_afford = can_afford
	_prison_occupancy = prison_occupancy
	for tile: Building in layout:
		update_module(tile)


func update_module(tile: Building) -> void:
	var footprint := Building.module_footprint(tile.position, tile.kind())
	var area := _routes.clearance_rect(footprint).merge(footprint)
	# Una puerta puede cambiar de orientación o abrirse después de una demolición.
	for turns in 4:
		area = area.merge(Routes.access_area(tile.position, turns, footprint.size.x * 0.5))
	_module_index.update(tile, area)


func remove_module(tile: Building) -> void:
	_module_index.remove(tile)


func connection_for(location: Vector2, kind: Building.Kind, turns: int,
		prefer_module_entrance: bool, layout: Dictionary[Building, Building]) -> Placement:
	var footprint := Building.module_footprint(location, kind)
	# Mismo margen que BuildingConnectivity.edge_neighbors para los bordes aproximados.
	var extent := footprint.position.abs().max(footprint.end.abs())
	var nearby: Dictionary[Building, Building] = {}
	for tile: Building in _module_index.candidates(footprint.grow(maxf(1.0, maxf(extent.x, extent.y) * 0.00002))):
		if not tile.private_property:
			nearby[tile] = layout[tile]
	var placement := Placement.new()
	placement.joining = BuildingConnectivity.adjacent_entrances(footprint, kind, nearby)
	placement.retained_entrance = BuildingConnectivity.entrance_to_keep(
		placement.joining, footprint, location, kind, turns, prefer_module_entrance, nearby)
	return placement


func _building_residents() -> Array[Node]:
	var residents: Array[Node] = []
	for person in _buildings.get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		var entrance := person.get_parent() as Building
		if entrance != null and _building_entrances.has(entrance):
			residents.append(person)
	return residents


func can_place(location: Vector2, kind: Building.Kind, turns: int, prefer_module_entrance: bool) -> bool:
	if not _can_build_kind.call(kind):
		return false
	return _check_placement(location, kind, turns, prefer_module_entrance, _building_entrances) != null


func can_place_informal_home(location: Vector2, turns: int) -> bool:
	return _check_placement(location, Building.Kind.INFORMAL_HOME, turns, true, _building_entrances) != null


func building_bounds(kind: Building.Kind) -> Rect2:
	return _map_bounds if kind == Building.Kind.SECURITY_FENCE else _construction_bounds


func overlaps_zoning(footprint: Rect2) -> bool:
	var half_cell := Vector2.ONE * Building.MODULE_SIZE * 0.5
	var first := Vector2i(((footprint.position - half_cell) / Building.MODULE_SIZE).floor())
	var last := Vector2i(((footprint.end + half_cell) / Building.MODULE_SIZE).ceil())
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var center := Vector2(x, y) * Building.MODULE_SIZE
			if zoned_lots.has(center) and footprint.intersects(Building.module_footprint(
					center, Building.Kind.LOW_DENSITY_RESIDENTIAL)):
				return true
	return false


func zoned_building_turns(location: Vector2, kind: Building.Kind, check_occupants := true) -> int:
	var residents := null if check_occupants else SpatialIndex.new()
	for turns in 4:
		if _check_placement(location, kind, turns, true, _building_entrances, residents, {}, {}, true) != null:
			return turns
	return -1


func _check_placement(
	location: Vector2, kind: Building.Kind, turns: int, prefer_module_entrance: bool,
	layout: Dictionary[Building, Building], residents: SpatialIndex = null,
	relocated: Dictionary[Building.Inhabitant, Vector2] = {},
	planned_owners: Dictionary[Building, Building.Inhabitant] = {}, private_placement := false
) -> Placement:
	var footprint := Building.module_footprint(location, kind)
	if not building_bounds(kind).encloses(footprint) or overlaps_park(footprint):
		return null
	if not private_placement and overlaps_zoning(footprint):
		return null
	var clearance := _routes.clearance_rect(footprint)
	var security_module := Building.is_security_module(kind)
	var placement := Placement.new()
	var retained_entrance: Building
	var access := Rect2()
	if not security_module:
		if not private_placement:
			placement = connection_for(location, kind, turns, prefer_module_entrance, layout)
		var joining := placement.joining
		for entrance: Building in joining:
			var owner: Building.Inhabitant = planned_owners.get(entrance, entrance.business_owner)
			if owner == null:
				continue
			if placement.business_owner != null and placement.business_owner != owner:
				return null
			placement.business_owner = owner
		if kind == Building.Kind.PRISON and joining.size() > 1:
			var inmates := 0
			for prison in joining:
				inmates += _prison_occupancy.call(prison)
			if inmates > Prison.MAX_STAFF * Prison.CAPACITY_PER_EMPLOYEE:
				return null
		retained_entrance = placement.retained_entrance
		access = Routes.access_area(location, turns, footprint.size.x * 0.5)
		if retained_entrance != null:
			access = Routes.access_area(retained_entrance.position, retained_entrance.entrance_turns,
				Building.module_size(retained_entrance.kind()) * 0.5)
			if clearance.intersects(access):
				return null
		if not _routes.bounds.encloses(Rect2(_buildings.to_global(access.position), access.size)):
			return null
	if _overlaps_transport(Rect2(_buildings.to_global(footprint.position), footprint.size)):
		return null
	var nearby := _module_index.candidates(clearance.merge(footprint))
	if not security_module:
		for building: Building in _module_index.candidates(access):
			if not nearby.has(building):
				nearby.append(building)
	for building: Building in nearby:
		var occupied := Building.module_footprint(building.position, building.kind())
		if footprint.intersects(occupied):
			return null
		var occupied_clearance := _routes.clearance_rect(occupied)
		var entrance_owner: Building = layout[building]
		var entrance_stays_open := entrance_owner == building and not placement.joining.has(entrance_owner) \
			and not Building.is_security_module(building.kind())
		if entrance_stays_open and clearance.intersects(Routes.access_area(
				building.position, entrance_owner.entrance_turns, occupied.size.x * 0.5)):
			return null
		if not security_module and building != retained_entrance and occupied_clearance.intersects(access):
			return null
	var occupants: Array = _building_residents() if residents == null else residents.candidates(clearance)
	for child: Building.Inhabitant in occupants:
		var resident_position: Vector2 = relocated.get(child, _buildings.to_local(child.global_position))
		if clearance.has_point(resident_position):
			var entrance_will_move := not relocated.has(child) and placement.joining.any(
				func(entrance: Building) -> bool:
					return entrance != retained_entrance and child.is_using_entrance(entrance)
			)
			if not entrance_will_move:
				return null
	return placement


func _overlaps_tram(world_footprint: Rect2) -> bool:
	var track_clearance := _track_routes.clearance_rect(world_footprint)
	for tram: TramLine in _tram_lines.get_children():
		if tram.overlaps_platforms(world_footprint):
			return true
		var points := tram.segments()
		for index in range(1, points.size()):
			if Routes.segment_intersects_area(points[index - 1], points[index], track_clearance):
				return true
	return false


func _overlaps_transport(world_footprint: Rect2) -> bool:
	return _overlaps_tram(world_footprint) or overlaps_street(world_footprint)


func overlaps_street(world_footprint: Rect2) -> bool:
	return _isometric.streets.overlaps(world_footprint)


func overlaps_park(footprint: Rect2) -> bool:
	for park: Park in _parks.get_children():
		if footprint.intersects(Park.footprint(park.position)):
			return true
	return false


func can_place_park(location: Vector2) -> bool:
	var footprint := Park.footprint(location)
	if not _construction_bounds.encloses(footprint) or overlaps_park(footprint) or overlaps_zoning(footprint):
		return false
	for tile: Building in _module_index.candidates(footprint):
		if footprint.intersects(Building.module_footprint(tile.position, tile.kind())):
			return false
	return not _overlaps_transport(Rect2(_parks.to_global(footprint.position), footprint.size))


func can_place_street(location: Vector2) -> bool:
	var footprint := CobblestoneStreet.footprint(location)
	if not _map_bounds.encloses(footprint) or overlaps_park(footprint) or overlaps_zoning(footprint):
		return false
	for tile: Building in _module_index.candidates(footprint):
		if footprint.intersects(Building.module_footprint(tile.position, tile.kind())):
			return false
	# Las calles pueden solaparse parcialmente entre sí; solo se prohíbe
	# duplicar el mismo centro.
	if _isometric.streets.has_module_center(_cobblestone_streets.to_global(location)):
		return false
	return not _overlaps_tram(Rect2(_cobblestone_streets.to_global(footprint.position), footprint.size))


func module_access_is_clear(tile: Building, turns: int) -> bool:
	var access := Routes.access_area(tile.position, turns, Building.module_size(tile.kind()) * 0.5)
	if not _routes.bounds.encloses(Rect2(_buildings.to_global(access.position), access.size)):
		return false
	for other: Building in _module_index.candidates(access):
		if other != tile and _routes.clearance_rect(
				Building.module_footprint(other.position, other.kind())).intersects(access):
			return false
	return true


func plan_drag(origin: Vector2, module_size: Vector2, end: Vector2, kind: Building.Kind,
		turns: int, prefer_entrance: bool, park: bool, street: bool, cost: int) -> Array[Vector2]:
	var locations: Array[Vector2] = []
	var pending: Array[Building] = []
	var planned_owners: Dictionary[Building, Building.Inhabitant] = {}
	var layout: Dictionary[Building, Building] = {}
	if not park and not street:
		layout = _building_entrances.duplicate()
	if not park and not street and not _can_build_kind.call(kind):
		return locations
	var extent := end.abs()
	var columns := ceili(extent.x / module_size.x) + 1
	var count := columns * (ceili(extent.y / module_size.y) + 1)
	if not park and not street and (kind == Building.Kind.CENTRAL_BANK or kind == Building.Kind.GOVERNMENT_HOUSE):
		count = 1
	var residents: SpatialIndex
	var occupants: Array[Node] = []
	var relocated: Dictionary[Building.Inhabitant, Vector2] = {}
	for index in range(count):
		var row := floori(float(index) / columns)
		var tile_offset := (Vector2(index % columns, row) * module_size).min(extent)
		var location := origin + tile_offset * end.sign()
		if street and _isometric.streets.has_module_center(_cobblestone_streets.to_global(location)):
			continue
		if not _can_afford.call((locations.size() + 1) * cost):
			break
		if park:
			if not can_place_park(location):
				break
		elif street:
			if not can_place_street(location):
				break
		else:
			if residents == null:
				residents = SpatialIndex.new()
				occupants = _building_residents()
				for person: Building.Inhabitant in occupants:
					residents.update(person, Rect2(_buildings.to_local(person.global_position), Vector2.ZERO))
			var placement := _check_placement(location, kind, turns, prefer_entrance, layout, residents, relocated, planned_owners)
			if placement == null:
				break
			if index + 1 == count or Building.is_security_module(kind):
				locations.append(location)
				continue
			# Simula las uniones y sus entradas sin modificar los edificios del mapa.
			var module: Building = PlannedModule.new(kind, location, turns)
			pending.append(module)
			var joining := placement.joining
			var entrance := placement.retained_entrance
			if entrance == null:
				entrance = module
			joining.erase(entrance)
			if not joining.is_empty():
				var offset := Routes.ACCESS_OFFSET + Vector2((module_size.x - Building.MODULE_SIZE) * 0.5, 0)
				var access := entrance.position + offset.rotated(entrance.entrance_turns * PI / 2.0)
				for tile: Building in layout:
					if joining.has(layout[tile]):
						layout[tile] = entrance
				for person: Building.Inhabitant in occupants:
					if not relocated.has(person) and joining.any(person.is_using_entrance):
						relocated[person] = access
						residents.update(person, Rect2(access, Vector2.ZERO))
			layout[module] = entrance
			planned_owners[entrance] = placement.business_owner
			update_module(module)
		locations.append(location)
	for module in pending:
		remove_module(module)
		module.free()
	return locations
