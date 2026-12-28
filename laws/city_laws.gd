extends RefCounted

signal changed(id: String)

const Currency := preload("res://world/economy/currency.gd")
const HOUSING_RENT := "housing_rent"
const INDUSTRIAL_RENT := "industrial_rent"
const COMMERCIAL_RENT := "commercial_rent"
const MINIMUM_WAGE := "minimum_wage"
const WEEKLY_REST := "weekly_rest"
const WORKING_AGE := "working_age"
const RETIREMENT_AGE := "retirement_age"
const MEN_WORK_BAN := "men_work_ban"
const WOMEN_WORK_BAN := "women_work_ban"
const ARRIVAL_SEX_RESTRICTION := "arrival_sex_restriction"
const DAILY_ARRIVAL_QUOTA := "daily_arrival_quota"
const WELCOME_BONUS := "welcome_bonus"
const ARRIVAL_CONFISCATION := "arrival_confiscation"
const PUBLIC_PENSION := "public_pension"
const CHILD_ALLOWANCE := "child_allowance"
const UNEMPLOYMENT_BENEFIT := "unemployment_benefit"
const UNIVERSAL_BASIC_INCOME := "universal_basic_income"
const SUSPEND_ARRIVALS := "suspend_arrivals"
const BIRTH_CONTROL := "birth_control"
const GOVERNMENT_TYPE := "government_type"
const MINOR_RENT_EXEMPTION := "minor_rent_exemption"
const SOCIAL_RENT_EXEMPTION := "social_rent_exemption"
const UNEMPLOYED_RENT_EXEMPTION := "unemployed_rent_exemption"
const RETIRED_RENT_EXEMPTION := "retired_rent_exemption"
const FOOD_IMPORT_DUTY := "food_import_duty"
const WAGE_TAX := "wage_tax"
const COMMERCIAL_SALES_TAX := "commercial_sales_tax"
const INDUSTRIAL_ENVIRONMENTAL_TAX := "industrial_environmental_tax"
const FOOD_SUBSIDY := "food_subsidy"
const GUARANTEED_FOOD_RATION := "guaranteed_food_ration"
const THEFT_PENALTY := "theft_penalty"
const ASSAULT_PENALTY := "assault_penalty"
const DEATH_PENALTY := "death_penalty"
const LEGACY_POLICE_FUNDING := "police_funding"
const POLICE_PATROL_QUOTA := "police_patrol_quota"
const POLICE_WAGE := "police_wage"
const GOVERNOR_HOUSE_BALANCE := "governor_house"
const PRISON_WAGES_BALANCE := "prison_wages"
const FUNERAL_WAGE := "funeral_wage"
const DEFAULT_FUNERAL_WAGE := 5 * Currency.UNIT
const DEFAULT_POLICE_PATROL_QUOTA := 2
const DEFAULT_POLICE_WAGE := 5 * Currency.UNIT
const MAX_POLICE_WAGE := 20 * Currency.UNIT
const DICTATORSHIP := 1
const DEFAULT_WORKING_AGE := 6
const NO_RETIREMENT_AGE := -1
# Coinciden con Building.Inhabitant.Sex; las prohibiciones usan marcas de bits.
const SEX_MAN := 0
const SEX_WOMAN := 1
const WORK_BAN_MAN := 1
const WORK_BAN_WOMAN := 2
const DEFAULT_RENT := Currency.UNIT
const MAX_RENT := 5 * Currency.UNIT
const MAX_MINIMUM_WAGE := 20 * Currency.UNIT
const MAX_PUBLIC_PENSION := 20 * Currency.UNIT
const MAX_DAILY_FAMILY_BENEFIT := 20 * Currency.UNIT
const RENT_LAWS := [HOUSING_RENT, INDUSTRIAL_RENT, COMMERCIAL_RENT]
const BALANCE_LABELS := {
	HOUSING_RENT: "Alquiler de vivienda",
	INDUSTRIAL_RENT: "Alquiler de industria",
	COMMERCIAL_RENT: "Alquiler de comercio",
	MINOR_RENT_EXEMPTION: "Alquiler no cobrado (menores)",
	SOCIAL_RENT_EXEMPTION: "Alquiler no cobrado (saldo negativo)",
	UNEMPLOYED_RENT_EXEMPTION: "Alquiler no cobrado (desempleados)",
	RETIRED_RENT_EXEMPTION: "Alquiler no cobrado (jubilados)",
	FOOD_IMPORT_DUTY: "Arancel a la comida importada",
	WAGE_TAX: "Impuesto sobre salarios",
	COMMERCIAL_SALES_TAX: "Impuesto sobre ventas comerciales",
	INDUSTRIAL_ENVIRONMENTAL_TAX: "Tasa ambiental industrial",
	FOOD_SUBSIDY: "Bonificación de comida",
	GUARANTEED_FOOD_RATION: "Raciones alimentarias garantizadas",
	PUBLIC_PENSION: "Pensiones públicas",
	CHILD_ALLOWANCE: "Ayudas por menor",
	UNEMPLOYMENT_BENEFIT: "Prestaciones por desempleo",
	UNIVERSAL_BASIC_INCOME: "Renta básica universal",
	POLICE_WAGE: "Sueldos de la policía",
	GOVERNOR_HOUSE_BALANCE: "Casa del gobernador",
	PRISON_WAGES_BALANCE: "Sueldos de cárceles",
	FUNERAL_WAGE: "Sueldos funerarios",
	WELCOME_BONUS: "Bonos de acogida",
	ARRIVAL_CONFISCATION: "Expropiación en frontera",
}
const CATALOG := {
	THEFT_PENALTY: {
		"scope": "security",
		"title": "Pena por robo", "description": "Días de cárcel por robo o atraco. Si se deroga, se cierra el incidente sin sanción.",
		"min": 0, "max": 30, "step": 1, "format": "%d días", "initial": null,
	},
	ASSAULT_PENALTY: {
		"scope": "security",
		"title": "Pena por agresión", "description": "Días de cárcel por agresión o asesinato.",
		"min": 0, "max": 100, "step": 1, "format": "%d días", "initial": null,
	},
	DEATH_PENALTY: {
		"scope": "security",
		"title": "Pena de muerte", "description": "Se aplica al autor detenido por un asesinato consumado.",
		"min": 1, "max": 1, "step": 1, "format": "Pena de muerte activa", "initial": null,
	},
	POLICE_PATROL_QUOTA: {
		"scope": "security",
		"title": "Policías destinados a patrullar",
		"description": "Máximo de policías que pueden patrullar a la vez por módulo de comisaría.",
		"min": 0, "max": 4, "step": 1, "format": "%d por módulo", "initial": DEFAULT_POLICE_PATROL_QUOTA,
	},
	POLICE_WAGE: {
		"scope": "security",
		"title": "Sueldo policial por turno",
		"description": "Sueldo bruto por turno completado. Se respeta el salario mínimo general. Si se deroga, se vuelve al sueldo base ajustado por inflación.",
		"min": 0, "max": MAX_POLICE_WAGE, "step": 1, "format": "currency", "initial": DEFAULT_POLICE_WAGE,
	},
	FUNERAL_WAGE: {
		"scope": "health",
		"title": "Sueldo funerario",
		"description": "Sueldo municipal por turno completado. Se respeta el salario mínimo general. Si se deroga, se usa la base de 5 ç ajustada por inflación.",
		"min": 0, "max": 20 * Currency.UNIT, "step": 1, "format": "currency", "initial": DEFAULT_FUNERAL_WAGE,
	},
	MINOR_RENT_EXEMPTION: {
		"scope": "rent",
		"title": "Exención de alquiler para menores", "description": "Los menores de 18 años quedan exentos del alquiler de vivienda.",
		"min": 1, "max": 1, "step": 1, "format": "Menores exentos", "initial": null,
	},
	SOCIAL_RENT_EXEMPTION: {
		"scope": "rent",
		"title": "Alquiler social por saldo negativo",
		"description": "En cada cobro, el residente cuya familia tenga saldo negativo queda exento del alquiler de vivienda.",
		"min": 1, "max": 1, "step": 1, "format": "Saldo negativo exento", "initial": null,
	},
	UNEMPLOYED_RENT_EXEMPTION: {
		"scope": "rent",
		"title": "Exención de alquiler para desempleados",
		"description": "Quedan exentos los residentes en edad laboral sin puesto, incluso si una ley les prohíbe trabajar. Excluye encarcelados y quienes salen de la ciudad.",
		"min": 1, "max": 1, "step": 1, "format": "Desempleados exentos", "initial": null,
	},
	RETIRED_RENT_EXEMPTION: {
		"scope": "rent",
		"title": "Exención de alquiler para jubilados",
		"description": "Quedan exentos los residentes que han alcanzado la edad de jubilación vigente. Requiere una edad de jubilación activa.",
		"min": 1, "max": 1, "step": 1, "format": "Jubilados exentos", "initial": null,
	},
	FOOD_IMPORT_DUTY: {
		"scope": "commerce",
		"title": "Arancel a la comida importada", "description": "El comercio paga al ayuntamiento un porcentaje sobre el coste de los alimentos que importa.",
		"min": 0, "max": 100, "step": 1, "format": "%d %%", "initial": null, "proposal": 10,
	},
	WAGE_TAX: {
		"scope": "tax",
		"title": "Impuesto sobre salarios", "description": "El ayuntamiento retiene un porcentaje del sueldo bruto de cada turno completado.",
		"min": 0, "max": 100, "step": 1, "format": "%d %%", "initial": null, "proposal": 10,
	},
	COMMERCIAL_SALES_TAX: {
		"scope": "tax",
		"title": "Impuesto sobre ventas comerciales",
		"description": "Cada comercio paga al ayuntamiento un porcentaje de sus ingresos brutos por ventas al cierre diario.",
		"min": 0, "max": 100, "step": 1, "format": "%d %%", "initial": null, "proposal": 10,
	},
	INDUSTRIAL_ENVIRONMENTAL_TAX: {
		"scope": "tax",
		"title": "Tasa ambiental industrial",
		"description": "Cada industria paga al ayuntamiento el importe fijado por unidad producida al cierre diario. Puede dejar su saldo en negativo.",
		"min": 0, "max": Currency.UNIT, "step": 1, "format": "currency", "initial": null, "proposal": 10,
	},
	FOOD_SUBSIDY: {
		"scope": "food",
		"title": "Bonificación en la compra de comida", "description": "El ayuntamiento paga un porcentaje del precio de la comida que compra la familia.",
		"min": 0, "max": 100, "step": 1, "format": "%d %%", "initial": null, "proposal": 25,
	},
	GUARANTEED_FOOD_RATION: {
		"scope": "food",
		"title": "Ración alimentaria garantizada",
		"description": "El ayuntamiento añade al cierre el número fijado de unidades (0–2) por residente al stock familiar o a la despensa del gobernador, a su coste indexado. Excluye encarcelados y quienes salen de la ciudad.",
		"min": 0, "max": 2, "step": 1, "format": "%d ud./día", "initial": null, "proposal": 1,
	},
	GOVERNMENT_TYPE: {
		"scope": "government",
		"title": "Tipo de gobierno", "description": "Forma de gobierno vigente en la ciudad.",
		"min": DICTATORSHIP, "max": DICTATORSHIP, "step": 1,
		"format": "Dictadura", "initial": DICTATORSHIP,
	},
	WEEKLY_REST: {
		"scope": "work",
		"title": "Días libres semanales",
		"description": "Descanso pagado por turno. Los cambios se aplican el lunes siguiente.",
		"min": 1, "max": 3, "step": 1, "format": "%d", "initial": 1,
		"options": {1: "1 día", 2: "2 días", 3: "3 días"},
	},
	WORKING_AGE: {
		"scope": "work",
		"title": "Edad legal para trabajar", "description": "Edad mínima para trabajar. Si se deroga, se puede trabajar a cualquier edad.",
		"min": 0, "max": 100, "step": 1, "format": "%d años", "initial": DEFAULT_WORKING_AGE,
	},
	RETIREMENT_AGE: {
		"scope": "work",
		"title": "Edad de jubilación", "description": "A partir de esta edad se libera el puesto de trabajo al terminar el turno en curso.",
		"min": 0, "max": 100, "step": 1, "format": "%d años", "initial": null, "proposal": 65,
	},
	WOMEN_WORK_BAN: {
		"scope": "work",
		"title": "Las mujeres no pueden trabajar",
		"description": "Al activarla se cancelan los empleos y trayectos al trabajo de las mujeres. Al derogarla pueden volver a buscar empleo.",
		"min": 1, "max": 1, "step": 1, "format": "Prohibición vigente", "initial": null,
	},
	MEN_WORK_BAN: {
		"scope": "work",
		"title": "Los hombres no pueden trabajar",
		"description": "Al activarla se cancelan los empleos y trayectos al trabajo de los hombres. Al derogarla pueden volver a buscar empleo.",
		"min": 1, "max": 1, "step": 1, "format": "Prohibición vigente", "initial": null,
	},
	PUBLIC_PENSION: {
		"scope": "social",
		"title": "Pensión pública de jubilación", "description": "Importe diario por jubilado a cargo del ayuntamiento. Requiere una edad de jubilación vigente.",
		"min": 0, "max": MAX_PUBLIC_PENSION, "step": 1, "format": "currency", "initial": null, "proposal": 2 * Currency.UNIT,
	},
	CHILD_ALLOWANCE: {
		"scope": "social",
		"title": "Ayuda por menor",
		"description": "Importe diario por menor de 18 años abonado al saldo de su familia por el ayuntamiento al cierre.",
		"min": 0, "max": MAX_DAILY_FAMILY_BENEFIT, "step": 1, "format": "currency", "initial": null, "proposal": Currency.UNIT,
	},
	UNEMPLOYMENT_BENEFIT: {
		"scope": "social",
		"title": "Prestación por desempleo",
		"description": "Importe diario por residente en edad laboral y sin puesto asignado, incluso si una ley le prohíbe trabajar. Excluye encarcelados y quienes salen de la ciudad.",
		"min": 0, "max": MAX_DAILY_FAMILY_BENEFIT, "step": 1, "format": "currency", "initial": null, "proposal": Currency.UNIT,
	},
	UNIVERSAL_BASIC_INCOME: {
		"scope": "social",
		"title": "Renta básica universal",
		"description": "Importe diario por residente que no esté saliendo de la ciudad, incluidos menores y encarcelados. Se abona a su familia y se acumula con otras ayudas.",
		"min": 0, "max": MAX_DAILY_FAMILY_BENEFIT, "step": 1, "format": "currency", "initial": null, "proposal": Currency.UNIT,
	},
	SUSPEND_ARRIVALS: {
		"scope": "immigration",
		"title": "Suspensión de nuevas llegadas", "description": "Pausa las nuevas entradas. Quienes ya van de camino pueden ocupar su plaza reservada.",
		"min": 1, "max": 1, "step": 1, "format": "Llegadas suspendidas", "initial": null,
	},
	ARRIVAL_SEX_RESTRICTION: {
		"scope": "immigration",
		"title": "Acceso fronterizo por sexo",
		"description": "En las nuevas llegadas solo se admiten personas del sexo seleccionado; se rechaza la familia si no queda un adulto admitido. Quienes ya están en camino terminan de entrar.",
		"min": SEX_MAN, "max": SEX_WOMAN, "step": 1, "format": "%d", "initial": null, "proposal": SEX_MAN,
		"options": {SEX_MAN: "Solo hombres", SEX_WOMAN: "Solo mujeres"},
	},
	DAILY_ARRIVAL_QUOTA: {
		"scope": "immigration", "title": "Cupo diario de entrada",
		"description": "Máximo de personas admitidas por día. La familia entra junta si cabe en el cupo. Una reserva cancelada el mismo día libera su cupo.",
		"min": 0, "max": 100, "step": 1, "format": "%d personas/día", "initial": null, "proposal": 10,
	},
	WELCOME_BONUS: {
		"scope": "immigration", "title": "Bono de acogida",
		"description": "Pago único del ayuntamiento a cada familia del exterior cuando se instala en su vivienda.",
		"min": 0, "max": 100 * Currency.UNIT, "step": 1, "format": "currency", "initial": null, "proposal": 10 * Currency.UNIT,
	},
	ARRIVAL_CONFISCATION: {
		"scope": "immigration", "title": "Expropiación en frontera",
		"description": "Al admitir a una nueva familia, el ayuntamiento recibe todo el dinero que trae. El bono de acogida se liquida aparte al instalarse.",
		"min": 1, "max": 1, "step": 1, "format": "Expropiación activa", "initial": null,
	},
	BIRTH_CONTROL: {
		"scope": "population",
		"title": "Control natal", "description": "Control natal activo: no se producen nacimientos.",
		"min": 1, "max": 1, "step": 1, "format": "Control natal activo", "initial": null,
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
		"title": "Salario mínimo", "description": "Importe mínimo por turno completado en industrias, comercios, comisarías y cementerios.",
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


func police_patrol_quota() -> int:
	return int(_active.get(POLICE_PATROL_QUOTA, 0))


func apply(id: String, value: int) -> void:
	if _valid_value(id, value) and _active.get(id) != value:
		_active[id] = value
		changed.emit(id)


func repeal(id: String) -> void:
	if id != GOVERNMENT_TYPE and _active.erase(id):
		changed.emit(id)


func working_age() -> int:
	return int(_active.get(WORKING_AGE, 0))


func retirement_age() -> int:
	return saved_retirement_age(_active)


func work_bans() -> int:
	return saved_work_bans(_active)


static func saved_work_bans(state: Dictionary) -> int:
	var bans := 0
	if state.get(MEN_WORK_BAN) != null:
		bans = bans | WORK_BAN_MAN
	if state.get(WOMEN_WORK_BAN) != null:
		bans = bans | WORK_BAN_WOMAN
	return bans


static func saved_retirement_age(state: Dictionary) -> int:
	return int(state.get(RETIREMENT_AGE, NO_RETIREMENT_AGE))


static func saved_working_age(state: Dictionary) -> int:
	var value: Variant = state.get(WORKING_AGE, DEFAULT_WORKING_AGE)
	return 0 if value == null else int(value)


func save_state() -> Dictionary:
	var state := _active.duplicate()
	# El valor nulo distingue una derogación de una partida anterior a la ley.
	for id in [WEEKLY_REST, WORKING_AGE, POLICE_PATROL_QUOTA, POLICE_WAGE, FUNERAL_WAGE]:
		if not state.has(id):
			state[id] = null
	return state


func restore_city(city: Dictionary) -> void:
	_active.clear()
	_active[WEEKLY_REST] = CATALOG[WEEKLY_REST].initial
	_active[WORKING_AGE] = DEFAULT_WORKING_AGE
	_active[GOVERNMENT_TYPE] = DICTATORSHIP
	_active[POLICE_PATROL_QUOTA] = DEFAULT_POLICE_PATROL_QUOTA
	_active[POLICE_WAGE] = DEFAULT_POLICE_WAGE
	_active[FUNERAL_WAGE] = DEFAULT_FUNERAL_WAGE
	if city.has("laws"):
		for id in city.laws:
			if id == LEGACY_POLICE_FUNDING:
				continue
			if city.laws[id] == null:
				_active.erase(id)
			else:
				_active[id] = int(city.laws[id])
		if not city.laws.has(POLICE_PATROL_QUOTA) and city.laws.has(LEGACY_POLICE_FUNDING):
			var funding: Variant = city.laws[LEGACY_POLICE_FUNDING]
			if funding == null:
				_active.erase(POLICE_PATROL_QUOTA)
			else:
				_active[POLICE_PATROL_QUOTA] = ceili(float(funding) / 25.0)
	else:
		_active[HOUSING_RENT] = int(city.rent)
		_active[INDUSTRIAL_RENT] = int(city.rent)


static func valid_state(state: Variant) -> bool:
	if not state is Dictionary:
		return false
	for id in state:
		if id in [WEEKLY_REST, WORKING_AGE, POLICE_PATROL_QUOTA, POLICE_WAGE, FUNERAL_WAGE, LEGACY_POLICE_FUNDING] and state[id] == null:
			continue
		if id == LEGACY_POLICE_FUNDING:
			var funding: Variant = state[id]
			if not (funding is int or funding is float) or funding < 0 or funding > 100 or fmod(funding, 5) != 0:
				return false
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
