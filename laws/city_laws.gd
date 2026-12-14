extends RefCounted

signal changed(id: String)

const Currency := preload("res://world/economy/currency.gd")
const HOUSING_RENT := "housing_rent"
const INDUSTRIAL_RENT := "industrial_rent"
const COMMERCIAL_RENT := "commercial_rent"
const MINIMUM_WAGE := "minimum_wage"
const WORKING_AGE := "working_age"
const DEFAULT_WORKING_AGE := 6
const DEFAULT_RENT := Currency.UNIT
const MAX_RENT := 5 * Currency.UNIT
const MAX_MINIMUM_WAGE := 20 * Currency.UNIT
const CATALOG := {
	WORKING_AGE: {
		"scope": "work",
		"title": "Edad legal para trabajar", "description": "Edad mínima para trabajar. Si se deroga, se puede trabajar a cualquier edad.",
		"min": 0, "max": 100, "step": 1, "format": "%d años", "initial": DEFAULT_WORKING_AGE,
	},
	HOUSING_RENT: {
		"scope": "rent",
		"title": "Alquiler de vivienda", "description": "Importe diario por habitante.",
		"min": 0, "max": MAX_RENT, "step": 1, "format": "currency", "initial": DEFAULT_RENT,
	},
	INDUSTRIAL_RENT: {
		"scope": "rent",
		"title": "Alquiler de industria", "description": "Importe diario por módulo industrial.",
		"min": 0, "max": MAX_RENT, "step": 1, "format": "currency", "initial": DEFAULT_RENT,
	},
	COMMERCIAL_RENT: {
		"scope": "rent",
		"title": "Alquiler de comercio", "description": "Importe diario por módulo comercial.",
		"min": 0, "max": MAX_RENT, "step": 1, "format": "currency", "initial": null,
	},
	MINIMUM_WAGE: {
		"scope": "work",
		"title": "Salario mínimo", "description": "Importe mínimo que industrias y comercios pagan por turno completado.",
		"min": 0, "max": MAX_MINIMUM_WAGE, "step": 1, "format": "currency", "initial": null,
	},
}

var _active: Dictionary = {}


func _init() -> void:
	for id in CATALOG:
		if CATALOG[id].initial != null:
			_active[id] = CATALOG[id].initial


func active_value(id: String) -> Variant:
	return _active.get(id)


func apply(id: String, value: int) -> void:
	if _valid_value(id, value) and _active.get(id) != value:
		_active[id] = value
		changed.emit(id)


func repeal(id: String) -> void:
	if _active.erase(id):
		changed.emit(id)


func working_age() -> int:
	return int(_active.get(WORKING_AGE, 0))


static func saved_working_age(state: Dictionary) -> int:
	var value: Variant = state.get(WORKING_AGE, DEFAULT_WORKING_AGE)
	return 0 if value == null else int(value)


func save_state() -> Dictionary:
	var state := _active.duplicate()
	# El valor nulo distingue una derogación de una partida anterior a la ley.
	if not state.has(WORKING_AGE):
		state[WORKING_AGE] = null
	return state


func restore_city(city: Dictionary) -> void:
	_active.clear()
	_active[WORKING_AGE] = DEFAULT_WORKING_AGE
	if city.has("laws"):
		for id in city.laws:
			if id == WORKING_AGE and city.laws[id] == null:
				_active.erase(id)
			else:
				_active[id] = int(city.laws[id])
	else:
		_active[HOUSING_RENT] = int(city.rent)
		_active[INDUSTRIAL_RENT] = int(city.rent)


static func valid_state(state: Variant) -> bool:
	if not state is Dictionary:
		return false
	for id in state:
		if id == WORKING_AGE and state[id] == null:
			continue
		if not id is String or not _valid_value(id, state[id]):
			return false
	return true


static func _valid_value(id: String, value: Variant) -> bool:
	if not CATALOG.has(id) or not (value is int or value is float):
		return false
	var rule: Dictionary = CATALOG[id]
	return value >= rule.min and value <= rule.max and value == floorf(value) \
		and (int(value) - int(rule.min)) % int(rule.step) == 0
