extends Node

const Validation := preload("res://saves/save_validation.gd")
const PoliticalStability := preload("res://world/political_stability.gd")
const Building := preload("res://buildings/building.gd")

const DIRECTORY := "user://saves"
const BACKUP_SUFFIX := ".bak"
const VERSION := 30
const DAY_DURATION := 240.0
const EXECUTION_PENALTY_DURATION := Validation.EXECUTION_PENALTY_DURATION
const MAP_SCENE := "res://world/map.tscn"
const MENU_SCENE := "res://ui/main_menu.tscn"
const Resident := preload("res://inhabitants/inhabitant.gd")

var active_id := ""
var active_name := ""
var pending_city: Dictionary = {}
var pending_governor_identity: Dictionary = {}


func start_city(city_name: String, slot_id := "", city: Dictionary = {}, governor_identity: Dictionary = {}) -> Error:
	var error := get_tree().change_scene_to_file(MAP_SCENE)
	if error == OK:
		active_id = Crypto.new().generate_random_bytes(16).hex_encode() if slot_id.is_empty() else slot_id
		active_name = city_name
		pending_city = city
		pending_governor_identity = governor_identity.duplicate()
		get_tree().paused = false
	return error


func take_pending_city() -> Dictionary:
	var city := pending_city
	pending_city = {}
	return city


func take_pending_governor_identity() -> Dictionary:
	var identity := pending_governor_identity
	pending_governor_identity = {}
	return identity


func save_city(city: Dictionary) -> Error:
	if active_id.is_empty():
		active_id = Crypto.new().generate_random_bytes(16).hex_encode()
		active_name = "Mi ciudad"
	var folder_error := DirAccess.make_dir_recursive_absolute(DIRECTORY)
	if folder_error != OK:
		return folder_error
	var path := _path(active_id)
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var record := {
		"version": VERSION, "id": active_id, "name": active_name,
		"saved_at": Time.get_unix_time_from_system(), "city": city,
	}
	file.store_string(JSON.stringify(record, "", true, true))
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		return write_error
	if not _valid_record(_read(temporary), active_id, false):
		DirAccess.remove_absolute(temporary)
		return ERR_INVALID_DATA
	var previous := _read(path)
	if _valid_record(_migrate_record(previous), active_id):
		var backup := path + BACKUP_SUFFIX
		var backup_temporary := backup + ".tmp"
		var backup_error := DirAccess.copy_absolute(path, backup_temporary)
		if backup_error != OK:
			return backup_error
		backup_error = DirAccess.rename_absolute(backup_temporary, backup)
		if backup_error != OK:
			return backup_error
	var replace_error := DirAccess.rename_absolute(temporary, path)
	if replace_error == OK:
		_write_slot_summary(path, _slot_summary(active_id, record, FileAccess.get_modified_time(path)))
	return replace_error


func list_slots() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(DIRECTORY):
		return result
	for filename in DirAccess.get_files_at(DIRECTORY):
		if filename.ends_with(".json" + BACKUP_SUFFIX):
			var primary := filename.trim_suffix(BACKUP_SUFFIX)
			if not FileAccess.file_exists(DIRECTORY.path_join(primary)):
				result.append(_read_slot_summary(primary.get_basename()))
			continue
		if filename.get_extension() != "json":
			continue
		var slot_id := filename.get_basename()
		result.append(_read_slot_summary(slot_id))
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.saved_at > b.saved_at)
	return result


func _slot_summary(slot_id: String, record: Dictionary, modified_at: int) -> Dictionary:
	var city: Variant = record.get("city")
	var day: Variant = city.get("day") if city is Dictionary else null
	var saved_at: Variant = record.get("saved_at")
	var city_name: Variant = record.get("name")
	return {
		"id": slot_id,
		"name": city_name if Validation.valid_name(city_name) else "Partida sin identificar (%s)" % slot_id,
		"day": int(day) if Validation.integer(day, 1) else 0,
		"population": _saved_population(city),
		"saved_at": float(saved_at) if Validation.timestamp(saved_at) else float(modified_at),
	}


func _saved_population(city: Variant) -> int:
	if not city is Dictionary:
		return 0
	var buildings: Variant = city.get("buildings")
	if not buildings is Array:
		return 0
	var total := 0
	for building in buildings:
		if not building is Dictionary:
			continue
		var residents: Variant = building.get("residents")
		if residents is Array:
			total += residents.size()
	return total


func _read_slot_summary(slot_id: String) -> Dictionary:
	var path := _path(slot_id)
	var modified_at := FileAccess.get_modified_time(path)
	var file := FileAccess.open(path, FileAccess.READ)
	var size := file.get_length() if file != null else -1
	var cached := _read(path + ".meta")
	var summary: Variant = cached.get("summary")
	if size >= 0 and cached.get("modified_at") == modified_at and cached.get("size") == size \
			and summary is Dictionary and summary.get("id") == slot_id and summary.get("name") is String \
			and Validation.integer(summary.get("day"), 0) \
			and Validation.integer(summary.get("population"), 0) \
			and Validation.timestamp(summary.get("saved_at")):
		return summary
	# Las partidas anteriores obtienen su ficha en el primer listado.
	var record := _read(path)
	if record.is_empty():
		var backup := path + BACKUP_SUFFIX
		return _slot_summary(slot_id, _read(backup), FileAccess.get_modified_time(backup))
	summary = _slot_summary(slot_id, record, modified_at)
	_write_slot_summary(path, summary)
	return summary


func _write_slot_summary(path: String, summary: Dictionary) -> void:
	var save_file := FileAccess.open(path, FileAccess.READ)
	if save_file == null:
		return
	var cache_path := path + ".meta"
	var temporary := cache_path + ".tmp"
	var cache_file := FileAccess.open(temporary, FileAccess.WRITE)
	if cache_file == null:
		return
	cache_file.store_string(JSON.stringify({
		"modified_at": FileAccess.get_modified_time(path),
		"size": save_file.get_length(),
		"summary": summary,
	}))
	cache_file.flush()
	var error := cache_file.get_error()
	cache_file.close()
	if error == OK:
		DirAccess.rename_absolute(temporary, cache_path)


func delete_slot(slot_id: String) -> String:
	if slot_id.get_file() != slot_id or slot_id.is_empty():
		return "No se pudo eliminar la partida."
	var path := _path(slot_id)
	var backup := path + BACKUP_SUFFIX
	var meta := path + ".meta"
	var existed := FileAccess.file_exists(path) or FileAccess.file_exists(backup)
	if not existed:
		return "La partida ya no existe."
	if FileAccess.file_exists(path) and DirAccess.remove_absolute(path) != OK:
		return "No se pudo eliminar la partida."
	if FileAccess.file_exists(backup) and DirAccess.remove_absolute(backup) != OK:
		return "No se pudo eliminar la copia de seguridad."
	if FileAccess.file_exists(meta):
		DirAccess.remove_absolute(meta)
	for temp in [path + ".tmp", backup + ".tmp", meta + ".tmp"]:
		if FileAccess.file_exists(temp):
			DirAccess.remove_absolute(temp)
	if active_id == slot_id:
		active_id = ""
		active_name = ""
	return ""


func load_slot(slot_id: String) -> String:
	if slot_id.get_file() != slot_id or slot_id.is_empty():
		return "No se pudo leer la partida."
	var record := _migrate_record(_read(_path(slot_id)))
	if _incompatible_version(record):
		return "La partida pertenece a una versión incompatible."
	if not _valid_record(record, slot_id):
		record = _migrate_record(_read(_path(slot_id) + BACKUP_SUFFIX))
		if _incompatible_version(record):
			return "La partida pertenece a una versión incompatible."
		if not _valid_record(record, slot_id):
			return "El archivo de la partida está dañado o no se pudo leer."
	if start_city(record.name, slot_id, record.city) != OK:
		return "No se pudo abrir el mapa."
	return ""


func _incompatible_version(record: Dictionary) -> bool:
	var version: Variant = record.get("version")
	return Validation.integer(version, 0) and version != VERSION


func _migrate_record(record: Dictionary) -> Dictionary:
	if record.get("version") == 22:
		if record.get("city") is Dictionary:
			record.city["execution_penalty_deadlines"] = []
		record.version = 23
	if record.get("version") == 23:
		if record.get("city") is Dictionary:
			record.city["political_stability"] = PoliticalStability.new().save_state()
		record.version = 24
	if record.get("version") == 24:
		if record.get("city") is Dictionary and record.city.get("crime") is Dictionary:
			record.city.crime["coup_officers"] = []
			record.city.crime["coup_arrival_deadline"] = 0
		record.version = 25
	if record.get("version") == 25:
		if record.get("city") is Dictionary and record.city.get("crime") is Dictionary:
			record.city.crime["coup_detainees"] = []
		record.version = 26
	if record.get("version") == 26:
		if record.get("city") is Dictionary and record.city.get("buildings") is Array:
			for building: Variant in record.city.buildings:
				if building is Dictionary:
					building["health"] = 100
		record.version = 27
	if record.get("version") == 27:
		if record.get("city") is Dictionary:
			record.city["zoned_lots"] = []
			record.city["private_rent_today"] = 0
			if record.city.get("buildings") is Array:
				for building: Variant in record.city.buildings:
					if building is Dictionary:
						building["private_property"] = false
						building["property_owner"] = ""
						building["estate_balance"] = 0
		record.version = 28
	if record.get("version") == 28:
		if record.get("city") is Dictionary:
			record.city["zoning_unlocked"] = _saved_population(record.city) >= Building.ZONING_MIN_POPULATION
		record.version = 29
	if record.get("version") == 29:
		record.version = VERSION
	return record


func _valid_record(record: Dictionary, slot_id: String, allow_excess_jobs := true) -> bool:
	var city: Variant = record.get("city")
	if not city is Dictionary or record.get("version") != VERSION \
			or record.get("id") != slot_id or not Validation.valid_name(record.get("name")) \
			or not Validation.timestamp(record.get("saved_at")) \
			or not city.get("route_points") is Array or not city.get("crime") is Dictionary \
			or not city.has("exterior_profile"):
		return false
	return Validation.valid_city(city, allow_excess_jobs)


func _path(slot_id: String) -> String:
	return DIRECTORY.path_join(slot_id + ".json")


func _read(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return {}
	return json.data if json.data is Dictionary else {}


func vector_data(value: Vector2) -> Array:
	return [value.x, value.y]


func read_vector(value: Array) -> Vector2:
	return Vector2(value[0], value[1])


func points_data(points: PackedVector2Array) -> Array:
	var result: Array = []
	for point in points:
		result.append(vector_data(point))
	return result


func route_points_ref(path: Resident.Routes.RoutePoints, route_ids: Dictionary) -> int:
	var views: Dictionary = route_ids.views
	var sequences: Dictionary = route_ids.sequences
	if not views.has(path):
		var points := path.to_packed()
		if not sequences.has(points):
			sequences[points] = sequences.size()
		views[path] = sequences[points]
	return views[path]


func route_points_data(route_ids: Dictionary) -> Array:
	var sequences: Dictionary = route_ids.sequences
	var result: Array = []
	result.resize(sequences.size())
	for points: PackedVector2Array in sequences:
		result[sequences[points]] = points_data(points)
	return result


func read_route_points(points: Array, restored_paths: Dictionary) -> Resident.Routes.RoutePoints:
	if not restored_paths.has(points):
		restored_paths[points] = Resident.Routes.RoutePoints.new(read_points(points))
	return restored_paths[points]


func read_points(points: Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in points:
		result.append(read_vector(point))
	return result
