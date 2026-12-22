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
const PoliceStation := preload("res://buildings/police_station.gd")
const SecurityManager := preload("res://crime/security_manager.gd")
const PrisonPanel := preload("res://ui/panels/prison_panel.tscn")
const BUILDING_TITLES := ["Vivienda", "Industria", "Comercio", "Banco Central", "Comisaría",
	"Cárcel", "Cámara de vigilancia", "Valla de seguridad", "Foco de seguridad", "Cementerio"]
const BUILDING_CAPTIONS := ["Familias alojadas", "Capacidad", "En atención", "", "En turno", "", "", "", "", "Cuerpos almacenados"]

var _building_icons: Array[Texture2D] = []
var _building_residents_loaded := false
var _selected_family: Building.Inhabitant.Family
var _economy: CityEconomy
var _build_controls: Control
var _city: Node2D
var _security_building: Building
var _security_toggle: Button
var _security_content: VBoxContainer
var _security_meter: ProgressBar
var _security_level: Label
var _upgrade_rows: Dictionary[String, Button] = {}
var _prison_panel: VBoxContainer
var _work_shifts: VBoxContainer
var _funeral_details: Label
var _shift_buttons: Array[Button] = []
var _shift_rosters: Array[Label] = []


func configure(economy: CityEconomy, build_controls: Control) -> void:
	_economy = economy
	_build_controls = build_controls


func bind_security(city: Node2D) -> void:
	_city = city


func _ready() -> void:
	var icon_sheet := preload("res://ui/panels/building_inspector_icons.svg")
	for index in 3:
		var icon := AtlasTexture.new()
		icon.atlas = icon_sheet
		icon.region = Rect2(index * 24, 0, 24, 24)
		_building_icons.append(icon)
	%ResidentsToggle.toggled.connect(_on_residents_toggled)
	%ResidentList.meta_clicked.connect(_on_resident_clicked)
	get_viewport().size_changed.connect(_fit_building_panel)
	var body: VBoxContainer = %Body
	_work_shifts = VBoxContainer.new()
	body.add_child(_work_shifts)
	_work_shifts.hide()
	for shift in Building.Inhabitant.POLICE_SHIFT_COUNT:
		var card := PanelContainer.new()
		card.theme_type_variation = &"CompactPanelGroup"
		_work_shifts.add_child(card)
		var content := VBoxContainer.new()
		card.add_child(content)
		var toggle := Button.new()
		toggle.toggle_mode = true
		toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
		content.add_child(toggle)
		_shift_buttons.append(toggle)
		var roster := Label.new()
		roster.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		roster.hide()
		content.add_child(roster)
		_shift_rosters.append(roster)
		toggle.toggled.connect(func(expanded: bool) -> void:
			roster.visible = expanded
			_fit_building_panel.call_deferred())
	_prison_panel = PrisonPanel.instantiate()
	body.add_child(_prison_panel)
	_funeral_details = Label.new()
	_funeral_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_funeral_details)
	_security_toggle = Button.new()
	_security_toggle.toggle_mode = true
	_security_toggle.text = "▸ Seguridad"
	body.add_child(_security_toggle)
	_security_content = VBoxContainer.new()
	_security_content.hide()
	body.add_child(_security_content)
	_security_level = Label.new()
	_security_content.add_child(_security_level)
	_security_meter = ProgressBar.new()
	_security_meter.max_value = 300.0
	_security_meter.custom_minimum_size.y = 12.0
	_security_meter.show_percentage = false
	_security_content.add_child(_security_meter)
	for id in SecurityManager.UPGRADE_COSTS:
		var row := Button.new()
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.pressed.connect(_buy_security_upgrade.bind(id))
		_security_content.add_child(row)
		_upgrade_rows[id] = row
	_security_toggle.toggled.connect(func(expanded: bool) -> void:
		_security_content.visible = expanded
		_security_toggle.text = "▾ Seguridad" if expanded else "▸ Seguridad"
		_fit_building_panel.call_deferred())


func open(family: Building.Inhabitant.Family = null) -> void:
	_selected_family = family
	_security_toggle.button_pressed = false
	for toggle in _shift_buttons:
		toggle.button_pressed = false
	_building_residents_loaded = false
	%ResidentList.text = ""
	var show_family := family != null
	%ResidentsToggle.set_pressed_no_signal(show_family)
	_on_residents_toggled(show_family)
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
	var caption := "Familia" if _selected_family != null else "Habitantes"
	%ResidentsToggle.text = "%s %s" % ["▾" if expanded else "▸", caption]
	_fit_building_panel.call_deferred()


func refresh_residents() -> void:
	_building_residents_loaded = false
	if visible and %ResidentList.visible:
		residents_requested.emit()
		_fit_building_panel.call_deferred()


func update_residents(residents: Array[Building.Inhabitant]) -> void:
	if _selected_family != null:
		residents = residents.filter(func(resident: Building.Inhabitant) -> bool:
			return resident.family == _selected_family)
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
	var used: int = building.officers_on_duty() if building is PoliceStation else building.group_occupancy()
	var is_cemetery := kind == Building.Kind.CEMETERY
	_security_toggle.visible = not is_cemetery
	_security_content.visible = not is_cemetery and _security_toggle.button_pressed
	_funeral_details.visible = is_cemetery and _city != null
	if kind == Building.Kind.RESIDENTIAL and _city != null:
		used = _city._family_members(building).size()
	elif _funeral_details.visible:
		var counts: Vector2i = _city._funerals.counts(building)
		used = counts.x
		_funeral_details.text = "Plazas reservadas  %d\nCuerpos pendientes en la ciudad  %d\nSueldo por turno  %s\nCoste diario con la plantilla actual  %s\nCoste por módulo  %s" % [
			counts.y, _city._funerals.pending_count(), Currency.format_amount(wage),
			Currency.format_amount(wage * building.employment_service().assigned_jobs()),
			Currency.format_amount(_economy.indexed_price(Building.construction_cost(kind))),
		]
	%BuildingTitle.text = BUILDING_TITLES[kind]
	%BuildingIcon.texture = _building_icons[kind] if kind < _building_icons.size() else null
	%BuildingCapacityCaption.text = BUILDING_CAPTIONS[kind]
	%BuildingCapacityCard.visible = kind in [Building.Kind.RESIDENTIAL, Building.Kind.COMMERCIAL, Building.Kind.POLICE_STATION, Building.Kind.CEMETERY]
	%BuildingCapacity.text = "%d / %d" % [used, capacity]
	var is_residential := kind == Building.Kind.RESIDENTIAL
	%BuildingJobsCard.visible = building.employment_service() != null
	%ResidentsToggle.visible = is_residential
	%ResidentList.visible = is_residential and %ResidentsToggle.button_pressed
	var employment := building.employment_service()
	if employment != null:
		%BuildingJobs.text = "%d / %d" % [employment.assigned_jobs(), building.group_job_capacity()]
	%BusinessToday.visible = Building.is_business(kind)
	%BusinessYesterday.visible = Building.is_business(kind)
	_work_shifts.visible = employment != null
	if employment != null:
		_update_work_shifts(building, employment)
	if building is Industry:
		_update_industry_details(building, rent_rate, wage)
	elif building is Commerce:
		_update_commerce_details(building, rent_rate, wage)
	_prison_panel.visible = kind == Building.Kind.PRISON
	if _prison_panel.visible and _city != null:
		_prison_panel.refresh(building, _city._crime.imprisoned)
	_update_security(building)
	_fit_building_panel.call_deferred()


func _update_work_shifts(building: Building, employment: Building.ServiceQueue) -> void:
	var shift_count := building.employment_shift_count()
	for shift in _shift_buttons.size():
		var toggle := _shift_buttons[shift]
		toggle.get_parent().get_parent().visible = shift < shift_count
		if shift >= shift_count:
			continue
		var start := building.work_shift_start(shift) / 60
		var end := (start + Building.Inhabitant.WORK_SHIFT_MINUTES / 60) % 24
		var arrow := "▾" if toggle.button_pressed else "▸"
		toggle.text = "%s  %02d:00–%02d:00   %d / %d" % [
			arrow, start, end, employment.jobs_in_shift(shift), building.jobs_per_shift()]
	if not _shift_buttons.any(func(toggle: Button) -> bool: return toggle.button_pressed and toggle.is_visible_in_tree()):
		return
	var rosters: Array[PackedStringArray] = [PackedStringArray(), PackedStringArray(), PackedStringArray()]
	var is_station := building is PoliceStation
	var responding: Dictionary = _city._crime._responding_officers() if is_station and _city != null else {}
	for id in employment.employee_ids():
		var shift := employment.job_shift(id)
		if not _shift_buttons[shift].button_pressed:
			continue
		var worker := instance_from_id(id) as Building.Inhabitant
		if not is_instance_valid(worker) or worker.is_queued_for_deletion():
			continue
		var status := "Fuera de turno"
		if worker.duty_workplace() == building:
			status = "De servicio" if is_station else "En turno"
			if responding.has(worker):
				status = "Atendiendo un aviso"
			elif is_station and _city != null and _city._police.is_patrolling(worker):
				status = "Patrullando"
		rosters[shift].append("%s · %s" % [worker.full_name, status])
	for shift in shift_count:
		if _shift_buttons[shift].button_pressed:
			rosters[shift].sort()
			_shift_rosters[shift].text = "Sin personal asignado" if rosters[shift].is_empty() else "\n".join(rosters[shift])


func _update_security(building: Building) -> void:
	_security_building = building
	if _city == null or not _security_content.visible:
		return
	var allowed := SecurityManager.allowed_upgrades(building.kind())
	var level: float = _city._crime.security.building_security(building, _city._modules_by_entrance.get(building, {}),
		_city._police.covers(building.global_position))
	_security_level.text = "Nivel de seguridad · %d / 300" % roundi(level)
	_security_meter.value = level
	var municipal := SecurityManager.municipal(building.kind())
	for id in _upgrade_rows:
		var row := _upgrade_rows[id]
		row.visible = id in allowed
		var installed := building.security_upgrades.has_upgrade(id)
		var price := _economy.indexed_price(SecurityManager.UPGRADE_COSTS[id])
		var title: String = SecurityManager.UPGRADE_TITLES[id]
		if installed:
			row.text = "✓ %s · Instalada" % title
		elif municipal:
			row.text = "%s · Comprar por %s" % [title, Currency.format_amount(price)]
		else:
			row.text = "%s · Pendiente" % title
		row.disabled = installed or not municipal or not _economy.can_afford(price)


func _buy_security_upgrade(id: String) -> void:
	if _city != null and is_instance_valid(_security_building):
		_city._crime.security.buy_municipal(_security_building, id, _economy)
		_update_security(_security_building)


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
	if _build_controls == null or not is_inside_tree():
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
