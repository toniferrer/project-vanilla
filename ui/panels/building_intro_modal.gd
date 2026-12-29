extends Control

signal closed
signal action_requested(action_id: String)

var _action_id := ""

@onready var _title: Label = %Title
@onready var _description: Label = %Description
@onready var _features: Label = %Features
@onready var _action_button: Button = %ActionButton
@onready var _close_button: Button = %CloseButton


func _ready() -> void:
	hide()
	_action_button.pressed.connect(_on_action_pressed)
	_close_button.pressed.connect(dismiss)


func open(title: String, description: String, features: Array[String],
		action_label: String, action_id: String) -> void:
	_title.text = title
	_description.text = description
	_features.text = "\n".join(features.map(func(item: String) -> String: return "• " + item))
	_action_id = action_id
	_action_button.text = action_label
	_action_button.visible = not action_label.is_empty() and not action_id.is_empty()
	show()
	_close_button.grab_focus()


func dismiss() -> bool:
	if not visible:
		return false
	hide()
	_action_id = ""
	closed.emit()
	return true


func covers_pointer(viewport_position: Vector2) -> bool:
	return visible and $Panel.get_global_rect().has_point(viewport_position)


func _on_action_pressed() -> void:
	var id := _action_id
	dismiss()
	if not id.is_empty():
		action_requested.emit(id)
