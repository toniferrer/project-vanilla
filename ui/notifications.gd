extends VBoxContainer

var _housing_shortage := false
var _missing_jobs := 0
var _stock_warnings := PackedStringArray()
var _crime_warnings: Array[Dictionary] = []
var _body_warnings := PackedStringArray()

@onready var _button: Button = $ToggleSurface/Toggle
@onready var _warning: PanelContainer = $WarningSurface
@onready var _scroll: ScrollContainer = $WarningSurface/Scroll
@onready var _messages: RichTextLabel = $WarningSurface/Scroll/Messages


func _ready() -> void:
	_button.toggled.connect(_update_visibility)


func update_city_warnings(housing_shortage: bool, stock_warnings: PackedStringArray) -> void:
	if _housing_shortage == housing_shortage and _stock_warnings == stock_warnings:
		return
	_housing_shortage = housing_shortage
	_stock_warnings = stock_warnings
	_refresh_messages()


func update_job_shortage(missing_jobs: int) -> void:
	if _missing_jobs == missing_jobs:
		return
	_missing_jobs = missing_jobs
	_refresh_messages()


func update_body_warnings(pending: int, cemeteries: int, inaccessible: int) -> void:
	var warnings := PackedStringArray()
	if pending > 0:
		warnings.append("Cuerpos pendientes de recogida  %d" % pending)
		if cemeteries == 0:
			warnings.append("No hay ningún cementerio para recoger los cuerpos.")
		elif inaccessible > 0:
			warnings.append("Cuerpos inaccesibles  %d" % inaccessible)
	if warnings != _body_warnings:
		_body_warnings = warnings
		_refresh_messages()


func show_crime_alert(title: String, location: String, expires_at: int) -> void:
	_crime_warnings.push_front({"message": "%s · %s" % [title, location], "expires_at": expires_at})
	if _crime_warnings.size() > 5:
		_crime_warnings.pop_back()
	_refresh_messages()


func expire_crime_alerts(simulation_minute: int) -> void:
	var previous_count := _crime_warnings.size()
	for index in range(previous_count - 1, -1, -1):
		var expires_at: int = _crime_warnings[index].expires_at
		if expires_at >= 0 and simulation_minute >= expires_at:
			_crime_warnings.remove_at(index)
	if _crime_warnings.size() != previous_count:
		_refresh_messages()


func _refresh_messages() -> void:
	var messages := PackedStringArray()
	if _housing_shortage:
		messages.append("En estos momentos no hay vivienda disponible para nuevos ciudadanos")
	if _missing_jobs == 1:
		messages.append("Falta 1 puesto de trabajo en la ciudad.")
	elif _missing_jobs > 1:
		messages.append("Faltan %d puestos de trabajo en la ciudad." % _missing_jobs)
	messages.append_array(_stock_warnings)
	messages.append_array(_body_warnings)
	for index in messages.size():
		messages[index] = messages[index].replace("[", "[lb]")
	for alert in _crime_warnings:
		messages.append("[color=#ff9a9a]%s[/color]" % alert.message.replace("[", "[lb]"))
	if _crime_warnings.is_empty():
		_button.remove_theme_color_override("font_color")
	else:
		_button.add_theme_color_override("font_color", Color("#ff9a9a"))
	_messages.text = "[center]%s[/center]" % "\n".join(messages)
	var use_scroll := messages.size() > 4
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if use_scroll else ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size.y = 150.0 if use_scroll else 0.0
	_button.text = "Notificaciones (%d)" % messages.size()
	visible = not messages.is_empty()
	_update_visibility(_button.button_pressed)


func _update_visibility(expanded: bool) -> void:
	_warning.visible = visible and expanded


func covers_pointer(viewport_position: Vector2) -> bool:
	return visible and (
		$ToggleSurface.get_global_rect().has_point(viewport_position)
		or (_warning.visible and _warning.get_global_rect().has_point(viewport_position))
	)
