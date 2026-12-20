extends PanelContainer

signal closed
signal residents_requested
signal resident_selected(citizen: Building.Inhabitant)

const BalanceText := preload("res://ui/balance_text.gd")
const Currency := preload("res://world/economy/currency.gd")
const Building := preload("res://buildings/building.gd")
const CityEconomy := preload("res://world/economy/city_economy.gd")
const Industry := preload("res://buildings/industrial.gd")
const Commerce := preload("res://buildings/commercial.gd")
const BUILDING_TITLES := ["Vivienda", "Industria", "Comercio"]
const BUILDING_CAPTIONS := ["Ocupación", "Capacidad", "En atención"]

var _building_icons: Array[Texture2D] = []
var _building_residents_loaded := false
var _economy: CityEconomy
var _build_controls: Control


func configure(economy: CityEconomy, build_controls: Control) -> void:
	_economy = economy
	_build_controls = build_controls


func _ready() -> void:
	var icon_sheet := preload("res://ui/panels/building_inspector_icons.svg")
	for index in BUILDING_TITLES.size():
		var icon := AtlasTexture.new()
		icon.atlas = icon_sheet
		icon.region = Rect2(index * 24, 0, 24, 24)
		_building_icons.append(icon)
	%ResidentsToggle.toggled.connect(_on_residents_toggled)
	%ResidentList.meta_clicked.connect(_on_resident_clicked)
	get_viewport().size_changed.connect(_fit_building_panel)


func open() -> void:
	_building_residents_loaded = false
	%ResidentList.text = ""
	%ResidentsToggle.set_pressed_no_signal(false)
	_on_residents_toggled(false)
	show()
	%Scroll.scroll_vertical = 0


func close() -> bool:
	if not visible:
		return false
	hide()
	closed.emit()
	return true


func _on_resident_clicked(metadata: Variant) -> void:
	var citizen := instance_from_id(int(metadata)) as Building.Inhabitant
	if is_instance_valid(citizen) and not citizen.is_queued_for_deletion():
		resident_selected.emit(citizen)


func _on_residents_toggled(expanded: bool) -> void:
	if expanded and not _building_residents_loaded:
		residents_requested.emit()
	%ResidentList.visible = expanded
	%ResidentsToggle.text = "▾ Habitantes" if expanded else "▸ Habitantes"
	_fit_building_panel.call_deferred()


func refresh_residents() -> void:
	_building_residents_loaded = false
	if visible and %ResidentList.visible:
		residents_requested.emit()
		_fit_building_panel.call_deferred()


func update_residents(residents: Array[Building.Inhabitant]) -> void:
	var rows := PackedStringArray()
	if residents.is_empty():
		rows.append("Sin habitantes")
	var families := {}
	var leaving := PackedStringArray()
	for resident in residents:
		var age_text := "1 año" if resident.age == 1 else "%d años" % resident.age
		var row := "•  [url=%d]%s[/url] · %s" % [
			resident.get_instance_id(), resident.full_name.replace("[", "[lb]"), age_text,
		]
		if resident.family == null:
			leaving.append(row)
		else:
			if not families.has(resident.family):
				families[resident.family] = []
			families[resident.family].append(row)
	for family: Building.Inhabitant.Family in families:
		rows.append("Familia · Saldo %s" % BalanceText.format_balance(self, family.balance, true))
		rows.append("Comida · %d ud." % family.food_stock)
		rows.append_array(PackedStringArray(families[family]))
	if not leaving.is_empty():
		rows.append("De salida de la ciudad")
		rows.append_array(leaving)
	%ResidentList.text = "\n".join(rows)
	_building_residents_loaded = true


func update_details(building: Building, rent_rate: int, wage: int) -> void:
	var kind := building.kind()
	var capacity := building.group_capacity()
	var used := building.group_occupancy()
	%BuildingTitle.text = BUILDING_TITLES[kind]
	%BuildingIcon.texture = _building_icons[kind]
	%BuildingCapacityCaption.text = BUILDING_CAPTIONS[kind]
	%BuildingCapacityCard.visible = kind != Building.Kind.INDUSTRIAL
	%BuildingCapacity.text = "%d / %d" % [used, capacity]
	var is_residential := kind == Building.Kind.RESIDENTIAL
	%BuildingJobsCard.visible = Building.is_business(kind)
	%ResidentsToggle.visible = is_residential
	%ResidentList.visible = is_residential and %ResidentsToggle.button_pressed
	var employment := building.employment_service()
	if employment != null:
		%BuildingJobs.text = "%d / %d" % [employment.assigned_jobs(), building.group_job_capacity()]
	%BusinessToday.visible = employment != null
	%BusinessYesterday.visible = employment != null
	%BusinessOpening.visible = employment != null
	if employment != null:
		var minute := building.opening_minute
		%BusinessOpening.text = "Abre a las %02d:%02d" % [minute / 60, minute % 60]
	if building is Industry:
		_update_industry_details(building, rent_rate, wage)
	elif building is Commerce:
		_update_commerce_details(building, rent_rate, wage)
	_fit_building_panel.call_deferred()


func _update_industry_details(industry: Industry, rent_rate: int, wage: int) -> void:
	%BusinessToday.text = ("Existencias · %d\nProducción hoy · %d\nSaldo · %s\n\n" +
		"Producción por turno · %d\nSalario por unidad · %s\nVenta local y exportación · %s/u\nAlquiler diario · %s") % [
		industry.inventory, industry.today.produced, BalanceText.format_balance(self, industry.balance, true),
		Industry.PRODUCTS_PER_SHIFT, Currency.format_amount(roundi(float(wage) / Industry.PRODUCTS_PER_SHIFT)),
		Currency.format_amount(_economy.indexed_price(Industry.PRODUCT_PRICE)),
		Currency.format_amount(industry.daily_rent(rent_rate), true),
	]
	var close := industry.yesterday
	%BusinessYesterday.text = "Ayer\nSin datos" if close.is_empty() else (
		"Ayer\nVendidas a tiendas · %d\nExportadas · %d\nIngresos · %s\nSalarios · %s\nAlquiler · %s\nResultado · %s"
	) % [
		close.local, close.exported, Currency.format_amount(close.revenue, true),
		Currency.format_amount(close.wages, true), Currency.format_amount(close.rent, true),
		BalanceText.format_balance(self, close.revenue - close.wages - close.rent, true),
	]


func _update_commerce_details(shop: Commerce, rent_rate: int, wage: int) -> void:
	var price := _economy.indexed_price(Building.Inhabitant.FOOD_PRICE)
	var subsidy := _economy.food_subsidy_per_unit(price)
	var local_price := _economy.indexed_price(Industry.PRODUCT_PRICE)
	var base_import_price := _economy.indexed_price(Commerce.IMPORT_PRICE)
	var duty := _economy.food_import_duty(base_import_price)
	var import_price := base_import_price + duty
	var price_details := Currency.format_amount(price - subsidy) + "/u"
	if subsidy > 0:
		price_details += " · Bonificación %s/u" % Currency.format_amount(subsidy)
	var import_details := Currency.format_amount(import_price) + "/u"
	if duty > 0:
		import_details += " · Arancel incluido %s/u" % Currency.format_amount(duty)
	%BusinessToday.text = ("Existencias · %d / %d de objetivo\nVendidas hoy · %d\nSaldo · %s\n\n" +
		"Precio al habitante · %s\nCompra local · %s/u · Margen %s/u\nImportación · %s · Margen %s/u\nSalario por turno · %s\nAlquiler diario · %s") % [
		shop.inventory, shop.stock_target(), shop.today.sold, BalanceText.format_balance(self, shop.balance, true),
		price_details, Currency.format_amount(local_price),
		BalanceText.format_balance(self, price - local_price), import_details,
		BalanceText.format_balance(self, price - import_price), Currency.format_amount(wage),
		Currency.format_amount(shop.daily_rent(rent_rate), true),
	]
	var close := shop.yesterday
	%BusinessYesterday.text = "Ayer\nSin datos" if close.is_empty() else (
		"Ayer\nRecibidas de fábricas · %d\nImportadas · %d\nVendidas · %d\nIngresos · %s\nMargen bruto · %s"
	) % [
		close.local, close.imported, close.sold, Currency.format_amount(close.revenue, true),
		BalanceText.format_balance(self, close.revenue - close.cost, true),
	]


func _fit_building_panel() -> void:
	if _build_controls == null:
		return
	var body: VBoxContainer = %Body
	var scroll: ScrollContainer = %Scroll
	var details: VBoxContainer = $Details
	var header: Control = $Details/Header
	var panel_style := get_theme_stylebox("panel")
	var bottom := get_viewport().get_visible_rect().end.y
	var tools_rect: Rect2 = _build_controls.get_global_rect()
	if tools_rect.end.x > get_global_rect().position.x:
		bottom = minf(bottom, tools_rect.position.y)
	var available := bottom - offset_top - 16.0
	available -= header.size.y + details.get_theme_constant("separation") + panel_style.get_minimum_size().y
	var height := minf(body.get_combined_minimum_size().y, maxf(0.0, available))
	if scroll.custom_minimum_size.y != height:
		scroll.custom_minimum_size.y = height
		reset_size.call_deferred()
