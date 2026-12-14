extends PanelContainer

signal close_requested

const CityLaws := preload("res://laws/city_laws.gd")
const Currency := preload("res://world/economy/currency.gd")

var _laws: CityLaws
var _rows: Dictionary = {}

@onready var _close: Button = %CloseLaws
@onready var _rent_toggle: Button = %RentToggle
@onready var _rent_list: VBoxContainer = %RentLaws
@onready var _work_toggle: Button = %WorkToggle
@onready var _work_list: VBoxContainer = %WorkLaws


func bind_laws(laws: CityLaws) -> void:
	_laws = laws
	_close.pressed.connect(func() -> void: close_requested.emit())
	_rent_toggle.toggled.connect(_toggle_group.bind(_rent_toggle, _rent_list, "Precios del alquiler"))
	_work_toggle.toggled.connect(_toggle_group.bind(_work_toggle, _work_list, "Trabajo"))
	var groups := {"rent": _rent_list, "work": _work_list}
	for id in CityLaws.CATALOG:
		var rule: Dictionary = CityLaws.CATALOG[id]
		_add_row(groups[rule.scope], id, rule)
	_laws.changed.connect(_refresh_row)


func open() -> void:
	for id in _rows:
		_refresh_row(id)
	%LawScroll.scroll_vertical = 0
	show()
	_close.grab_focus()


func _toggle_group(expanded: bool, toggle: Button, list: VBoxContainer, title: String) -> void:
	list.visible = expanded
	toggle.text = ("▾ " if expanded else "▸ ") + title


func _add_row(list: VBoxContainer, id: String, rule: Dictionary) -> void:
	if list.get_child_count() > 0:
		list.add_child(HSeparator.new())
	var title := Label.new()
	title.text = rule.title
	list.add_child(title)
	var description := Label.new()
	description.text = rule.description
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.theme_type_variation = &"StatLabel"
	list.add_child(description)
	var status := Label.new()
	list.add_child(status)
	var slider := HSlider.new()
	slider.min_value = rule.min
	slider.max_value = rule.max
	slider.step = rule.step
	slider.custom_minimum_size.y = 24
	slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	slider.tooltip_text = rule.title
	list.add_child(slider)
	var actions := HBoxContainer.new()
	list.add_child(actions)
	var amount := Label.new()
	amount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(amount)
	var apply := Button.new()
	apply.text = "Aplicar"
	actions.add_child(apply)
	var repeal := Button.new()
	repeal.text = "Derogar"
	actions.add_child(repeal)
	_rows[id] = {"status": status, "slider": slider, "amount": amount, "apply": apply, "repeal": repeal}
	slider.value_changed.connect(func(_value: float) -> void: _refresh_draft(id))
	apply.pressed.connect(func() -> void: _laws.apply(id, int(slider.value)))
	repeal.pressed.connect(_laws.repeal.bind(id))


func _refresh_row(id: String) -> void:
	var row: Dictionary = _rows[id]
	var rule: Dictionary = CityLaws.CATALOG[id]
	var active: Variant = _laws.active_value(id)
	row.status.text = "Derogada" if active == null else "Vigente · %s" % _format_value(active, rule.format)
	row.slider.set_value_no_signal(active if active != null else rule.min)
	row.repeal.disabled = active == null
	_refresh_draft(id)
	if row.apply.has_focus() or (row.repeal.has_focus() and row.repeal.disabled):
		row.slider.grab_focus()


func _refresh_draft(id: String) -> void:
	var row: Dictionary = _rows[id]
	var value := int(row.slider.value)
	row.amount.text = _format_value(value, CityLaws.CATALOG[id].format)
	row.apply.disabled = _laws.active_value(id) == value


static func _format_value(value: int, format: String) -> String:
	return Currency.format_amount(value) if format == "currency" else format % value
