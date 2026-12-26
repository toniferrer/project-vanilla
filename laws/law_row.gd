extends PanelContainer

signal draft_changed

const CityLaws := preload("res://laws/city_laws.gd")
const Currency := preload("res://world/economy/currency.gd")

var pending := false
var _id: String
var _laws: CityLaws
var _rule: Dictionary
@onready var _slider: HSlider = %Value
@onready var _editor: VBoxContainer = %Editor


func setup(laws: CityLaws, id: String, icon: Texture2D) -> void:
	_laws = laws
	_id = id
	_rule = CityLaws.CATALOG[id]
	%Icon.texture = icon
	%Title.text = _rule.title
	tooltip_text = _rule.description
	%Edit.tooltip_text = _rule.description
	%Description.text = _rule.description
	_slider.min_value = _rule.min
	_slider.max_value = _rule.max
	_slider.step = _rule.step
	_slider.visible = _rule.min != _rule.max
	if _rule.has("options"):
		_slider.tick_count = int(_rule.max) - int(_rule.min) + 1
		_slider.ticks_on_borders = true
	_slider.tooltip_text = _rule.title
	_slider.value_changed.connect(_refresh_draft.unbind(1))
	%Edit.pressed.connect(_set_editing.bind(true))
	%Discard.pressed.connect(reset)
	%Apply.pressed.connect(func() -> void: _laws.apply(_id, int(_slider.value)))
	%Repeal.pressed.connect(_laws.repeal.bind(id))
	reset()


func reset() -> void:
	var active: Variant = _laws.active_value(_id)
	var enabled := active != null
	%Status.text = "✓  Vigente" if enabled else "⊖  Derogada"
	%Status.theme_type_variation = &"LawActive" if enabled else &"StatLabel"
	%Edit.text = "Editar" if enabled else "Activar"
	%Repeal.visible = enabled
	%Amount.text = _format_value(active) if enabled else ""
	%Current.text = %Amount.text if enabled else "Derogada"
	_slider.set_value_no_signal(active if enabled else _rule.get("proposal", _rule.min))
	_set_editing(false)


func _set_editing(editing: bool) -> void:
	var focused := get_viewport().gui_get_focus_owner()
	_editor.visible = editing
	%Description.visible = editing
	%Edit.visible = not editing and _id != CityLaws.GOVERNMENT_TYPE
	%Amount.visible = not editing
	%Icon.visible = not editing
	_refresh_draft()
	if editing:
		if _slider.visible:
			_slider.grab_focus()
		else:
			%Apply.grab_focus()
	elif focused and is_ancestor_of(focused) and is_visible_in_tree():
		%Edit.grab_focus()


func _refresh_draft() -> void:
	var value := int(_slider.value)
	var changed: bool = _editor.visible and _laws.active_value(_id) != value
	%Proposal.text = _format_value(value)
	%Apply.disabled = not changed
	if changed != pending:
		pending = changed
		%Pending.visible = pending
		theme_type_variation = &"LawPending" if pending else &"CompactPanelInset"
		draft_changed.emit()


func _format_value(value: int) -> String:
	if _rule.has("options"):
		return str(_rule.options.get(value, value))
	if _rule.min == _rule.max:
		return _rule.format
	if _rule.format == "currency":
		return ("%.2f ç" % (float(value) / Currency.UNIT)).replace(".", ",")
	return _rule.format % value
