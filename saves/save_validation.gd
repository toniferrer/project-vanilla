extends RefCounted

const DAY_DURATION := 240.0
const EXECUTION_PENALTY_DURATION := 7 * DAY_DURATION
const Tram := preload("res://world/transport/tram_line.gd")
const Resident := preload("res://inhabitants/inhabitant.gd")
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const Building := preload("res://buildings/building.gd")
const PoliceStation := preload("res://buildings/police_station.gd")
const Cemetery := preload("res://buildings/cemetery.gd")
const Prison := preload("res://buildings/prison.gd")
const Residential := preload("res://buildings/residential.gd")
const Settlements := preload("res://world/housing/informal_settlements.gd")
const Park := preload("res://buildings/park.gd")
const CobblestoneStreet := preload("res://world/transport/cobblestone_street.gd")
const Industry := preload("res://buildings/industrial.gd")
const Commerce := preload("res://buildings/commercial.gd")
const WalkingTrails := preload("res://world/transport/walking_trails.gd")
const CityLaws := preload("res://laws/city_laws.gd")
const CityEconomy := preload("res://world/economy/city_economy.gd")
const PoliticalStability := preload("res://world/political_stability.gd")
const ExternalConnection := preload("res://world/external_connection.gd")


static func valid_name(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty() and value.length() <= 48


static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _valid_political_stability(state: Variant, day: int) -> bool:
	if state is not Dictionary:
		return false
	var pressure: Variant = state.get("pressure_history")
	var support: Variant = state.get("support_history")
	if pressure is not Array or support is not Array or pressure.size() != support.size() \
			or pressure.size() > mini(PoliticalStability.HISTORY_DAYS, day - 1):
		return false
	for index in pressure.size():
		if not integer(pressure[index], 0, 100) \
				or not integer(support[index], PoliticalStability.NO_POLICE_SUPPORT, 100):
			return false
	return integer(state.get("critical_days"), 0, mini(pressure.size(), PoliticalStability.TRIGGER_DAYS - 1)) \
		and integer(state.get("crisis_deadline"), 0, day + PoliticalStability.CRISIS_DAYS)


static func timestamp(value: Variant) -> bool:
	return _number(value) and value >= 0 and value < 253402300800.0


static func integer(value: Variant, minimum := -9007199254740991, maximum := 9007199254740991) -> bool:
	return _number(value) and value == floorf(float(value)) and value >= minimum and value <= maximum


static func read_vector(value: Array) -> Vector2:
	return Vector2(float(value[0]), float(value[1]))


static func _vector(value: Variant) -> bool:
	return value is Array and value.size() == 2 and _number(value[0]) and _number(value[1]) \
		and absf(value[0]) <= 6144.0 and absf(value[1]) <= 6144.0


static func _points(value: Variant) -> bool:
	if not value is Array or value.size() < 2:
		return false
	for index in value.size():
		if not _vector(value[index]):
			return false
		if index > 0 and read_vector(value[index]).is_equal_approx(read_vector(value[index - 1])):
			return false
	return true


static func _valid_walking_marks(marks: Variant) -> bool:
	if not marks is Array:
		return false
	var cells := {}
	for mark: Variant in marks:
		if not mark is Array or mark.size() != 4 \
				or not integer(mark[0], -2147483648, 2147483647) \
				or not integer(mark[1], -2147483648, 2147483647) \
				or not _number(mark[2]) or mark[2] <= 0.0 or mark[2] > WalkingTrails.MARK_SECONDS \
				or not _number(mark[3]) or mark[3] < 0.0 or mark[3] > DAY_DURATION * WalkingTrails.LIFETIME_DAYS:
			return false
		if (mark[2] == WalkingTrails.MARK_SECONDS) != (mark[3] > 0.0):
			return false
		var cell := Vector2i(int(mark[0]), int(mark[1]))
		if cells.has(cell):
			return false
		cells[cell] = true
	return true


static func valid_city(city: Variant, allow_excess_jobs := false) -> bool:
	if not city is Dictionary or not integer(city.get("day"), 1) \
			or not integer(city.get("weekly_rest_count"), 0, 3) \
			or not integer(city.get("admitted_today"), 0) \
			or not _number(city.get("elapsed")) or city.elapsed < 0 or city.elapsed >= DAY_DURATION \
			or not integer(city.get("balance")) \
			or not _vector(city.get("camera")) or not _number(city.get("zoom")) \
			or city.zoom < 0.25 or city.zoom > 4.0 or not integer(city.get("next_line"), 1):
		return false
	if city.get("connected_sidewalk_routes") != true:
		return false
	if not city.get("has_shown_central_bank_intro") is bool:
		return false
	if not city.get("has_shown_government_house_intro") is bool:
		return false
	if not city.get("zoning_unlocked") is bool:
		return false
	if city.has("governor_identity"):
		var identity: Variant = city.governor_identity
		if not identity is Dictionary or not valid_name(identity.get("full_name")) \
				or not integer(identity.get("sex"), Resident.Sex.MAN, Resident.Sex.WOMAN):
			return false
	var profile: Variant = city.get("exterior_profile")
	if not profile is Dictionary or profile.get("name") not in ExternalConnection.TERRITORY_NAMES \
			or profile.get("regime") not in ExternalConnection.REGIMES \
			or not integer(profile.get("stability"), 0, 100) \
			or not integer(profile.get("suspension_changed_day", 0), 0, int(city.day)):
		return false
	var reason: Variant = profile.get("stability_reason", "")
	var change: Variant = profile.get("stability_change", 0)
	if not integer(change, -ExternalConnection.SUSPENSION_PENALTY, ExternalConnection.OPEN_BORDER_RECOVERY) \
			or (change == 0 and reason != "") \
			or (change != 0 and not ExternalConnection.STABILITY_REASONS.has(reason)):
		return false
	var route_points: Variant = city.get("route_points")
	if route_points is not Array:
		return false
	for points in route_points:
		if not _valid_route_points(points):
			return false
	if not _valid_monetary_state(city.get("monetary")):
		return false
	if not CityLaws.valid_state(city.get("laws")):
		return false
	if not _number(city.get("average_wealth")):
		return false
	if not integer(city.get("wellbeing"), 0, 100):
		return false
	if not _valid_political_stability(city.get("political_stability"), int(city.day)):
		return false
	var execution_deadlines: Variant = city.get("execution_penalty_deadlines")
	if execution_deadlines is not Array:
		return false
	var now := (int(city.day) - 1) * DAY_DURATION + float(city.elapsed)
	var previous_deadline := now
	for deadline in execution_deadlines:
		if not _number(deadline) or deadline <= now or deadline < previous_deadline \
				or deadline > now + EXECUTION_PENALTY_DURATION:
			return false
		previous_deadline = float(deadline)
	for key in ["rent_income_today", "ticket_income_today", "rent_income_yesterday", "private_rent_today"]:
		if not integer(city.get(key), 0):
			return false
	for field in ["law_balance_today", "law_balance_yesterday"]:
		var law_balance: Variant = city.get(field)
		if not law_balance is Dictionary:
			return false
		for id in law_balance:
			if not CityLaws.BALANCE_LABELS.has(id) or not integer(law_balance[id]):
				return false
	if not integer(city.get("negative_balances_yesterday"), 0):
		return false
	if not integer(city.get("transport_balance_yesterday")):
		return false
	var trails: Variant = city.get("walked_trails")
	if not trails is Array or trails.size() > 4356:
		return false
	for trail in trails:
		if not _points(trail) or trail.size() != 2:
			return false
	if city.get("walking_texel_size") != WalkingTrails.TEXEL_SIZE \
			or not _valid_walking_marks(city.get("walking_marks")):
		return false
	for key in ["buildings", "streets", "trams"]:
		if not city.get(key) is Array:
			return false
	var family_balances: Variant = city.get("families")
	if not family_balances is Array:
		return false
	for balance in family_balances:
		if not integer(balance):
			return false
	var family_ids: Variant = city.get("family_ids")
	if not family_ids is Array or family_ids.size() != family_balances.size():
		return false
	var unique_family_ids := {}
	for id in family_ids:
		if not _valid_save_id(id) or unique_family_ids.has(id):
			return false
		unique_family_ids[id] = true
	var family_settlements: Variant = city.get("family_settlements")
	if not family_settlements is Array or family_settlements.size() != family_balances.size():
		return false
	var entries: Variant = city.get("negative_families_yesterday")
	if not entries is Array \
			or (not entries.is_empty() and entries.size() != int(city.negative_balances_yesterday)):
		return false
	var seen := {}
	for entry in entries:
		if not entry is Dictionary or not integer(entry.get("family"), -1, family_balances.size() - 1) \
				or not integer(entry.get("balance"), -9007199254740991, -1):
			return false
		var names: Variant = entry.get("names")
		if not names is String or names.strip_edges().is_empty():
			return false
		var family_id := int(entry.family)
		if entry.get("family_id") != (family_ids[family_id] if family_id >= 0 else ""):
			return false
		if family_id >= 0:
			if seen.has(family_id):
				return false
			seen[family_id] = true
	var stocks: Variant = city.get("family_food_stocks")
	if not stocks is Array or stocks.size() != family_balances.size():
		return false
	for stock in stocks:
		if not integer(stock, 0):
			return false
	var families := {}
	var working_age := CityLaws.saved_working_age(city.laws)
	var retirement_age := CityLaws.saved_retirement_age(city.laws)
	var work_bans := CityLaws.saved_work_bans(city.laws)
	var resident_keys := {}
	var resident_states := {}
	var resident_slots := {}
	var housing_capacity := {}
	var assigned_jobs := {}
	var assigned_work_shifts := {}
	var public_shifts_in_progress := {}
	var job_capacities := {}
	var prepaid_lines := []
	var positions := {}
	var has_central_bank := false
	var has_government_house := false
	var last_kind := Building.Kind.SOCIAL_HOUSING
	for index in city.buildings.size():
		var building: Variant = city.buildings[index]
		if not building is Dictionary or not _vector(building.get("position")) \
				or not integer(building.get("kind"), 0, last_kind) \
				or not Building.SecurityUpgrades.valid_state(building.get("security_upgrades", {})) \
				or not integer(building.get("entrance_turns"), 0, 3) \
				or not integer(building.get("variant"), 0, 2) \
				or not integer(building.get("construction_day"), 1, int(city.day)) \
				or not integer(building.get("health"), 0, 100) \
				or not building.get("private_property") is bool \
				or not building.get("property_owner") is String \
				or not integer(building.get("estate_balance"), 0) \
				or not integer(building.get("entrance"), 0, city.buildings.size() - 1) \
				or not building.get("residents") is Array:
			return false
		var position := read_vector(building.position)
		var kind := int(building.kind) as Building.Kind
		if building.private_property:
			if not _zoning_kind(kind) or building.entrance != index:
				return false
		elif building.property_owner != "" or building.estate_balance != 0:
			return false
		if building.has("patrol_points"):
			var patrol: Variant = building.patrol_points
			if kind != Building.Kind.POLICE_STATION or building.entrance != index or not _points(patrol) \
					or patrol.size() > PoliceStation.MAX_PATROL_POINTS or read_vector(patrol[0]).is_equal_approx(read_vector(patrol[-1])):
				return false
		if positions.has(position) or (not Building.is_residential(kind) \
				and kind != Building.Kind.GOVERNMENT_HOUSE and not building.residents.is_empty()):
			return false
		if Building.is_independent_module(kind) and building.entrance != index:
			return false
		if Building.is_residential(kind):
			var entrance_index := int(building.entrance)
			housing_capacity[entrance_index] = int(housing_capacity.get(entrance_index, 0)) + Residential.family_capacity(kind)
		if kind == Building.Kind.CENTRAL_BANK:
			if has_central_bank or building.entrance != index:
				return false
			has_central_bank = true
		if kind == Building.Kind.GOVERNMENT_HOUSE:
			if has_government_house or building.entrance != index:
				return false
			if not integer(building.get("governor_food"), 0) or building.residents.size() != 1:
				return false
			if not integer(building.get("governor_staff"), 0) \
					or not integer(building.get("governor_wage"), -1):
				return false
			has_government_house = true
		elif building.has("governor_food") or building.has("governor_staff") or building.has("governor_wage"):
			return false
		if kind == Building.Kind.PRISON:
			if not integer(building.get("prison_staff", 0), 0, Prison.MAX_STAFF) \
					or not integer(building.get("prison_wage", -1), -1):
				return false
			if building.entrance != index and (building.get("prison_staff", 0) != 0 or building.get("prison_wage", -1) != -1):
				return false
		elif building.has("prison_staff") or building.has("prison_wage"):
			return false
		if Building.is_business(kind) and building.entrance == index:
			if not _valid_business(building.get("business"), kind):
				return false
		elif building.has("business"):
			return false
		var compact := Building.is_security_module(kind)
		if compact:
			var step := Vector2.ONE * Building.SECURITY_MODULE_SIZE
			var grid_position := position - step * 0.5
			if grid_position != grid_position.snapped(step) or building.entrance != index:
				return false
		positions[position] = Building.module_footprint(position, kind if compact or kind == Building.Kind.PRISON else Building.Kind.RESIDENTIAL)
		var capacity := 0
		match kind:
			Building.Kind.INDUSTRIAL:
				capacity = Industry.JOB_CAPACITY
			Building.Kind.COMMERCIAL:
				capacity = Commerce.JOB_CAPACITY
			Building.Kind.POLICE_STATION:
				capacity = PoliceStation.JOB_CAPACITY
			Building.Kind.CEMETERY:
				capacity = Cemetery.JOB_CAPACITY
			Building.Kind.GOVERNMENT_HOUSE:
				capacity = int(building.governor_staff)
			Building.Kind.PRISON:
				capacity = int(building.get("prison_staff", 0))
		if capacity > 0:
			var entrance_index := int(building.entrance)
			job_capacities[entrance_index] = int(job_capacities.get(entrance_index, 0)) + capacity
		for resident in building.residents:
			if not _valid_resident(resident, int(city.day)) \
					or not _valid_weekly_rest(resident, city):
				return false
			if not _valid_save_id(resident.get("id")):
				return false
			if kind == Building.Kind.GOVERNMENT_HOUSE:
				if resident.slot != 0 or resident.get("family") != -1 or resident.get("family_id") != "" \
						or resident.get("workplace") != -1 or Resident.saved_leaving_city(resident) \
						or not integer(resident.get("health"), 1, 100) or resident.has("governor_food_cargo"):
					return false
			else:
				if not _valid_family_member(resident, int(building.entrance), family_balances.size(), families):
					return false
				var family_id := int(resident.family)
				if resident.get("family_id") != (family_ids[family_id] if family_id >= 0 else ""):
					return false
			var workplace: Variant = resident.get("workplace")
			if not integer(workplace, -1, city.buildings.size() - 1):
				return false
			if int(workplace) >= 0:
				if not resident.has("work_shift"):
					return false
				var job_site: Variant = city.buildings[int(workplace)]
				if not job_site is Dictionary or not integer(job_site.get("kind"), 0, last_kind):
					return false
				var workplace_kind := int(job_site.kind) as Building.Kind
				if not integer(resident.work_shift, 0, Building.employment_schedule(workplace_kind).size() - 1):
					return false
			var age := int(resident.age)
			var retired := retirement_age != CityLaws.NO_RETIREMENT_AGE and age >= retirement_age
			var sex := int(resident.sex) as Resident.Sex
			var sex_ban := CityLaws.WORK_BAN_WOMAN if sex == Resident.Sex.WOMAN else CityLaws.WORK_BAN_MAN
			var work_banned := (work_bans & sex_ban) != 0
			if int(workplace) >= 0 and age >= working_age and not work_banned \
					and (not retired or Resident.saved_shift_in_progress(resident.get("motion"))):
				var workplace_index := int(workplace)
				assigned_jobs[workplace_index] = int(assigned_jobs.get(workplace_index, 0)) + 1
				var worksite: Variant = city.buildings[workplace_index]
				if worksite is Dictionary and worksite.get("kind") in [Building.Kind.GOVERNMENT_HOUSE, Building.Kind.PRISON] \
						and Resident.saved_shift_in_progress(resident.get("motion")):
					public_shifts_in_progress[workplace_index] = int(public_shifts_in_progress.get(workplace_index, 0)) + 1
				var key := Vector2i(workplace_index, int(resident.work_shift))
				assigned_work_shifts[key] = int(assigned_work_shifts.get(key, 0)) + 1
			var slot_key := "%d/%d" % [index, int(resident.slot)]
			var key: String = resident.id
			if resident_keys.has(key) or resident_slots.has(slot_key):
				return false
			resident_keys[key] = true
			resident_states[key] = resident
			resident_slots[slot_key] = true
			if resident.prepaid_line != 0:
				prepaid_lines.append(int(resident.prepaid_line))
	if not _valid_settlements(city, family_balances):
		return false
	if families.size() != family_balances.size():
		return false
	for family: Dictionary in families.values():
		if family.has_staying_member and not family.has_staying_adult:
			return false
	for building in city.buildings:
		var entrance: Dictionary = city.buildings[int(building.entrance)]
		if entrance.entrance != building.entrance or entrance.kind != building.kind:
			return false
	if not has_government_house:
		for resident: Dictionary in resident_states.values():
			if resident.has("governor_food_cargo"):
				return false
	for workplace_index: int in assigned_jobs:
		var capacity := maxi(int(job_capacities.get(workplace_index, 0)), int(public_shifts_in_progress.get(workplace_index, 0)))
		if capacity == 0 or city.buildings[workplace_index].entrance != workplace_index:
			return false
		if not allow_excess_jobs and assigned_jobs[workplace_index] > capacity:
			return false
	for key: Vector2i in assigned_work_shifts:
		var workplace: Dictionary = city.buildings[key.x]
		var shifts := Building.employment_schedule(int(workplace.kind) as Building.Kind).size()
		var capacity := int(job_capacities.get(key.x, 0))
		var shift_capacity := capacity / shifts
		if workplace.kind in [Building.Kind.GOVERNMENT_HOUSE, Building.Kind.PRISON]:
			shift_capacity = maxi(shift_capacity, int(public_shifts_in_progress.get(key.x, 0)))
		if int(workplace.kind) == Building.Kind.INDUSTRIAL:
			shift_capacity = Industry.shift_job_capacity(capacity, key.y)
		if not allow_excess_jobs and assigned_work_shifts[key] > shift_capacity:
			return false
	if not _valid_arrivals(city.get("arrivals"), city.buildings, resident_keys, resident_slots,
			int(city.day), int(city.admitted_today)):
		return false
	for family: Dictionary in families.values():
		housing_capacity[family.entrance] -= 1
	var unique_arrival_family_ids := {}
	for id in family_ids:
		unique_arrival_family_ids[id] = true
	for arrival: Dictionary in city.arrivals:
		var entrance := int(city.buildings[int(arrival.home)].entrance)
		if city.buildings[entrance].kind in [Building.Kind.INFORMAL_HOME, Building.Kind.SOCIAL_HOUSING]:
			return false
		housing_capacity[entrance] -= 1
		if unique_arrival_family_ids.has(arrival.family_id):
			return false
		unique_arrival_family_ids[arrival.family_id] = true
	for free: int in housing_capacity.values():
		if free < 0:
			return false
	for index in city.buildings.size():
		var building: Dictionary = city.buildings[index]
		if building.property_owner != "":
			var property_owner: Dictionary = resident_states.get(building.property_owner, {})
			if property_owner.is_empty() or property_owner.family_id == "" or building.estate_balance != 0:
				return false
		if building.entrance != index and city.buildings[int(building.entrance)].private_property:
			return false
		if building.has("business") and building.business.owner != "":
			var owner: Dictionary = resident_states.get(building.business.owner, {})
			if owner.is_empty() or owner.family_id == "":
				return false
	if not _valid_demography(city, resident_states, resident_keys):
		return false
	var occupied: Array = positions.values()
	if not _valid_nonstandard_footprints(positions) \
			or not _valid_parks(city.get("parks"), occupied):
		return false
	var lot_footprints: Array[Rect2] = []
	if not _valid_zoned_lots(city.get("zoned_lots"), occupied, lot_footprints):
		return false
	occupied.append_array(lot_footprints)
	if not _valid_cobblestone_streets(city.streets, occupied):
		return false
	var numbers := {}
	for tram in city.trams:
		if not _valid_tram(tram, int(city.next_line), resident_keys) or numbers.has(int(tram.number)):
			return false
		if not lot_footprints.is_empty() and _tram_overlaps_lots(tram, lot_footprints):
			return false
		numbers[int(tram.number)] = tram
	var motions := []
	for arrival in city.arrivals:
		for member: Dictionary in arrival.get("members", [arrival]):
			var prepaid := int(member.get("prepaid_line", 0))
			if prepaid != 0:
				prepaid_lines.append(prepaid)
			if member.has("motion"):
				var motion: Variant = member.motion
				if not motion is Dictionary or motion.get("service") != false \
						or not integer(motion.get("movement"), Resident.Movement.TRAVELING, Resident.Movement.RIDING_TRAM) \
						or int(motion.movement) not in [Resident.Movement.TRAVELING, Resident.Movement.WAITING_FOR_TRAM, Resident.Movement.RIDING_TRAM]:
					return false
				motions.append({"motion": motion, "leaving": false, "inbound": true})
	for building in city.buildings:
		for resident in building.residents:
			var leaving := Resident.saved_leaving_city(resident)
			motions.append({"motion": resident.motion, "leaving": leaving})
			if resident.has("commute") and not _valid_commute(resident, numbers, route_points):
				return false
	for prepaid_line in prepaid_lines:
		if not numbers.has(prepaid_line):
			return false
	var passengers_by_train := {}
	var reserved_food_by_shop: Dictionary[int, int] = {}
	var queue_tickets := {}
	for entry: Dictionary in motions:
		var motion: Variant = entry.motion
		if not _valid_motion(motion, city.buildings, numbers, int(city.day), route_points, entry.leaving,
				entry.get("inbound", false), city.parks):
			return false
		if motion.has("tram_queue_ticket"):
			var visit: Dictionary = motion.visit
			var direction := signi(int(visit.alighting) - int(visit.boarding))
			var key: Array = [int(visit.line), int(visit.boarding), direction, int(motion.tram_queue_ticket)]
			if queue_tickets.has(key):
				return false
			queue_tickets[key] = true
		if motion.has("reserved_food"):
			var destination := int(motion.visit.destination) if motion.has("visit") else int(motion.door)
			var reserved := int(reserved_food_by_shop.get(destination, 0)) + int(motion.reserved_food)
			var business: Dictionary = city.buildings[destination].get("business", {})
			if reserved > int(business.get("inventory", 0)):
				return false
			reserved_food_by_shop[destination] = reserved
		if int(motion.movement) == Resident.Movement.RIDING_TRAM:
			var ride: Dictionary = motion.ride
			var train := Vector2i(int(ride.line), int(ride.train))
			var passengers := int(passengers_by_train.get(train, 0)) + 1
			if passengers > Tram.MAX_WAGONS * Tram.SEATS_PER_WAGON:
				return false
			passengers_by_train[train] = passengers
	if not city.get("pause_on_crime_alert", false) is bool or (city.has("crime") and not _valid_crime_state(city)):
		return false
	return true


static func _valid_crime_state(city: Dictionary) -> bool:
	var state: Variant = city.crime
	if not state is Dictionary or not _number(state.get("average_index")) \
			or state.average_index < 0 or state.average_index > 100:
		return false
	for field in ["history", "today", "successful_today", "scheduled", "journeys", "sentences", "attempts", "damage"]:
		if not state.get(field) is Array:
			return false
	for field in ["arrests", "rehabilitation"]:
		if not state.get(field) is Dictionary:
			return false
	if state.history.size() > 50 or state.journeys.size() > 5 \
			or state.today.size() != 7 or state.successful_today.size() != 7:
		return false
	for type in 7:
		if not integer(state.today[type], 0) or not integer(state.successful_today[type], 0, int(state.today[type])):
			return false
	var day := int(city.day)
	if not integer(state.get("next_occasional_day", 0), 0, day + 30):
		return false
	for entry in state.history:
		if not entry is Dictionary or not integer(entry.get("type"), 0, 6) or not integer(entry.get("day"), 1, day) \
				or not integer(entry.get("minute"), 0, 1439) or not integer(entry.get("loot"), 0) \
				or not entry.get("success") is bool or not entry.get("witnessed") is bool \
				or not entry.get("alerted") is bool or not _vector(entry.get("location")):
			return false
	var profiles := {}
	var prisons := {}
	for index in city.buildings.size():
		var building: Dictionary = city.buildings[index]
		if building.kind == Building.Kind.PRISON and building.entrance == index:
			prisons[index] = true
		for resident: Dictionary in building.residents:
			var profile: Dictionary = resident.get("criminal_profile", {})
			profiles[resident.id] = int(profile.get("state", -1))
	var used := {}
	var has_occasional_journey := false
	for entry in state.journeys:
		if not entry is Dictionary or not integer(entry.get("deadline"), -1, day * 1440 + 30):
			return false
		var expected := CriminalProfile.State.FLEEING if entry.deadline >= 0 else CriminalProfile.State.ACTIVE
		var key: Variant = entry.get("resident")
		if profiles.get(key) != expected or used.has(key) or not integer(entry.get("type"), 0, 6) \
				or not integer(entry.get("building"), -1, city.buildings.size() - 1) \
				or not integer(entry.get("park"), -1, city.get("parks", []).size() - 1) \
				or not entry.get("victim") is String or (entry.victim != "" and not profiles.has(entry.victim)) \
				or not _valid_crime_resident_keys(entry.get("responders"), profiles) \
				or not integer(entry.get("loot"), 0) or not entry.get("success") is bool \
				or not _vector(entry.get("destination")):
			return false
		var occasional: Variant = entry.get("occasional", false)
		if not occasional is bool:
			return false
		if occasional:
			if has_occasional_journey or entry.deadline >= 0 or int(entry.type) not in [
					Crime.Type.THEFT_HOME, Crime.Type.THEFT_SHOP, Crime.Type.THEFT_INDUSTRY, Crime.Type.VANDALISM]:
				return false
			has_occasional_journey = true
		used[key] = true
	for entry in state.sentences:
		if not entry is Dictionary or not integer(entry.get("prison"), 0, city.buildings.size() - 1) \
				or not integer(entry.get("until"), CriminalProfile.LIFE_SENTENCE, (day + 100) * 1440):
			return false
		var last_meal_limit := day * 1440
		if int(entry.until) != CriminalProfile.LIFE_SENTENCE:
			last_meal_limit = mini(int(entry.until), last_meal_limit)
		if not integer(entry.get("last_meal"), 0, last_meal_limit):
			return false
		var key: Variant = entry.get("resident")
		var prison := int(entry.prison)
		if profiles.get(key) != CriminalProfile.State.IN_PRISON or used.has(key) or not prisons.has(prison):
			return false
		used[key] = true
	var coup_detainees: Variant = state.get("coup_detainees")
	if not _valid_crime_resident_keys(coup_detainees, profiles):
		return false
	for key: String in coup_detainees:
		if profiles[key] != CriminalProfile.State.ARRESTED or used.has(key):
			return false
		used[key] = true
	for key in state.rehabilitation:
		if profiles.get(key) != CriminalProfile.State.REHABILITATED or used.has(key) \
				or not integer(state.rehabilitation[key], 0, (day + 7) * 1440):
			return false
		used[key] = true
	for key in profiles:
		if profiles[key] in [CriminalProfile.State.IN_PRISON, CriminalProfile.State.REHABILITATED] and not used.has(key):
			return false
	for key in state.arrests:
		if not profiles.has(key) or not _valid_crime_resident_keys(state.arrests[key], profiles):
			return false
	if not _valid_crime_resident_keys(state.scheduled, profiles):
		return false
	var executions: Variant = state.get("executions", [])
	if not _valid_crime_resident_keys(executions, profiles):
		return false
	var execution_targets := {}
	for key: String in executions:
		if execution_targets.has(key):
			return false
		execution_targets[key] = true
	var coup_officers: Variant = state.get("coup_officers")
	if not _valid_crime_resident_keys(coup_officers, profiles) \
			or not integer(state.get("coup_arrival_deadline"), 0, (day + 1) * 1440) \
			or (state.coup_arrival_deadline == 0 and not coup_officers.is_empty()):
		return false
	var coup_participants := {}
	for officer: String in coup_officers:
		if coup_participants.has(officer):
			return false
		coup_participants[officer] = true
	for entry in state.attempts:
		if not entry is Dictionary or not integer(entry.get("building"), 0, city.buildings.size() - 1) \
				or not integer(entry.get("day"), maxi(1, day - 30), day):
			return false
	for entry in state.damage:
		if not entry is Dictionary or not integer(entry.get("park"), 0, city.get("parks", []).size() - 1) \
				or not integer(entry.get("until"), day, day + 3):
			return false
	return true


static func _valid_crime_resident_keys(keys: Variant, residents: Dictionary) -> bool:
	if not keys is Array:
		return false
	for key in keys:
		if not key is String or not residents.has(key):
			return false
	return true


static func _valid_commute(resident: Dictionary, trams: Dictionary, route_points: Array) -> bool:
	var commute: Variant = resident.commute
	return int(resident.get("workplace", -1)) >= 0 and commute is Dictionary \
			and _valid_saved_route(commute.get("outbound"), trams, route_points) \
			and _valid_saved_route(commute.get("inbound"), trams, route_points)


static func validated_frequent_visits(city: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var entries: Variant = city.get("frequent_visits", [])
	if not entries is Array:
		return result
	var lines := {}
	for line: Dictionary in city.trams:
		lines[int(line.number)] = line
	for index in mini(entries.size(), Resident.Routes.MAX_SHARED_VISITS):
		var entry: Variant = entries[index]
		if entry is Dictionary and _vector(entry.get("origin")) \
				and integer(entry.get("destination"), 0, city.buildings.size() - 1) \
				and integer(entry.get("walking"), 1, Resident.Routes.MAX_PREFERENCE) \
				and integer(entry.get("tram"), 1, Resident.Routes.MAX_PREFERENCE) \
				and integer(entry.get("fare_budget"), -1, Tram.MAX_FARE) \
				and integer(entry.get("uses", Resident.Routes.FREQUENT_VISIT_USES), 1, Resident.Routes.FREQUENT_VISIT_USES) \
				and _valid_saved_route(entry.get("route"), lines, city.get("route_points", [])):
			result.append(entry)
	return result


static func _valid_saved_route(leg: Variant, trams: Dictionary, route_points: Array) -> bool:
	if not leg is Dictionary or not _resolve_route_points(leg, "points", route_points) \
			or not _number(leg.get("duration")) or leg.duration < 0.0 \
			or not integer(leg.get("preferred_fare", -1), -1, Tram.MAX_FARE):
		return false
	if not leg.has("line"):
		return not leg.points.is_empty()
	if not integer(leg.line, 1) or not trams.has(int(leg.line)):
		return false
	var last_stop: int = trams[int(leg.line)].stops.size() - 1
	return integer(leg.get("boarding"), 0, last_stop) and integer(leg.get("alighting"), 0, last_stop) \
			and int(leg.boarding) != int(leg.alighting) and _resolve_route_points(leg, "after_tram", route_points) \
			and not leg.after_tram.is_empty()


static func _valid_monetary_state(state: Variant) -> bool:
	if not state is Dictionary:
		return false
	var inflation: Variant = state.get("annual_inflation")
	if not _number(inflation) or inflation < CityEconomy.MIN_INFLATION:
		return false
	for key in ["euros_per_crown", "price_index"]:
		var factor: Variant = state.get(key)
		if not _number(factor) or factor < CityEconomy.MIN_FACTOR or factor > CityEconomy.MAX_FACTOR:
			return false
	for key in ["euro_cents", "gold_grams", "issued_today"]:
		if not integer(state.get(key), 0):
			return false
	if not integer(state.get("demolished_output_today", 0)):
		return false
	if state.has("confidence") and not _valid_confidence(state.confidence):
		return false
	var replenishing: Variant = state.get("replenishing_euros", false)
	if not replenishing is bool:
		return false
	if state.has("auto_euro"):
		if not _valid_auto_euro(state.auto_euro) or (replenishing and not state.auto_euro.enabled):
			return false
	elif replenishing:
		return false
	var history: Variant = state.get("gdp_history")
	if not history is Array or history.size() > CityEconomy.GDP_WINDOW:
		return false
	for output: Variant in history:
		if not integer(output):
			return false
	return true


static func _valid_auto_euro(settings: Variant) -> bool:
	if not settings is Dictionary or not settings.get("enabled") is bool:
		return false
	for key in ["minimum", "target", "daily_limit", "cash_floor"]:
		if not integer(settings.get(key), 0):
			return false
	return CityEconomy.valid_auto_euro_limits(int(settings.minimum), int(settings.target),
		int(settings.daily_limit), int(settings.cash_floor))


static func _valid_confidence(state: Variant) -> bool:
	if not state is Dictionary:
		return false
	var limits := {
		"score": 100, "grace": CityEconomy.CONFIDENCE_GRACE,
		"scarce_days": 3, "adequate_days": 3, "stable_days": 3, "issue_streak": 3,
		"opening_euros": CityEconomy.MAX_AMOUNT, "commitment_euros": CityEconomy.MAX_AMOUNT,
		"commitment_days": CityEconomy.COMMITMENT_DAYS, "cooldown": CityEconomy.COMMITMENT_COOLDOWN,
	}
	for key in limits:
		if not integer(state.get(key), 0, limits[key]):
			return false
	var reason: Variant = state.get("last_reason")
	return integer(state.get("net_euros_sold"), -CityEconomy.MAX_AMOUNT, int(state.opening_euros)) \
		and integer(state.get("last_delta"), -10, 3) and reason is String and reason.length() <= 300 \
		and (state.commitment_days == 0 or state.commitment_euros > 0) \
		and (state.commitment_euros == 0 or state.cooldown == 0)


static func _valid_business(business: Variant, kind: int) -> bool:
	if not business is Dictionary or not integer(business.get("balance")) \
			or not integer(business.get("inventory"), 0) or not business.get("owner") is String \
			or (business.owner != "" and business.balance != 0):
		return false
	if kind == Building.Kind.COMMERCIAL:
		if not business.get("ran_out_today") is bool:
			return false
		var value: Variant = business.get("stock_value")
		if not integer(value, 0) or (business.inventory == 0 and value != 0):
			return false
	var activity := Industry.ACTIVITY if kind == Building.Kind.INDUSTRIAL else Commerce.ACTIVITY
	var closing := Industry.CLOSING if kind == Building.Kind.INDUSTRIAL else Commerce.CLOSING
	return _valid_business_stats(business.get("today"), activity) \
		and _valid_business_stats(business.get("yesterday"), closing, true)


static func _valid_business_stats(stats: Variant, defaults: Dictionary, allow_empty := false) -> bool:
	if not stats is Dictionary:
		return false
	if allow_empty and stats.is_empty():
		return true
	for key in defaults:
		if not integer(stats.get(key), 0):
			return false
	return true


static func _valid_nonstandard_footprints(positions: Dictionary) -> bool:
	var bounds := Rect2(-6144, -6144, 12288, 12288)
	var cells := {}
	var nonstandard: Array[Rect2] = []
	for center: Vector2 in positions:
		var footprint: Rect2 = positions[center]
		if footprint.size.x != Building.MODULE_SIZE:
			if not bounds.encloses(footprint):
				return false
			nonstandard.append(footprint)
		var cell := Vector2i((center / Building.MODULE_SIZE).floor())
		if not cells.has(cell):
			cells[cell] = []
		cells[cell].append(footprint)
	for footprint in nonstandard:
		var search := footprint.grow(Building.PRISON_MODULE_SIZE * 0.5)
		var first := Vector2i((search.position / Building.MODULE_SIZE).floor())
		var last := Vector2i((search.end / Building.MODULE_SIZE).floor())
		for y in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				for other: Rect2 in cells.get(Vector2i(x, y), []):
					if other != footprint and footprint.intersects(other):
						return false
	return true


static func _zoning_kind(kind: Variant) -> bool:
	return integer(kind) and Building.ZONING_COLORS.has(int(kind))


static func _valid_zoned_lots(lots: Variant, occupied: Array, footprints: Array[Rect2]) -> bool:
	if not lots is Array:
		return false
	var bounds := Rect2(-6096, -6096, 12192, 12192)
	var centers := {}
	for lot: Variant in lots:
		if not lot is Dictionary or not _vector(lot.get("position")) \
				or not _zoning_kind(lot.get("kind")) or not integer(lot.get("price"), 0):
			return false
		var center := read_vector(lot.position)
		var footprint := Building.module_footprint(center, int(lot.kind) as Building.Kind)
		if centers.has(center) or center != center.snapped(Vector2.ONE * Building.MODULE_SIZE) \
				or not bounds.encloses(footprint):
			return false
		for other: Rect2 in occupied:
			if footprint.intersects(other):
				return false
		centers[center] = true
		footprints.append(footprint)
	return true


static func _tram_overlaps_lots(tram: Dictionary, lots: Array[Rect2]) -> bool:
	var points := PackedVector2Array()
	for point in tram.points:
		points.append(read_vector(point))
	var platforms := Tram.platform_transforms(points, PackedInt32Array(tram.stops))
	for lot in lots:
		for platform in platforms:
			if Tram.platform_intersects(platform, lot):
				return true
		for index in range(1, points.size()):
			if Routes.segment_intersects_area(points[index - 1], points[index], lot.grow(Tram.CLEARANCE)):
				return true
	return false


static func _valid_parks(parks: Variant, building_footprints: Array) -> bool:
	if not parks is Array:
		return false
	var map_bounds := Rect2(-6144, -6144, 12288, 12288)
	var occupied := building_footprints
	for position in parks:
		if not _vector(position):
			return false
		var footprint := Park.footprint(read_vector(position))
		if not map_bounds.encloses(footprint):
			return false
		for other in occupied:
			if footprint.intersects(other):
				return false
		occupied.append(footprint)
	return true


static func _valid_settlements(city: Dictionary, balances: Variant) -> bool:
	var entries: Variant = city.family_settlements
	if not entries is Array or entries.size() != balances.size():
		return false
	for family_index in entries.size():
		var entry: Variant = entries[family_index]
		if not entry is Dictionary or not integer(entry.get("days"), 0, Settlements.DAYS_IN_DEBT) \
				or not integer(entry.get("previous_rent"), 0):
			return false
	for index in city.buildings.size():
		var building: Dictionary = city.buildings[index]
		if building.kind == Building.Kind.INFORMAL_HOME and building.variant != 0:
			return false
	return true


static func _valid_cobblestone_streets(streets: Variant, occupied: Array) -> bool:
	if not streets is Array:
		return false
	var map_bounds := Rect2(-6144, -6144, 12288, 12288)
	var centers: Array[Vector2] = []
	for entry in streets:
		if not entry is Dictionary or not _vector(entry.get("position")) \
				or not integer(entry.get("turns"), 0, 3) or not entry.get("pedestrian") is bool:
			return false
		var center := read_vector(entry.position)
		var footprint := CobblestoneStreet.footprint(center)
		if not map_bounds.encloses(footprint):
			return false
		for other in occupied:
			if footprint.intersects(other):
				return false
		# Las calles pueden solaparse parcialmente entre sí, pero no duplicar centro.
		for other_center: Vector2 in centers:
			if center.is_equal_approx(other_center):
				return false
		centers.append(center)
	return true


static func _valid_park_reference(value: Variant, parks: Array) -> bool:
	if not _vector(value):
		return false
	var position := read_vector(value)
	for park in parks:
		if position.is_equal_approx(read_vector(park)):
			return true
	return false


static func _valid_motion(motion: Variant, buildings: Array, trams: Dictionary, day: int, route_points: Array,
		leaving := false, inbound := false, parks: Array = []) -> bool:
	if not motion is Dictionary or not _vector(motion.get("position")) \
			or not motion.get("visible") is bool or not motion.get("service") is bool \
			or not motion.get("route_current") is bool \
			or not integer(motion.get("movement"), Resident.Movement.EXITING, Resident.Movement.RIDING_TRAM) \
			or not integer(motion.get("door"), 0, buildings.size() - 1) \
			or not integer(motion.get("arrival_activity"), Resident.Activity.WORK, Resident.Activity.PARK) \
			or int(motion.arrival_activity) == 8 \
			or not integer(motion.get("trip_day"), 0, day):
		return false
	var crossing_border: Variant = motion.get("crossing_border", false)
	if not crossing_border is bool or (crossing_border and (
			not (leaving or inbound) or motion.movement != Resident.Movement.TRAVELING
			or not motion.visible or motion.service or (leaving and motion.has("visit")))):
		return false
	for key in ["wait", "retry"]:
		if not _number(motion.get(key)) or motion[key] < 0.0:
			return false
	if motion.has("pedestrian_block"):
		var block: Variant = motion.pedestrian_block
		if not block is Dictionary or not _vector(block.get("target")) \
				or not _number(block.get("distance")) or block.distance < 0.0 \
				or not _number(block.get("time")) or block.time <= 0.0:
			return false
	if motion.has("walk_segment_start") and (not motion.has("visit") or not _vector(motion.walk_segment_start)):
		return false
	var waiting: bool = motion.movement == Resident.Movement.WAITING_FOR_TRAM
	if motion.has("tram_queue_ticket") and (not waiting or not integer(motion.tram_queue_ticket, 0)):
		return false
	if waiting and not integer(motion.get("tram_queue_ticket"), 0):
		return false
	if motion.has("departure_block"):
		var departure: Variant = motion.departure_block
		if not leaving or not departure is Dictionary or not _vector(departure.get("position")) \
				or not _number(departure.get("time")) or departure.time <= 0.0 \
				or departure.time > Resident.DEPARTURE_BLOCK_LIMIT:
			return false
	var destination := int(motion.door)
	if motion.has("visit"):
		var visit: Variant = motion.visit
		if not visit is Dictionary \
				or not _resolve_route_points(visit, "points", route_points) \
				or not integer(visit.get("waypoint", 0), 0, visit.points.size()) \
				or int(motion.movement) not in [Resident.Movement.EXITING, Resident.Movement.TRAVELING, Resident.Movement.WAITING_FOR_TRAM, Resident.Movement.RIDING_TRAM]:
			return false
		if visit.has("park_position"):
			if int(visit.get("destination", -2)) != -1 \
					or motion.arrival_activity != Resident.Activity.PARK or motion.service or visit.has("line") \
					or not _valid_park_reference(visit.park_position, parks):
				return false
		elif not integer(visit.get("destination"), 0, buildings.size() - 1):
			return false
		if motion.movement == Resident.Movement.EXITING and not leaving and (
				not Building.is_residential(int(buildings[int(motion.door)].kind) as Building.Kind)
				or int(motion.arrival_activity) not in [
					Resident.Activity.WORK, Resident.Activity.BUY_FOOD, Resident.Activity.VISIT_NEIGHBOR, Resident.Activity.PARK]):
			return false
		destination = int(visit.destination)
		if visit.has("line"):
			if not integer(visit.line, 1) or not trams.has(int(visit.line)):
				return false
			var last_stop: int = trams[int(visit.line)].stops.size() - 1
			if not integer(visit.get("boarding"), 0, last_stop) \
					or not integer(visit.get("alighting"), 0, last_stop) \
					or visit.boarding == visit.alighting or not _resolve_route_points(visit, "after_tram", route_points) \
					or visit.after_tram.is_empty():
				return false
		elif waiting:
			return false
	elif waiting:
		return false
	if motion.movement == Resident.Movement.RIDING_TRAM:
		var ride: Variant = motion.get("ride")
		if not ride is Dictionary or not integer(ride.get("line"), 1) or not trams.has(int(ride.line)):
			return false
		var tram: Dictionary = trams[int(ride.line)]
		if not integer(ride.get("alighting"), 0, tram.stops.size() - 1) \
				or not integer(ride.get("train"), 0, tram.train_phases.size() - 1):
			return false
		if motion.has("visit") and (motion.visit.get("line") != ride.line or motion.visit.get("alighting") != ride.alighting):
			return false
	if motion.has("reserved_food") and (not motion.service or leaving \
			or motion.arrival_activity != Resident.Activity.BUY_FOOD \
			or not integer(motion.reserved_food, Resident.FOOD_PURCHASE_UNITS, Resident.FOOD_PURCHASE_UNITS)):
		return false
	if motion.service:
		var building: Dictionary = buildings[destination]
		if int(building.entrance) != destination:
			return false
		if motion.arrival_activity == Resident.Activity.WORK:
			return int(building.kind) in [Building.Kind.INDUSTRIAL, Building.Kind.COMMERCIAL,
				Building.Kind.POLICE_STATION, Building.Kind.CEMETERY, Building.Kind.GOVERNMENT_HOUSE, Building.Kind.PRISON]
		return motion.arrival_activity == Resident.Activity.BUY_FOOD and building.kind == Building.Kind.COMMERCIAL
	return true


static func _resolve_route_points(route: Dictionary, field: String, route_points: Array) -> bool:
	var value: Variant = route.get(field)
	if integer(value, 0, route_points.size() - 1):
		route[field] = route_points[int(value)]
		return true
	return _valid_route_points(value)


static func _valid_route_points(value: Variant) -> bool:
	if not value is Array:
		return false
	for point in value:
		if not _vector(point):
			return false
	return true


static func _valid_save_id(id: Variant) -> bool:
	return id is String and id.length() == 32 and id.is_valid_hex_number(false)


static func _valid_demography(city: Dictionary, residents: Dictionary, resident_keys: Dictionary) -> bool:
	var index: Variant = city.get("birth_index")
	if not _number(index) or index < 0.0 or index > 5.0:
		return false
	var factors: Variant = city.get("birth_factors")
	if not factors is Array or factors.size() != 5:
		return false
	for factor in factors:
		if not _number(factor) or factor < -1.0 or factor > 1.0:
			return false
	var history: Variant = city.get("demographic_history")
	if not history is Dictionary:
		return false
	for day in history:
		if not day is String or not day.is_valid_int() or not integer(int(day), maxi(1, int(city.day) - 720), int(city.day)) \
				or not integer(history[day]):
			return false
	var bodies: Variant = city.get("bodies")
	if not bodies is Array:
		return false
	var seen := {}
	var workers := {}
	var spaces := {}
	for building: Dictionary in city.buildings:
		if int(building.kind) == Building.Kind.CEMETERY:
			var entrance := int(building.entrance)
			spaces[entrance] = int(spaces.get(entrance, 0)) + Cemetery.BODIES_PER_MODULE
	for body in bodies:
		if not body is Dictionary or not _valid_save_id(body.get("id")) or seen.has(body.id) \
				or resident_keys.has(body.id) or not integer(body.get("day"), 1, int(city.day)) \
				or not integer(body.get("cause"), 0, 4) or not _vector(body.get("position")):
			return false
		seen[body.id] = true
		if body.has("cemetery"):
			if not integer(body.cemetery, 0, city.buildings.size() - 1):
				return false
			var cemetery := int(body.cemetery)
			if city.buildings[cemetery].entrance != cemetery or int(spaces.get(cemetery, 0)) <= 0:
				return false
			spaces[cemetery] -= 1
		if body.has("worker"):
			if not body.has("cemetery") or not _valid_save_id(body.worker) or workers.has(body.worker) \
					or not residents.has(body.worker) or not body.get("returning", false) is bool:
				return false
			var worker: Dictionary = residents[body.worker]
			var motion: Variant = worker.get("motion")
			if not motion is Dictionary or worker.get("workplace") != body.cemetery or motion.get("door") != body.cemetery \
					or motion.get("arrival_activity") != Resident.Activity.WORK or motion.get("service") != true \
					or motion.get("funeral_trip") != true \
					or Resident.saved_leaving_city(worker):
				return false
			workers[body.worker] = true
	for id in residents:
		var resident: Dictionary = residents[id]
		if resident.get("motion") is Dictionary and resident.motion.get("funeral_trip", false) != workers.has(id):
			return false
	return true


static func _valid_arrivals(
	arrivals: Variant, buildings: Array, resident_keys: Dictionary, resident_slots: Dictionary,
	day: int, admitted_today: int
) -> bool:
	if not arrivals is Array:
		return false
	var pending_admitted_today := 0
	for arrival in arrivals:
		if not arrival is Dictionary or not integer(arrival.get("home"), 0, buildings.size() - 1) \
				or not integer(arrival.get("admission_day"), 0, day) \
				or not integer(arrival.get("balance")) \
				or not integer(arrival.get("slot"), 0, 1000000):
			return false
		var home := int(arrival.home)
		var slot_key := "%d/%d" % [home, int(arrival.slot)]
		if not Building.is_residential(int(buildings[home].kind) as Building.Kind) or resident_slots.has(slot_key):
			return false
		resident_slots[slot_key] = true
		var members: Variant = arrival.get("members")
		if not _valid_save_id(arrival.get("family_id")) or not members is Array \
				or members.is_empty() or members.size() > Resident.MAX_FAMILY_SIZE:
			return false
		var has_adult := false
		for member in members:
			if not member is Dictionary or not integer(member.get("age"), 0, 84) \
					or not integer(member.get("prepaid_line"), 0) or not _vector(member.get("position")) \
					or not valid_name(member.get("full_name")) \
					or not integer(member.get("sex"), Resident.Sex.MAN, Resident.Sex.WOMAN) \
					or not _valid_save_id(member.get("id")):
				return false
			var key: String = member.id
			if resident_keys.has(key):
				return false
			has_adult = has_adult or int(member.age) >= Resident.ADULT_AGE
			resident_keys[key] = true
		if not has_adult:
			return false
		if int(arrival.admission_day) == day:
			pending_admitted_today += members.size()
	return pending_admitted_today <= admitted_today


static func _valid_family_member(resident: Dictionary, entrance: int, family_count: int, families: Dictionary) -> bool:
	if not integer(resident.get("family"), -1, family_count - 1):
		return false
	var leaving := Resident.saved_leaving_city(resident)
	var id := int(resident.family)
	if id == -1:
		return leaving
	if not families.has(id):
		families[id] = {
			"entrance": entrance, "size": 0,
			"has_staying_member": false, "has_staying_adult": false,
		}
	var family: Dictionary = families[id]
	if family.entrance != entrance or family.size >= Resident.MAX_FAMILY_SIZE:
		return false
	family.size += 1
	if not leaving:
		family.has_staying_member = true
		if int(resident.get("age", 0)) >= Resident.ADULT_AGE:
			family.has_staying_adult = true
	return true


static func _valid_weekly_rest(resident: Dictionary, city: Dictionary) -> bool:
	var weekdays: Variant = resident.get("rest_weekdays", [])
	if not weekdays is Array or weekdays.size() > 3 or resident.get("rest_job_changed", false) is not bool \
			or not integer(resident.get("rest_skip_day", 0), 0, int(city.day)) \
			or int(resident.get("rest_skip_day", 0)) not in [0, int(city.day)]:
		return false
	var seen := {}
	for weekday in weekdays:
		if not integer(weekday, 0, 6) or seen.has(int(weekday)):
			return false
		seen[int(weekday)] = true
	if not resident.has("rest_pay"):
		return true
	var pay: Variant = resident.rest_pay
	var now := (int(city.day) - 1) * Resident.MINUTES_PER_DAY \
		+ floori(float(city.elapsed) * Resident.MINUTES_PER_DAY / DAY_DURATION)
	if not pay is Dictionary or not integer(pay.get("end"), now + 1, now + Resident.WORK_SHIFT_MINUTES) \
			or not integer(pay.get("workplace"), -1, city.buildings.size() - 1) \
			or not integer(pay.get("fallback"), 0) \
			or not integer(pay.get("kind"), 0) or int(pay.kind) not in [
				Building.Kind.INDUSTRIAL, Building.Kind.COMMERCIAL, Building.Kind.POLICE_STATION,
				Building.Kind.CEMETERY, Building.Kind.GOVERNMENT_HOUSE, Building.Kind.PRISON,
			]:
		return false
	if int(pay.workplace) == -1:
		return true
	var workplace: Variant = city.buildings[int(pay.workplace)]
	return workplace is Dictionary and workplace.get("kind") == pay.kind


static func _valid_resident(resident: Variant, day: int) -> bool:
	if not resident is Dictionary or not integer(resident.get("slot"), 0, 1000000) \
			or not integer(resident.get("age"), 0) \
			or not integer(resident.get("health"), 0, 100) \
			or not integer(resident.get("age_limit_day"), 0, day + 29) \
			or not valid_name(resident.get("full_name")) \
			or not integer(resident.get("sex"), Resident.Sex.MAN, Resident.Sex.WOMAN) \
			or not integer(resident.get("origin"), Resident.Origin.UNKNOWN, Resident.Origin.OUTSIDE) \
			or not integer(resident.get("prepaid_line"), 0) or not integer(resident.get("walking"), 1, 50) \
			or not integer(resident.get("tram"), 1, 50) or not integer(resident.get("birth"), 1, day) \
			or not integer(resident.get("activity"), Resident.Activity.WORK, Resident.Activity.PARK) \
			or int(resident.activity) == 8 \
			or not resident.get("leaving_city") is bool \
			or not integer(resident.get("balance_before_joining_family")) \
			or not integer(resident.get("last_job_review_day"), 0, day) \
			or not resident.get("motion") is Dictionary:
		return false
	if resident.has("governor_food_cargo") and (not integer(resident.governor_food_cargo) \
			or resident.governor_food_cargo not in [0, Resident.FOOD_PURCHASE_UNITS]):
		return false
	if resident.has("criminal_profile") and not _valid_criminal_profile(resident.criminal_profile, day):
		return false
	var wellbeing_loss: Variant = resident.get("crime_wellbeing_loss", 0.0)
	if not _number(wellbeing_loss) or wellbeing_loss < 0.0 or wellbeing_loss > 100.0 \
			or not integer(resident.get("last_crime_impact_day", 0), 0, day):
		return false
	var waiting_at_home: Variant = resident.get("waiting_at_home")
	if not waiting_at_home is bool or (waiting_at_home and (
		resident.get("sleeping", false) or int(resident.get("activity", -1)) == Resident.Activity.PARK
	)):
		return false
	var energy: Variant = resident.get("energy")
	if not _number(energy) or energy < 0.0 or energy > 100.0 \
			or not resident.get("sleeping") is bool:
		return false
	for key in ["ate", "worked", "visited"]:
		if not resident.get(key) is bool:
			return false
	if not integer(resident.get("neighbor_visit_decision"), Resident.NeighborVisitDecision.PENDING,
			Resident.NeighborVisitDecision.VISIT):
		return false
	var afforded_rent: Variant = resident.get("afforded_rent", true)
	if (afforded_rent != null and not afforded_rent is bool) or not resident.get("afforded_transport", true) is bool:
		return false
	return true


static func _valid_criminal_profile(profile: Variant, day: int) -> bool:
	if not profile is Dictionary:
		return false
	var index: Variant = profile.get("criminal_index")
	var skill: Variant = profile.get("skill")
	return _number(index) and index >= 0.0 and index <= 100.0 \
		and _number(skill) and skill >= 0.0 and skill <= 200.0 \
		and integer(profile.get("state"), CriminalProfile.State.NONE, CriminalProfile.State.REHABILITATED) \
		and profile.get("have_committed_crimes") is bool \
		and integer(profile.get("crimes_committed"), 0) and integer(profile.get("times_arrested"), 0) \
		and integer(profile.get("days_in_prison_remaining"), 0, 100) \
		and integer(profile.get("last_evaluation_day"), -1, day) \
		and integer(profile.get("days_unemployed"), 0, day)


static func _valid_tram(tram: Variant, next_line: int, resident_keys: Dictionary) -> bool:
	if not tram is Dictionary or not _points(tram.get("points")) \
			or not integer(tram.get("number"), 1, next_line - 1) \
			or not integer(tram.get("fare"), 0, Tram.MAX_FARE) \
			or not integer(tram.get("wagons"), 1, Tram.MAX_WAGONS) \
			or not integer(tram.get("next_queue_ticket", 0), 0) \
			or not _number(tram.get("time")) or tram.time < 0 \
			or not tram.get("stops") is Array or tram.stops.size() < 2 \
			or not tram.get("riders") is Array:
		return false
	var previous := -1
	for stop in tram.stops:
		if not integer(stop, previous + 1, tram.points.size() - 1):
			return false
		previous = int(stop)
	if tram.stops[0] != 0 or previous != tram.points.size() - 1:
		return false
	var phases: Variant = tram.get("train_phases")
	if not phases is Array or phases.is_empty() or phases.size() > tram.stops.size():
		return false
	for phase in phases:
		if not _number(phase) or phase < 0.0:
			return false
	var delays: Variant = tram.get("train_delays")
	if not delays is Array or delays.size() != phases.size():
		return false
	for delay in delays:
		if not _number(delay) or delay < 0.0:
			return false
	for key in ["past_riders", "yesterday_riders", "today_revenue", "yesterday_revenue"]:
		if not integer(tram.get(key), 0):
			return false
	var counted := {}
	for rider in tram.riders:
		if not rider is String or not resident_keys.has(rider) or counted.has(rider):
			return false
		counted[rider] = true
	return true

