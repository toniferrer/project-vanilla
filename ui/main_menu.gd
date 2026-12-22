extends Control

enum View { HOME, NEW_CITY, LOAD_CITY }

var _view := View.HOME


func _ready() -> void:
	%NewCity.pressed.connect(_show_view.bind(View.NEW_CITY))
	%LoadCity.pressed.connect(_show_view.bind(View.LOAD_CITY))
	%Back.pressed.connect(_show_view.bind(View.HOME))
	%Confirm.pressed.connect(_confirm)
	%CityName.text_changed.connect(func(_text: String) -> void: _update_confirm())
	%CityName.text_submitted.connect(func(_text: String) -> void: _confirm())
	%Slots.item_selected.connect(func(_index: int) -> void: _update_confirm())
	%Slots.item_activated.connect(func(_index: int) -> void: _confirm())
	_show_view(View.HOME)


func _show_view(view: View) -> void:
	_view = view
	%Message.hide()
	%NewCity.visible = view == View.HOME
	%LoadCity.visible = view == View.HOME
	%NewCityGuide.visible = view == View.NEW_CITY
	%CityName.visible = view == View.NEW_CITY
	%Slots.visible = view == View.LOAD_CITY
	%Confirm.visible = view != View.HOME
	%Back.visible = view != View.HOME
	match view:
		View.HOME:
			%LoadCity.disabled = SaveGames.list_slots().is_empty()
			%NewCity.grab_focus()
		View.NEW_CITY:
			%CityName.clear()
			%Confirm.text = "Empezar"
			%CityName.grab_focus()
		View.LOAD_CITY:
			_refresh_slots()
			%Confirm.text = "Cargar"
			%Slots.grab_focus()
	_update_confirm()


func _refresh_slots() -> void:
	%Slots.clear()
	for slot in SaveGames.list_slots():
		var day := "Día %d" % slot.day if slot.day > 0 else "Día desconocido"
		var index: int = %Slots.add_item("%s · %s" % [day, slot.name])
		%Slots.set_item_metadata(index, slot.id)
		%Slots.set_item_tooltip(index, "%s · %s · %s" % [slot.name, day,
			Time.get_datetime_string_from_unix_time(int(slot.saved_at), true) + " UTC"])
	if %Slots.item_count > 0:
		%Slots.select(0)


func _update_confirm() -> void:
	%Confirm.disabled = (%CityName.text.strip_edges().is_empty() if _view == View.NEW_CITY
		else %Slots.get_selected_items().is_empty())


func _confirm() -> void:
	if %Confirm.disabled:
		return
	var message := ""
	if _view == View.NEW_CITY:
		if SaveGames.start_city(%CityName.text.strip_edges()) == OK:
			return
		message = "No se pudo abrir el mapa."
	elif _view == View.LOAD_CITY:
		var index: int = %Slots.get_selected_items()[0]
		message = SaveGames.load_slot(%Slots.get_item_metadata(index))
		if message.is_empty():
			return
	%Message.text = message
	%Message.show()

