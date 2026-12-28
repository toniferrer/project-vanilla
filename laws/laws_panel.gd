extends PanelContainer

signal close_requested
signal governor_requested

const CityLaws := preload("res://laws/city_laws.gd")
const LawRow := preload("res://laws/law_row.gd")
const ROW := preload("res://laws/law_row.tscn")
const SCALES := "M12 2V21 M6 21H18 M3 6H21 M5 6L1 15H9L5 6 M1 15Q5 21 9 15 M19 6L15 15H23L19 6 M15 15Q19 21 23 15"
const HOUSE := "M2 11L12 3L22 11 M5 9V21H10V14H14V21H19V9"
const WORK := "M3 7H21V21H3Z M8 7V3H16V7 M3 12H21 M12 11V14"
const POPULATION := "M12 10A4 4 0 1 0 12 2A4 4 0 1 0 12 10 M4 22V20A8 8 0 0 1 20 20V22"
const SCOPES := {
	"rent": ["Precio del alquiler", HOUSE],
	"work": ["Trabajo", WORK],
	"social": ["Protección social", "M12 21L3 12C-2 4 7 0 12 7C17 0 26 4 21 12Z"],
	"immigration": ["Inmigración", "M13 3H21V21H13M2 12H16M10 6L16 12L10 18"],
	"population": ["Población", POPULATION],
	"health": ["Salud", "M12 4V20 M4 12H20"],
	"commerce": ["Comercio", WORK],
	"tax": ["Fiscalidad", SCALES],
	"food": ["Alimentación", HOUSE],
	"security": ["Seguridad", "M12 2L21 6V12Q21 18 12 22Q3 18 3 12V6Z"],
}
const ICONS := {
	CityLaws.HOUSING_RENT: HOUSE,
	CityLaws.INDUSTRIAL_RENT: "M2 21V10L9 6V11L16 7V11H18V3H21L22 21Z M6 16H7 M11 16H12 M16 16H17",
	CityLaws.COMMERCIAL_RENT: "M3 10L5 4H19L21 10Q18 15 15 10Q12 15 9 10Q6 15 3 10 M5 13V21H19V13 M12 21V16H16V21",
	CityLaws.WORKING_AGE: "M2 5H22V21H2Z M7 3V7 M17 3V7 M2 10H22 M8 15H10 M14 15H16",
	CityLaws.MINIMUM_WAGE: "M3 6H21V19H3Z M8 6V4H18V6 M21 10H14V15H21 M17 12.5H18",
}

var _laws: CityLaws
var _rows: Dictionary[String, LawRow] = {}
var _active_groups: Dictionary[String, LawGroup] = {}
var _repealed_groups: Dictionary[String, LawGroup] = {}
var _after_close: Callable
var _query := ""
var _saved_scroll := Vector2i.ZERO
var _pending_scroll := Vector2i(-1, -1)


class LawGroup:
	var card := PanelContainer.new()
	var toggle := Button.new()
	var summary := Label.new()
	var list := VBoxContainer.new()
	var expanded_before_search := false


func bind_laws(laws: CityLaws) -> void:
	_laws = laws
	%Scales.texture = _icon(SCALES, 38)
	%CloseLaws.pressed.connect(close_requested.emit)
	%InspectGovernor.pressed.connect(governor_requested.emit)
	%Continue.pressed.connect(_cancel_close)
	%DiscardAll.pressed.connect(_discard_and_close)
	%ActiveTab.pressed.connect(_select_tab.bind(0))
	%RepealedTab.pressed.connect(_select_tab.bind(1))
	%LawTabs.tab_changed.connect(_select_tab)
	%LawSearch.right_icon = _icon("M16 16L22 22M17 10A7 7 0 1 0 3 10A7 7 0 1 0 17 10", 22)
	%LawSearch.text_changed.connect(_search)
	%FoldAll.pressed.connect(_fold_all)
	for scope: String in SCOPES:
		_active_groups[scope] = _make_group(%ActiveList, SCOPES[scope][0], SCOPES[scope][1], scope == "rent")
		_repealed_groups[scope] = _make_group(%RepealedList, SCOPES[scope][0], SCOPES[scope][1], true)
	for id in CityLaws.CATALOG:
		if id == CityLaws.GOVERNMENT_TYPE:
			continue
		var row: LawRow = ROW.instantiate()
		_group_for(id).list.add_child(row)
		_rows[id] = row
		row.setup(laws, id, _icon(ICONS.get(id, SCALES), 28))
		row.draft_changed.connect(_refresh_summary)
	_laws.changed.connect(_on_law_changed)
	_refresh_summary()


func open(governor_name: String) -> void:
	%GovernorName.text = "Gobernador: %s" % governor_name if not governor_name.is_empty() else "Gobernador: sin titular"
	%InspectGovernor.disabled = governor_name.is_empty()
	var government: Dictionary = CityLaws.CATALOG[CityLaws.GOVERNMENT_TYPE]
	%GovernmentType.text = "%s: %s" % [government.title, government.format]
	for id in _rows:
		var row := _rows[id]
		var list := _group_for(id).list
		if row.get_parent() != list:
			row.reparent(list, false)
		row.reset()
	_refresh_summary()
	%LawSearch.clear()
	_search("")
	%GovernmentTabs.current_tab = 0
	_select_tab(0)
	show()
	%CloseLaws.grab_focus()


func request_close(after_close: Callable) -> void:
	if %PendingCount.visible:
		_after_close = after_close
		%Warning.show()
		%Continue.grab_focus()
	else:
		after_close.call()


func _cancel_close() -> void:
	%Warning.hide()
	_after_close = Callable()
	%CloseLaws.grab_focus()


func _discard_and_close() -> void:
	var finish := _after_close
	_cancel_close()
	for row in _rows.values():
		row.reset()
	finish.call()


func _on_law_changed(id: String) -> void:
	if not _rows.has(id):
		return
	var row := _rows[id]
	var group := _group_for(id)
	if row.get_parent() != group.list:
		var focus_owner := get_viewport().gui_get_focus_owner()
		var focused := focus_owner != null and row.is_ancestor_of(focus_owner)
		row.reparent(group.list, false)
		row.reset()
		_refresh_summary()
		if not _query.is_empty() and row.visible:
			group.toggle.button_pressed = true
		if focused:
			var tab: Button = %ActiveTab if %LawTabs.current_tab == 0 else %RepealedTab
			tab.grab_focus()
		return
	row.reset()
	_refresh_summary()


func _group_for(id: String) -> LawGroup:
	var scope: String = CityLaws.CATALOG[id].scope
	return _repealed_groups[scope] if _laws.active_value(id) == null else _active_groups[scope]


func _make_group(parent: VBoxContainer, title: String, path: String, expanded := false) -> LawGroup:
	var group := LawGroup.new()
	var body := VBoxContainer.new()
	group.card.theme_type_variation = &"CompactPanelGroup"
	parent.add_child(group.card)
	group.card.add_child(body)
	body.add_theme_constant_override("separation", 4)
	body.add_child(group.toggle)
	group.toggle.toggle_mode = true
	group.toggle.flat = true
	group.toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	group.toggle.text = title
	group.toggle.custom_minimum_size.y = 36
	group.toggle.add_theme_font_size_override("font_size", 24)
	group.toggle.add_child(group.summary)
	group.summary.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	group.summary.offset_right = -16
	group.summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	group.summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	group.summary.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	group.summary.add_theme_font_size_override("font_size", 20)
	body.add_child(group.list)
	group.list.add_theme_constant_override("separation", 5)
	group.toggle.set_pressed_no_signal(expanded)
	_toggle_group(expanded, group.list, group.toggle, path)
	group.toggle.toggled.connect(func(opened: bool) -> void:
		_toggle_group(opened, group.list, group.toggle, path)
		_update_fold_button()
	)
	return group


func _toggle_group(expanded: bool, list: VBoxContainer, toggle: Button, path: String) -> void:
	list.visible = expanded
	var chevron := "M2 10L6 14L10 10" if expanded else "M4 8L8 12L4 16"
	toggle.icon = _icon(chevron, 25, path)


func _select_tab(index: int) -> void:
	if %LawTabs.current_tab != index:
		%LawTabs.current_tab = index
		return
	%ActiveTab.set_pressed_no_signal(index == 0)
	%RepealedTab.set_pressed_no_signal(index == 1)
	_update_fold_button()
	_restore_scroll(index)


static func _normalize(text: String) -> String:
	return text.strip_edges().to_lower().replace("á", "a").replace("é", "e").replace("í", "i").replace("ó", "o").replace("ú", "u")


func _search(text: String) -> void:
	var query := _normalize(text)
	if query == _query:
		return
	if _query.is_empty():
		_saved_scroll = Vector2i(%Activas.scroll_vertical, %Derogadas.scroll_vertical)
		for group: LawGroup in _active_groups.values() + _repealed_groups.values():
			group.expanded_before_search = group.list.visible
	_query = query
	var terms := query.split(" ", false)
	for id in _rows:
		var rule: Dictionary = CityLaws.CATALOG[id]
		var key := _normalize("%s %s" % [rule.title, SCOPES[rule.scope][0]])
		var matched := true
		for term in terms:
			if not key.contains(term):
				matched = false
				break
		_rows[id].visible = matched
	_refresh_summary()
	for group: LawGroup in _active_groups.values() + _repealed_groups.values():
		group.toggle.button_pressed = group.expanded_before_search if query.is_empty() else group.card.visible
	_pending_scroll = _saved_scroll if query.is_empty() else Vector2i.ZERO
	_restore_scroll(%LawTabs.current_tab)


func _restore_scroll(index: int) -> void:
	if _pending_scroll[index] < 0:
		return
	# Las barras recalculan sus límites después de ordenar las filas y sus grupos.
	await get_tree().process_frame
	await get_tree().process_frame
	if %LawTabs.current_tab == index and _pending_scroll[index] >= 0:
		var scroll: ScrollContainer = %LawTabs.get_tab_control(index)
		scroll.scroll_vertical = _pending_scroll[index]
		_pending_scroll[index] = -1


func _current_groups() -> Array:
	return _active_groups.values() if %LawTabs.current_tab == 0 else _repealed_groups.values()


func _any_expanded() -> bool:
	for group: LawGroup in _current_groups():
		if group.card.visible and group.list.visible:
			return true
	return false


func _fold_all() -> void:
	var expand := not _any_expanded()
	for group: LawGroup in _current_groups():
		if group.card.visible:
			group.toggle.button_pressed = expand


func _update_fold_button() -> void:
	%FoldAll.text = "Plegar todo" if _any_expanded() else "Desplegar todo"
	var empty := true
	for group: LawGroup in _current_groups():
		if group.card.visible:
			empty = false
			break
	%FoldAll.disabled = empty
	%NoLaws.visible = empty
	%NoLaws.text = "No hay leyes en esta pestaña." if _query.is_empty() else "No hay coincidencias en esta pestaña."


func _refresh_summary() -> void:
	var total := 0
	for row in _rows.values():
		total += int(row.pending)
	%ActiveTab.text = "Activas (%s)" % _summarize(_active_groups)
	%RepealedTab.text = "Derogadas (%s)" % _summarize(_repealed_groups)
	_update_fold_button()
	%PendingCount.visible = total > 0
	%PendingCount.text = "◷  1 cambio pendiente" if total == 1 else "◷  %d cambios pendientes" % total
	if total == 0 and %Warning.visible:
		_cancel_close()


func _summarize(groups: Dictionary[String, LawGroup]) -> String:
	var count := 0
	var matches := 0
	for group in groups.values():
		var shown := 0
		var pending := 0
		for row: LawRow in group.list.get_children():
			shown += int(row.visible)
			pending += int(row.pending and row.visible)
		count += group.list.get_child_count()
		matches += shown
		group.card.visible = shown > 0
		group.summary.theme_type_variation = &"EconomyImpact" if pending else &"Label"
		var note := "◷  1 pendiente" if pending == 1 else "◷  %d pendientes" % pending
		group.summary.text = "%s     ·     %d" % [note, shown] if pending else str(shown)
	return str(count) if _query.is_empty() else "%d de %d" % [matches, count]

static func _icon(path: String, height: int, second_path := "") -> ImageTexture:
	var width := 24 if second_path.is_empty() else 42
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="24" fill="none" stroke="white" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">' % width
	svg += '<path d="%s"/>' % path
	if not second_path.is_empty():
		svg += '<path transform="translate(18 0)" d="%s"/>' % second_path
	var image := Image.new()
	image.load_svg_from_string(svg + "</svg>", height / 24.0)
	return ImageTexture.create_from_image(image)
