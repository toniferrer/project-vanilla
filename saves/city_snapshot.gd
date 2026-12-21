extends RefCounted

const CityEconomy := preload("res://world/economy/city_economy.gd")
const Building := preload("res://buildings/building.gd")
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const TramLine := preload("res://world/transport/tram_line.gd")
const PedestrianStreet := preload("res://world/transport/pedestrian_street.gd")
const Park := preload("res://buildings/park.gd")


static func capture_entities(
	buildings_root: Node, streets_root: Node, parks_root: Node, trams_root: Node,
	arrivals_in_progress: Array, building_entrances: Dictionary[Building, Building], routes: Routes, crime: RefCounted,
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
		resident_keys[arrival.inhabitant.get_instance_id()] = "%d/%d" % [indices[arrival.home], arrival.slot]
	var families: Array[int] = []
	families.resize(family_ids.size())
	var family_food_stocks: Array[int] = []
	family_food_stocks.resize(family_ids.size())
	for family: Building.Inhabitant.Family in family_ids:
		families[family_ids[family]] = family.balance
		family_food_stocks[family_ids[family]] = family.food_stock
	var negative_families_yesterday: Array[Dictionary] = []
	for entry in negative_families:
		negative_families_yesterday.append({
			"family": family_ids.get(entry.family, -1), "names": entry.names, "balance": entry.balance,
		})
	var streets: Array = []
	for street: PedestrianStreet in streets_root.get_children():
		if not street.is_queued_for_deletion():
			streets.append(SaveGames.points_data(street.segments()))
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
		arrival.inhabitant.update_inbound_entrance(building_entrances[arrival.home as Building])
		arrivals.append({
			"home": indices[arrival.home], "slot": arrival.slot,
			"age": arrival.inhabitant.age,
			"full_name": arrival.inhabitant.full_name,
			"position": SaveGames.vector_data(arrival.inhabitant.global_position),
			"balance": arrival.inhabitant.money,
			"prepaid_line": arrival.inhabitant.migration_prepaid_line(),
			"motion": arrival.inhabitant.save_motion(indices, route_ids),
		})
	var frequent_visits := routes.save_frequent_visits(SaveGames, indices, route_ids)
	return {
		"arrivals": arrivals, "families": families,
		"family_food_stocks": family_food_stocks,
		"negative_families_yesterday": negative_families_yesterday,
		"walked_trails": walked_trails,
		"frequent_visits": frequent_visits, "route_points": SaveGames.route_points_data(route_ids),
		"buildings": buildings, "streets": streets, "trams": trams, "parks": parks,
		"crime": crime.save_state(indices, park_indices, resident_keys),
	}


static func restore_accounts(city: Dictionary, economy: CityEconomy) -> void:
	economy.money = int(city.balance)
	economy.restore_monetary_state(city.get("monetary", {}))
	economy.rent_income_today = int(city.get("rent_income_today", 0))
	economy.rent_income_yesterday = int(city.get("rent_income_yesterday", 0))
	economy.restore_law_balances(city.get("law_balance_today", {}), city.get("law_balance_yesterday", {}))
	economy.transport_balance_yesterday = int(city.get("transport_balance_yesterday", 0))
	if city.has("ticket_income_today"):
		economy.ticket_income_today = int(city.ticket_income_today)
	else:
		for tram: Dictionary in city.trams:
			economy.ticket_income_today += int(tram.today_revenue)


static func restore_routes(
	city: Dictionary, tiles: Array[Building], trams: Array[TramLine], routes: Routes,
	residents: Dictionary, commutes: Dictionary, movements: Dictionary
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
		resident.restore_motion(movements[resident], tiles, trams_by_number, restored_paths)
