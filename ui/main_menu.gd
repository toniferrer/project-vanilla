extends Control

enum View { HOME, NEW_CITY, LOAD_CITY }

const WIDE_BREAKPOINT := 1100.0

var _view := View.HOME
var _slot_ids: Array[String] = []
var _slot_names: Array[String] = []
var _slot_buttons: Array[Button] = []
var _slot_delete_buttons: Array[Button] = []
var _selected_slot := -1
var _pending_delete_slot := -1
var _slot_group := ButtonGroup.new()
var _pixel_scale := 1.0
var _wide := true

var _save_card_normal: StyleBoxFlat
var _save_card_hover: StyleBoxFlat
var _save_card_selected: StyleBoxFlat
var _save_card_selected_hover: StyleBoxFlat
var _save_card_focus: StyleBoxFlat
var _danger_normal: StyleBoxFlat
var _danger_hover: StyleBoxFlat
var _danger_pressed: StyleBoxFlat


func _ready() -> void:
	_build_save_card_styles()
	_slot_group.allow_unpress = false
	%NewCity.pressed.connect(_show_view.bind(View.NEW_CITY))
	%LoadCity.pressed.connect(_show_view.bind(View.LOAD_CITY))
	%Back.pressed.connect(_show_view.bind(View.HOME))
	%Confirm.pressed.connect(_confirm)
	%ConfirmDelete.pressed.connect(_confirm_delete_slot)
	%CancelDelete.pressed.connect(_cancel_delete_slot)
	%CityName.text_changed.connect(func(_text: String) -> void: _update_confirm())
	%CityName.text_submitted.connect(func(_text: String) -> void: %GovernorName.grab_focus())
	%GovernorName.text_changed.connect(func(_text: String) -> void: _update_confirm())
	%GovernorName.text_submitted.connect(func(_text: String) -> void:
		if %GovernorSex.selected == 0:
			%GovernorSex.grab_focus()
		else:
			_confirm())
	%GovernorSex.add_item("Hombre", SaveGames.Resident.Sex.MAN)
	%GovernorSex.add_item("Mujer", SaveGames.Resident.Sex.WOMAN)
	%GovernorSex.item_selected.connect(func(_index: int) -> void: _update_confirm())
	resized.connect(_update_responsive_layout)
	get_window().size_changed.connect(_update_responsive_layout)
	_show_view(View.HOME)
	_update_responsive_layout.call_deferred()


func _build_save_card_styles() -> void:
	_save_card_normal = _make_card_style(
		Color(0.110, 0.122, 0.102, 1), Color(0.604, 0.588, 0.522, 1), 1, 1)
	_save_card_hover = _make_card_style(
		Color(0.169, 0.200, 0.133, 1), Color(0.784, 0.353, 0.090, 1), 1, 2)
	_save_card_selected = _make_card_style(
		Color(0.478, 0.181, 0.055, 1), Color(0.949, 0.549, 0.200, 1), 1, 3)
	_save_card_selected_hover = _make_card_style(
		Color(0.784, 0.353, 0.090, 1), Color(0.898, 0.663, 0.235, 1), 1, 3)
	_save_card_focus = StyleBoxFlat.new()
	_save_card_focus.draw_center = false
	_save_card_focus.set_border_width_all(2)
	_save_card_focus.border_color = Color(0.898, 0.663, 0.235, 1)
	_save_card_focus.anti_aliasing = false
	_danger_normal = _make_card_style(
		Color(0.478, 0.181, 0.055, 1), Color(0.651, 0.173, 0.133, 1), 1, 1)
	_danger_hover = _make_card_style(
		Color(0.651, 0.173, 0.133, 1), Color(0.949, 0.549, 0.200, 1), 1, 1)
	_danger_pressed = _make_card_style(
		Color(0.478, 0.181, 0.055, 1), Color(0.651, 0.173, 0.133, 1), 1, 1)
	for danger_style: StyleBoxFlat in [_danger_normal, _danger_hover, _danger_pressed]:
		danger_style.content_margin_left = 12.0
		danger_style.content_margin_right = 12.0
		danger_style.content_margin_top = 8.0
		danger_style.content_margin_bottom = 8.0


func _make_card_style(bg: Color, border: Color, border_width: int, left_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.border_width_bottom = 3
	style.border_width_left = left_width
	style.anti_aliasing = false
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	return style


func _show_view(view: View) -> void:
	_view = view
	%Message.hide()
	_cancel_delete_slot()
	%Brand.visible = view != View.NEW_CITY
	%TransmissionPanel.visible = view == View.NEW_CITY
	%NewCity.visible = view == View.HOME
	%LoadCity.visible = view == View.HOME
	%CityNameCaption.visible = view == View.NEW_CITY
	%CityName.visible = view == View.NEW_CITY
	%GovernorNameCaption.visible = view == View.NEW_CITY
	%GovernorName.visible = view == View.NEW_CITY
	%GovernorSexCaption.visible = view == View.NEW_CITY
	%GovernorSex.visible = view == View.NEW_CITY
	%SlotsScroll.visible = view == View.LOAD_CITY
	%Confirm.visible = view != View.HOME
	%Back.visible = view != View.HOME
	%LoadHint.hide()
	%MenuSubtitle.visible = view != View.NEW_CITY
	match view:
		View.HOME:
			var empty := SaveGames.list_slots().is_empty()
			%LoadCity.disabled = empty
			%LoadHint.visible = empty
			%MenuEyebrow.hide()
			%MenuTitle.text = "Nuevo asentamiento"
			%MenuSubtitle.text = "Inicie una nueva ciudad o retome un registro guardado."
			%NewCity.grab_focus.call_deferred()
		View.NEW_CITY:
			%CityName.clear()
			%GovernorName.clear()
			%GovernorSex.select(0)
			%Confirm.text = "Fundar ciudad"
			%MenuEyebrow.hide()
			%MenuTitle.text = "Nueva partida"
			%CityName.grab_focus.call_deferred()
		View.LOAD_CITY:
			_refresh_slots()
			%Confirm.text = "Cargar"
			%MenuEyebrow.show()
			%MenuEyebrow.text = "ARCHIVOS DEL SECTOR"
			%MenuTitle.text = "Retomar registro"
			%MenuSubtitle.text = "Seleccione un asentamiento para continuar donde lo dejó."
			if _slot_buttons.is_empty():
				%Back.grab_focus.call_deferred()
			else:
				_slot_buttons[0].grab_focus.call_deferred()
	_update_confirm()
	_update_responsive_layout()
	%PageScroll.set_deferred("scroll_vertical", 0)


func _refresh_slots() -> void:
	for child in %Slots.get_children():
		%Slots.remove_child(child)
		child.queue_free()
	_slot_ids.clear()
	_slot_names.clear()
	_slot_buttons.clear()
	_slot_delete_buttons.clear()
	_selected_slot = -1
	_cancel_delete_slot()
	_slot_group = ButtonGroup.new()
	_slot_group.allow_unpress = false
	var slots := SaveGames.list_slots()
	for index in slots.size():
		var slot: Dictionary = slots[index]
		var day := "Día %d" % slot.day if slot.day > 0 else "Día desconocido"
		var population := int(slot.get("population", 0))
		var saved_at := Time.get_datetime_string_from_unix_time(int(slot.saved_at), true)

		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", int(round(_scaled(8.0))))
		%Slots.add_child(row)

		var button := Button.new()
		button.toggle_mode = true
		button.button_group = _slot_group
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.tooltip_text = "%s · %d hab. · %s · %s UTC" % [slot.name, population, day, saved_at]
		button.add_theme_stylebox_override("normal", _save_card_normal)
		button.add_theme_stylebox_override("hover", _save_card_hover)
		button.add_theme_stylebox_override("pressed", _save_card_selected)
		button.add_theme_stylebox_override("hover_pressed", _save_card_selected_hover)
		button.add_theme_stylebox_override("focus", _save_card_focus)
		button.pressed.connect(_select_slot.bind(index))
		button.focus_entered.connect(_select_slot.bind(index))
		button.gui_input.connect(_on_slot_gui_input.bind(index))
		row.add_child(button)
		_slot_buttons.append(button)
		_slot_ids.append(str(slot.id))
		_slot_names.append(str(slot.name))

		var content := VBoxContainer.new()
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(content)

		var title_row := HBoxContainer.new()
		title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_row.add_theme_constant_override("separation", int(round(_scaled(10.0))))
		content.add_child(title_row)

		var name_label := Label.new()
		name_label.text = str(slot.name)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.add_theme_color_override("font_color", Color(0.902, 0.871, 0.784, 1))
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_row.add_child(name_label)

		var pop_label := Label.new()
		pop_label.text = "%d hab." % population
		pop_label.add_theme_color_override("font_color", Color(0.898, 0.663, 0.235, 1))
		pop_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_row.add_child(pop_label)

		var detail_label := Label.new()
		detail_label.text = "%s · %s UTC" % [day, saved_at.left(16)]
		detail_label.add_theme_color_override("font_color", Color(0.604, 0.588, 0.522, 1))
		detail_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		detail_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(detail_label)

		var delete_button := Button.new()
		delete_button.text = "Eliminar"
		delete_button.tooltip_text = "Eliminar %s" % slot.name
		delete_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		delete_button.add_theme_color_override("font_color", Color(0.902, 0.871, 0.784, 1))
		delete_button.add_theme_color_override("font_hover_color", Color(0.902, 0.871, 0.784, 1))
		delete_button.add_theme_color_override("font_pressed_color", Color(0.902, 0.871, 0.784, 1))
		delete_button.add_theme_stylebox_override("normal", _danger_normal)
		delete_button.add_theme_stylebox_override("hover", _danger_hover)
		delete_button.add_theme_stylebox_override("pressed", _danger_pressed)
		delete_button.add_theme_stylebox_override("focus", _save_card_focus)
		delete_button.pressed.connect(_request_delete_slot.bind(index))
		row.add_child(delete_button)
		_slot_delete_buttons.append(delete_button)

		_style_save_card(button, delete_button)
	%LoadHint.visible = slots.is_empty()
	if not _slot_buttons.is_empty():
		_slot_buttons[0].button_pressed = true
		_select_slot(0)


func _style_save_card(button: Button, delete_button: Button) -> void:
	button.custom_minimum_size.y = _scaled(76.0)
	var content := button.get_child(0) as VBoxContainer
	content.offset_left = _scaled(16.0)
	content.offset_top = _scaled(11.0)
	content.offset_right = -_scaled(16.0)
	content.offset_bottom = -_scaled(11.0)
	content.add_theme_constant_override("separation", int(round(_scaled(3.0))))
	var rows := content.get_children()
	if rows.size() >= 2:
		var title_row := rows[0] as HBoxContainer
		var title_labels := title_row.get_children()
		if title_labels.size() >= 2:
			_set_font(title_labels[0] as Control, 17.0)
			_set_font(title_labels[1] as Control, 14.0)
		_set_font(rows[1] as Control, 13.0)
	delete_button.custom_minimum_size = Vector2(_scaled(88.0), _scaled(76.0))
	_set_font(delete_button, 13.0)


func _request_delete_slot(index: int) -> void:
	if index < 0 or index >= _slot_ids.size():
		return
	%Message.hide()
	_pending_delete_slot = index
	%DeleteConfirmLabel.text = "¿Eliminar «%s» de forma permanente?" % _slot_names[index]
	%DeleteConfirmPanel.show()
	%CancelDelete.grab_focus.call_deferred()


func _cancel_delete_slot() -> void:
	_pending_delete_slot = -1
	if is_node_ready():
		%DeleteConfirmPanel.hide()


func _confirm_delete_slot() -> void:
	if _pending_delete_slot < 0 or _pending_delete_slot >= _slot_ids.size():
		_cancel_delete_slot()
		return
	var error := SaveGames.delete_slot(_slot_ids[_pending_delete_slot])
	_cancel_delete_slot()
	if not error.is_empty():
		%Message.text = error
		%Message.show()
		return
	_refresh_slots()
	_update_confirm()
	if _slot_buttons.is_empty():
		%Back.grab_focus.call_deferred()
	else:
		_slot_buttons[0].grab_focus.call_deferred()


func _select_slot(index: int) -> void:
	if index < 0 or index >= _slot_buttons.size():
		return
	_selected_slot = index
	_slot_buttons[index].button_pressed = true
	_update_confirm()


func _on_slot_gui_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.double_click:
		_select_slot(index)
		_confirm()


func _input(event: InputEvent) -> void:
	if _view != View.LOAD_CITY or not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if key.pressed and not key.echo and (key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER) \
			and get_viewport().gui_get_focus_owner() in _slot_buttons:
		_confirm()
		get_viewport().set_input_as_handled()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _pending_delete_slot >= 0:
			_cancel_delete_slot()
		elif _view != View.HOME:
			_show_view(View.HOME)


func _update_confirm() -> void:
	match _view:
		View.HOME:
			%Confirm.disabled = true
		View.NEW_CITY:
			%Confirm.disabled = %CityName.text.strip_edges().is_empty() \
				or %GovernorName.text.strip_edges().is_empty() or %GovernorSex.selected <= 0
		View.LOAD_CITY:
			%Confirm.disabled = _selected_slot < 0


func _update_responsive_layout() -> void:
	if not is_node_ready() or not is_inside_tree():
		return
	var window_size := get_window().size
	var safe_size := Vector2(maxf(size.x, 1.0), maxf(size.y, 1.0))
	var raw_pixel_scale := minf(window_size.x / safe_size.x, window_size.y / safe_size.y)
	_pixel_scale = clampf(raw_pixel_scale, 0.35, 1.0)
	var wide := float(window_size.x) >= WIDE_BREAKPOINT
	if wide != _wide:
		_wide = wide
	%Layout.columns = 2 if wide else 1
	var menu_index := 0 if not wide and _view == View.NEW_CITY else 1
	if %MenuHolder.get_index() != menu_index:
		%Layout.move_child(%MenuHolder, menu_index)
	var horizontal_margin := int(round(_scaled(clampf(window_size.x * 0.038, 22.0, 64.0))))
	var vertical_margin := int(round(_scaled(clampf(window_size.y * 0.038, 18.0, 44.0))))
	%PageMargin.add_theme_constant_override("margin_left", horizontal_margin)
	%PageMargin.add_theme_constant_override("margin_right", horizontal_margin)
	%PageMargin.add_theme_constant_override("margin_top", vertical_margin)
	%PageMargin.add_theme_constant_override("margin_bottom", vertical_margin)
	%Layout.custom_minimum_size = Vector2(
		maxf(0.0, size.x - float(horizontal_margin * 2)),
		0.0
	)
	%Layout.add_theme_constant_override("h_separation", int(round(_scaled(52.0 if wide else 0.0))))
	%Layout.add_theme_constant_override("v_separation", int(round(_scaled(28.0 if wide else 22.0))))
	%Hero.size_flags_vertical = Control.SIZE_EXPAND_FILL if wide else Control.SIZE_FILL
	%MenuHolder.size_flags_vertical = Control.SIZE_EXPAND_FILL if wide else Control.SIZE_FILL
	%Hero.custom_minimum_size.x = _scaled(460.0) if wide else 0.0
	%MenuHolder.custom_minimum_size.x = _scaled(420.0) if wide else 0.0
	%MenuPanel.custom_minimum_size.x = _scaled(400.0) if wide else 0.0
	%TransmissionPanel.custom_minimum_size.x = _scaled(560.0) if wide else 0.0
	%Hero.add_theme_constant_override("separation", int(round(_scaled(22.0))))
	%Slots.add_theme_constant_override("separation", int(round(_scaled(10.0))))

	var brand_text := %Brand.get_node("BrandText") as VBoxContainer
	var dispatch_vbox := %DispatchMargin.get_node("DispatchVBox") as VBoxContainer
	var options := %MenuMargin.get_node("Options") as VBoxContainer
	%Brand.add_theme_constant_override("separation", int(round(_scaled(22.0))))
	brand_text.add_theme_constant_override("separation", int(round(_scaled(6.0))))
	dispatch_vbox.add_theme_constant_override("separation", int(round(_scaled(14.0))))
	options.add_theme_constant_override("separation", int(round(_scaled(14.0))))
	_set_margins(%DispatchMargin, 28.0, 24.0)
	_set_margins(%MenuMargin, 28.0, 28.0)

	var logo_width := 560.0 if window_size.x >= 1500 else 460.0 if wide else 320.0
	var logo_height := logo_width * (372.0 / 1276.0)
	%Title.custom_minimum_size = Vector2(_scaled(logo_width), _scaled(logo_height))
	_set_font(%DispatchHeader, 12.0)
	_set_font(%RadioLine, 18.0 if wide else 16.0)
	_set_font(%AlertLabel, 14.0 if wide else 13.0)
	_set_font(%StoryTitle, 26.0 if wide else 22.0)
	_set_font(%StoryBody, 16.0 if wide else 15.0)
	_set_font(%MenuEyebrow, 12.0)
	_set_font(%MenuTitle, 28.0 if wide else 24.0)
	_set_font(%MenuSubtitle, 15.0)
	_set_font(%NewCity, 18.0)
	_set_font(%LoadCity, 18.0)
	_set_font(%LoadHint, 14.0)
	_set_font(%CityNameCaption, 13.0)
	_set_font(%CityName, 18.0)
	_set_font(%GovernorNameCaption, 13.0)
	_set_font(%GovernorName, 18.0)
	_set_font(%GovernorSexCaption, 13.0)
	_set_font(%GovernorSex, 18.0)
	%GovernorSex.get_popup().add_theme_font_size_override("font_size", int(round(_scaled(16.0))))
	_set_font(%Confirm, 18.0)
	_set_font(%Back, 16.0)
	_set_font(%Message, 14.0)
	_set_font(%DeleteConfirmLabel, 14.0)
	_set_font(%ConfirmDelete, 14.0)
	_set_font(%CancelDelete, 14.0)

	%NewCity.custom_minimum_size.y = _scaled(52.0)
	%LoadCity.custom_minimum_size.y = _scaled(52.0)
	%CityName.custom_minimum_size.y = _scaled(50.0)
	%GovernorName.custom_minimum_size.y = _scaled(50.0)
	%GovernorSex.custom_minimum_size.y = _scaled(50.0)
	%Confirm.custom_minimum_size.y = _scaled(50.0)
	%Back.custom_minimum_size.y = _scaled(46.0)
	%ConfirmDelete.custom_minimum_size.y = _scaled(38.0)
	%CancelDelete.custom_minimum_size.y = _scaled(38.0)
	%SlotsScroll.custom_minimum_size.y = _scaled(250.0)
	for index in _slot_buttons.size():
		_style_save_card(_slot_buttons[index], _slot_delete_buttons[index])


func _scaled(value: float) -> float:
	return value / maxf(_pixel_scale, 0.01)


func _set_font(control: Control, font_size: float) -> void:
	control.add_theme_font_size_override("font_size", int(round(_scaled(font_size))))


func _set_margins(control: Control, horizontal: float, vertical: float) -> void:
	var horizontal_pixels := int(round(_scaled(horizontal)))
	var vertical_pixels := int(round(_scaled(vertical)))
	control.add_theme_constant_override("margin_left", horizontal_pixels)
	control.add_theme_constant_override("margin_right", horizontal_pixels)
	control.add_theme_constant_override("margin_top", vertical_pixels)
	control.add_theme_constant_override("margin_bottom", vertical_pixels)


func _confirm() -> void:
	if %Confirm.disabled:
		return
	var message := ""
	if _view == View.NEW_CITY:
		var identity := {"full_name": %GovernorName.text.strip_edges(), "sex": %GovernorSex.get_selected_id()}
		if SaveGames.start_city(%CityName.text.strip_edges(), "", {}, identity) == OK:
			return
		message = "No se pudo abrir el mapa."
	elif _view == View.LOAD_CITY:
		if _selected_slot < 0:
			return
		message = SaveGames.load_slot(_slot_ids[_selected_slot])
		if message.is_empty():
			return
	else:
		return
	%Message.text = message
	%Message.show()
