extends CanvasLayer

const PoliticalStability := preload("res://world/political_stability.gd")

signal build_requested(kind: Building.Kind)
signal zoning_requested(kind: Building.Kind)
signal zoning_removal_requested
signal zoning_closed
signal property_repurchase_requested
signal park_requested
signal tram_toggled(enabled: bool)
signal cobblestone_street_requested(pedestrian: bool)
signal bulldozer_toggled(enabled: bool)
signal build_tab_changed(tab: int)
signal session_menu_changed(open: bool)
signal game_speed_changed(multiplier: int)
signal simulation_pause_changed(paused: bool)
signal save_requested
signal leave_requested(save_first: bool)
signal building_panel_closed
signal exterior_panel_visibility_changed(open: bool)
signal housing_upgrade_requested
signal building_residents_requested
signal citizen_changed(citizen: Building.Inhabitant)
signal citizen_building_requested(building: Building, family: Building.Inhabitant.Family)
signal negative_family_selected(family: Building.Inhabitant.Family)
signal informal_family_selected(family: Building.Inhabitant.Family)
signal social_family_selected(family: Building.Inhabitant.Family)
signal building_warning_activated(building: Building)
signal building_intro_visibility_changed(open: bool)
signal coup_detainees_action_requested(execute: bool)

const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const BalancesPanel := preload("res://ui/panels/balances_panel.gd")
const BalanceText := preload("res://ui/balance_text.gd")
const TramPanel := preload("res://ui/panels/tram_panel.gd")
const TramLine := preload("res://world/transport/tram_line.gd")
const Currency := preload("res://world/economy/currency.gd")
const Building := preload("res://buildings/building.gd")
const Origin := Building.Inhabitant.Origin
const POPULATION_ORIGINS := {
	Origin.NATIVE: "Nacidos en la ciudad",
	Origin.OUTSIDE: "Llegados del exterior",
	Origin.UNKNOWN: "Origen desconocido",
}
const Park := preload("res://buildings/park.gd")
const CityLaws := preload("res://laws/city_laws.gd")
const ExternalConnection := preload("res://world/external_connection.gd")
const LawsPanel := preload("res://laws/laws_panel.gd")
const HelpPanel := preload("res://ui/panels/help_panel.gd")
const CityEconomy := preload("res://world/economy/city_economy.gd")
const EconomyPanel := preload("res://ui/panels/economy_panel.gd")
const SocietyPanel := preload("res://ui/panels/society_panel.tscn")
const BuildingPanel := preload("res://ui/panels/building_panel.gd")
const BuildingIntroModal := preload("res://ui/panels/building_intro_modal.tscn")
const BuildingIntroModalScript := preload("res://ui/panels/building_intro_modal.gd")
const CitizenPanel := preload("res://ui/panels/citizen_panel.gd")
const Industry := preload("res://buildings/industrial.gd")
const Commerce := preload("res://buildings/commercial.gd")
const Residential := preload("res://buildings/residential.gd")
const Cemetery := preload("res://buildings/cemetery.gd")
const StreetLayer := preload("res://world/transport/cobblestone_layer.gd")
const CobblestoneStreet := preload("res://world/transport/cobblestone_street.gd")
const SecurityPanel := preload("res://ui/panels/security_panel.tscn")
const PollutionPanel := preload("res://ui/panels/pollution_panel.tscn")
const CrimeSystem := preload("res://crime/crime_system.gd")
const SecurityOverlay := preload("res://ui/security_overlay.gd")
const PollutionOverlay := preload("res://pollution/pollution_overlay.gd")
enum CatalogTool { PEDESTRIAN_STREET = -4, STREET = -3, TRAM = -2, PARK = -1 }
enum ViewMode { NONE, SECURITY, POLLUTION }

const ZONING_LABELS := {
	Building.Kind.LOW_DENSITY_RESIDENTIAL: "Residencial",
	Building.Kind.COMMERCIAL: "Comercial",
	Building.Kind.INDUSTRIAL: "Industrial",
}
const ZONING_DENSITY_LABELS := {
	Building.Kind.LOW_DENSITY_RESIDENTIAL: "Baja densidad",
	Building.Kind.RESIDENTIAL: "Densidad media",
	Building.Kind.HIGH_DENSITY_RESIDENTIAL: "Alta densidad",
}

var _zoning_cards: Dictionary[Building.Kind, Button] = {}
var _zoning_density_buttons: Dictionary[Building.Kind, Button] = {}

const BUILD_CATALOG := {
	"Vivienda": {
		Building.Kind.SOCIAL_HOUSING: ["Vivienda social", preload("res://buildings/social_housing_isometric/view_01.png")],
		Building.Kind.LOW_DENSITY_RESIDENTIAL: ["Vivienda de baja densidad", preload("res://buildings/low_density_residential_isometric/view_01.png")],
		Building.Kind.RESIDENTIAL: ["Vivienda de densidad media", preload("res://buildings/residential_isometric/view_01.png")],
		Building.Kind.HIGH_DENSITY_RESIDENTIAL: ["Vivienda de alta densidad", preload("res://ui/high_density_residential_thumbnail.png")],
	},
	"Producción y comercio": {
		Building.Kind.INDUSTRIAL: ["Industria", preload("res://buildings/industrial_isometric/view_01.png")],
		Building.Kind.COMMERCIAL: ["Comercio", preload("res://buildings/commercial_isometric/view_01.png")],
	},
	"Transporte": {
		CatalogTool.STREET: ["Calle adoquinada", null],
		CatalogTool.PEDESTRIAN_STREET: ["Calle peatonal", null],
		CatalogTool.TRAM: ["Tranvía", preload("res://world/transport/tram_wagon.png")],
	},
	"Espacio público": {
		CatalogTool.PARK: ["Parque", preload("res://buildings/park_tree/view_01.png")],
		Building.Kind.SECURITY_LIGHT: ["Farola", preload("res://buildings/security_light_isometric/view_01.png")],
	},
	"Seguridad": {
		Building.Kind.POLICE_STATION: ["Comisaría", preload("res://buildings/police_station_isometric/view_01.png")],
		Building.Kind.PRISON: ["Cárcel", preload("res://buildings/prison_isometric/view_01.png")],
		Building.Kind.SECURITY_CAMERA: ["Cámara de vigilancia", preload("res://buildings/security_camera_isometric/view_01.png")],
		Building.Kind.SECURITY_FENCE: ["Valla", preload("res://buildings/security_fence_isometric/view_01.png")],
	},
	"Gobierno": {
		Building.Kind.GOVERNMENT_HOUSE: ["Casa de Gobierno", preload("res://buildings/government_house_isometric/view_01.png")],
		Building.Kind.CENTRAL_BANK: ["Banco Central", preload("res://buildings/central_bank_isometric/view_01.png")],
	},
	"Salud": {
		Building.Kind.CEMETERY: ["Cementerio", preload("res://buildings/cemetery_isometric/view_01.png")],
	},
}

var _construction_mode_active := false
var _build_category := 0
var _build_categories: Array[Button] = []
var _build_cards: Dictionary[int, Button] = {}
var _economy: CityEconomy
var _displayed_minute := -1
var _simulation_minute := -1
var _has_central_bank := false
var _has_government_house := false
var _read_governor: Callable
var _population := 0
var _municipal_balance := 0
var _daily_balance := 0
var _security_panel: PanelContainer
var _security_legend: PanelContainer
var _pollution_panel: PanelContainer
var _pollution_legend: PanelContainer
var _admin_buttons: Dictionary[Button, String] = {}
var _views_button: Button
var _society_button: Button
var _society_panel := SocietyPanel.instantiate()
var _read_society: Callable
var _views_menu: PopupMenu
var _overlay_status: Label
var _security_city: Node2D
var _security_overlay: SecurityOverlay
var _pollution_overlay: PollutionOverlay
var _current_view: ViewMode = ViewMode.NONE

var _negative_family_count := 0
var _negative_families: Array[Dictionary] = []
var _informal_families: Dictionary = {}
var _social_families: Dictionary = {}
var _governor_defeat := false
var _building_intro_modal: BuildingIntroModalScript

@onready var _hud: HBoxContainer = $HUD
@onready var _wealth_stat: RichTextLabel = %WealthStat
@onready var _unemployment_stat: Label = %UnemploymentStat
@onready var _hud_buttons: Array[Button] = [%MoneyCount, %PopulationCount]
@onready var _hud_popovers: Array[PanelContainer] = [$BalancesPanel, $PopulationDetails]
@onready var _hud_chevrons: Array[Label] = [%MoneyChevron, %PopulationChevron]
@onready var _laws_panel: LawsPanel = $LawsPanel
@onready var _balances_panel: BalancesPanel = $BalancesPanel
@onready var _help_panel: HelpPanel = $HelpPanel
@onready var _economy_panel: EconomyPanel = $EconomyPanel
@onready var _day_count: Label = %DayCount
@onready var _clock: Label = %Clock
@onready var _game_speed: OptionButton = %GameSpeed
@onready var _tram_panel: TramPanel = $TramPanel
@onready var _exterior_panel: PanelContainer = $ExteriorPanel
@onready var _building_panel: BuildingPanel = $BuildingPanel
@onready var _citizen_panel: CitizenPanel = $CitizenPanel

var _indicator_readings: Dictionary[Control, int] = {}
var _wellbeing_ring: Control
var _pressure_ring: Control
var _support_ring: Control


func _ready() -> void:
	_setup_administration()
	%IndicatorsToggle.toggled.connect(_toggle_city_indicators)
	_wellbeing_ring = _add_indicator("Bienestar", Color("#C85A17"))
	_pressure_ring = _add_indicator("Presión social", Color("#E5A93C"))
	_support_ring = _add_indicator("Respaldo\ninstitucional", Color("#6F8F4E"))
	%IndicatorsList.move_child(%CrisisStatus, -1)
	%IndicatorsList.move_child(%CoupDetaineeActions, -1)
	%ExpelCoupDetainees.pressed.connect(func() -> void: coup_detainees_action_requested.emit(false))
	%ExecuteCoupDetainees.pressed.connect(func() -> void: coup_detainees_action_requested.emit(true))
	_toggle_city_indicators(%IndicatorsToggle.button_pressed)
	_society_panel.material = $PolicyButtons/LawsButtonPanel.material
	add_child(_society_panel)
	move_child(_society_panel, %SessionOverlay.get_index())
	_society_panel.close_requested.connect(_close_society)
	_building_intro_modal = BuildingIntroModal.instantiate()
	add_child(_building_intro_modal)
	_building_intro_modal.closed.connect(func() -> void: building_intro_visibility_changed.emit(false))
	_building_intro_modal.action_requested.connect(_on_building_intro_action)
	%CloseExterior.pressed.connect(close_exterior_panel)
	%ExteriorPolicyToggle.toggled.connect(_toggle_exterior_policies)
	get_viewport().size_changed.connect(_fit_exterior_panel)
	_exterior_panel.visibility_changed.connect(func() -> void:
		exterior_panel_visibility_changed.emit(is_exterior_panel_open())
	)
	%SessionButton.pressed.connect(_open_session_menu)
	_game_speed.item_selected.connect(_on_game_speed_selected)
	%PauseSimulation.toggled.connect(_on_simulation_pause_toggled)
	%SaveCity.pressed.connect(func() -> void: save_requested.emit())
	%LeaveCity.pressed.connect(_show_leave_confirmation.bind(true))
	%ResumeCity.pressed.connect(_close_session_menu)
	%SaveAndLeave.pressed.connect(func() -> void: leave_requested.emit(true))
	%DiscardCity.pressed.connect(func() -> void: leave_requested.emit(false))
	%CancelLeave.pressed.connect(_show_leave_confirmation.bind(false))
	_create_build_catalog()
	get_viewport().size_changed.connect(_resize_build_menu)
	%LawsButton.pressed.connect(_toggle_laws)
	%HelpButton.pressed.connect(_toggle_help)
	_help_panel.close_requested.connect(_close_help)
	%EconomyButton.pressed.connect(_toggle_economy)
	_economy_panel.close_requested.connect(close_economy)
	_building_panel.closed.connect(building_panel_closed.emit)
	_building_panel.housing_upgrade_requested.connect(housing_upgrade_requested.emit)
	_building_panel.property_repurchase_requested.connect(property_repurchase_requested.emit)
	_create_zoning_menu()
	_building_panel.economy_requested.connect(open_economy)
	_building_panel.residents_requested.connect(building_residents_requested.emit)
	_building_panel.resident_selected.connect(open_citizen_panel)
	_citizen_panel.citizen_changed.connect(citizen_changed.emit)
	_citizen_panel.building_requested.connect(citizen_building_requested.emit)
	$Notifications.building_warning_activated.connect(building_warning_activated.emit)
	%PopulationContent.minimum_size_changed.connect(
		_position_hud_popover.bind(1), CONNECT_DEFERRED
	)
	%BirthToggle.toggled.connect(_toggle_birth_factors)
	%PopulationAgeToggle.toggled.connect(_toggle_population_ages)
	%PopulationOriginToggle.toggled.connect(_toggle_population_origins)
	%NegativeBalancesToggle.toggled.connect(_toggle_negative_families)
	%InformalFamiliesToggle.toggled.connect(_toggle_informal_families)
	%SocialFamiliesToggle.toggled.connect(_toggle_social_families)
	_laws_panel.close_requested.connect(close_laws)
	_laws_panel.governor_requested.connect(_open_governor)
	for caption in ["Vivienda", "Comida", "Saldo", "Bienestar", "Empleo"]:
		_add_population_stat(%BirthFactors, caption)
	for caption in ["Menores de 5 años", "De 5 a 13 años", "De 14 a 17 años",
			"De 18 a 67 años", "Mayores de 67 años"]:
		_add_population_stat(%PopulationAges, caption)
	for caption: String in POPULATION_ORIGINS.values():
		_add_population_stat(%PopulationOrigins, caption)
	update_demography(2.0, PackedFloat32Array([0, 0, 0, 0, 0]), 0)
	update_population_age_counts(PackedInt32Array([0, 0, 0, 0, 0]))
	update_population_origin_counts({})
	update_average_wealth(0.0)
	for index in _hud_buttons.size():
		_hud_buttons[index].toggled.connect(_toggle_hud_popover.bind(index))
		_hud_popovers[index].minimum_size_changed.connect(_position_hud_popover.bind(index), CONNECT_DEFERRED)
	_hud.resized.connect(_position_hud_popovers)
	$PolicyButtons.resized.connect(_position_hud_popovers)
	get_viewport().size_changed.connect(_position_hud_popovers)


func _setup_administration() -> void:
	var menu := _admin_button("Administración", "M3 5H21M3 12H21M3 19H21")
	$PolicyButtons.move_child(menu.get_parent(), 0)
	menu.toggled.connect(_expand_administration)
	_admin_button("Gobierno", "M2 9L12 3L22 9ZM5 12V18M12 12V18M19 12V18M2 21H22", %LawsButton)
	_admin_button("Economía", HelpPanel.EURO, %EconomyButton)
	_society_button = _admin_button("Sociedad", "M12 2V12H22M21 15A10 10 0 1 1 9 2")
	_society_button.pressed.connect(_toggle_society)
	_views_button = _admin_button("Vistas", "M2 12Q12 -2 22 12Q12 26 2 12ZM9 12A3 3 0 1 0 15 12A3 3 0 1 0 9 12")
	_views_button.disabled = true
	_views_button.toggle_mode = false
	%HelpButton.icon = HelpPanel._icon("M7 8A5 5 0 1 1 14 12Q12 13 12 16M12 20V21", 22, HelpPanel.BONE)
	%SessionButton.icon = HelpPanel._icon("M10 2H14L15 5L18 6L21 5L23 9L20 12L23 15L21 19L18 18L15 19L14 22H10L9 19L6 18L3 19L1 15L4 12L1 9L3 5L6 6L9 5ZM8 12A4 4 0 1 0 16 12A4 4 0 1 0 8 12", 22, HelpPanel.BONE)
	%SessionButton.tooltip_text = "Partida"
	menu.tooltip_text = "Mostrar u ocultar los nombres de la barra"
	%HelpButton.text = ""
	%SessionButton.text = ""
	_expand_administration(false)


func _admin_button(caption: String, path: String, button: Button = null) -> Button:
	if button == null:
		var frame := PanelContainer.new()
		frame.material = $PolicyButtons/LawsButtonPanel.material
		frame.theme_type_variation = &"PixelSurface"
		$PolicyButtons.add_child(frame)
		button = Button.new()
		button.theme_type_variation = &"HUDButton"
		button.toggle_mode = true
		frame.add_child(button)
		button.tooltip_text = caption
	button.icon = HelpPanel._icon(path, 22)
	button.add_theme_color_override(&"icon_normal_color", Color(HelpPanel.BONE))
	button.add_theme_color_override(&"icon_disabled_color", Color(HelpPanel.ASH))
	button.custom_minimum_size = Vector2(38, 34)
	_admin_buttons[button] = caption
	return button


func _expand_administration(expanded: bool) -> void:
	for button in _admin_buttons:
		button.text = _admin_buttons[button] if expanded else ""
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT if expanded else HORIZONTAL_ALIGNMENT_CENTER
		button.icon_alignment = button.alignment
	$PolicyButtons.reset_size()
	if _security_panel != null:
		_fit_view_panels.call_deferred()


func set_game_speed(multiplier: int) -> void:
	_game_speed.select(_game_speed.get_item_index(multiplier))


func _on_simulation_pause_toggled(paused: bool) -> void:
	%PauseSimulation.text = "▶" if paused else "Ⅱ"
	%PauseSimulation.tooltip_text = "Reanudar simulación" if paused else "Pausar simulación"
	simulation_pause_changed.emit(paused)


func _on_game_speed_selected(index: int) -> void:
	game_speed_changed.emit(_game_speed.get_item_id(index))


func _make_swatch(color: Color) -> ImageTexture:
	var image := Image.create_empty(12, 12, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)


func update_city_notifications(warnings: Array[Dictionary]) -> void:
	$Notifications.update_city_warnings(warnings)


func show_crime_approach(crime_type: int, minute: int, destination: Vector2) -> void:
	_show_crime_notification(crime_type, "Sospechoso salió hacia el objetivo · %s" % CrimeSystem.CRIME_NAMES[crime_type], minute, destination)


func show_crime_alert(entry: Dictionary) -> void:
	var title: String = CrimeSystem.CRIME_NAMES[int(entry.type)]
	if not entry.success:
		title = "Intento frustrado · %s" % title
	_show_crime_notification(int(entry.type), title, int(entry.minute), SaveGames.read_vector(entry.location))


func _show_crime_notification(crime_type: int, title: String, minute: int, point: Vector2) -> void:
	var is_theft := crime_type in [
		Crime.Type.THEFT_HOME, Crime.Type.THEFT_SHOP, Crime.Type.THEFT_INDUSTRY, Crime.Type.BANK_ROBBERY,
	]
	var expires_at := _simulation_minute + 24 * 60 if is_theft else -1
	$Notifications.show_crime_alert(title, "%02d:%02d · Casilla %d, %d" % [
		minute / 60, minute % 60, floori(point.x / 48.0), floori(point.y / 48.0)], expires_at)
	if pauses_on_crime_alert():
		%PauseSimulation.button_pressed = true


func bind_views(city: Node2D, security_overlay: SecurityOverlay, pollution_overlay: PollutionOverlay) -> void:
	_security_city = city
	_security_overlay = security_overlay
	_pollution_overlay = pollution_overlay
	_building_panel.bind_security(city)
	var glass: Material = $PolicyButtons/LawsButtonPanel.material
	
	# Panel de seguridad
	_security_panel = SecurityPanel.instantiate()
	_security_panel.material = glass
	_security_panel.theme_type_variation = &"PixelSurface"
	add_child(_security_panel)
	_security_panel.close_requested.connect(_close_security)
	
	# Panel de contaminación
	_pollution_panel = PollutionPanel.instantiate()
	_pollution_panel.material = glass
	_pollution_panel.theme_type_variation = &"PixelSurface"
	add_child(_pollution_panel)
	_pollution_panel.close_requested.connect(_close_pollution)
	
	_views_button.disabled = false
	_views_menu = PopupMenu.new()
	_views_menu.theme = $PolicyButtons.theme
	_views_menu.add_radio_check_item("Ninguna", ViewMode.NONE)
	_views_menu.add_radio_check_item("Seguridad", ViewMode.SECURITY)
	_views_menu.add_radio_check_item("Contaminación", ViewMode.POLLUTION)
	_views_menu.set_item_checked(0, true)
	_views_menu.id_pressed.connect(_on_view_selected)
	_views_button.pressed.connect(func() -> void:
		_views_menu.position = Vector2i($PolicyButtons.get_global_rect().end.x + 8, _views_button.global_position.y)
		_views_menu.popup())
	add_child(_views_menu)
	
	# Leyenda de seguridad
	_security_legend = PanelContainer.new()
	_security_legend.theme = $PolicyButtons.theme
	_security_legend.material = glass
	_security_legend.theme_type_variation = &"PixelSurface"
	add_child(_security_legend)
	var content := VBoxContainer.new()
	_security_legend.add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	var title := Label.new()
	title.text = "Vista de seguridad"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := Button.new()
	close.text = "Cerrar"
	close.pressed.connect(_close_security)
	header.add_child(close)
	var legend := RichTextLabel.new()
	legend.bbcode_enabled = true
	legend.fit_content = true
	legend.scroll_active = false
	legend.custom_minimum_size.x = 275.0
	legend.text = "[color=#6F8F4E]● Seguro[/color]   [color=#E5A93C]● Medio[/color]\n" \
		+ "[color=#F28C33]● Vulnerable[/color]   [color=#A62C22]● En riesgo[/color]\n[color=#C85A17]● Cobertura policial[/color]"
	content.add_child(legend)
	for item in [["Radios de cámaras y farolas", "show_modules"], ["Cobertura de comisarías", "show_police"],
			["Delincuentes activos", "show_criminals"]]:
		var check := CheckBox.new()
		check.text = item[0]
		check.button_pressed = true
		var property: String = item[1]
		check.toggled.connect(func(enabled: bool) -> void:
			security_overlay.set(property, enabled)
			security_overlay.queue_redraw())
		content.add_child(check)
	_overlay_status = Label.new()
	content.add_child(_overlay_status)
	_security_legend.hide()
	
	# Leyenda de contaminación
	_pollution_legend = PanelContainer.new()
	_pollution_legend.theme = $PolicyButtons.theme
	_pollution_legend.material = glass
	_pollution_legend.theme_type_variation = &"PixelSurface"
	add_child(_pollution_legend)
	var p_content := VBoxContainer.new()
	_pollution_legend.add_child(p_content)
	var p_header := HBoxContainer.new()
	p_content.add_child(p_header)
	var p_title := Label.new()
	p_title.text = "Vista de contaminación"
	p_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p_header.add_child(p_title)
	var p_close := Button.new()
	p_close.text = "Cerrar"
	p_close.pressed.connect(_close_pollution)
	p_header.add_child(p_close)
	var p_legend := RichTextLabel.new()
	p_legend.bbcode_enabled = true
	p_legend.fit_content = true
	p_legend.scroll_active = false
	p_legend.custom_minimum_size.x = 275.0
	p_legend.text = "[color=#6F8F4E]■[/color] Limpio  [color=#E5A93C]■[/color] Moderado  [color=#A62C22]■[/color] Severo\n" \
		+ "Cada casilla muestra su nivel de contaminación.\n" \
		+ "Los edificios se tiñen según su exposición."
	p_content.add_child(p_legend)
	_pollution_legend.hide()
	
	get_viewport().size_changed.connect(_fit_view_panels)
	_fit_view_panels()


func _on_view_selected(mode: ViewMode) -> void:
	# Desactivar la vista anterior
	match _current_view:
		ViewMode.SECURITY:
			_security_overlay.set_active(false)
			_security_panel.hide()
			_security_legend.hide()
		ViewMode.POLLUTION:
			_pollution_overlay.set_active(false)
			_pollution_panel.hide()
			_pollution_legend.hide()
	
	_current_view = mode
	
	# Actualizar el check del menú
	for i in _views_menu.item_count:
		_views_menu.set_item_checked(i, _views_menu.get_item_id(i) == mode)
	
	# Activar la nueva vista
	match mode:
		ViewMode.SECURITY:
			_security_city.prepare_security_overlay()
			_security_overlay.set_active(true)
			_security_panel.show()
			_security_legend.show()
			refresh_security()
		ViewMode.POLLUTION:
			_pollution_overlay.set_active(true)
			_pollution_panel.show()
			_pollution_legend.show()
			refresh_pollution()
		ViewMode.NONE:
			pass
	_fit_view_panels.call_deferred()


func _close_security() -> void:
	_on_view_selected(ViewMode.NONE)
	_views_button.grab_focus()


func _close_pollution() -> void:
	_on_view_selected(ViewMode.NONE)
	_views_button.grab_focus()


func _fit_view_panels() -> void:
	if not is_inside_tree():
		return
	var screen := get_viewport().get_visible_rect().size
	var left: float = $PolicyButtons.get_global_rect().end.x + 8.0
	_security_panel.position.x = left
	_pollution_panel.position.x = left
	_security_panel.get_node("Content/Scroll").custom_minimum_size.y = clampf(screen.y - 235.0, 120.0, 420.0)
	_security_panel.reset_size()
	_security_legend.reset_size()
	_security_legend.position = Vector2(maxf(16.0, screen.x - _security_legend.size.x - 16.0),
		maxf(110.0, screen.y - _security_legend.size.y - 75.0))
	_pollution_panel.get_node("Content/Scroll").custom_minimum_size.y = clampf(screen.y - 235.0, 120.0, 420.0)
	_pollution_panel.reset_size()
	_pollution_legend.reset_size()
	_pollution_legend.position = Vector2(maxf(16.0, screen.x - _pollution_legend.size.x - 16.0),
		maxf(110, screen.y - _pollution_legend.size.y - 75.0))


func refresh_security() -> void:
	if _security_panel.visible:
		_security_panel.refresh(_security_city)
	if _security_legend.visible:
		var active: Dictionary = _security_city._crime.active
		var fleeing := 0
		for citizen: Building.Inhabitant in active:
			if is_instance_valid(citizen) and citizen.criminal_profile.state == CriminalProfile.State.FLEEING:
				fleeing += 1
		_overlay_status.text = "Delincuentes activos · %d\n%d hacia el objetivo · %d en fuga" % [
			active.size(), active.size() - fleeing, fleeing]


func refresh_pollution() -> void:
	if _pollution_panel.visible:
		_pollution_panel.refresh(_security_city)


func pauses_on_crime_alert() -> bool:
	return _security_panel != null and _security_panel.get_node("%PauseAlerts").button_pressed


func restore_crime_alert_setting(enabled: bool) -> void:
	_security_panel.get_node("%PauseAlerts").set_pressed_no_signal(enabled)


func update_demography(index: float, factors: PackedFloat32Array, recent: int) -> void:
	%BirthIndex.text = ("%.2f" % index).replace(".", ",") + " %"
	for factor_index in factors.size():
		var value: Label = %BirthFactors.get_child(factor_index).get_child(1)
		value.text = ("%+.2f" % factors[factor_index]).replace(".", ",")
	%DemographicBalance.text = "%+d último año" % recent


func update_body_notifications(pending: int, cemeteries: int, inaccessible: int) -> void:
	$Notifications.update_body_warnings(pending, cemeteries, inaccessible)


func update_population(total: int) -> void:
	_population = total
	_update_zoning_densities()
	%PopulationValue.text = Currency.format_whole(total)
	%PopulationTotal.text = Currency.format_whole(total) + " habitantes"
	if _economy != null:
		update_money(_economy.money)


func update_population_age_counts(counts: PackedInt32Array) -> void:
	for age_index in counts.size():
		var value: Label = %PopulationAges.get_child(age_index).get_child(1)
		value.text = Currency.format_whole(counts[age_index])


func update_population_origin_counts(counts: Dictionary[Origin, int]) -> void:
	var row := 0
	for origin: Origin in POPULATION_ORIGINS:
		var value: Label = %PopulationOrigins.get_child(row).get_child(1)
		value.text = Currency.format_whole(counts.get(origin, 0))
		row += 1


func _add_population_stat(container: VBoxContainer, caption: String) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Label.new()
	label.text = caption
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	row.add_child(Label.new())
	container.add_child(row)


func update_average_wealth(average_wealth: float) -> void:
	var amount := ("%.2f" % average_wealth).replace(".", ",")
	_wealth_stat.text = BalanceText.color_balance(_hud, amount + " ç", average_wealth)


func update_wellbeing(percent: int, execution_penalty: int) -> void:
	%Wellbeing.text = "%d %%" % percent
	%WellbeingMeter.value = percent
	var details := "Alimentación 45 % · Vivienda 35 % · Riqueza 20 %"
	if execution_penalty > 0:
		details += "\nReducción por ejecuciones: %d %%" % execution_penalty
	%Wellbeing.tooltip_text = details
	_update_indicator(_wellbeing_ring, percent, "Bienestar\n" + details)


func update_political_indicators(pressure: int, support: int, deadline: int, day: int, coup_active: bool) -> void:
	_update_indicator(_pressure_ring, pressure,
		"Presión social\nBienestar municipal bajo y proporción de habitantes con menos del 40 % de bienestar.")
	var support_details := "Respaldo institucional\nBienestar medio de los hogares de la plantilla policial."
	if support < 0:
		support_details += "\nSin datos de hogares policiales."
	_update_indicator(_support_ring, support, support_details)
	%CrisisStatus.visible = deadline > 0 or coup_active
	var remaining := deadline - day
	if coup_active:
		%CrisisStatus.text = "Intento de golpe\nAgentes en camino"
	elif remaining > 0:
		var days := "Queda 1 día" if remaining == 1 else "Quedan %d días" % remaining
		var goals := "Presión < %d %%\nRespaldo > %d %%" % [
			PoliticalStability.RECOVERY_PRESSURE_THRESHOLD,
			PoliticalStability.RECOVERY_SUPPORT_THRESHOLD,
		]
		%CrisisStatus.text = "Crisis de gobierno\n" + days + "\n" + goals
	elif deadline > 0:
		%CrisisStatus.text = "Plazo agotado\nIntento de golpe\npendiente"


func show_failed_coup(now: int) -> void:
	$Notifications.show_crime_alert("Golpe de Estado frustrado", "Casa de Gobierno", now + 60)


func update_coup_detainees(count: int) -> void:
	var show_actions := count > 0
	if show_actions and not %CoupDetaineeActions.visible and not %IndicatorsToggle.button_pressed:
		%IndicatorsToggle.button_pressed = true
	%CoupDetaineeActions.visible = show_actions
	%CoupDetaineeCount.text = "1 detenido sin plaza" if count == 1 else "%d detenidos sin plaza" % count


func _toggle_city_indicators(expanded: bool) -> void:
	%IndicatorsBody.visible = expanded
	%IndicatorsToggle.text = "− Indicadores" if expanded else "+ Indicadores"
	%IndicatorsToggle.tooltip_text = "Ocultar indicadores" if expanded else "Mostrar indicadores"


func _add_indicator(caption: String, accent: Color) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	%IndicatorsList.add_child(row)
	var ring := Control.new()
	ring.custom_minimum_size = Vector2(52, 52)
	ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ring)
	var value := Label.new()
	value.name = "Value"
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	value.add_theme_font_size_override(&"font_size", 16)
	ring.add_child(value)
	value.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var title := Label.new()
	title.text = caption
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override(&"font_size", 15)
	row.add_child(title)
	_indicator_readings[ring] = -1
	ring.draw.connect(_draw_indicator_ring.bind(ring, accent))
	ring.resized.connect(ring.queue_redraw)
	return ring


func _update_indicator(ring: Control, percent: int, details: String) -> void:
	_indicator_readings[ring] = percent
	var value: Label = ring.get_node("Value")
	value.text = "%d %%" % percent if percent >= 0 else "—"
	ring.tooltip_text = details
	ring.queue_redraw()


func _draw_indicator_ring(ring: Control, accent: Color) -> void:
	var center := ring.size / 2.0
	var radius := minf(center.x, center.y) - 5.0
	var percent: int = _indicator_readings[ring]
	ring.draw_circle(center, radius, Color("#2B3322"), true, -1.0, true)
	ring.draw_arc(center, radius, 0.0, TAU, 96, Color("#1C1F1A"), 5.0, true)
	if percent > 0.0:
		var start := -PI / 2.0
		ring.draw_arc(center, radius, start, start + TAU * percent / 100.0,
			96, accent, 4.0, true)


func update_unemployment(total: int) -> void:
	_unemployment_stat.text = str(total)
	var jobs_label: Label = %JobsBadgeValue
	jobs_label.text = str(total)
	if total < 0:
		jobs_label.add_theme_color_override(&"font_color", Color("#A62C22"))
		jobs_label.add_theme_constant_override(&"outline_size", 3)
	else:
		jobs_label.remove_theme_color_override(&"font_color")
		jobs_label.remove_theme_constant_override(&"outline_size")


func update_housing_vacancies(total: int) -> void:
	%HousingBadge.visible = total > 0
	%HousingBadgeValue.text = str(total)


func update_negative_balances_yesterday(total: int, families: Array[Dictionary]) -> void:
	_negative_family_count = total
	_negative_families = families
	_toggle_negative_families(%NegativeBalancesToggle.button_pressed)


func _toggle_negative_families(expanded: bool) -> void:
	var count_text := Currency.format_whole(_negative_family_count) if _negative_family_count >= 0 else "—"
	%NegativeBalancesToggle.text = "%s Familias con saldo negativo ayer · %s" % ["▾" if expanded else "▸", count_text]
	%NegativeFamiliesDetails.visible = expanded
	_position_hud_popover.call_deferred(1)
	for row in %NegativeFamiliesList.get_children():
		%NegativeFamiliesList.remove_child(row)
		row.queue_free()
	if not expanded:
		return
	%NegativeFamiliesScroll.visible = not _negative_families.is_empty()
	%NegativeFamiliesMessage.visible = _negative_families.is_empty()
	if _negative_families.is_empty():
		%NegativeFamiliesMessage.text = (
			"Ninguna familia cerró el día con saldo negativo." if _negative_family_count == 0
			else "El desglose de ayer no está disponible."
		)
		return
	for entry in _negative_families:
		var button := Button.new()
		button.custom_minimum_size.y = 36
		button.theme_type_variation = &"HUDButton"
		button.tooltip_text = entry.names
		button.disabled = entry.family == null
		if button.disabled:
			button.tooltip_text += "\nEsta familia ya no reside en la ciudad."
		button.pressed.connect(negative_family_selected.emit.bind(entry.family))
		%NegativeFamiliesList.add_child(button)

		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(row)
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 10
		row.offset_right = -10

		var names := Label.new()
		names.text = entry.names
		names.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(names)

		var balance := Label.new()
		balance.text = Currency.format_amount(entry.balance, true)
		balance.add_theme_color_override("font_color", BalanceText.balance_color(button, entry.balance))
		row.add_child(balance)
	%NegativeFamiliesScroll.custom_minimum_size.y = minf(136.0, %NegativeFamiliesList.get_combined_minimum_size().y)


func update_informal_families(families: Dictionary) -> void:
	if _informal_families == families:
		return
	_informal_families = families
	_toggle_informal_families(%InformalFamiliesToggle.button_pressed)


func is_informal_families_open() -> bool:
	return %InformalFamiliesDetails.is_visible_in_tree()


func _toggle_informal_families(expanded: bool) -> void:
	%InformalFamiliesToggle.text = "%s Familias en chabolas · %s" % [
		"▾" if expanded else "▸", Currency.format_whole(_informal_families.size()),
	]
	%InformalFamiliesDetails.visible = expanded
	_position_hud_popover.call_deferred(1)
	if not expanded:
		return
	for row in %InformalFamiliesList.get_children():
		%InformalFamiliesList.remove_child(row)
		row.queue_free()
	%InformalFamiliesMessage.visible = _informal_families.is_empty()
	%InformalFamiliesScroll.visible = not _informal_families.is_empty()
	for family: Building.Inhabitant.Family in _informal_families:
		var entry: Dictionary = _informal_families[family]
		var status := "Puede pagar el alquiler" if entry.can_pay else "Aún no puede pagar el alquiler"
		var button := _housing_family_button(entry.names, informal_family_selected.emit.bind(family))
		button.custom_minimum_size.y = 56
		button.text = ""
		button.tooltip_text += "\n" + status
		%InformalFamiliesList.add_child(button)
		var row := VBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(row)
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		for caption: String in [entry.names, status]:
			var label := Label.new()
			label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			label.text = caption
			row.add_child(label)
	%InformalFamiliesScroll.custom_minimum_size.y = minf(136.0, %InformalFamiliesList.get_combined_minimum_size().y)


func update_social_families(families: Dictionary) -> void:
	if _social_families == families:
		return
	_social_families = families
	_toggle_social_families(%SocialFamiliesToggle.button_pressed)


func _toggle_social_families(expanded: bool) -> void:
	%SocialFamiliesToggle.text = "%s Familias en viviendas sociales · %s" % [
		"▾" if expanded else "▸", Currency.format_whole(_social_families.size()),
	]
	%SocialFamiliesDetails.visible = expanded
	_position_hud_popover.call_deferred(1)
	if not expanded:
		return
	for row in %SocialFamiliesList.get_children():
		%SocialFamiliesList.remove_child(row)
		row.queue_free()
	%SocialFamiliesMessage.visible = _social_families.is_empty()
	%SocialFamiliesScroll.visible = not _social_families.is_empty()
	for family: Building.Inhabitant.Family in _social_families:
		var names: String = _social_families[family].names
		%SocialFamiliesList.add_child(_housing_family_button(names, social_family_selected.emit.bind(family)))
	%SocialFamiliesScroll.custom_minimum_size.y = minf(136.0, %SocialFamiliesList.get_combined_minimum_size().y)


func _housing_family_button(names: String, on_pressed: Callable) -> Button:
	var button := Button.new()
	button.custom_minimum_size.y = 36
	button.theme_type_variation = &"HUDButton"
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.text = names
	button.tooltip_text = names
	button.pressed.connect(on_pressed)
	return button


func show_unavailable_family() -> void:
	%NegativeFamiliesMessage.text = "Esta familia ya no reside en la ciudad."
	%NegativeFamiliesMessage.show()


func _toggle_birth_factors(expanded: bool) -> void:
	%BirthToggle.text = "▾ Índice anual de natalidad" if expanded else "▸ Índice anual de natalidad"
	%BirthDetails.visible = expanded
	_position_hud_popover.call_deferred(1)


func _toggle_population_ages(expanded: bool) -> void:
	%PopulationAgeToggle.text = "▾ Ver por edades" if expanded else "▸ Ver por edades"
	%AgeDetails.visible = expanded
	_position_hud_popover.call_deferred(1)


func _toggle_population_origins(expanded: bool) -> void:
	%PopulationOriginToggle.text = "▾ Ver por origen" if expanded else "▸ Ver por origen"
	%OriginDetails.visible = expanded
	_position_hud_popover.call_deferred(1)


func update_money(amount: int) -> void:
	_municipal_balance = amount
	_update_money_label()
	for id in _build_cards:
		if id == CatalogTool.TRAM:
			continue
		var card: Button = _build_cards[id]
		var cost := _economy.indexed_price(card.get_meta("base_cost"))
		var title: String = card.get_meta("title")
		var detail: String = card.get_meta("detail")
		var already_built: bool = (id == Building.Kind.CENTRAL_BANK and _has_central_bank) \
			or (id == Building.Kind.GOVERNMENT_HOUSE and _has_government_house)
		var min_population := 0
		if id == Building.Kind.RESIDENTIAL:
			min_population = Building.MEDIUM_DENSITY_MIN_POPULATION
		elif id == Building.Kind.HIGH_DENSITY_RESIDENTIAL:
			min_population = Building.HIGH_DENSITY_MIN_POPULATION
		var population_locked: bool = min_population > 0 and _population < min_population
		if population_locked:
			detail = "Bloqueada · %d/%d hab." % [_population, min_population]
		card.text = "%s\n%s · %s" % [title, detail, Currency.format_amount(cost)]
		card.disabled = already_built or population_locked or amount < cost
		var description: String = card.get_meta("description")
		if already_built:
			description = "Ya hay una Casa de Gobierno en la ciudad." if id == Building.Kind.GOVERNMENT_HOUSE \
				else "Ya hay un Banco Central en la ciudad."
		elif population_locked:
			description = "Requiere al menos %d habitantes. Población actual: %d/%d." % [
				min_population, _population, min_population,
			]
		elif card.disabled:
			description = "Saldo insuficiente para construir."
		card.tooltip_text = "%s · %s\n%s" % [title, Currency.format_amount(cost), description]


func _create_build_catalog() -> void:
	for category in BUILD_CATALOG:
		var button := Button.new()
		button.text = category
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 34
		button.add_theme_font_size_override("font_size", 16)
		button.theme_type_variation = &"BuildSelectionButton"
		button.toggle_mode = true
		button.pressed.connect(_select_build_category.bind(_build_categories.size()))
		%BuildCategories.add_child(button)
		_build_categories.append(button)
		for id in BUILD_CATALOG[category]:
			var entry: Array = BUILD_CATALOG[category][id]
			_add_build_card(id, entry[0], entry[1])
	%BuildSearch.text_changed.connect(_filter_build_cards)
	%BuildSearch.text_submitted.connect(_focus_first_build_result)
	_filter_build_cards("")


func _add_build_card(id: int, title: String, thumbnail: Texture2D) -> void:
	var card := Button.new()
	card.theme_type_variation = &"BuildSelectionButton"
	card.alignment = HORIZONTAL_ALIGNMENT_LEFT
	card.custom_minimum_size.y = 58
	card.add_theme_font_size_override("font_size", 17)
	card.clip_text = true
	card.toggle_mode = true
	card.icon = thumbnail
	card.expand_icon = true
	card.add_theme_constant_override("icon_max_width", 52)
	card.add_theme_constant_override("h_separation", 12)
	var detail := "1 casilla"
	var description := "Pulsa R para girar el módulo."
	var base_cost := 0
	var color := Color.WHITE
	match id:
		CatalogTool.TRAM:
			detail = "Trazar una línea"
			description = "Marca el origen y las paradas con clics. Pulsa Finalizar línea o Intro para confirmar. Esc para cancelar."
			color = TramLine.TRACK_COLOR
			card.toggled.connect(_on_tram_toggled)
		CatalogTool.STREET, CatalogTool.PEDESTRIAN_STREET:
			var pedestrian := id == CatalogTool.PEDESTRIAN_STREET
			base_cost = CobblestoneStreet.CONSTRUCTION_COST
			description = "Los tramos vecinos se conectan automáticamente. Los peatones caminan un 20 % más rápido."
			color = CobblestoneStreet.COLOR
			card.icon = StreetLayer.street_thumbnail(pedestrian)
			if pedestrian:
				description = "Toda la calle es acera. Los peatones caminan un 20 % más rápido."
			card.pressed.connect(cobblestone_street_requested.emit.bind(pedestrian))
		CatalogTool.PARK:
			base_cost = Park.CONSTRUCTION_COST
			description = "Coloca un parque con césped, árboles y flores."
			color = Park.COLOR
			card.pressed.connect(park_requested.emit)
		_:
			var kind := id as Building.Kind
			base_cost = Building.construction_cost(kind)
			color = Building.COLORS[kind]
			if Building.is_security_module(kind):
				detail = "Módulo de seguridad"
			if kind == Building.Kind.SOCIAL_HOUSING:
				detail = "2 familias · Alquiler 0 ç"
				description = "Una casilla. Aloja a dos familias procedentes de chabolas. Pulsa R para girar el módulo."
			if kind == Building.Kind.CENTRAL_BANK:
				description = "Desbloquea Economía. Pulsa R para girar el módulo."
			if kind == Building.Kind.GOVERNMENT_HOUSE:
				description = "Desbloquea Leyes. Solo se puede construir una. Pulsa R para girar el módulo."
			card.pressed.connect(build_requested.emit.bind(kind))
	card.text = "%s\n%s" % [title, detail]
	card.tooltip_text = description
	card.set_meta("title", title)
	card.set_meta("base_cost", base_cost)
	card.set_meta("detail", detail)
	card.set_meta("description", description)
	var swatch := TextureRect.new()
	card.add_child(swatch)
	swatch.texture = _make_swatch(color)
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	swatch.offset_left = -27.0
	swatch.offset_right = -11.0
	swatch.offset_top = -8.0
	swatch.offset_bottom = 8.0
	%BuildEntries.add_child(card)
	_build_cards[id] = card


func _select_build_category(index: int) -> void:
	var changed := _build_category != index
	_build_category = index
	%BuildSearch.clear()
	_filter_build_cards("")
	if changed:
		build_tab_changed.emit(index)


func _focus_first_build_result(_query: String) -> void:
	for card: Button in _build_cards.values():
		if card.visible and not card.disabled:
			card.grab_focus()
			return


func _filter_build_cards(query: String) -> void:
	var terms := _normalize_build_query(query).split(" ", false)
	var count := 0
	var index := 0
	for category in BUILD_CATALOG:
		_build_categories[index].set_pressed_no_signal(terms.is_empty() and index == _build_category)
		for id in BUILD_CATALOG[category]:
			var card: Button = _build_cards[id]
			var searchable := _normalize_build_query("%s %s" % [card.get_meta("title"), category])
			var matches := index == _build_category if terms.is_empty() else true
			for term in terms:
				if not searchable.contains(term):
					matches = false
					break
			card.visible = matches
			count += int(matches)
		index += 1
	%BuildNoResults.visible = count == 0
	%EntryScroll.scroll_vertical = 0
	if not $BuildMenuIdleTimer.is_stopped():
		$BuildMenuIdleTimer.start()


func _normalize_build_query(value: String) -> String:
	return value.strip_edges().to_lower().replace("á", "a").replace("é", "e").replace("í", "i").replace("ó", "o").replace("ú", "u").replace("ü", "u")


func update_day(weekday: String, day: int, month: int, year: int) -> void:
	_day_count.text = "%s %02d/%02d del año %d" % [weekday, day, month, year]


func update_clock(minute_of_day: int, simulation_minute: int) -> void:
	if simulation_minute != _simulation_minute:
		_simulation_minute = simulation_minute
		$Notifications.expire_crime_alerts(simulation_minute)
	if minute_of_day == _displayed_minute:
		return
	_displayed_minute = minute_of_day
	@warning_ignore("integer_division")
	var hour := minute_of_day / 60
	_clock.text = "%02d:%02d" % [hour, minute_of_day % 60]


func _toggle_hud_popover(expanded: bool, index: int) -> void:
	if expanded:
		_close_hud_popovers()
		if _laws_panel.visible:
			_laws_panel.request_close(_close_laws_and_open.bind(_toggle_hud_popover.bind(true, index)))
			return
		close_economy()
		_close_society()
		_close_help()
		_hud_buttons[index].grab_focus()
	_set_hud_popover(index, expanded)


func _set_hud_popover(index: int, open: bool) -> void:
	_hud_buttons[index].set_pressed_no_signal(open)
	_hud_chevrons[index].text = "▴" if open else "▾"
	_hud_popovers[index].visible = open
	if open:
		_position_hud_popover(index)


func _close_hud_popovers() -> void:
	for index in _hud_popovers.size():
		_set_hud_popover(index, false)


func _position_hud_popovers() -> void:
	for index in _hud_popovers.size():
		_position_hud_popover(index)


func _position_hud_popover(index: int) -> void:
	if not is_inside_tree():
		return
	var panel := _hud_popovers[index]
	if not panel.visible:
		return
	var trigger := _hud_card_rect(index)
	if panel == $PopulationDetails:
		var scroll: ScrollContainer = %PopulationScroll
		var frame := panel.get_theme_stylebox("panel").get_minimum_size()
		var available := get_viewport().get_visible_rect().end - Vector2(32.0, trigger.end.y + 24.0)
		scroll.custom_minimum_size = Vector2(
			minf(452.0, maxf(0.0, available.x - frame.x)),
			minf(%PopulationContent.get_combined_minimum_size().y, maxf(0.0, available.y - frame.y))
		)
	panel.reset_size()
	var max_x := get_viewport().get_visible_rect().end.x - panel.size.x - 16.0
	var left: float = $PolicyButtons.get_global_rect().end.x + 8.0
	panel.position = Vector2(minf(maxf(trigger.position.x, left), maxf(16.0, max_x)), trigger.end.y + 8.0)


func _hud_card_rect(index: int) -> Rect2:
	var card := _hud_buttons[index].get_parent() as Control
	return card.get_global_transform() * Rect2(Vector2.ZERO, card.size)


func bind_laws(laws: CityLaws, read_governor: Callable) -> void:
	_read_governor = read_governor
	_laws_panel.bind_laws(laws)
	_balances_panel.bind_laws(laws)


func _toggle_help() -> void:
	if not _close_help():
		_open_help()


func _open_help() -> void:
	if _laws_panel.visible:
		%HelpButton.set_pressed_no_signal(false)
		_laws_panel.request_close(_close_laws_and_open.bind(_open_help))
		return
	close_economy()
	_close_society()
	_close_hud_popovers()
	_help_panel.open()
	%HelpButton.set_pressed_no_signal(true)


func _close_help() -> bool:
	if not _help_panel.visible:
		return false
	_help_panel.hide()
	%HelpButton.set_pressed_no_signal(false)
	%HelpButton.grab_focus()
	return true


func _toggle_laws() -> void:
	if not _has_government_house:
		return
	if not close_laws():
		open_laws()


func open_laws() -> void:
	if not _has_government_house:
		return
	close_economy()
	_close_society()
	_close_help()
	_close_hud_popovers()
	var governor: Building.Inhabitant = _read_governor.call()
	_laws_panel.open(governor.full_name if is_instance_valid(governor) else "")
	%LawsButton.set_pressed_no_signal(true)


func _open_governor() -> void:
	var governor: Building.Inhabitant = _read_governor.call()
	if is_instance_valid(governor) and not governor.is_queued_for_deletion():
		_laws_panel.request_close(_close_laws_and_open.bind(_inspect_governor))


func _inspect_governor() -> void:
	var governor: Building.Inhabitant = _read_governor.call()
	if is_instance_valid(governor) and not governor.is_queued_for_deletion():
		open_citizen_panel(governor)


func close_laws() -> bool:
	if not _laws_panel.visible:
		return false
	%LawsButton.set_pressed_no_signal(true)
	_laws_panel.request_close(_close_laws_and_open)
	return true


func _close_laws_and_open(next: Callable = Callable()) -> void:
	_laws_panel.hide()
	%LawsButton.set_pressed_no_signal(false)
	%LawsButton.grab_focus()
	if next.is_valid():
		next.call()


func bind_economy(economy: CityEconomy) -> void:
	_economy = economy
	_tram_panel.economy = economy
	_tram_panel.build_controls = $BuildControls
	_building_panel.configure(economy, $BuildControls)
	_economy_panel.bind_economy(economy)
	economy.monetary_state_changed.connect(refresh_economy)


func refresh_economy() -> void:
	update_money(_economy.money)
	_economy_panel.refresh()
	_tram_panel.refresh()


func bind_society(read_stats: Callable) -> void:
	_read_society = read_stats


func refresh_society() -> void:
	if _society_panel.visible:
		_society_panel.refresh(_read_society.call())


func _toggle_society() -> void:
	if not _close_society():
		_open_society()


func _open_society() -> void:
	if _laws_panel.visible:
		_society_button.set_pressed_no_signal(false)
		_laws_panel.request_close(_close_laws_and_open.bind(_open_society))
		return
	close_economy()
	_close_help()
	_close_hud_popovers()
	_society_panel.open(_read_society.call())
	_society_button.set_pressed_no_signal(true)


func _close_society() -> bool:
	if not _society_panel.visible:
		return false
	_society_panel.hide()
	_society_button.set_pressed_no_signal(false)
	_society_button.grab_focus()
	return true


func _toggle_economy() -> void:
	if not close_economy():
		open_economy()


func open_economy() -> void:
	if not _has_central_bank:
		return
	if _laws_panel.visible:
		%EconomyButton.set_pressed_no_signal(false)
		_laws_panel.request_close(_close_laws_and_open.bind(open_economy))
		return
	_close_society()
	_close_hud_popovers()
	_close_help()
	_economy_panel.open()
	%EconomyButton.set_pressed_no_signal(true)


func show_building_intro(kind: Building.Kind) -> void:
	if _building_intro_modal == null:
		return
	match kind:
		Building.Kind.GOVERNMENT_HOUSE:
			_building_intro_modal.open(
				"Casa de Gobierno",
				"Has establecido la sede del gobierno municipal. Desde aquí diriges la ciudad.",
				[
					"Desbloquea el botón Gobierno para promulgar leyes por ámbitos (trabajo, vivienda, inmigración, fiscalidad, protección social, seguridad y medio ambiente).",
					"Alberga al gobernador y permite gestionar su personal y reservas de comida.",
				],
				"Abrir Gobierno",
				"open_laws"
			)
			building_intro_visibility_changed.emit(true)
		Building.Kind.CENTRAL_BANK:
			_building_intro_modal.open(
				"Banco Central",
				"Has fundado la autoridad económica de la ciudad.",
				[
					"Desbloquea el botón Economía para consultar el presupuesto municipal y el balance diario.",
					"Permite gestionar impuestos, inflación, PIB y reservas en euros y oro.",
				],
				"Abrir Economía",
				"open_economy"
			)
			building_intro_visibility_changed.emit(true)


func is_building_intro_open() -> bool:
	return _building_intro_modal != null and _building_intro_modal.visible


func _on_building_intro_action(action_id: String) -> void:
	match action_id:
		"open_laws":
			if _has_government_house and not _laws_panel.visible:
				_toggle_laws()
		"open_economy":
			open_economy()


func set_central_bank_built(built: bool) -> void:
	_has_central_bank = built
	if not built:
		close_economy()
	%EconomyButton.disabled = not built
	%EconomyButton.tooltip_text = "Economía" if built else "Construye un Banco Central en Gobierno para abrir Economía."
	update_money(_economy.money)


func set_government_house_built(built: bool) -> void:
	_has_government_house = built
	if not built:
		close_laws()
	%LawsButton.disabled = not built
	%LawsButton.tooltip_text = "Gobierno" if built else "Construye la Casa de Gobierno en Gobierno para abrir Gobierno."
	update_money(_economy.money)


func close_economy() -> bool:
	if not _economy_panel.visible:
		return false
	_economy_panel.hide()
	%EconomyButton.set_pressed_no_signal(false)
	%EconomyButton.grab_focus()
	return true


func update_daily_balances(transport: int, rent: int, transport_yesterday: int, rent_yesterday: int,
		laws_today: Dictionary, laws_yesterday: Dictionary) -> void:
	_balances_panel.update_daily_balances(transport, rent, transport_yesterday, rent_yesterday, laws_today, laws_yesterday)
	_daily_balance = BalancesPanel.net_cash_total(transport, rent, laws_today)
	_update_money_label()


func _update_money_label() -> void:
	var label: RichTextLabel = %MoneyValue
	var caption := "%s [font_size=22](%s)[/font_size]" % [
		BalanceText.format_balance(label, _municipal_balance, true),
		BalanceText.format_balance(label, _daily_balance, true, true),
	]
	caption = caption.replace(" ç", "ç")
	if label.text == caption:
		return
	label.text = caption
	var content: HBoxContainer = %MoneyCount.get_node("Content")
	var padding := content.offset_left - content.offset_right
	var chevron_width: float = %MoneyChevron.get_combined_minimum_size().x
	var separation := content.get_theme_constant(&"separation")
	%MoneyCount.custom_minimum_size.x = maxf(192, label.get_content_width() + padding + chevron_width + separation)


func open_tram_panel(line: TramLine) -> void:
	close_exterior_panel()
	close_building_panel()
	_tram_panel.open(line)


func selected_tram() -> TramLine:
	return _tram_panel.selected_tram()


func close_tram_panel(line: TramLine = null) -> bool:
	return _tram_panel.close(line)


func open_building_panel(family: Building.Inhabitant.Family = null) -> void:
	close_exterior_panel()
	close_tram_panel()
	if family != null:
		_close_hud_popovers()
	_building_panel.open(family)


func close_building_panel() -> bool:
	return _building_panel.close()


func open_citizen_panel(citizen: Building.Inhabitant) -> void:
	close_exterior_panel()
	close_building_panel()
	close_tram_panel()
	_citizen_panel.open(citizen)


func close_citizen_panel() -> bool:
	return _citizen_panel.close()


func refresh_citizen_panel() -> void:
	_citizen_panel.refresh()


func configure_citizen_panel(read_household: Callable, read_businesses: Callable, read_properties: Callable,
		execution_status: Callable, request_execution: Callable) -> void:
	_citizen_panel.configure(read_household, read_businesses, read_properties, $BuildControls, execution_status, request_execution)


func refresh_building_residents() -> void:
	_building_panel.refresh_residents()


func update_building_residents(residents: Array[Building.Inhabitant]) -> void:
	_building_panel.update_residents(residents)


func update_building_condition(days: int, health: int) -> void:
	_building_panel.update_condition(days, health)


func update_building_details(building: Building, rent_rate: int, wage: int, housing_upgrade_cost: int,
		texture: Texture2D, reservations: int) -> void:
	_building_panel.update_details(building, rent_rate, wage, housing_upgrade_cost, texture, reservations)


func open_exterior_panel() -> void:
	close_building_panel()
	close_tram_panel()
	close_citizen_panel()
	_exterior_panel.show()
	%CloseExterior.grab_focus()
	%ExteriorScroll.scroll_vertical = 0
	_fit_exterior_panel.call_deferred()


func is_exterior_panel_open() -> bool:
	return _exterior_panel.visible


func close_exterior_panel() -> bool:
	var was_open := is_exterior_panel_open()
	_exterior_panel.hide()
	return was_open


func _toggle_exterior_policies(expanded: bool) -> void:
	%ExteriorPolicies.visible = expanded
	%ExteriorPolicyToggle.text = "▾ Políticas de entrada" if expanded else "▸ Políticas de entrada"
	_fit_exterior_panel.call_deferred()


func _fit_exterior_panel() -> void:
	if not _exterior_panel.visible:
		return
	var scroll: ScrollContainer = %ExteriorScroll
	var available := get_viewport().get_visible_rect().end.y - _exterior_panel.offset_top - 16.0
	available -= _exterior_panel.get_theme_stylebox("panel").get_minimum_size().y
	available -= $ExteriorPanel/Content/Header.size.y + $ExteriorPanel/Content.get_theme_constant("separation")
	var height := minf(%ExteriorBody.get_combined_minimum_size().y, maxf(0.0, available))
	if scroll.custom_minimum_size.y != height:
		scroll.custom_minimum_size.y = height
		_exterior_panel.reset_size.call_deferred()


func update_exterior_details(profile: Dictionary, laws: CityLaws, admitted: int, families: int) -> void:
	%ExteriorName.text = profile.name
	%ExteriorRegime.text = profile.regime
	%ExteriorStability.text = "Estabilidad · %d %%" % profile.stability
	%ExteriorStabilityMeter.value = profile.stability
	var change := int(profile.get("stability_change", 0))
	%ExteriorStabilityChange.visible = change != 0
	if change != 0:
		var points := "%+d puntos" % change if absi(change) != 1 else "%+d punto" % change
		%ExteriorStabilityChange.text = "%s · %s" % [
			points, ExternalConnection.STABILITY_REASONS[profile.stability_reason],
		]
	var suspension: Variant = laws.active_value(CityLaws.SUSPEND_ARRIVALS)
	var restriction: Variant = laws.active_value(CityLaws.ARRIVAL_SEX_RESTRICTION)
	var quota: Variant = laws.active_value(CityLaws.DAILY_ARRIVAL_QUOTA)
	var bonus: Variant = laws.active_value(CityLaws.WELCOME_BONUS)
	var confiscation: Variant = laws.active_value(CityLaws.ARRIVAL_CONFISCATION)
	var access := "Entradas permitidas"
	var status := &"open"
	if suspension != null:
		access = "Entradas suspendidas"
		status = &"closed"
	elif quota != null and admitted >= int(quota):
		access = "Cupo agotado"
		status = &"restricted"
	elif restriction != null:
		access = "Solo hombres" if restriction == CityLaws.SEX_MAN else "Solo mujeres"
		status = &"restricted"
	%ExteriorAccess.text = access
	%ExteriorAccess.add_theme_color_override("font_color", _exterior_panel.get_theme_color(status, &"DetailPanel"))
	%ExteriorQuota.text = "%d personas admitidas" % admitted if quota == null else "%d / %d personas" % [admitted, int(quota)]
	%ExteriorQuotaMeter.visible = quota != null
	if quota != null:
		%ExteriorQuotaMeter.set_counts(admitted, int(quota))
	var free := maxi(0, int(quota) - admitted) if quota != null else 0
	%ExteriorFree.text = "Sin límite" if quota == null else ("%d plaza libre" if free == 1 else "%d plazas libres") % free
	%ExteriorTransit.text = "Familias en camino · %d" % families
	var bonus_text := "Derogado" if bonus == null else "%s por familia" % Currency.format_amount(int(bonus))
	var confiscation_text := "Derogada" if confiscation == null else "En vigor"
	var policies := PackedStringArray()
	if suspension != null:
		policies.append("Suspensión de entradas · En vigor")
	if restriction != null:
		policies.append("Restricción de entradas · " + ("Solo hombres" if restriction == CityLaws.SEX_MAN else "Solo mujeres"))
	policies.append("Bono de acogida · " + bonus_text)
	policies.append("Expropiación en frontera · " + confiscation_text)
	%ExteriorPolicies.text = "\n".join(policies)
	_fit_exterior_panel.call_deferred()


func covers_pointer(viewport_position: Vector2) -> bool:
	var badge: Control = %PopulationBadge
	var badge_position := badge.get_global_transform().affine_inverse() * viewport_position
	if badge.is_visible_in_tree() and Rect2(Vector2.ZERO, badge.size).has_point(badge_position):
		return true
	for index in _hud_buttons.size():
		if _hud_card_rect(index).has_point(viewport_position):
			return true
		var panel := _hud_popovers[index]
		if panel.visible and panel.get_global_rect().has_point(viewport_position):
			return true
	return (
		%SessionOverlay.visible
		or development_panel_covers_pointer(viewport_position)
		or $Notifications.covers_pointer(viewport_position)
		or _game_speed.get_popup().visible
		or $Utilities.get_global_rect().has_point(viewport_position)
		or $PolicyButtons.get_global_rect().has_point(viewport_position)
		or $CityIndicators/Header.get_global_rect().has_point(viewport_position)
		or (%IndicatorsBody.visible and %IndicatorsBody.get_global_rect().has_point(viewport_position))
		or (_views_menu != null and _views_menu.visible)
		or (_pollution_panel != null and _pollution_panel.visible and _pollution_panel.get_global_rect().has_point(viewport_position))
		or (_pollution_legend != null and _pollution_legend.visible and _pollution_legend.get_global_rect().has_point(viewport_position))
		or (_building_intro_modal != null and _building_intro_modal.covers_pointer(viewport_position))
		or (_economy_panel.visible and _economy_panel.get_global_rect().has_point(viewport_position))
		or (_society_panel.visible and _society_panel.get_global_rect().has_point(viewport_position))
		or (_laws_panel.visible and _laws_panel.get_global_rect().has_point(viewport_position))
		or (_help_panel.visible and _help_panel.get_global_rect().has_point(viewport_position))
		or (_tram_panel.visible and _tram_panel.get_global_rect().has_point(viewport_position))
		or (_exterior_panel.visible and _exterior_panel.get_global_rect().has_point(viewport_position))
		or (_building_panel.visible and _building_panel.get_global_rect().has_point(viewport_position))
		or (_citizen_panel.visible and _citizen_panel.get_global_rect().has_point(viewport_position))
		or (_security_panel != null and _security_panel.visible and _security_panel.get_global_rect().has_point(viewport_position))
		or (_security_legend != null and _security_legend.visible and _security_legend.get_global_rect().has_point(viewport_position))
		or $RightHUD/DayPanel.get_global_rect().has_point(viewport_position)
		or $BuildControls.get_global_rect().has_point(viewport_position)
	)


func development_panel_covers_pointer(viewport_position: Vector2) -> bool:
	return $DevelopmentMode.visible and $DevelopmentMode.get_global_rect().has_point(viewport_position)


func update_development_routes(routes: Routes) -> void:
	if not $DevelopmentMode.visible:
		return
	var counts := routes.resident_route_counts()
	var total := 0
	for residents in counts:
		total += residents
	total = maxi(1, total)
	var rows: Array[Node] = $DevelopmentMode/Content/RouteStates.get_children()
	for index in rows.size():
		var row := rows[index]
		var count: Label = row.get_node("Count")
		var meter: ProgressBar = row.get_node("Meter")
		count.text = str(counts[index])
		meter.max_value = total
		meter.value = counts[index]
	var population := 0
	var stuck := 0
	var retrying := 0
	for person: Building.Inhabitant in get_tree().get_nodes_in_group(Building.Inhabitant.MAP_GROUP):
		population += 1
		if person._visit != null:
			continue
		if person.is_retrying_route():
			retrying += 1
		if person._movement == Building.Inhabitant.Movement.TRAVELING \
				and not person._sleeping and not person._is_inside_home() \
				and is_instance_valid(person.routes) \
				and not person.routes.is_walkable(person.global_position):
			stuck += 1
	var inhabitants := maxi(1, population)
	_update_development_row("Stuck", stuck, inhabitants)
	_update_development_row("Retrying", retrying, inhabitants)
	_update_development_row("Recoveries", Building.Inhabitant.unwalkable_recoveries, inhabitants)


func _update_development_row(row_name: String, count: int, total: int) -> void:
	var row := $DevelopmentMode/Content/InhabitantStates.get_node(row_name)
	var label: Label = row.get_node("Count")
	var meter: ProgressBar = row.get_node("Meter")
	label.text = str(count)
	meter.max_value = total
	meter.value = count


func _input(event: InputEvent) -> void:
	if not $BuildControls/Stack/Content.visible or $BuildMenuIdleTimer.is_stopped():
		return
	if event is InputEventMouseButton and $BuildControls.get_global_rect().has_point(event.position):
		$BuildMenuIdleTimer.start()
	elif event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_focus_next") or event.is_action_pressed("ui_focus_prev"):
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null and $BuildControls/Stack/Content.is_ancestor_of(focused):
			$BuildMenuIdleTimer.start()


func set_construction_mode_active(active: bool) -> void:
	_construction_mode_active = active
	if active:
		$BuildMenuIdleTimer.stop()
	elif $BuildControls/Stack/Content.visible:
		$BuildMenuIdleTimer.start()


func _open_build_menu() -> void:
	_close_zoning_menu()
	var had_focus: bool = $BuildControls/Stack/Actions/ConstructionButton.has_focus()
	_set_build_menu_expanded(true)
	if not _construction_mode_active:
		$BuildMenuIdleTimer.start()
	if had_focus:
		_build_categories[_build_category].grab_focus()


func _create_zoning_menu() -> void:
	for kind: Building.Kind in ZONING_LABELS:
		var category := "Vivienda" if kind == Building.Kind.LOW_DENSITY_RESIDENTIAL else "Producción y comercio"
		var card := Button.new()
		card.theme_type_variation = &"BuildSelectionButton"
		card.toggle_mode = true
		card.text = ZONING_LABELS[kind]
		card.icon = BUILD_CATALOG[category][kind][1]
		card.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		card.expand_icon = true
		card.add_theme_constant_override("icon_max_width", 150)
		card.add_theme_font_size_override("font_size", 20)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size.y = 156
		card.pressed.connect(_select_zoning.bind(kind))
		var swatch := ColorRect.new()
		swatch.color = Building.ZONING_COLORS[kind]
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		swatch.offset_left = 5
		swatch.offset_right = -5
		swatch.offset_top = 5
		swatch.offset_bottom = 13
		card.add_child(swatch)
		%ZoningCards.add_child(card)
		var selected_style := card.get_theme_stylebox("pressed").duplicate() as StyleBoxFlat
		selected_style.bg_color = Color("#1C1F1A").lerp(swatch.color, 0.45)
		card.add_theme_stylebox_override("pressed", selected_style)
		card.add_theme_stylebox_override("hover_pressed", selected_style)
		_zoning_cards[kind] = card
	for kind: Building.Kind in ZONING_DENSITY_LABELS:
		var button := Button.new()
		button.theme_type_variation = &"BuildSelectionButton"
		button.toggle_mode = true
		button.text = ZONING_DENSITY_LABELS[kind]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_select_zoning.bind(kind))
		var swatch := ColorRect.new()
		swatch.color = Building.ZONING_COLORS[kind]
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(swatch)
		swatch.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		swatch.offset_left = 4
		swatch.offset_right = -4
		swatch.offset_top = -6
		swatch.offset_bottom = -3
		%ZoningDensities.add_child(button)
		_zoning_density_buttons[kind] = button
	_update_zoning_densities()
	%ZoningTool.toggled.connect(_toggle_zoning_menu)
	%CloseZoning.pressed.connect(_close_zoning_menu)
	%RemoveZoning.pressed.connect(func() -> void:
		_update_zoning_selection(-1, true)
		zoning_removal_requested.emit())


func unlock_zoning() -> void:
	%ZoningTool.disabled = false
	%ZoningTool.tooltip_text = "Elige un uso y marca solares en el mapa. Esc para salir."


func _select_zoning(kind: Building.Kind) -> void:
	_update_zoning_selection(kind, false)
	zoning_requested.emit(kind)


func _update_zoning_densities() -> void:
	for kind: Building.Kind in _zoning_density_buttons:
		var button := _zoning_density_buttons[kind]
		var minimum := int(Building.HOUSING_MIN_POPULATION.get(kind, 0))
		button.disabled = _population < minimum
		button.tooltip_text = "Disponible a partir de %d habitantes." % minimum if button.disabled else ""


func _update_zoning_selection(selected: int, removing: bool) -> void:
	var residential := ZONING_DENSITY_LABELS.has(selected)
	var selected_card := Building.Kind.LOW_DENSITY_RESIDENTIAL if residential else selected
	for kind: Building.Kind in _zoning_cards:
		var card := _zoning_cards[kind]
		card.set_pressed_no_signal(kind == selected_card)
		card.text = ("✓ " if kind == selected_card else "") + ZONING_LABELS[kind]
	%ZoningDensities.visible = residential
	for kind: Building.Kind in _zoning_density_buttons:
		_zoning_density_buttons[kind].set_pressed_no_signal(kind == selected)
	%RemoveZoning.set_pressed_no_signal(removing)
	_resize_build_menu()


func _toggle_zoning_menu(open: bool) -> void:
	if not open:
		_close_zoning_menu()
		return
	_collapse_build_menu()
	%ZoningMenu.show()
	_resize_build_menu()


func _close_zoning_menu() -> void:
	if %ZoningMenu.visible:
		set_zoning_inactive()
		zoning_closed.emit()


func set_zoning_inactive() -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and %ZoningMenu.is_ancestor_of(focused):
		%ZoningTool.grab_focus()
	%ZoningMenu.hide()
	%ZoningTool.set_pressed_no_signal(false)
	_update_zoning_selection(-1, false)
	_resize_build_menu()


func update_property_details(building: Building, price: int, rent_rate: int) -> void:
	_building_panel.update_property(building, price, rent_rate)


func _collapse_build_menu() -> void:
	$BuildMenuIdleTimer.stop()
	var focused := get_viewport().gui_get_focus_owner()
	var had_focus: bool = focused != null and $BuildControls/Stack/Content.is_ancestor_of(focused)
	_set_build_menu_expanded(false)
	if had_focus:
		$BuildControls/Stack/Actions/ConstructionButton.grab_focus()


func _set_build_menu_expanded(expanded: bool) -> void:
	$BuildControls/Stack/Content.visible = expanded
	$BuildControls/Stack/Actions/ConstructionButton.visible = not expanded
	_resize_build_menu()


func _resize_build_menu() -> void:
	var panel: PanelContainer = $BuildControls
	panel.custom_minimum_size.x = minf(760.0, get_viewport().get_visible_rect().size.x - 32.0) if $BuildControls/Stack/Content.visible else 0.0
	if %ZoningMenu.visible:
		panel.custom_minimum_size.x = minf(740.0, get_viewport().get_visible_rect().size.x - 32.0)
	panel.reset_size()


func show_zoned_lot_preview(pointer: Vector2, kind: Building.Kind, price: int) -> void:
	var zone: String = ZONING_LABELS.get(kind, "Residencial")
	if ZONING_DENSITY_LABELS.has(kind):
		zone += " · " + ZONING_DENSITY_LABELS[kind]
	set_build_cost_preview(pointer, price, zone + "\nPrecio de venta")


func set_build_cost_preview(pointer: Vector2, cost: int, caption := "Coste total") -> void:
	var panel: PanelContainer = $BuildCostPreview
	panel.visible = cost >= 0
	if not panel.visible:
		return
	var label: Label = $BuildCostPreview/Total
	var message := "%s · %s" % [caption, Currency.format_amount(cost)]
	if label.text != message:
		label.text = message
		panel.reset_size()
	var viewport_size := get_viewport().get_visible_rect().size
	var offset := Vector2(18, 18)
	if pointer.x + offset.x + panel.size.x > viewport_size.x:
		offset.x = -panel.size.x - offset.x
	if pointer.y + offset.y + panel.size.y > viewport_size.y:
		offset.y = -panel.size.y - offset.y
	panel.position = (pointer + offset).clamp(Vector2.ZERO, (viewport_size - panel.size).max(Vector2.ZERO))


func set_build_capacity_hint(placing: bool, kind: Building.Kind, placing_street := false, placing_park := false, pedestrian := false) -> void:
	var hint: Label = %BuildCapacityHint
	var message := ""
	if placing_street:
		message = "Arrastra desde una calle existente para ampliarla. Los tramos se conectan automáticamente."
	elif placing:
		match kind:
			Building.Kind.RESIDENTIAL:
				message = "Cada módulo de vivienda de densidad media admite %d familias." % Residential.CAPACITY
			Building.Kind.LOW_DENSITY_RESIDENTIAL:
				message = "Cada vivienda de baja densidad admite una familia."
			Building.Kind.HIGH_DENSITY_RESIDENTIAL:
				message = "Cada módulo de vivienda de alta densidad admite %d familias y no se une a los vecinos." % Residential.HIGH_DENSITY_CAPACITY
			Building.Kind.SOCIAL_HOUSING:
				message = "Aloja a %d familias procedentes de chabolas. Alquiler: 0 ç." % Residential.SOCIAL_HOUSING_CAPACITY
			Building.Kind.INDUSTRIAL:
				message = "Cada módulo de industria ofrece %d puestos de trabajo." % Industry.JOB_CAPACITY
			Building.Kind.COMMERCIAL:
				message = "Cada módulo de comercio admite %d clientes y ofrece %d puestos de trabajo." % [
					Commerce.CUSTOMER_CAPACITY, Commerce.JOB_CAPACITY,
				]
			Building.Kind.CEMETERY:
				message = "Cada módulo admite %d cuerpos y ofrece %d puestos por turno." % [
					Cemetery.BODIES_PER_MODULE, Cemetery.WORKERS_PER_SHIFT,
				]
	for id in _build_cards:
		if id == CatalogTool.TRAM:
			continue
		var card: Button = _build_cards[id]
		card.set_pressed_no_signal(
			(placing_street and id == (CatalogTool.PEDESTRIAN_STREET if pedestrian else CatalogTool.STREET))
			or (placing and not placing_street and id == kind)
			or (placing_park and id == CatalogTool.PARK)
		)
	if hint.text == message:
		return
	hint.text = message
	hint.tooltip_text = message
	hint.visible = not message.is_empty()
	$BuildControls.reset_size.call_deferred()


func set_tram_active(active: bool) -> void:
	_build_cards[CatalogTool.TRAM].set_pressed_no_signal(active)
	set_tram_prompt("Elige el origen" if active else "Tranvía")


func set_tram_prompt(prompt: String) -> void:
	_build_cards[CatalogTool.TRAM].text = "Tranvía\n%s" % ("Trazar una línea" if prompt == "Tranvía" else prompt)


func _on_tram_toggled(enabled: bool) -> void:
	tram_toggled.emit(enabled)


func set_bulldozer_active(active: bool) -> void:
	%BulldozerTool.set_pressed_no_signal(active)


func _on_bulldozer_toggled(enabled: bool) -> void:
	if enabled:
		_close_zoning_menu()
	bulldozer_toggled.emit(enabled)

func show_save_result(error: Error) -> void:
	if error == OK:
		show_session_message("Partida guardada.")
	else:
		show_session_message("No se pudo guardar la partida.")


func show_session_message(message: String) -> void:
	%SessionMessage.text = message
	%SessionMessage.show()


func _open_session_menu() -> void:
	%SessionOverlay.show()
	_show_leave_confirmation(false)
	session_menu_changed.emit(true)


func show_governor_defeat() -> void:
	_governor_defeat = true
	_show_leave_confirmation(true)
	%SessionTitle.text = "Partida terminada"
	%SaveAndLeave.hide()
	%CancelLeave.hide()
	%DiscardCity.text = "Volver al menú principal"
	%DiscardCity.focus_next = %DiscardCity.get_path_to(%DiscardCity)
	%DiscardCity.focus_previous = %DiscardCity.focus_next
	%SessionOverlay.show()
	show_session_message("El gobernador ha muerto.")
	%DiscardCity.grab_focus()
	session_menu_changed.emit(true)


func _close_session_menu() -> void:
	%SessionOverlay.hide()
	%SessionButton.grab_focus()
	session_menu_changed.emit(false)


func _show_leave_confirmation(confirming: bool) -> void:
	var actions: Array[Button] = [%SaveCity, %LeaveCity, %ResumeCity]
	var choices: Array[Button] = [%SaveAndLeave, %DiscardCity, %CancelLeave]
	%SessionTitle.text = "¿Volver al menú principal?" if confirming else SaveGames.active_name
	if %SessionTitle.text.is_empty():
		%SessionTitle.text = "Partida"
	%SessionMessage.hide()
	for button in actions:
		button.visible = not confirming
	for button in choices:
		button.visible = confirming
	var visible_buttons := choices if confirming else actions
	for index in visible_buttons.size():
		var button := visible_buttons[index]
		var next := button.get_path_to(visible_buttons[(index + 1) % visible_buttons.size()])
		var previous := button.get_path_to(visible_buttons[posmod(index - 1, visible_buttons.size())])
		button.focus_next = next
		button.focus_previous = previous
		button.focus_neighbor_bottom = next
		button.focus_neighbor_top = previous
		button.focus_neighbor_left = previous
		button.focus_neighbor_right = next
	visible_buttons[0].grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if _governor_defeat:
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.keycode == KEY_F12 and event.pressed and not event.echo:
		if not %SessionOverlay.visible:
			$DevelopmentMode.visible = not $DevelopmentMode.visible
			if $DevelopmentMode.visible:
				$DevelopmentMode/Content/Close.grab_focus()
			get_viewport().set_input_as_handled()
		return
	if not event.is_action_pressed("ui_cancel"):
		return
	if %ZoningMenu.visible and not %SessionOverlay.visible:
		_close_zoning_menu()
		get_viewport().set_input_as_handled()
		return
	if not %SessionOverlay.visible:
		if _building_intro_modal != null and _building_intro_modal.dismiss():
			get_viewport().set_input_as_handled()
			return
		if _close_society() or _close_help():
			get_viewport().set_input_as_handled()
			return
		if close_exterior_panel():
			get_viewport().set_input_as_handled()
			return
		if _current_view != ViewMode.NONE:
			_on_view_selected(ViewMode.NONE)
			get_viewport().set_input_as_handled()
			return
		for index in _hud_popovers.size():
			if _hud_popovers[index].visible:
				_set_hud_popover(index, false)
				_hud_buttons[index].grab_focus()
				get_viewport().set_input_as_handled()
				return
		_open_session_menu()
	elif %CancelLeave.visible:
		_show_leave_confirmation(false)
	else:
		_close_session_menu()
	get_viewport().set_input_as_handled()
