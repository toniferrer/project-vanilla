extends RefCounted

const CityEconomy := preload("res://world/economy/city_economy.gd")
const Building := preload("res://buildings/building.gd")
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const TramLine := preload("res://world/transport/tram_line.gd")
const CobblestoneStreet := preload("res://world/transport/cobblestone_street.gd")
const Park := preload("res://buildings/park.gd")


static func capture_entities(
	buildings_root: Node, streets_root: Node, parks_root: Node, trams_root: Node,
	arrivals_in_progress: Array, routes: Routes, crime: RefCounted, funerals: RefCounted,
	negative_families: Array[Dictionary]
) -> Dictionary:
	var tiles: Array[Building] = []
	var indices := {}
	for child in buildings_root.get_children():
		if child is Building and not child.is_queued_for_deletion():
			indices[child] = tiles.size()
			tiles.append(child)
	var buildings: Array = []
	var resident_keys := {}
	var family_ids := {}
	var route_ids := {"views": {}, "sequences": {}}
	for tile in tiles:
		buildings.append(tile.save_state(indices, resident_keys, family_ids, route_ids))
	for arrival in arrivals_in_progress:
		for member: Building.Inhabitant in arrival.members:
			resident_keys[member.get_instance_id()] = member.save_id
	var families: Array[int] = []
	families.resize(family_ids.size())
	var family_save_ids: Array[String] = []
	family_save_ids.resize(family_ids.size())
	var family_food_stocks: Array[int] = []
	family_food_stocks.resize(family_ids.size())
	var family_settlements: Array[Dictionary] = []
	family_settlements.resize(family_ids.size())
	for family: Building.Inhabitant.Family in family_ids:
		families[family_ids[family]] = family.balance
		family_save_ids[family_ids[family]] = family.save_id
		family_food_stocks[family_ids[family]] = family.food_stock
		family_settlements[family_ids[family]] = {
			"days": family.settlement_debt_days,
			"previous_rent": family.settlement_previous_rent,
		}
	var negative_families_yesterday: Array[Dictionary] = []
	for entry in negative_families:
		negative_families_yesterday.append({
			"family": family_ids.get(entry.family, -1), "names": entry.names, "balance": entry.balance,
			"family_id": entry.family.save_id if family_ids.has(entry.family) else "",
		})
	var streets: Array = []
	for module: CobblestoneStreet in streets_root.get_children():
		if not module.is_queued_for_deletion():
			streets.append({
				"position": SaveGames.vector_data(module.position),
				"turns": module.turns,
				"pedestrian": module.pedestrian,
			})
	var parks: Array = []
	var park_indices := {}
	for park: Park in parks_root.get_children():
		park_indices[park] = parks.size()
		parks.append(SaveGames.vector_data(park.position))
	var trams: Array = []
	for tram: TramLine in trams_root.get_children():
		if not tram.is_queued_for_deletion():
			var state := tram.save_state(resident_keys)
			state["points"] = SaveGames.points_data(tram.segments())
			trams.append(state)
	var walked_trails: Array = []
	for trail in routes.remembered_trails():
		walked_trails.append(SaveGames.points_data(trail))
	var arrivals: Array = []
	for arrival in arrivals_in_progress:
		var members: Array[Dictionary] = []
		for member: Building.Inhabitant in arrival.members:
			var state := {
				"id": member.save_id, "age": member.age, "full_name": member.full_name,
				"sex": int(member.sex),
				"position": SaveGames.vector_data(member.global_position),
				"prepaid_line": member.migration_prepaid_line(),
			}
			if not arrival.waiting.has(member):
				state.motion = member.save_motion(indices, route_ids)
			members.append(state)
		arrivals.append({
			"home": indices[arrival.home], "slot": arrival.slot,
			"admission_day": arrival.admission_day,
			"family_id": arrival.family.save_id, "balance": arrival.family.balance, "members": members,
		})
	var frequent_visits := routes.save_frequent_visits(SaveGames, indices, route_ids)
	return {
		"arrivals": arrivals, "families": families,
		"family_ids": family_save_ids,
		"family_food_stocks": family_food_stocks,
		"family_settlements": family_settlements,
		"negative_families_yesterday": negative_families_yesterday,
		"walked_trails": walked_trails,
		"connected_sidewalk_routes": true,
		"frequent_visits": frequent_visits, "route_points": SaveGames.route_points_data(route_ids),
		"buildings": buildings, "streets": streets, "trams": trams, "parks": parks,
		"crime": crime.save_state(indices, park_indices, resident_keys),
		"bodies": funerals.save_state(indices),
	}


static func restore_accounts(city: Dictionary, economy: CityEconomy) -> void:
	economy.money = int(city.balance)
	economy.restore_monetary_state(city.monetary)
	economy.rent_income_today = int(city.rent_income_today)
	economy.private_rent_today = int(city.private_rent_today)
	economy.rent_income_yesterday = int(city.rent_income_yesterday)
	economy.restore_law_balances(city.law_balance_today, city.law_balance_yesterday)
	economy.transport_balance_yesterday = int(city.transport_balance_yesterday)
	economy.ticket_income_today = int(city.ticket_income_today)


static func restore_routes(
	city: Dictionary, tiles: Array[Building], trams: Array[TramLine], routes: Routes,
	residents: Dictionary, commutes: Dictionary, movements: Dictionary, parks: Array = []
) -> void:
	for index in trams.size():
		trams[index].restore_state(city.trams[index], residents)
	var trams_by_number := {}
	for tram in trams:
		trams_by_number[tram.line_number] = tram
	var restored_paths := {}
	routes.restore_frequent_visits(SaveGames, SaveGames.Validation.validated_frequent_visits(city), tiles, trams_by_number, restored_paths)
	for resident in commutes:
		resident.restore_commute(commutes[resident], trams_by_number, restored_paths)
	for resident in movements:
		resident.restore_motion(movements[resident], tiles, trams_by_number, restored_paths, parks)
	for tram in trams:
		tram.finish_restore()
