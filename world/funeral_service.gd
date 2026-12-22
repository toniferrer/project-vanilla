extends RefCounted

const Building := preload("res://buildings/building.gd")
const Resident := preload("res://inhabitants/inhabitant.gd")
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const Cemetery := preload("res://buildings/cemetery.gd")

var bodies: Array[Dictionary] = []
var _active := {}
var _last_dispatch_minute := -1
var _access_revision := -1
var _body_access := {}


func add_body(map, body: Dictionary) -> void:
	bodies.append(body)
	body.marker = map._draw_body(SaveGames.read_vector(body.position))
	_last_dispatch_minute = -1


func counts(cemetery: Building) -> Vector2i:
	var result := Vector2i.ZERO
	for body in bodies:
		if body.get("cemetery") == cemetery:
			if body.has("worker"):
				result.y += 1
			else:
				result.x += 1
	return result


func pending_count() -> int:
	var pending := 0
	for body in bodies:
		pending += int(not body.has("cemetery"))
	return pending


func tick(map, minute: int) -> void:
	reconcile()
	for worker: Resident in _active.keys():
		var body: Dictionary = _active[worker]
		if not worker.security_trip_arrived():
			continue
		if body.get("returning", false):
			_active.erase(worker)
			body.erase("worker")
			body.erase("returning")
			body.marker.queue_free()
			body.erase("marker")
			worker.finish_funeral_trip(true)
			continue
		var destination := Routes.access_point(body.cemetery)
		var path: PackedVector2Array = map._routes.find_path(worker.global_position, destination)
		if path.is_empty() and worker.global_position.distance_squared_to(destination) > 1.0:
			_cancel(worker, body)
			continue
		body.returning = true
		body.marker.hide()
		_body_access.erase(body.id)
		_last_dispatch_minute = -1
		worker.start_security_trip(destination, path, true)
	if _last_dispatch_minute != minute:
		_last_dispatch_minute = minute
		_dispatch(map)


func reconcile() -> void:
	for worker: Resident in _active.keys():
		var body: Dictionary = _active[worker]
		if not _worker_valid(worker, body.cemetery) or worker.security_trip_blocked():
			_cancel(worker, body)


func release_worker(worker: Resident) -> void:
	if _active.has(worker):
		_cancel(worker, _active[worker])


func _worker_valid(worker: Resident, cemetery: Building) -> bool:
	return is_instance_valid(worker) and not worker.is_queued_for_deletion() \
		and not worker.is_leaving_city() and not worker.is_in_prison() \
		and worker.is_assigned_to(cemetery) and worker.has_funeral_trip() and worker.security_destination().is_finite()


func _cancel(worker: Resident, body: Dictionary) -> void:
	_active.erase(worker)
	if is_instance_valid(worker) and not worker.is_queued_for_deletion():
		worker.finish_funeral_trip(false)
	body.erase("worker")
	body.erase("cemetery")
	body.erase("returning")
	body.marker.show()
	_last_dispatch_minute = -1


func _dispatch(map) -> void:
	var awaiting_collection := 0
	for body in bodies:
		awaiting_collection += int(not body.has("cemetery") or (body.has("worker") and not body.get("returning", false)))
	if awaiting_collection == 0:
		map._ui.update_body_notifications(0, 0, 0)
		return
	var available := {}
	var spaces := {}
	var cemeteries: Array[Building] = []
	for body in bodies:
		if body.has("cemetery"):
			var cemetery: Building = body.cemetery
			spaces[cemetery] = int(spaces.get(cemetery, cemetery.group_capacity())) - 1
	for cemetery: Building in map._modules_by_entrance:
		if not cemetery is Cemetery:
			continue
		cemeteries.append(cemetery)
		if not spaces.has(cemetery):
			spaces[cemetery] = cemetery.group_capacity()
		if spaces[cemetery] <= 0:
			continue
		var workers: Array[Resident] = []
		for id in cemetery.employment_service().serving_ids():
			var worker := instance_from_id(id) as Resident
			if is_instance_valid(worker) and worker.is_available_for_security_trip() and not _active.has(worker) \
					and worker.duty_workplace() == cemetery:
				workers.append(worker)
		if not workers.is_empty():
			available[cemetery] = workers
	var inaccessible := 0
	if _access_revision != map._routes.revision:
		_access_revision = map._routes.revision
		_body_access.clear()
	for body in bodies:
		if body.has("cemetery"):
			continue
		var destination := SaveGames.read_vector(body.position)
		var choices := available.keys()
		choices.shuffle()
		for cemetery: Building in choices:
			var worker: Resident = available[cemetery].back()
			var origin := worker.security_trip_origin()
			var path: PackedVector2Array = map._routes.find_path(origin, destination)
			if path.is_empty() and origin.distance_squared_to(destination) > 1.0:
				continue
			body.cemetery = cemetery
			body.worker = worker
			spaces[cemetery] -= 1
			_active[worker] = body
			available[cemetery].pop_back()
			if available[cemetery].is_empty() or spaces[cemetery] == 0:
				available.erase(cemetery)
			worker.begin_funeral_trip(destination, path)
			break
		if not body.has("worker"):
			if not cemeteries.is_empty() and not _body_reachable(map, body.id, destination, cemeteries):
				inaccessible += 1
	map._ui.update_body_notifications(awaiting_collection, cemeteries.size(), inaccessible)


func _body_reachable(map, id: String, destination: Vector2, cemeteries: Array[Building]) -> bool:
	if not _body_access.has(id):
		var reachable := false
		if map._routes.is_walkable(destination):
			for cemetery in cemeteries:
				var origin := Routes.access_point(cemetery)
				var path: PackedVector2Array = map._routes.find_path(origin, destination)
				if not path.is_empty() or origin.distance_squared_to(destination) <= 1.0:
					reachable = true
					break
		_body_access[id] = reachable
	return _body_access[id]


func prepare_demolition(map, cemetery: Building, remaining_capacity: int) -> bool:
	var used := counts(cemetery)
	if used.x + used.y <= remaining_capacity:
		return true
	var slots := {}
	for target: Building in map._modules_by_entrance:
		if target is Cemetery and target != cemetery:
			var count := counts(target)
			if count.x + count.y >= target.group_capacity():
				continue
			var path: PackedVector2Array = map._routes.find_path(Routes.access_point(cemetery), Routes.access_point(target))
			if not path.is_empty():
				slots[target] = target.group_capacity() - count.x - count.y
	var transfers := []
	for body in bodies:
		if body.get("cemetery") != cemetery:
			continue
		if remaining_capacity > 0:
			remaining_capacity -= 1
			continue
		if slots.is_empty():
			return false
		var destination: Building = slots.keys().pick_random()
		transfers.append([body, destination])
		slots[destination] -= 1
		if slots[destination] == 0:
			slots.erase(destination)
	for transfer in transfers:
		var body: Dictionary = transfer[0]
		if body.has("worker"):
			_cancel(body.worker, body)
		else:
			body.cemetery = transfer[1]
	return true


func update_entrance(previous: Building, replacement: Building) -> void:
	for body in bodies:
		if body.get("cemetery") == previous:
			if body.has("worker"):
				_cancel(body.worker, body)
			else:
				body.cemetery = replacement


func redistribute_after_demolition(previous: Building, components: Array[Building]) -> void:
	var free := {}
	for component in components:
		free[component] = component.group_capacity()
	for body in bodies:
		if body.get("cemetery") != previous:
			continue
		if int(free.get(previous, 0)) > 0:
			free[previous] -= 1
		elif body.has("worker"):
			_cancel(body.worker, body)
		else:
			var choices := components.filter(func(component: Building) -> bool: return free[component] > 0)
			var destination: Building = choices.pick_random()
			body.cemetery = destination
			free[destination] -= 1


func save_state(indices: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for body in bodies:
		var state := {"id": body.id, "position": body.position, "day": body.day, "cause": body.cause}
		if body.has("cemetery"):
			state.cemetery = indices[body.cemetery]
		if body.has("worker"):
			state.worker = body.worker.save_id
			state.returning = body.get("returning", false)
		result.append(state)
	return result


func restore_state(map, records: Array, tiles: Array, residents: Dictionary) -> void:
	for record: Dictionary in records:
		var body := record.duplicate()
		add_body(map, body)
		body.erase("cemetery")
		body.erase("worker")
		body.erase("returning")
		if not record.has("cemetery"):
			continue
		var cemetery: Building = tiles[int(record.cemetery)]
		if not record.has("worker"):
			body.cemetery = cemetery
			body.marker.queue_free()
			body.erase("marker")
			continue
		var worker: Resident = residents.get(record.worker)
		if not is_instance_valid(worker) or not worker.is_assigned_to(cemetery):
			if is_instance_valid(worker):
				worker._cancel_work_trip()
			continue
		var returning: bool = record.get("returning", false)
		var destination := Routes.access_point(cemetery) if returning else SaveGames.read_vector(body.position)
		var origin := worker.security_trip_origin()
		var path: PackedVector2Array = map._routes.find_path(origin, destination)
		if path.is_empty() and origin.distance_squared_to(destination) > 1.0:
			worker.begin_funeral_trip(destination, path)
			worker.finish_funeral_trip(false)
			continue
		body.cemetery = cemetery
		body.worker = worker
		body.returning = returning
		body.marker.visible = not returning
		_active[worker] = body
		worker.begin_funeral_trip(destination, path)
