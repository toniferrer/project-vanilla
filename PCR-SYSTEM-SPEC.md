# Especificación Técnica: Sistema de Criminalidad y Seguridad
## ProjectVanilla — Documento para implementación

---

## 1. Resumen Ejecutivo

Añadir un sistema de criminalidad donde los habitantes pueden cometer delitos reales contra otros habitantes y edificios. El jugador puede prevenirlos construyendo infraestructuras de seguridad y promulgando leyes. El sistema debe ser **computacionalmente barato**: los cálculos pesados se hacen por intervalos, no por frame.

---

## 2. Sistemas Existentes Relevantes (NO modificar su comportamiento)

| Sistema | Archivo | Uso en este feature |
|---------|---------|---------------------|
| Habitantes | `inhabitants/inhabitant.gd` | Añadir estado delincuente, índice criminal |
| Familias | Gestionado en `inhabitant.gd` | Saldo familiar como botín de robos |
| Edificios | `buildings/building.gd`, `building_module.tscn` | Nuevos tipos: Comisaría, Cárcel. Mejoras de seguridad |
| Banco Central | `buildings/central_bank.gd` | Objetivo de atracos, reservar oro/euros |
| Economía | `world/economy/city_economy.gd` | Multas, gastos de seguridad, reservas |
| Leyes | `laws/city_laws.gd` | Nuevas leyes de seguridad y penas |
| Rutas | `world/transport/navigation/resident_routes.gd` | Los delincuentes usan las mismas rutas |
| Guardado | `saves/city_snapshot.gd`, `save_games.gd` | Persistir estado delincuente |
| UI | `ui/game_ui.gd`, `ui/panels/` | Panel de seguridad, notificaciones |
| Bienestar | `world/map.gd` | Afectado por criminalidad |

---

## 3. Nuevos Archivos a Crear

```
project-vanilla/
├── crime/
│   ├── crime_system.gd          # Coordinador principal del sistema
│   ├── criminal_profile.gd      # Datos de un delincuente (Resource)
│   ├── crime.gd                 # Definición de un delito (Resource)
│   ├── security_manager.gd      # Calcula seguridad de edificios
│   └── police_manager.gd        # Gestiona policías y persecuciones
├── buildings/
│   ├── police_station.gd        # Edificio Comisaría
│   ├── prison.gd                # Edificio Cárcel
│   ├── security_camera.gd       # Módulo Cámara de vigilancia
│   ├── security_fence.gd        # Módulo Valla de seguridad
│   └── security_light.gd        # Módulo Foco de seguridad
├── ui/
│   ├── security_overlay.gd      # Vista de mapa de seguridad por colores (overlay)
│   └── panels/
│       ├── security_panel.tscn  # Panel de estadísticas de seguridad
│       ├── security_panel.gd
│       ├── prison_panel.tscn    # Panel de gestión de cárcel
│       └── prison_panel.gd
└── laws/
	└── (añadir leyes en city_laws.gd existente)
```

---

## 4. Estructura de Datos

### 4.1 CriminalProfile (Resource)
Se añade como propiedad en `inhabitant.gd`:

```gdscript
# inhabitants/inhabitant.gd — añadir:
var criminal_profile: CriminalProfile = null  # null si no es delincuente
```

```gdscript
# crime/criminal_profile.gd
class_name CriminalProfile
extends Resource

# Índice de criminalidad 0-100. Se recalcula cada día, no cada frame.
var criminal_index: float = 0.0

# Habilidad criminal 0-200. Aleatoria al nacer, mejora con delitos cometidos.
var skill: float = 0.0

# Estado actual
enum State { NONE, POTENTIAL, ACTIVE, FLEEING, ARRESTED, IN_PRISON, REHABILITATED }
var state: State = State.NONE

# Delito que está planeando/ejecutando ahora (null si no hay)
var current_crime: Crime = null

# Historia
have_committed_crimes: bool = false
var crimes_committed: int = 0
var times_arrested: int = 0
var days_in_prison_remaining: int = 0

# Objetivo actual del delito (referencia débil para no bloquear liberación)
var target_building_id: int = -1   # ID del edificio objetivo
var target_inhabitant_id: int = -1 # ID del habitante objetivo (para robos a personas)

# Control de rendimiento: cuándo fue la última vez que se evaluó
var last_evaluation_day: int = -1
```

### 4.2 Crime (Resource)

```gdscript
# crime/crime.gd
class_name Crime
extends Resource

enum Type { THEFT_HOME, THEFT_SHOP, THEFT_INDUSTRY, BANK_ROBBERY, ASSAULT, MURDER, VANDALISM }

var type: Type
var perpetrator_id: int = -1       # ID del habitante delincuente
var victim_id: int = -1            # ID del habitante víctima (-1 si es edificio)
var building_id: int = -1          # ID del edificio afectado (-1 si es persona)
var loot_amount: int = 0           # Cantidad robada en centésimas de ç
var success: bool = false
var day: int = 0
var hour: int = 0
var witnessed: bool = false        # Si algún policía/lo vio cometerse
```

### 4.3 Estados del Delincuente

```
NONE → POTENTIAL → ACTIVE → (éxito) → NONE/POTENTIAL
					│           (fracaso) → FLEEING → ARRESTED → IN_PRISON → REHABILITATED
					└──────────→ FLEEING (si huye)
```

---

## 5. Mecánicas Detalladas

### 5.1 Cálculo del Índice de Criminalidad

**Frecuencia**: Una vez al día (al cierre diario, en `daily_accounts.gd` o nuevo `crime_system.gd`).

**NO calcular por frame.** Usar un temporizador diario.

```gdscript
# crime/crime_system.gd
function _calculate_daily_criminal_index() -> void:
	var inhabitants: Array = map.get_inhabitants()
	for inhabitant in inhabitants:
		if inhabitant.is_child():
			continue  # Los menores no delinquen
		
		var profile: CriminalProfile = inhabitant.criminal_profile
		if profile == null:
			profile = CriminalProfile.new()
			profile.skill = randf_range(10.0, 80.0)  # Habilidad base aleatoria
			inhabitant.criminal_profile = profile
		
		var index: float = 0.0
		
		# Factor 1: Saldo familiar negativo
		var family_balance: int = inhabitant.get_family_balance()
		if family_balance < 0:
			index += min(30.0, abs(family_balance) / 100.0)  # Máx +30
		
		# Factor 2: Desempleo prolongado
		if not inhabitant.has_job():
			index += min(25.0, inhabitant.days_unemployed * 2.0)  # Máx +25
		
		# Factor 3: Hambre (stock de comida familiar en 0)
		if inhabitant.get_family_food_stock() <= 0:
			index += 20.0
		
		# Factor 4: Desigualdad (si el PIB per cápita es alto pero él es pobre)
		var gini: float = map.city_economy.get_inequality_index()
		if gini > 0.5 and family_balance < 0:
			index += 15.0
		
		# Factor 5: Zona sin cobertura policial
		if not police_manager.is_zone_covered(inhabitant.get_home_position()):
			index += 10.0
		
		# Factor 6: Leyes laxas (sin pena por robo configurada)
		if city_laws.active_value("theft_penalty") == null:
			index += 10.0
		
		# Factor 7: Reincidencia (si ya fue delincuente)
		if profile.times_arrested > 0:
			index += 5.0 * profile.times_arrested  # Máx +15
		
		# Factor 8: Bienestar bajo
		if inhabitant.wellbeing < 30.0:
			index += 10.0
		
		profile.criminal_index = clamp(index, 0.0, 100.0)
		
		# Transición de estado
		_update_criminal_state(inhabitant, profile)
```

### 5.2 Transición de Estados

```gdscript
# crime/crime_system.gd
function _update_criminal_state(inhabitant, profile: CriminalProfile) -> void:
	match profile.state:
		CriminalProfile.State.NONE:
			if profile.criminal_index >= 70.0:
				profile.state = CriminalProfile.State.POTENTIAL
				
		CriminalProfile.State.POTENTIAL:
			if profile.criminal_index < 50.0:
				profile.state = CriminalProfile.State.NONE
			elif profile.criminal_index >= 70.0:
				# Decidir si cometre un delito HOY
				# Solo se evalúa una vez al día por habitante
				if randf() < (profile.criminal_index - 60.0) / 100.0:
					_plan_crime(inhabitant, profile)
```

### 5.3 Planificación de Delitos

**Clave de rendimiento**: Solo un número limitado de delincuentes pueden estar activos simultáneamente.

```gdscript
# crime/crime_system.gd
const MAX_ACTIVE_CRIMINALS: int = 5  # Ajustable según rendimiento

var active_criminals: Array[int] = []  # IDs de habitantes delincuentes activos

function _plan_crime(inhabitant, profile: CriminalProfile) -> void:
	# Límite de delincuentes activos simultáneos
	if active_criminals.size() >= MAX_ACTIVE_CRIMINALS:
		return
	
	# Elegir tipo de delito según perfil y oportunidad
	var crime_type: Crime.Type = _choose_crime_type(inhabitant, profile)
	if crime_type == Crime.Type.NONE:
		return
	
	var crime: Crime = Crime.new()
	crime.type = crime_type
	crime.perpetrator_id = inhabitant.id
	crime.day = map.current_day
	crime.hour = map.current_hour
	
	# Buscar objetivo
	var target = _find_crime_target(inhabitant, crime_type)
	if target == null:
		return
	
	if target is Building:
		crime.building_id = target.id
	else:
		crime.victim_id = target.id
	
	profile.current_crime = crime
	profile.state = CriminalProfile.State.ACTIVE
	active_criminals.append(inhabitant.id)
	
	# El delincuente cambia su rutina: en vez de ir al trabajo/ocio, va al objetivo
	_redirect_inhabitant_to_crime(inhabitant, target)
```

### 5.4 Selección de Objetivo

```gdscript
# crime/crime_system.gd
function _find_crime_target(inhabitant, crime_type: Crime.Type):
	match crime_type:
		Crime.Type.THEFT_HOME:
			# Buscar vivienda cercana con moradores ausentes y saldo positivo
			return _find_vulnerable_home(inhabitant)
			
		Crime.Type.THEFT_SHOP:
			# Buscar comercio abierto con saldo/existencias
			return _find_vulnerable_shop(inhabitant)
			
		Crime.Type.BANK_ROBBERY:
			# Solo si hay Banco Central y el delincuente tiene skill >= 100
			if inhabitant.criminal_profile.skill < 100.0:
				return null
			return _find_central_bank()
			
		Crime.Type.ASSAULT, Crime.Type.MURDER:
			# Requiere tener una víctima específica (venganza o robo violento)
			return _find_personal_victim(inhabitant)
```

### 5.5 Ejecución del Delito

Cuando el delincuente llega al objetivo (usando el sistema de rutas existente):

```gdscript
# crime/crime_system.gd
function _execute_crime(inhabitant, profile: CriminalProfile) -> void:
	var crime: Crime = profile.current_crime
	if crime == null:
		return
	
	# Calcular seguridad del objetivo
	var security: float = 0.0
	if crime.building_id >= 0:
		var building = map.get_building_by_id(crime.building_id)
		security = security_manager.get_building_security(building)
	else:
		# Víctima persona: seguridad basada en zona policial
		var victim = map.get_inhabitant_by_id(crime.victim_id)
		security = 20.0  # Base
		if police_manager.is_zone_covered(victim.position):
			security += 40.0
	
	# Comparar habilidad vs seguridad
	var success_chance: float = clamp(
		(profile.skill - security) / 100.0 + 0.5,  # Base 50% si iguales
		0.05,  # Mín 5%
		0.95   # Máx 95%
	)
	
	crime.success = randf() < success_chance
	
	if crime.success:
		_apply_crime_success(inhabitant, crime)
	else:
		_apply_crime_failure(inhabitant, crime)
	
	# Registrar delito
	crime_system.register_crime(crime)
	
	# Limpiar estado
	profile.current_crime = null
	profile.state = CriminalProfile.State.POTENTIAL
	active_criminals.erase(inhabitant.id)
	
	# El delincuente vuelve a su rutina normal
	_return_to_normal_routine(inhabitant)
```

### 5.6 Consecuencias de Delitos Exitosos

```gdscript
# crime/crime_system.gd
function _apply_crime_success(inhabitant, crime: Crime) -> void:
	match crime.type:
		Crime.Type.THEFT_HOME:
			var victim = map.get_inhabitant_by_id(crime.victim_id)
			var stolen: int = int(victim.get_family_balance() * randf_range(0.3, 0.5))
			victim.add_family_balance(-stolen)
			inhabitant.add_family_balance(stolen)
			crime.loot_amount = stolen
			# La víctima pierde bienestar
			victim.wellbeing -= 20.0
			# Notificación
			notifications.show_crime_alert("Robo en vivienda", victim.get_home_address())
			
		Crime.Type.BANK_ROBBERY:
			var bank = map.get_building_by_id(crime.building_id)
			var stolen: int = int(bank.get_reserves_value() * 0.2)  # 20% de reservas
			bank.remove_reserves(stolen)
			inhabitant.add_family_balance(stolen)
			crime.loot_amount = stolen
			notifications.show_crime_alert("¡Atraco al Banco Central!", "Banco Central")
			# Alarma global: todos los policías van al banco
			police_manager.trigger_alarm(crime.building_id)
			
		Crime.Type.MURDER:
			var victim = map.get_inhabitant_by_id(crime.victim_id)
			victim.die()  # Muerte permanente
			crime.loot_amount = 0
			notifications.show_crime_alert("Asesinato", victim.get_name())
			# La familia de la víctima pierde bienestar masivo
			victim.family_wellbeing_shock(-50.0)
```

### 5.7 Sistema de Seguridad de Edificios

```gdscript
# crime/security_manager.gd
class_name SecurityManager
extends Node

# Caché de seguridad por edificio. Se recalcula solo cuando cambia algo.
var _security_cache: Dictionary = {}  # building_id -> float

func get_building_security(building: Building) -> float:
	if _security_cache.has(building.id):
		return _security_cache[building.id]
	
	var security: float = _calculate_security(building)
	_security_cache[building.id] = security
	return security

func _calculate_security(building: Building) -> float:
	var security: float = 10.0  # Base
	
	# Tipo de edificio
	match building.type:
		"central_bank":
			security += 20.0
		"commercial":
			security += 5.0
		"industrial":
			security += 5.0
		"residential":
			security += 0.0
	
	# Módulos de seguridad adyacentes (vallas, cámaras, focos)
	security += _count_adjacent_security_modules(building) * 10.0
	
	# Mejoras aplicadas al edificio
	security += building.security_upgrades.get_total_bonus()
	
	# Cobertura policial de la zona
	if police_manager.is_zone_covered(building.get_center_position()):
		security += 25.0
	
	return clamp(security, 0.0, 300.0)

func invalidate_cache(building_id: int = -1) -> void:
	if building_id >= 0:
		_security_cache.erase(building_id)
	else:
		_security_cache.clear()
```

### 5.8 Módulos de Seguridad (Nuevos Edificios)

Se añaden en **Construir → Servicios**:

```gdscript
# buildings/security_camera.gd
class_name SecurityCamera
extends BuildingModule

# Radio de detección en casillas
const DETECTION_RADIUS: int = 8

func _ready() -> void:
	building_type = "security_camera"
	display_name = "Cámara de vigilancia"
	base_price = 30_00  # 30 ç en centésimas
	
func get_security_bonus() -> float:
	return 15.0

func detects_position(pos: Vector2) -> bool:
	return global_position.distance_to(pos) <= DETECTION_RADIUS * 48
```

```gdscript
# buildings/security_fence.gd
class_name SecurityFence
extends BuildingModule

func _ready() -> void:
	building_type = "security_fence"
	display_name = "Valla de seguridad"
	base_price = 10_00  # 10 ç

func get_security_bonus() -> float:
	return 10.0

# Las vallas bloquean el paso (como edificios) pero son atravesables por policías
func is_walkable_for(is_police: bool) -> bool:
	return is_police
```

```gdscript
# buildings/security_light.gd
class_name SecurityLight
extends BuildingModule

const LIGHT_RADIUS: int = 5

func _ready() -> void:
	building_type = "security_light"
	display_name = "Foco de seguridad"
	base_price = 15_00  # 15 ç
	
func get_security_bonus() -> float:
	return 8.0

# Reduce el índice criminal de habitantes en el radio durante la noche
func affects_criminal_index() -> bool:
	return map.current_hour >= 20 or map.current_hour <= 6
```

### 5.9 Comisaría de Policía

```gdscript
# buildings/police_station.gd
class_name PoliceStation
extends Building

const COVERAGE_RADIUS: int = 20  # Casillas

var assigned_officers: Array[int] = []  # IDs de habitantes policías
var patrol_targets: Array[Vector2] = []

func _ready() -> void:
	building_type = "police_station"
	display_name = "Comisaría"
	base_price = 150_00  # 150 ç
	job_slots = 12  # Cuatro policías por módulo en cada uno de los tres turnos.
	unc is_zone_covered(pos: Vector2) -> bool:
	return global_position.distance_to(pos) <= COVERAGE_RADIUS * 48
```

Los policías son habitantes normales con empleo en la comisaría. Los turnos fijos son de 06:00 a 14:00, de 14:00 a 22:00 y de 22:00 a 06:00. El turno nocturno conserva la asignación y el servicio al cambiar de día. Los agentes de turno pueden salir de patrulla según el cupo legal.

### 5.10 Cárcel

```gdscript
# buildings/prison.gd
class_name Prison
extends Building

var inmates: Array[int] = []  # IDs de habitantes encarcelados
const CAPACITY_PER_MODULE: int = 4

func _ready() -> void:
	building_type = "prison"
	display_name = "Cárcel"
	base_price = 200_00  # 200 ç
	
func can_accept_inmate() -> bool:
	return inmates.size() < get_module_count() * CAPACITY_PER_MODULE

func add_inmate(inhabitant_id: int, days: int) -> bool:
	if not can_accept_inmate():
		return false
	inmates.append(inhabitant_id)
	var inhabitant = map.get_inhabitant_by_id(inhabitant_id)
	inhabitant.criminal_profile.state = CriminalProfile.State.IN_PRISON
	inhabitant.criminal_profile.days_in_prison_remaining = days
	# El habitante desaparece del mapa (está en la cárcel)
	inhabitant.set_in_prison(true)
	return true
```

### 5.11 Mejoras de Edificio (Security Upgrades)

**Los edificios pagan sus propias mejoras con sus fondos.** No es una decisión del jugador (excepto en edificios municipales como el Banco Central).

#### Quién paga qué

| Tipo de edificio | Fuente de fondos | Decisión |
|------------------|-----------------|----------|
| Vivienda | Saldo familiar | La familia compra mejoras si tiene saldo suficiente y percibe riesgo |
| Comercio | Saldo del negocio | El comercio invierte si tiene beneficios y ha sufrido intentos de robo |
| Industria | Saldo del negocio | Igual que comercio |
| Banco Central | Saldo municipal | El jugador decide (edificio municipal) |
| Comisaría/Cárcel | Saldo municipal | El jugador decide (edificios municipales) |

#### Comportamiento automático (edificios privados)

Cada cierto tiempo (ej. cada 7 días, no cada frame), los edificios privados evalúan si comprar mejoras:

```gdscript
# crime/security_manager.gd — Evaluación automática de compras
func _evaluate_automatic_upgrades() -> void:
	var buildings: Array = map.get_private_buildings()
	for building in buildings:
		if not building.can_afford_upgrades():
			continue
		
		var upgrades: SecurityUpgrades = building.security_upgrades
		var balance: int = building.get_available_balance()
		
		# Factor de riesgo: si ha habido delitos cerca o intentos contra este edificio
		var risk: float = _calculate_risk_perception(building)
		
		# Las familias priorizan proteger su hogar
		if building.type == "residential":
			_try_buy_upgrade(building, upgrades, "reinforced_door", 50_00, balance, risk)
			_try_buy_upgrade(building, upgrades, "alarm_connected", 75_00, balance, risk)
			
		# Los comercios/industrias priorizan caja fuerte si manejan mucho dinero
		elif building.type in ["commercial", "industrial"]:
			if balance > 500_00 and risk > 0.3:
				_try_buy_upgrade(building, upgrades, "safe_box", 100_00, balance, risk)
			_try_buy_upgrade(building, upgrades, "reinforced_door", 50_00, balance, risk)
			_try_buy_upgrade(building, upgrades, "alarm_connected", 75_00, balance, risk)

# Se ejecuta cada 7 días, no cada frame
func _calculate_risk_perception(building: Building) -> float:
	var risk: float = 0.0
	# +0.3 si hubo un delito en este edificio en los últimos 30 días
	# +0.2 si hubo delitos en edificios cercanos (radio 10 casillas)
	# +0.1 si el índice criminal medio de la zona es alto
	# -0.1 si hay comisaría cercana (sensación de seguridad)
	return clamp(risk, 0.0, 1.0)

func _try_buy_upgrade(building, upgrades, upgrade_name: String, cost: int, balance: int, risk: float) -> void:
	if upgrades.has_upgrade(upgrade_name):
		return  # Ya la tiene
	
	# Solo compra si el riesgo justifica el gasto
	# Umbral: riesgo * 100 > costo en ç
	if risk * 100.0 < cost / 100.0:
		return
	
	# Solo compra si puede permitírselo sin quedar en negativo
	if balance - cost < 0:
		return
	
	# Comprar
	building.pay_from_balance(cost)
	upgrades.add_upgrade(upgrade_name)
	security_manager.invalidate_cache(building.id)
	
	# Notificación opcional (si el jugador quiere ver la actividad económica)
	# notifications.show_info("Una familia ha instalado una puerta reforzada")
```

#### Estructura de datos

```gdscript
# buildings/building.gd — añadir:
var security_upgrades: SecurityUpgrades = SecurityUpgrades.new()

# crime/security_upgrades.gd
class_name SecurityUpgrades
extends Resource

var reinforced_door: bool = false      # +20 seguridad, costo 50ç
var alarm_connected: bool = false      # +25 seguridad, costo 75ç
var safe_box: bool = false             # +15 seguridad, protege 30% del saldo, costo 100ç
var underground_vault: bool = false    # +30 seguridad (solo Banco Central), costo 200ç

func get_total_bonus() -> float:
	var bonus: float = 0.0
	if reinforced_door: bonus += 20.0
	if alarm_connected: bonus += 25.0
	if safe_box: bonus += 15.0
	if underground_vault: bonus += 30.0
	return bonus

func has_upgrade(name: String) -> bool:
	match name:
		"reinforced_door": return reinforced_door
		"alarm_connected": return alarm_connected
		"safe_box": return safe_box
		"underground_vault": return underground_vault
	return false

func add_upgrade(name: String) -> void:
	match name:
		"reinforced_door": reinforced_door = true
		"alarm_connected": alarm_connected = true
		"safe_box": safe_box = true
		"underground_vault": underground_vault = true
```

#### Restricciones por tipo de edificio

| Mejora | Viviendas | Comercios | Industrias | Banco Central | Comisaría/Cárcel |
|--------|:--------:|:---------:|:----------:|:-------------:|:----------------:|
| **Puerta reforzada** (50ç) | ✅ | ✅ | ✅ | ✅ | ✅ |
| **Alarma conectada** (75ç) | ✅ | ✅ | ✅ | ✅ | ✅ |
| **Caja fuerte** (100ç) | ❌ | ✅ | ✅ | ✅ | ❌ |
| **Bóveda subterránea** (200ç) | ❌ | ❌ | ❌ | ✅ | ❌ |

#### Efecto en el gameplay

- **Desigualdad de seguridad**: Las familias ricas tienen casas protegidas; las pobres son objetivo fácil. Los delincuentes prefieren objetivos vulnerables (se calcula en `_find_crime_target`).
- **Economía autorregulada**: Si hay mucha delincuencia, los edificios gastan en seguridad → menos dinero para otros gastos → puede crear círculo vicioso o virtuoso.
- **El jugador solo controla lo municipal**: Banco Central, Comisaría, Cárcel. El resto es simulación emergente.

---

## 6. Nuevas Leyes (añadir en `laws/city_laws.gd`)

```gdscript
# Añadir al catálogo de leyes existente:

# Ámbito: Seguridad
{ 
	id: "theft_penalty",
	scope: "Seguridad",
	title: "Pena por robo",
	description: "Días de cárcel por cometer un robo. Si está derogada, los robos no tienen consequence legal.",
	type: "numeric",
	min: 0, max: 30, step: 1,
	format: "%d días",
	default: null  # Empieza derogada
},
{
	id: "assault_penalty",
	scope: "Seguridad",
	title: "Pena por agresión",
	description: "Días de cárcel por agresión o asesinato.",
	type: "numeric",
	min: 0, max: 100, step: 1,
	format: "%d días",
	default: null
},
{
	id: "death_penalty",
	scope: "Seguridad",
	title: "Pena de muerte",
	description: "Los delincuentes condenados por asesinato son ejecutados en vez de encerrados.",
	type: "boolean",
	default: false
},
{
	id: "police_patrol_quota",
	scope: "Seguridad",
	title: "Policías destinados a patrullar",
	description: "Máximo de policías que pueden patrullar a la vez por módulo de comisaría.",
	type: "numeric",
	min: 0, max: 4, step: 1,
	format: "%d por módulo",
	default: 2
},
{
	id: "police_wage",
	scope: "Seguridad",
	title: "Sueldo policial por turno",
	type: "numeric",
	min: 0, max: 2000, step: 1,
	format: "currency",
	default: 500
}
```

El sueldo policial se expresa en céntimos de ç y respeta el salario mínimo general. Si se deroga, se aplica el sueldo base indexado. La financiación de partidas anteriores se convierte en un cupo por módulo al dividir el porcentaje entre 25 y redondear hacia arriba.

---

## 7. Integración con Guardado/Carga

### 7.1 Datos a Persistir

Añadir en `saves/city_snapshot.gd`:

```gdscript
# En la captura de cada habitante, añadir:
"criminal_profile": {
	"criminal_index": float,
	"skill": float,
	"state": int,  # CriminalProfile.State como int
	"crimes_committed": int,
	"times_arrested": int,
	"days_in_prison_remaining": int,
	"have_committed_crimes": bool
}

#En la captura de cada edificio, añadir:
"security_upgrades": {
	"reinforced_door": bool,
	"alarm_connected": bool,
	"safe_box": bool,
	"underground_vault": bool
}

# Nuevas entidades guardadas:
"crimes_history": [  # Últimos 50 delitos (para estadísticas)
	{
		"type": int,
		"day": int,
		"success": bool,
		"loot": int
	}
]
```

### 7.2 Migración de Partidas Anteriores

```gdscript
# En save_games.gd o city_snapshot.gd, al cargar partida antigua:
if not save_data.has("criminal_profile"):
	# Partida anterior: todos los habitantes empiezan sin perfil criminal
	inhabitant.criminal_profile = null
	# Se creará bajo demanda en el primer cálculo diario
```

---

## 8. Interfaz de Usuario

### 8.1 Panel de Seguridad

Nuevo botón en el HUD: **Seguridad** (junto a Balances, Economía, Leyes).

`ui/panels/security_panel.tscn`:

```
┌─────────────────────────────────────┐
│  Seguridad Ciudadana                │
├─────────────────────────────────────┤
│  Índice de criminalidad:  [======] 45% │
│                                     │
│  Delitos hoy:                       │
│    Robos a viviendas:    3          │
│    Robos a comercios:    1          │
│    Atracos al banco:     0          │
│    Agresiones:           0          │
│                                     │
│  Delincuentes activos:   2 / 5      │
│  En cárcel:              4 / 8      │
│                                     │
│  Cobertura policial:     [====  ] 62% │
│                                     │
│  Últimos delitos:                   │
│    • Robo en Calle Mayor, 14:32     │
│    • Atraco frustrado en Banco      │
│    • Vandalismo en Parque Norte     │
└─────────────────────────────────────┘
```

### 8.2 Inspector de Edificio — Sección de Seguridad

En `ui/panels/building_panel.gd`, añadir sección colapsable. **Comportamiento diferente según tipo de edificio:**

#### Edificios privados (viviendas, comercios, industrias) — Solo lectura

Las mejoras se compran automáticamente. El inspector solo muestra el estado:

```
┌─────────────────────────────────────┐
│  ▼ Seguridad                        │
│                                     │
│  Nivel de seguridad: [======   ] 45 │
│                                     │
│  Mejoras instaladas:                │
│    [✓] Puerta reforzada             │
│    [ ] Alarma conectada             │
│    [✓] Caja fuerte                  │
│                                     │
│  (Se instalan automáticamente según  │
│   fondos y percepción de riesgo)    │
└─────────────────────────────────────┘
```

#### Edificios municipales (Banco Central, Comisaría, Cárcel) — Control del jugador

El jugador decide qué mejoras comprar con fondos municipales:

```
┌─────────────────────────────────────┐
│  ▼ Seguridad                        │
│                                     │
│  Nivel de seguridad: [======   ] 45 │
│                                     │
│  Mejoras disponibles:               │
│    [ ] Puerta reforzada      50 ç   │
│    [ ] Alarma conectada      75 ç   │
│    [ ] Caja fuerte          100 ç   │
│    [ ] Bóveda subterránea   200 ç   │  (solo Banco Central)
└─────────────────────────────────────┘
```

### 8.3 Inspector de Ciudadano — Antecedentes

En `ui/panels/citizen_panel.gd`, añadir si el habitante tiene perfil criminal:

```
┌─────────────────────────────────────┐
│  Antecedentes                       │
│                                     │
│  Estado: Delincuente potencial      │
│  Índice criminal: [========  ] 75   │
│  Delitos cometidos: 3               │
│  Detenciones: 1                     │
└─────────────────────────────────────┘
```

### 8.4 Notificaciones

Añadir en `ui/notifications.gd`:

```gdscript
 func show_crime_alert(title: String, location: String) -> void:
	# Notificación roja destacada
	# "¡ROBO! Vivienda en Calle Mayor"
	# "¡ATRAco! Banco Central"
	# Se pueden configurar para que pausar el juego (opción)
```

### 8.5 Vista de Mapa de Seguridad (Overlay)

**Activación**: Icono de **escudo** (🛡️) en el HUD, junto a los botones de Balances, Economía, Leyes y Seguridad. Al pulsarlo, se superpone una vista de colores sobre el mapa que muestra el nivel de seguridad de cada edificio.

#### Código de colores

| Color | Nivel de seguridad | Significado |
|-------|-------------------|-------------|
| 🟢 Verde | 80-300 | Muy seguro — los delincuentes lo evitarán |
| 🟡 Amarillo | 40-79 | Seguridad media — riesgo moderado |
| 🟠 Naranja | 15-39 | Vulnerable — objetivo probable |
| 🔴 Rojo | 0-14 | Muy vulnerable — objetivo prioritario |
| 🔵 Azul | — | Radio de cobertura de comisaría |
| ⚪ Gris | Sin datos | Edificio en construcción o sin calcular |

#### Elementos visibles en el overlay

1. **Edificios teñidos** según su nivel de seguridad (usando el caché existente, no recalcula)
2. **Radios de cámaras de vigilancia**: Círculo translúcido verde alrededor de cada cámara
3. **Radios de focos de seguridad**: Círculo translúcido amarillo alrededor de cada foco
4. **Cobertura de comisarías**: Círculo translúcido azul alrededor de cada comisaría
5. **Delincuentes activos**: Icono rojo intermitente sobre su posición en el mapa
6. **Vallas de seguridad**: Resaltadas en gris claro para ver el perímetro protegido

#### Panel flotante del overlay

Al activar la vista, aparece un panel flotante en una esquina:

```
┌─────────────────────────────────────┐
│  🛡️ Vista de Seguridad        [X]   │
├─────────────────────────────────────┤
│  Leyenda:                           │
│  🟢 Seguro    🟡 Medio              │
│  🟠 Vulnerable 🔴 En riesgo         │
│  🔵 Cobertura policial              │
│                                     │
│  ☑ Radios de cámaras y focos        │
│  ☑ Cobertura de comisarías          │
│  ☑ Delincuentes activos             │
│                                     │
│  ─────────────────────────────────  │
│  Delincuentes activos: 3            │
│  🔴 2 buscan objetivo vulnerable    │
│  🟡 1 huye de la policía            │
└─────────────────────────────────────┘
```

#### Implementación técnica

```gdscript
# ui/security_overlay.gd
class_name SecurityOverlay
extends CanvasLayer

var active: bool = false
var show_camera_radius: bool = true
var show_police_coverage: bool = true
var show_active_criminals: bool = true

# Colores por nivel de seguridad
const COLOR_SAFE: Color = Color(0.2, 0.8, 0.2, 0.5)      # Verde translúcido
const COLOR_MEDIUM: Color = Color(0.9, 0.9, 0.2, 0.5)    # Amarillo translúcido
const COLOR_VULNERABLE: Color = Color(0.9, 0.5, 0.1, 0.5) # Naranja translúcido
const COLOR_DANGER: Color = Color(0.9, 0.1, 0.1, 0.5)    # Rojo translúcido
const COLOR_POLICE: Color = Color(0.2, 0.4, 0.9, 0.3)    # Azul translúcido

func toggle() -> void:
	active = not active
	visible = active
	if active:
		_refresh_overlay()

func _refresh_overlay() -> void:
	# Usar el caché de seguridad existente, NO recalcular
	for building in map.get_all_buildings():
		var security: float = security_manager.get_building_security(building)
		var color: Color = _get_color_for_security(security)
		building.set_overlay_color(color)
	
	# Dibujar radios de módulos de seguridad
	if show_camera_radius:
		_draw_security_module_radius()
	
	if show_police_coverage:
		_draw_police_coverage()
	
	if show_active_criminals:
		_draw_active_criminals()

func _get_color_for_security(security: float) -> Color:
	if security >= 80.0:
		return COLOR_SAFE
	elif security >= 40.0:
		return COLOR_MEDIUM
	elif security >= 15.0:
		return COLOR_VULNERABLE
	else:
		return COLOR_DANGER

func _draw_security_module_radius() -> void:
	for module in map.get_security_modules():
		var radius: float = module.get_detection_radius() * 48
		draw_circle(module.global_position, radius, COLOR_SAFE)

func _draw_police_coverage() -> void:
	for station in map.get_police_stations():
		var radius: float = PoliceStation.COVERAGE_RADIUS * 48
		draw_circle(station.global_position, radius, COLOR_POLICE)

func _draw_active_criminals() -> void:
	for criminal_id in crime_system.active_criminals:
		var inhabitant = map.get_inhabitant_by_id(criminal_id)
		if inhabitant and inhabitant.is_visible_on_map():
			# Icono rojo intermitente sobre el delincuente
			draw_criminal_marker(inhabitant.global_position)
```

#### Integración en el HUD

En `ui/game_ui.tscn`, añadir botón de escudo junto a los existentes:

```
[📊 Balances] [💰 Economía] [📜 Leyes] [🛡️ Seguridad] [📖 Wiki]
										↑
								   Icono de escudo
								   alterna el overlay
```

Al pulsar el escudo:
- Se activa/desactiva el overlay de seguridad
- El botón queda resaltado mientras esté activo
- Se muestra el panel flotante con la leyenda
- Los clics en el mapa siguen funcionando normal (se puede seguir construyendo con el overlay activo)

#### Rendimiento

- El overlay **solo se dibuja cuando está activo** (no consume recursos si está desactivado)
- Usa el **caché de seguridad existente**, no recalcula nada
- Los colores se aplican como **modulate en los sprites existentes**, no crea geometría nueva
- Los radios se dibujan con `draw_circle()` en un `CanvasLayer` separado
- Al desactivar, se limpia todo el dibujo

---

## 9. Consideraciones de Rendimiento

### 9.1 Principios Clave

| Decisión | Motivo |
|----------|--------|
| Cálculo de índice criminal **solo 1 vez al día** | No por frame. Usa el cierre diario existente. |
| Máximo **5 delincuentes activos** simultáneos | Evita que todos los habitantes calculen delitos a la vez. |
| **Caché de seguridad** de edificios | Se recalcula solo cuando cambia algo (construcción, mejora). |
| Evaluación de compras de mejoras **cada 7 días** | Los edificios privados deciden invertir en seguridad periódicamente, no cada frame. |
| Los delincuentes usan el **sistema de rutas existente** | No crear pathfinding nuevo. |
| Los delitos se resuelven de forma **discreta** (éxito/fracaso) | No simulación física de forcejeos. |
| Historial de delitos limitado a **últimos 50** | Evita crecimiento ilimitado de memoria. |

### 9.2 Cuándo Invalidar Cachés

```gdscript
# Llamar a security_manager.invalidate_cache() cuando:
# - Se construye/demole un módulo de seguridad
# - Se aplica una mejora de seguridad
# - Se construye/demole una comisaría
# - Cambia la ley de financiación policial
```

### 9.3 Presupuesto de Rendimiento

- **CPU**: El cálculo diario de índices criminales para 1000 habitantes debe tardar < 5ms.
- **Memoria**: Cada CriminalProfile ocupa ~100 bytes. 1000 habitantes = 100KB. Aceptable.
- **Rede de delitos**: Máximo 5 activos simultáneos. Cada uno usa las rutas existentes.

---

## 10. Flujo de Juego Resumido

```
1. Cada día al cierre:
   a. Se calcula el índice criminal de cada habitante
   b. Los que superan umbral 70 pueden pasar a POTENTIAL
   c. Los POTENTIAL pueden decidir cometre delito (máx 5 activos)

2. Cada 7 días:
   a. Los edificios privados evalúan si comprar mejoras de seguridad
   b. Si tienen fondos y perciben riesgo, invierten en su protección
   c. Los edificios municipales (Banco, Comisaría) los decide el jugador

3. Durante el día:
   a. El delincuente ACTIVO se dirige al objetivo (rutas normales)
   b. Al llegar, se resuelve el delito (éxito/fracaso según skill vs seguridad)
   c. Si éxito: se aplica el robo/daño. Si fracasa: huye o es detenido.
   d. Si hay policía cerca y ve el delito: persecución → detención

4. Consecuencias:
   a. Víctimas pierden saldo/bienestar
   b. Delincuentes detenidos van a cárcel (si hay) o pagan multa
   c. Los edificios víctimas o cercanos aumentan percepción de riesgo
   d. En la siguiente evaluación semanal, pueden comprar más seguridad
   e. El jugador ve notificaciones y puede reaccionar con infraestructura pública
```

---

## 11. Orden de Implementación Sugerido

1. **Fase 1 — Datos básicos**: `CriminalProfile`, cálculo diario de índice, estados.
2. **Fase 2 — Delitos simples**: Robo a vivienda (el más común). Sin policía todavía.
3. **Fase 3 — Seguridad pasiva**: Módulos de cámara/valla/foco. Caché de seguridad.
4. **Fase 4 — Comisaría y policías**: Cobertura por zona, persecución básica.
5. **Fase 5 — Cárcel y leyes**: Encarcelamiento, penas configurables.
6. **Fase 6 — Delitos graves**: Atraco al Banco Central, asesinato.
7. **Fase 7 — Compra automática de mejoras**: Edificios privados invierten en seguridad cada 7 días.
8. **Fase 8 — UI completa**: Panel de seguridad, inspectores, notificaciones.
9. **Fase 9 — Mapa de seguridad (overlay)**: Vista de colores por nivel de seguridad con icono de escudo.
10. **Fase 10 — Guardado/carga**: Persistencia y migración.

---

## 12. Decisiones de Diseño Confirmadas

1. **Menores**: No delinquen. Solo adultos (18+ años).
2. **Muerte**: Permanente. El habitante se elimina del juego y su familia recibe el saldo como herencia.
3. **Máximo de delincuentes activos**: 5 simultáneos.
4. **Cámaras**: Solo detectan. No graban como prueba (simplifica).
5. **Guardias privados**: NO se implementan. Eliminados del diseño.

---

## 13. Reglas aprobadas

Estas reglas prevalecen donde corrigen o completan los ejemplos de las secciones anteriores.

### 13.1 Índice criminal y bienestar

- En cada cierre, sumar un día de desempleo a los adultos que puedan trabajar y no tengan empleo. Reiniciar al encontrar empleo o perder la capacidad legal de trabajar. Limitar la reincidencia a +15 puntos.
- Calcular el Gini una vez al cierre con el saldo no negativo de cada familia contado una sola vez. Si todos los saldos son cero, el Gini es 0. Aplicar +15 a familias endeudadas cuando el Gini supere 0,5.
- Calcular el bienestar individual con las tres necesidades existentes y restar el impacto de los delitos. Recuperar 5 puntos diarios desde el cierre siguiente al incidente. Usar los resultados individuales para el indicador municipal y las llegadas.
- Si la vivienda está dentro del radio de al menos un foco y la evaluación ocurre entre las 20:00 y las 06:00, restar 10 puntos al índice. El efecto de varios focos no se acumula. Cada delito exitoso aumenta la habilidad en 5, hasta 200.

### 13.2 Selección de delitos

Sortear entre los tipos con objetivo válido, usando pesos relativos.

| Delito | Peso | Requisito |
|---|---:|---|
| Robo en vivienda | 45 | Familia ajena con saldo positivo y vivienda sin moradores presentes |
| Robo en comercio | 25 | Comercio abierto con saldo positivo |
| Robo en industria | 12 | Industria con saldo positivo |
| Vandalismo | 10 | Parque con acceso |
| Agresión | 5 | Índice ≥85 y víctima adulta ajena a la familia visible en el mapa |
| Atraco al Banco Central | 2 | Habilidad ≥100 y reservas disponibles |
| Asesinato | 1 | Índice ≥95, habilidad ≥120 y víctima adulta que ya detuvo al delincuente |

Buscar a 20 casillas del delincuente, salvo el Banco Central, que se busca en toda la ciudad. Priorizar menor seguridad y desempatar por cercanía. Si el primer objetivo es inaccesible, probar hasta dos más. Al llegar, volver a validar el objetivo y cancelar sin registrar un intento si deja de cumplir los requisitos. En robos a viviendas, registrar el edificio y un habitante de referencia de la familia afectada.

Al cierre diario se decide quién intentará delinquir. Se elige el objetivo a las 12:00 del día siguiente.

### 13.3 Efectos y seguridad pasiva

- En viviendas, transferir entre el 30 % y el 50 % del saldo familiar y restar 20 puntos de bienestar. En comercios e industrias, transferir entre el 20 % y el 35 % del saldo disponible sin modificar existencias. La caja fuerte excluye el 30 % del saldo antes de calcular el robo.
- Una agresión exitosa resta 30 puntos de bienestar, sin botín. El asesinato elimina al habitante y resta 50 puntos a cada familiar superviviente. El saldo común permanece en la familia. En parques, el vandalismo resta 10 puntos a cada visitante presente y muestra el daño durante 3 días, con reparación automática.
- Para resolver un intento de vandalismo, un parque tiene 20 puntos de seguridad base y recibe 40 puntos adicionales si tiene cobertura policial, igual que una víctima individual.
- En el Banco Central, retirar el 20 % de los euros y el 20 % del oro de las reservas, redondeando hacia abajo en céntimos de euro y gramos. Convertir lo retirado a ç al tipo de cambio vigente y abonarlo al saldo familiar. Con caja fuerte, calcular el 20 % sobre el 70 % de cada reserva.
- Sumar +15 por cámara, +10 por valla y +8 por foco que comparta un borde con el edificio. Contar cada módulo una vez y mantener el resto de la fórmula de seguridad.

### 13.4 Policía

- Cada módulo tiene 12 puestos repartidos entre tres turnos. El límite de patrullas por comisaría es el menor entre los agentes de turno y el cupo legal por módulo multiplicado por el número de módulos. Al fijar el cupo en cero, se suspenden las patrullas. El ayuntamiento paga los turnos completados y la cobertura habitual se calcula en un radio de 20 casillas cuando hay agentes destinados a patrullar.
- Durante el turno, patrullar hasta cuatro puntos peatonales accesibles, uno por cuadrante. Reutilizar las rutas, con permiso para atravesar vallas. Los agentes conservan el turno mientras responden.
- Un agente a tres casillas o menos puede presenciar el intento. Una cámara dentro de sus ocho casillas o una alarma conectada avisa al agente disponible de turno más cercano dentro de 20 casillas. La alarma del Banco Central moviliza a todos los agentes de turno. Registrar por separado testigo policial y aviso.
- Un intento detectado inicia una huida tras resolver el delito. Un fallo sin detección devuelve al habitante a su rutina. La patrulla detiene al autor al acercarse a una casilla antes de 30 minutos de juego. Al vencer el plazo escapa. La huida ocupa una de las cinco plazas activas y el botín se aplica una sola vez.
- Durante la persecución, el habitante se dirige a la conexión exterior. Si llega, abandona la ciudad con el dinero. Derogar la financiación equivale a financiar al 0 % y suspende las patrullas.
- Al cruzar la conexión exterior, retirar del saldo familiar el importe exacto del botín del delito que provocó la persecución, aunque el saldo quede en negativo.

### 13.5 Sanciones y cárcel

- Aplicar la pena por robo a robos y atracos, y la de agresión a agresiones y asesinatos. Si la ley correspondiente está derogada, cerrar el incidente sin sanción. La pena de muerte activa prevalece para un asesinato consumado con detención. El vandalismo detectado se sanciona con la multa fija.
- Si la pena es de 0 días o todas las cárceles están llenas, cobrar al saldo familiar positivo hasta 20 ç de base indexados y abonarlos al municipio, sin generar deuda. Con pena positiva y plaza disponible, asignar la cárcel accesible más cercana.
- Descontar un día de condena por cada día completo desde el ingreso. Al salir, el habitante permanece rehabilitado durante siete días y luego se vuelve a evaluar. En prisión conserva familia y plaza de vivienda, libera el puesto de trabajo y recibe una ración diaria a cargo del municipio al coste indexado. Bloquear la demolición si la capacidad restante del edificio quedara por debajo de los internos asignados.
- Suspender el cobro del alquiler del habitante durante la condena. El alquiler se vuelve a aplicar según la rutina habitual al salir de prisión.

### 13.6 Compras automáticas

- Evaluar cada siete días. Dar +0,3 si hubo intentos contra el propio edificio y +0,2 si hubo intentos contra otros edificios dentro de 10 casillas, en ambos casos durante los últimos 30 días. Sumar +0,1 si los adultos que viven en ese radio tienen un índice criminal medio ≥60. Restar 0,1 con cobertura policial.
- Umbrales de riesgo de 0,30 para puerta, 0,40 para caja fuerte y 0,50 para alarma. La caja fuerte requiere además saldo superior a 500 ç de base indexados. Los precios de compra se actualizan por inflación.
- Permitir una compra por edificio y evaluación. Las viviendas priorizan puerta y luego alarma. Los negocios priorizan caja fuerte, puerta y alarma. En una vivienda compartida paga íntegramente la familia residente con mayor saldo que pueda afrontar la compra. La mejora protege todo el edificio.

### 13.7 Avisos, estadísticas y persistencia

- Mostrar avisos rojos para delitos exitosos e intentos detectados. La opción de pausar con estos avisos empieza desactivada. El panel cuenta los intentos del día por tipo y señala cuáles se consumaron. Calcular la cobertura municipal sobre viviendas, comercios, industrias y edificios municipales existentes.
- Conservar los últimos 50 incidentes para el panel. Mantener aparte los recuentos diarios y la última fecha de intento por edificio durante 30 días.
- Guardar delitos y persecuciones en curso, condenas, desempleo, impactos sobre el bienestar y mejoras. Reconstruir cobertura, cachés y plazas ocupadas con las referencias del guardado. Los efectos de delitos resueltos se conservan sin volver a aplicarse. Las partidas anteriores empiezan sin incidentes ni mejoras y adoptan los valores iniciales de las nuevas leyes.
