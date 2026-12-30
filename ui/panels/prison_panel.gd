extends VBoxContainer

const Building := preload("res://buildings/building.gd")
const Currency := preload("res://world/economy/currency.gd")
const Prison := preload("res://buildings/prison.gd")

var _prison: Prison
var _city: Node
var _inmate_count := 0


func _ready() -> void:
	%SentencesToggle.toggled.connect(func(expanded: bool) -> void:
		%Inmates.visible = expanded
		_update_sentences_caption())
	%StaffCount.max_value = Prison.MAX_STAFF
	%StaffCount.value_changed.connect(func(value: float) -> void:
		if is_instance_valid(_prison) and is_instance_valid(_city):
			_city.set_prison_staff(_prison, roundi(value)))
	%StaffWage.value_changed.connect(func(value: float) -> void:
		if is_instance_valid(_prison):
			_prison.staff_wage = roundi(value * Currency.UNIT))


func refresh(prison: Prison, city: Node, wage: int) -> void:
	_prison = prison
	_city = city
	%StaffCount.set_value_no_signal(prison.requested_staff)
	%StaffWage.set_value_no_signal(float(wage) / Currency.UNIT)
	var rows := PackedStringArray()
	for resident: Building.Inhabitant in city._crime.imprisoned:
		if is_instance_valid(resident) and city._crime.imprisoned[resident].prison == prison:
			var sentence: Dictionary = city._crime.imprisoned[resident]
			var term := "Cadena perpetua" if int(sentence.until) == Building.Inhabitant.CriminalProfile.LIFE_SENTENCE \
				else "%d días" % resident.criminal_profile.days_in_prison_remaining
			rows.append("%s · %s" % [resident.full_name, term])
	_inmate_count = rows.size()
	_update_sentences_caption()
	%Inmates.text = "\n".join(rows) if not rows.is_empty() else "Sin personas en prisión"

func _update_sentences_caption() -> void:
	var arrow := "▾" if %SentencesToggle.button_pressed else "▸"
	%SentencesToggle.text = "%s Condenas restantes · %d" % [arrow, _inmate_count]
