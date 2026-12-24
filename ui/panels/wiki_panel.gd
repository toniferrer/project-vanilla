extends PanelContainer

signal close_requested

const TOPICS := [
	["Primeros pasos", """1. Abre Edificios en la barra inferior y coloca una Vivienda de baja densidad cerca del paso fronterizo, al norte del mapa. Deja libre el camino hasta la entrada para que puedan llegar familias.
2. Construye cerca una Industria para ofrecer empleo y un Comercio donde las familias puedan comprar comida. Deja accesibles las puertas de ambos edificios.
3. Deja correr el reloj unos días. Si aparecen avisos en Notificaciones, revisa si faltan viviendas, empleos o alimentos. Pulsa un edificio para consultar sus plazas, ocupación o existencias antes de ampliar."""],
	["Mapa, construcción y parques", """Mueve la cámara con WASD o arrastra con el botón derecho fuera de las herramientas. Acerca o aleja la vista con la rueda.

Elige un edificio en la barra inferior. Pulsa R para girar el módulo y haz clic en la cuadrícula para colocarlo. Comprueba el precio del botón y la posición de la entrada antes de construir.

En Servicios puedes colocar parques. Los módulos de parque que comparten un borde se unen y los peatones pueden atravesarlos. Con Demoler, selecciona un módulo o una vía en el mapa para retirarlo. Si retiras viviendas ocupadas, las familias desplazadas buscan plazas juntas y pueden acabar marchándose."""],
	["Habitantes y bienestar", """Los habitantes buscan vivienda, trabajo y comida por su cuenta. Las familias comparten el saldo y la despensa. Los salarios ingresan en el saldo familiar y de ahí salen las compras, los alquileres y los billetes.

Pulsa el indicador de población para consultar el bienestar, los empleos disponibles y las familias con saldo negativo. El bienestar se calcula al cierre del día. Para que lleguen nuevos habitantes, la ciudad necesita un bienestar superior al 50 % y plazas libres a las que se pueda llegar desde la frontera.

La Vivienda de densidad media solo se puede construir con al menos 200 habitantes; si la población baja de esa cifra, vuelve a bloquearse, pero los módulos ya construidos se conservan. Cada módulo de Vivienda de densidad media admite tres familias. Una Vivienda de baja densidad admite una sola familia y tiene su propio acceso. Cada familia puede tener hasta cuatro personas. Las familias que llegan comparten 50 ç y conservan la plaza reservada mientras viajan. Pulsa una vivienda para consultar a sus familias.

Pulsa un peatón para ver su alimentación y su salud. Pasar un día sin comer reduce la salud. El panel de Población muestra el índice de natalidad y el balance de nacimientos y muertes de los últimos 360 días y del periodo anterior."""],
	["Cementerios", """Construye un cementerio desde Salud y deja paso a su entrada. Cada módulo permite almacenar 100 cuerpos y ofrece dos puestos por turno.

Los trabajadores recogen automáticamente los cuerpos accesibles, empezando por los más antiguos. Si una recogida sigue en curso al acabar el turno, el trabajador vuelve al cementerio antes de cobrar. El inspector muestra cuerpos almacenados, reservas, puestos y sueldos.

Los cuerpos pendientes aparecen en Notificaciones. Para demoler un cementerio con cuerpos, hace falta otro destino accesible con espacio suficiente para los que queden desplazados."""],
	["Trabajo, industria y comercio", """Las industrias y los comercios ofrecen puestos de trabajo. Cada trabajador cobra al completar su turno. Consulta los empleos y la hora de apertura en el inspector del edificio.

La industria produce durante los turnos, abastece primero a los comercios y exporta el excedente al cierre del día. Las tiendas venden alimentos y reponen sus existencias al cierre con mercancía local o importada.

Si un comercio se queda sin comida, revisa sus existencias y si hay otras tiendas accesibles. Si faltan empleos, amplía la industria o el comercio y deja paso a sus entradas."""],
	["Calles adoquinadas y tranvías", """En Transporte, elige Calle adoquinada y coloca sus módulos de una casilla con un clic o arrastrando para alinear varios. Los tramos que comparten un lateral se conectan y forman esquinas y cruces automáticamente. Los habitantes caminan un 20 % más rápido por estas calles.

Para un tranvía, marca el origen y al menos otra parada. Pulsa Intro o Finalizar línea. Coloca las paradas cerca de viviendas, empleos o tiendas, con acceso a pie. Pulsa la línea en el mapa para ajustar el precio del billete, el número de tranvías y los vagones.

Cada vagón tiene 24 plazas. Si se acumulan viajeros en los andenes, revisa la frecuencia, la capacidad y el coste de la línea en Balances."""],
	["Presupuesto y Banco Central", """Consulta el saldo municipal en la parte superior y pulsa el indicador para comparar los balances de transporte y alquileres de hoy y ayer. Las obras se pagan con el saldo municipal. Los alquileres vigentes generan ingresos y los tranvías tienen costes y pueden cobrar billetes.

Construye el Banco Central desde Gobierno para desbloquear Economía. Allí puedes consultar la inflación, el tipo de cambio y las reservas de euros y oro, además de revisar el efecto previsto de una emisión antes de confirmarla.

La inflación actualiza el índice de los precios automáticos cada 1 de enero. Los importes que fijas en Leyes y las tarifas de tranvía conservan su valor hasta que los cambies."""],
	["Leyes municipales", """Abre Leyes para consultar las reglas vigentes por ámbito. Despliega Leyes derogadas para activar una regla inactiva.

Compara la propuesta con el valor vigente y pulsa Aplicar cambio para ponerla en vigor. Usa Derogar para eliminar la regla vigente. Si una nueva edad mínima deja a alguien por debajo del límite legal, pierde su puesto de trabajo. Quien alcanza la edad de jubilación libera el puesto tras terminar el turno que ya haya empezado.

En Población puedes suspender las nuevas llegadas o activar Control natal para impedir los nacimientos. Las familias que ya van de camino conservan su reserva. En Salud puedes ajustar el sueldo funerario por turno.

Antes de subir alquileres o salarios, revisa los saldos de familias y negocios. Si intentas salir de Leyes con cambios pendientes, puedes seguir editando o descartarlos."""],
	["Tiempo y partidas guardadas", """Usa los controles junto a la fecha para pausar o cambiar la velocidad. Puedes planificar y construir en pausa. Reanuda el reloj para que avancen los trayectos, turnos y cierres diarios.

En Partida, elige Guardar partida para conservar el progreso. Si vuelves al menú principal, puedes guardar y salir. Para continuar, selecciona la ciudad en la pantalla de carga."""],
]


func _ready() -> void:
	%CloseWiki.pressed.connect(close_requested.emit)
	for index in TOPICS.size():
		_add_topic(TOPICS[index][0], TOPICS[index][1], index == 0)


func open() -> void:
	show()
	%CloseWiki.grab_focus()


func _add_topic(title: String, description: String, expanded: bool) -> void:
	var card := PanelContainer.new()
	card.theme_type_variation = &"CompactPanelGroup"
	%Topics.add_child(card)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	card.add_child(body)

	var toggle := Button.new()
	toggle.toggle_mode = true
	toggle.flat = true
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle.custom_minimum_size.y = 36
	toggle.add_theme_font_size_override("font_size", 24)
	body.add_child(toggle)

	var content := Label.new()
	content.text = description
	content.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_theme_font_size_override("font_size", 19)
	content.add_theme_constant_override("line_spacing", 4)
	body.add_child(content)

	toggle.toggled.connect(_set_topic_expanded.bind(toggle, content, title))
	toggle.set_pressed_no_signal(expanded)
	_set_topic_expanded(expanded, toggle, content, title)


func _set_topic_expanded(expanded: bool, toggle: Button, content: Label, title: String) -> void:
	toggle.text = ("▾  " if expanded else "▸  ") + title
	content.visible = expanded
