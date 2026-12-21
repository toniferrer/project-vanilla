extends RefCounted

const Building := preload("res://buildings/building.gd")
const Industry := preload("res://buildings/industrial.gd")
const Commerce := preload("res://buildings/commercial.gd")
const CityEconomy := preload("res://world/economy/city_economy.gd")
const CityLaws := preload("res://laws/city_laws.gd")


static func close_resident_balances(economy: CityEconomy, laws: CityLaws, families: Dictionary) -> Array[Dictionary]:
	var amount: Variant = laws.active_value(CityLaws.PUBLIC_PENSION)
	var pension := int(amount) if amount != null else 0
	var pension_cost := 0
	var negative_balances: Array[Dictionary] = []
	for family: Building.Inhabitant.Family in families:
		if pension > 0:
			for resident: Building.Inhabitant in families[family]:
				if resident.is_retired() and not resident.is_leaving_city():
					family.balance += pension
					pension_cost += pension
		if family.balance < 0:
			var names := PackedStringArray()
			for resident: Building.Inhabitant in families[family]:
				names.append(resident.full_name)
			negative_balances.append({"family": family, "names": ", ".join(names), "balance": family.balance})
	if pension_cost > 0:
		economy.apply_law_balance(CityLaws.PUBLIC_PENSION, -pension_cost)
	return negative_balances


static func settle_businesses(
	economy: CityEconomy, laws: CityLaws, factories: Array[Industry], shops: Array[Commerce]
) -> int:
	var product_price := economy.indexed_price(Industry.PRODUCT_PRICE)
	var base_import_price := economy.indexed_price(Commerce.IMPORT_PRICE)
	var import_duty := economy.food_import_duty(base_import_price)
	var import_price := base_import_price + import_duty
	var total_stock := 0
	var total_orders := 0
	for factory in factories:
		total_stock += factory.inventory
	for shop in shops:
		total_orders += shop.order_size()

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
			return business_position_before(a.shop, b.shop)
		)
		for index in deliveries.size():
			var delivery := deliveries[index]
			var units: int = delivery.units + int(index < unassigned)
			delivery.shop.settle_day(units, product_price, import_price)
	else:
		for shop in shops:
			shop.settle_day(0, product_price, import_price)

	var remaining_local := local_stock
	var commercial_rent := 0
	var industrial_rent := 0
	var total_import_duty := 0
	var output := 0
	var commerce_rate := business_rent_rate(laws, CityLaws.COMMERCIAL_RENT)
	for shop in shops:
		output += int(shop.yesterday.revenue) - int(shop.yesterday.cost)
		total_import_duty += int(shop.yesterday.imported) * import_duty
		var rent := shop.daily_rent(commerce_rate)
		shop.balance -= rent
		commercial_rent += rent
	var industry_rate := business_rent_rate(laws, CityLaws.INDUSTRIAL_RENT)
	for factory in factories:
		output += int(factory.today.produced) * product_price
		var supplied := mini(factory.inventory, remaining_local)
		remaining_local -= supplied
		var rent := factory.daily_rent(industry_rate)
		factory.settle_day(rent, supplied, product_price)
		industrial_rent += rent
	if commercial_rent > 0:
		economy.collect_rent(commercial_rent, CityLaws.COMMERCIAL_RENT)
	if industrial_rent > 0:
		economy.collect_rent(industrial_rent, CityLaws.INDUSTRIAL_RENT)
	if total_import_duty > 0:
		economy.apply_law_balance(CityLaws.FOOD_IMPORT_DUTY, total_import_duty)
	return output


static func business_rent_rate(laws: CityLaws, id: String) -> int:
	var amount: Variant = laws.active_value(id)
	return 0 if amount == null else int(amount)


static func business_position_before(a: Building, b: Building) -> bool:
	return a.position.y < b.position.y or (a.position.y == b.position.y and a.position.x < b.position.x)
