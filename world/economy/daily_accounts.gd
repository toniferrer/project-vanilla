extends RefCounted

const Building := preload("res://buildings/building.gd")
const Industry := preload("res://buildings/industrial.gd")
const Commerce := preload("res://buildings/commercial.gd")
const GovernmentHouse := preload("res://buildings/government_house.gd")
const CityEconomy := preload("res://world/economy/city_economy.gd")
const CityLaws := preload("res://laws/city_laws.gd")


static func close_resident_balances(economy: CityEconomy, laws: CityLaws, families: Dictionary,
		governor_house: GovernmentHouse = null) -> Array[Dictionary]:
	var pension_amount: Variant = laws.active_value(CityLaws.PUBLIC_PENSION)
	var child_amount: Variant = laws.active_value(CityLaws.CHILD_ALLOWANCE)
	var unemployment_amount: Variant = laws.active_value(CityLaws.UNEMPLOYMENT_BENEFIT)
	var basic_income_amount: Variant = laws.active_value(CityLaws.UNIVERSAL_BASIC_INCOME)
	var ration_amount: Variant = laws.active_value(CityLaws.GUARANTEED_FOOD_RATION)
	var pension := int(pension_amount) if pension_amount != null else 0
	var child_allowance := int(child_amount) if child_amount != null else 0
	var unemployment_benefit := int(unemployment_amount) if unemployment_amount != null else 0
	var basic_income := int(basic_income_amount) if basic_income_amount != null else 0
	var ration := int(ration_amount) if ration_amount != null else 0
	var pension_cost := 0
	var child_allowance_cost := 0
	var unemployment_cost := 0
	var basic_income_cost := 0
	var ration_units := 0
	var negative_balances: Array[Dictionary] = []
	for family: Building.Inhabitant.Family in families:
		if pension > 0 or child_allowance > 0 or unemployment_benefit > 0 or basic_income > 0 or ration > 0:
			for resident: Building.Inhabitant in families[family]:
				if resident.is_leaving_city():
					continue
				if pension > 0 and resident.is_retired():
					family.balance += pension
					pension_cost += pension
				if child_allowance > 0 and resident.age < Building.Inhabitant.ADULT_AGE:
					family.balance += child_allowance
					child_allowance_cost += child_allowance
				if unemployment_benefit > 0 and resident.is_working_age() and not resident.has_job() \
						and not resident.is_in_prison():
					family.balance += unemployment_benefit
					unemployment_cost += unemployment_benefit
				if basic_income > 0:
					family.balance += basic_income
					basic_income_cost += basic_income
				if ration > 0 and not resident.is_in_prison() and not resident.is_governor:
					family.food_stock += ration
					ration_units += ration
		if family.balance < 0:
			var names := PackedStringArray()
			for resident: Building.Inhabitant in families[family]:
				names.append(resident.full_name)
			negative_balances.append({"family": family, "names": ", ".join(names), "balance": family.balance})
	if ration > 0 and is_instance_valid(governor_house) and governor_house.governor != null:
		var governor := governor_house.governor
		if not governor.is_leaving_city() and not governor.is_in_prison():
			governor_house.food_stock += ration
			ration_units += ration
	if pension_cost > 0:
		economy.apply_law_balance(CityLaws.PUBLIC_PENSION, -pension_cost)
	if child_allowance_cost > 0:
		economy.apply_law_balance(CityLaws.CHILD_ALLOWANCE, -child_allowance_cost)
	if unemployment_cost > 0:
		economy.apply_law_balance(CityLaws.UNEMPLOYMENT_BENEFIT, -unemployment_cost)
	if basic_income_cost > 0:
		economy.apply_law_balance(CityLaws.UNIVERSAL_BASIC_INCOME, -basic_income_cost)
	if ration_units > 0:
		var ration_cost := ration_units * economy.indexed_price(Building.Inhabitant.FOOD_PRICE)
		economy.apply_law_balance(CityLaws.GUARANTEED_FOOD_RATION, -ration_cost)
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
	var total_sales_tax := 0
	var total_environmental_tax := 0
	var output := 0
	var commerce_rate := business_rent_rate(laws, CityLaws.COMMERCIAL_RENT)
	for shop in shops:
		total_import_duty += int(shop.yesterday.imported) * import_duty
		var sales_tax := economy.commercial_sales_tax(int(shop.yesterday.revenue))
		shop.balance -= sales_tax
		total_sales_tax += sales_tax
		var rent := shop.daily_rent(commerce_rate) if business_pays_rent(shop) else 0
		output += int(shop.yesterday.revenue) - int(shop.yesterday.cost) - rent
		shop.balance -= rent
		if shop.private_property:
			economy.collect_private_rent(shop, rent)
		else:
			commercial_rent += rent
	var industry_rate := business_rent_rate(laws, CityLaws.INDUSTRIAL_RENT)
	for factory in factories:
		var supplied := mini(factory.inventory, remaining_local)
		remaining_local -= supplied
		var rent := factory.daily_rent(industry_rate) if business_pays_rent(factory) else 0
		output += int(factory.today.produced) * product_price - rent
		var environmental_tax := economy.industrial_environmental_tax(int(factory.today.produced))
		factory.settle_day(rent, supplied, product_price, environmental_tax)
		total_environmental_tax += environmental_tax
		if factory.private_property:
			economy.collect_private_rent(factory, rent)
		else:
			industrial_rent += rent
	if commercial_rent > 0:
		economy.collect_rent(commercial_rent, CityLaws.COMMERCIAL_RENT)
	if industrial_rent > 0:
		economy.collect_rent(industrial_rent, CityLaws.INDUSTRIAL_RENT)
	if total_import_duty > 0:
		economy.apply_law_balance(CityLaws.FOOD_IMPORT_DUTY, total_import_duty)
	if total_sales_tax > 0:
		economy.apply_law_balance(CityLaws.COMMERCIAL_SALES_TAX, total_sales_tax)
	if total_environmental_tax > 0:
		economy.apply_law_balance(CityLaws.INDUSTRIAL_ENVIRONMENTAL_TAX, total_environmental_tax)
	return output


static func business_pays_rent(business: Building) -> bool:
	if not business.private_property:
		return true
	return is_instance_valid(business.business_owner) and (
		not is_instance_valid(business.property_owner)
		or business.business_owner.family != business.property_owner.family)


static func business_rent_rate(laws: CityLaws, id: String) -> int:
	var amount: Variant = laws.active_value(id)
	return 0 if amount == null else int(amount)


static func business_position_before(a: Building, b: Building) -> bool:
	return a.position.y < b.position.y or (a.position.y == b.position.y and a.position.x < b.position.x)
