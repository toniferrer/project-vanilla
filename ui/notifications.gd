extends VBoxContainer

signal stock_warning_activated(shop: Node)

const STACK_STEP := 10.0
const MAX_STACK_RISE := 30.0
const LIST_GAP := 6.0
const MAX_LIST_HEIGHT := 320.0
const TRANSITION_DURATION := 0.24

var _stock_warnings: Array[Dictionary] = []
var _stock_shops: Dictionary = {}
var _body_warnings: Dictionary = {}
var _crime_warnings: Array[Dictionary] = []
var _next_crime_id := 0
var _messages: Dictionary = {}
var _minimized := false
var _expanded := false
var _progress := 0.0
var _transition: Tween
var _ordered_cards: Array[PanelContainer] = []
var _minimize_button: Button

@onready var _toggle_surface: PanelContainer = $ToggleSurface
@onready var _button: Button = $ToggleSurface/Toggle
@onready var _scroll: ScrollContainer = $Scroll
@onready var _cards: Control = $Scroll/Cards


func _ready() -> void:
	_cards.resized.connect(_layout_cards)
	get_viewport().size_changed.connect(_layout_cards)
	get_window().mouse_exited.connect(_set_expanded.bind(false))
	_button.pressed.connect(_set_minimized.bind(false))
	_update_visibility()


func _input(event: InputEvent) -> void:
	if not event is InputEventMouseMotion:
		return
	_set_expanded(_scroll.get_global_rect().has_point(event.position))


func update_city_warnings(stock_warnings: Array[Dictionary]) -> void:
	if _stock_warnings == stock_warnings:
		return
	_stock_warnings = stock_warnings
	_refresh_messages()


func update_body_warnings(pending: int, cemeteries: int, inaccessible: int) -> void:
	var warnings := {}
	if pending > 0:
		warnings["pending_bodies"] = "Cuerpos pendientes de recogida  %d" % pending
		if cemeteries == 0:
			warnings["missing_cemetery"] = "No hay ningún cementerio para recoger los cuerpos."
		elif inaccessible > 0:
			warnings["inaccessible_bodies"] = "Cuerpos inaccesibles  %d" % inaccessible
	if warnings != _body_warnings:
		_body_warnings = warnings
		_refresh_messages()


func show_crime_alert(title: String, location: String, expires_at: int) -> void:
	_next_crime_id += 1
	_crime_warnings.push_back({
		"id": _next_crime_id, "message": "%s · %s" % [title, location], "expires_at": expires_at,
	})
	if _crime_warnings.size() > 5:
		_crime_warnings.pop_front()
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
	var active := {}
	for warning in _stock_warnings:
		var shop: Node = warning["shop"]
		if not is_instance_valid(shop):
			continue
		var key := "stock:%d" % shop.get_instance_id()
		active[key] = warning["text"]
		_stock_shops[key] = shop
	active.merge(_body_warnings)
	for alert in _crime_warnings:
		active[alert.id] = alert.message

	# Conservar el orden de llegada cuando se actualiza un aviso que sigue activo.
	for id in _messages.keys():
		if not active.has(id):
			_messages.erase(id)
			_stock_shops.erase(id)
	_messages.merge(active, true)

	var restore_focus := is_instance_valid(_minimize_button) and _minimize_button.has_focus()
	_minimize_button = null
	for card in _ordered_cards:
		_cards.remove_child(card)
		card.queue_free()
	_ordered_cards.clear()
	var ids := _messages.keys()
	# Dibujar primero los avisos antiguos para que los recientes queden encima.
	for index in ids.size():
		var card := _make_card(ids[index], index == ids.size() - 1)
		_cards.add_child(card)
		_ordered_cards.append(card)
	_ordered_cards.reverse()
	_update_visibility()
	if restore_focus and _scroll.is_visible_in_tree():
		_minimize_button.grab_focus()


func _make_card(id: Variant, newest: bool) -> PanelContainer:
	var card := PanelContainer.new()
	card.theme_type_variation = &"NotificationCard"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.minimum_size_changed.connect(_layout_cards, CONNECT_DEFERRED)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var label := Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 18)
	label.text = _messages[id]
	if id is int:
		label.add_theme_color_override("font_color", Color("#E5A93C"))
	row.add_child(label)
	var shop: Variant = _stock_shops.get(id)
	if shop is Node and is_instance_valid(shop):
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.tooltip_text = "Pulsa para ver el comercio"
		card.gui_input.connect(_on_stock_card_gui_input.bind(shop))
		card.mouse_entered.connect(func() -> void: card.modulate = Color(1.25, 1.25, 1.25))
		card.mouse_exited.connect(func() -> void: card.modulate = Color.WHITE)
	if newest:
		_minimize_button = Button.new()
		_minimize_button.name = "Minimize"
		_minimize_button.text = "−"
		_minimize_button.tooltip_text = "Minimizar notificaciones"
		_minimize_button.custom_minimum_size = Vector2(40, 34)
		_minimize_button.add_theme_font_size_override("font_size", 20)
		_minimize_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_minimize_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_minimize_button.pressed.connect(_set_minimized.bind(true))
		row.add_child(_minimize_button)
	return card


func _on_stock_card_gui_input(event: InputEvent, shop: Node) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		stock_warning_activated.emit(shop)


func _set_expanded(expanded: bool) -> void:
	if _expanded == expanded:
		return
	_expanded = expanded
	if _transition:
		_transition.kill()
	_transition = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_transition.tween_method(_set_progress, _progress, float(expanded), TRANSITION_DURATION)
	if not expanded and _scroll.scroll_vertical > 0:
		_transition.tween_property(_scroll, "scroll_vertical", 0, TRANSITION_DURATION)


func _set_progress(progress: float) -> void:
	_progress = progress
	_layout_cards()


func _layout_cards() -> void:
	if _ordered_cards.is_empty():
		return
	var front_height := _ordered_cards[0].get_combined_minimum_size().y
	var stack_depth := _ordered_cards.size() - 1
	var stack_rise := minf(STACK_STEP * stack_depth, MAX_STACK_RISE)
	var step := stack_rise / maxi(stack_depth, 1)
	var list_y := 0.0
	for index in _ordered_cards.size():
		var card := _ordered_cards[index]
		var inset := lerpf(step * index * 0.8, 0.0, _progress)
		card.size.x = _cards.size.x - inset * 2.0
		var height := card.get_combined_minimum_size().y
		var stack_y := stack_rise - step * index
		card.size.y = height
		card.position = Vector2(inset, lerpf(stack_y, list_y, _progress))
		list_y += height + LIST_GAP
	# Recortar las tarjetas largas detrás de la primera mientras están apiladas.
	var stack_height := front_height + stack_rise
	var content_height := lerpf(stack_height, list_y - LIST_GAP, _progress)
	_cards.custom_minimum_size.y = content_height
	var limit := minf(MAX_LIST_HEIGHT, get_viewport_rect().size.y * 0.4)
	_scroll.custom_minimum_size.y = minf(content_height, limit)


func _set_minimized(minimized: bool) -> void:
	_minimized = minimized
	_update_visibility()
	var control := _button if minimized else _minimize_button
	control.grab_focus()


func _update_visibility() -> void:
	var count := _messages.size()
	var can_expand := not _minimized and count > 1
	if not can_expand:
		if _transition:
			_transition.kill()
		_expanded = false
		_progress = 0.0
		_scroll.scroll_vertical = 0
	visible = count > 0
	_scroll.visible = visible and not _minimized
	_toggle_surface.visible = visible and _minimized
	set_process_input(can_expand)
	_button.text = "Notificaciones (%d)" % count
	_layout_cards()


func covers_pointer(viewport_position: Vector2) -> bool:
	return is_visible_in_tree() and (
		(_toggle_surface.visible and _toggle_surface.get_global_rect().has_point(viewport_position))
		or (_scroll.visible and _scroll.get_global_rect().has_point(viewport_position))
	)
