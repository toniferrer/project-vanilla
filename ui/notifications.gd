extends VBoxContainer

var _housing_shortage := false
var _missing_jobs := 0
var _stock_warnings := PackedStringArray()
var _crime_warnings := PackedStringArray()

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


func show_crime_alert(title: String, location: String) -> void:
	_crime_warnings.insert(0, "%s · %s" % [title, location])
	if _crime_warnings.size() > 5:
		_crime_warnings.resize(5)
	_button.add_theme_color_override("font_color", Color("#ff9a9a"))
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
	for index in messages.size():
		messages[index] = messages[index].replace("[", "[lb]")
	for alert in _crime_warnings:
		messages.append("[color=#ff9a9a]%s[/color]" % alert.replace("[", "[lb]"))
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
