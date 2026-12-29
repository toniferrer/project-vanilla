extends PanelContainer

signal close_requested

const FLAG := "M5 21V4 M5 4H19L15 8L19 12H5"
const HOUSE := "M2 11L12 3L22 11 M5 9V21H19V9 M9 21V14H15V21"
const POPULATION := "M12 10A4 4 0 1 0 12 2A4 4 0 1 0 12 10 M4 22V20A8 8 0 0 1 20 20V22"
const GRAVE := "M6 21V10A6 6 0 0 1 18 10V21 M4 21H20 M12 7V13 M9 10H15"
const WORK := "M3 7H21V21H3Z M8 7V3H16V7 M3 12H21 M12 11V14"
const TRAIN := "M4 3H20V15H4Z M4 15L2 21 M20 15L22 21 M8 18H16 M7 7H17 M9 11H15"
const SHIELD := "M12 2L21 6V12Q21 18 12 22Q3 18 3 12V6Z M12 7V13 M12 16V17"
const COIN := "M12 2V22 M17 6H9.5A3.5 3.5 0 0 0 9.5 13H14.5A3.5 3.5 0 0 1 14.5 20H6"
const EURO := "M19 5A7.5 7.5 0 0 0 6 10V14A7.5 7.5 0 0 0 19 19 M3 10H15 M3 14H14"
const SCALES := "M12 2V21 M6 21H18 M3 6H21 M5 6L1 15H9L5 6 M1 15Q5 21 9 15 M19 6L15 15H23L19 6 M15 15Q19 21 23 15"
const CLOCK := "M12 22A10 10 0 1 0 12 2A10 10 0 1 0 12 22 M12 6V12L16 14"

const EMBER := "#F28C33"
const BONE := "#E6DEC8"
const MOSS := "#6F8F4E"
const ASH := "#9A9685"
const AMBER := "#E5A93C"
const RUST := "#C85A17"
const POLICE := "#6495BF"
const GOLD := "#B99B62"
const DANGER := "#A62C22"

const TOPICS := [
	["Primeros pasos", FLAG, EMBER, """1. Abre [b]Construcción → Vivienda[/b] y coloca una [b]Vivienda de baja densidad[/b] cerca del paso fronterizo, al norte del mapa. Deja libre el camino hasta la entrada para que puedan llegar familias.
2. En [b]Producción y comercio[/b], construye cerca una [b]Industria[/b] para ofrecer empleo y un [b]Comercio[/b] donde las familias puedan comprar comida. Deja accesibles las puertas de ambos edificios.
3. Construye la [b]Casa de Gobierno[/b] desde [b]Gobierno[/b] (coste 0 ç) para desbloquear el panel de [b]Leyes[/b], y el [b]Banco Central[/b] si quieres acceder a [b]Economía[/b].
4. Deja correr el reloj unos días. Si aparecen avisos en [b]Notificaciones[/b], revisa si faltan viviendas, empleos o alimentos. Pulsa un edificio para consultar sus plazas, ocupación o existencias antes de ampliar."""],
	["Mapa, construcción y parques", HOUSE, BONE, """Mueve la cámara con [b]WASD[/b] o arrastra con el [b]botón derecho[/b] fuera de las herramientas. Acerca o aleja la vista con la rueda.

Elige un edificio en la barra inferior. Pulsa [b]R[/b] para girar el módulo y haz clic en la cuadrícula para colocarlo. Comprueba el precio del botón y la posición de la entrada antes de construir.

En [b]Espacio público[/b] puedes colocar parques. Los módulos de parque que comparten un borde se unen y los peatones pueden atravesarlos. Con [b]Demoler[/b], selecciona un módulo o una vía en el mapa para retirarlo. Si retiras viviendas ocupadas, las familias desplazadas buscan plazas juntas y pueden acabar marchándose."""],
	["Habitantes y bienestar", POPULATION, MOSS, """Los habitantes buscan vivienda, trabajo y comida por su cuenta. Las familias comparten el saldo y la despensa. Los salarios ingresan en el saldo familiar y de ahí salen las compras, los alquileres y los billetes.

Pulsa el indicador de [b]población[/b] para consultar el bienestar, los empleos disponibles y las familias con saldo negativo. El bienestar se calcula al cierre del día. Para que lleguen nuevos habitantes, la ciudad necesita un bienestar superior al 50 % y plazas libres a las que se pueda llegar desde la frontera.

La [b]Vivienda de densidad media[/b] solo se puede construir con al menos 200 habitantes; si la población baja de esa cifra, vuelve a bloquearse, pero los módulos ya construidos se conservan. Cada módulo es una vivienda con acceso propio y admite tres familias. Una [b]Vivienda de baja densidad[/b] admite una sola familia y tiene su propio acceso. La [b]Vivienda de alta densidad[/b] requiere 500 habitantes, cuesta 250 ç por módulo, admite treinta familias y cada torre tiene su propio acceso, sin unirse a las vecinas. Desde el inspector se puede mejorar una vivienda de baja a densidad media y una de densidad media a alta. Cada familia puede tener hasta cuatro personas. Las familias que llegan comparten 50 ç y conservan la plaza reservada mientras viajan.

Cada habitante tiene necesidades de [b]ocio[/b] y [b]energía[/b]. El ocio baja con las horas despierto y se recupera en los parques. La energía decide cuándo dormir: al llegar a 30 el habitante vuelve a casa. Pulsa un peatón para ver su alimentación, salud, ocio y energía. Pasar un día sin comer reduce la salud."""],
	["Cementerios", GRAVE, ASH, """Construye un cementerio desde [b]Salud[/b] y deja paso a su entrada. Cada módulo permite almacenar 100 cuerpos y ofrece dos puestos por turno.

Los trabajadores recogen automáticamente los cuerpos accesibles, empezando por los más antiguos. Si una recogida sigue en curso al acabar el turno, el trabajador vuelve al cementerio antes de cobrar. El inspector muestra cuerpos almacenados, reservas, puestos y sueldos.

Los cuerpos pendientes aparecen en [b]Notificaciones[/b]. Para demoler un cementerio con cuerpos, hace falta otro destino accesible con espacio suficiente para los que queden desplazados."""],
	["Trabajo, industria y comercio", WORK, AMBER, """Las industrias y los comercios ofrecen puestos de trabajo. Cada trabajador cobra al completar su turno. Consulta los empleos y la hora de apertura en el inspector del edificio.

La industria produce durante los turnos, abastece primero a los comercios y exporta el excedente al cierre del día. Las tiendas venden alimentos y reponen sus existencias al cierre con mercancía local o importada.

Si un comercio se queda sin comida, revisa sus existencias y si hay otras tiendas accesibles. Si faltan empleos, construye otra industria o amplía el comercio. Cada industria tiene su propia entrada y sus propias cuentas."""],
	["Calles y tranvías", TRAIN, POLICE, """En [b]Transporte[/b], elige [b]Calle adoquinada[/b] o [b]Calle peatonal[/b] y coloca sus módulos de una casilla con un clic o arrastrando para alinear varios. Los tramos que comparten un lateral se conectan y forman esquinas y cruces automáticamente. Los habitantes caminan un 20 % más rápido por ambas calles. La calle peatonal tiene acera en todo su ancho.

Para un tranvía, marca el origen y al menos otra parada. Pulsa [b]Intro[/b] o [b]Finalizar línea[/b]. Coloca las paradas cerca de viviendas, empleos o tiendas, con acceso a pie. Pulsa la línea en el mapa para ajustar el precio del billete, el número de tranvías y los vagones.

Cada vagón tiene 24 plazas. Si se acumulan viajeros en los andenes, revisa la frecuencia, la capacidad y el coste de la línea en [b]Balances[/b]."""],
	["Seguridad y delincuencia", SHIELD, DANGER, """En [b]Seguridad[/b] puedes colocar cámaras de vigilancia y vallas. Las farolas están en [b]Espacio público[/b]. Cada módulo bonifica a los edificios con los que comparte borde. Las cámaras tienen un radio de cobertura amplio y las farolas uno menor.

En [b]Seguridad[/b] también puedes construir comisarías y cárceles. Cada módulo de comisaría ofrece cuatro puestos por turno en tres turnos diarios. Los policías patrullan automáticamente y pueden perseguir delincuentes.

Pulsa [b]Seguridad[/b] en la barra lateral izquierda para ver las estadísticas, el mapa de calor de riesgo y la cobertura policial. Los edificios privados compran sus propias mejoras de seguridad cada siete días si el riesgo y sus fondos lo permiten.

La ciudad genera intentos ocasionales de robo y vandalismo. Cuando un sospechoso sale hacia su objetivo, aparece un aviso en Notificaciones y la cámara lo sigue. Si se captura, el delincuente puede acabar en prisión según las penas vigentes en Leyes."""],
	["Presupuesto y Gobierno", COIN, RUST, """Consulta el saldo municipal en la parte superior y pulsa el indicador para comparar los balances de transporte y alquileres de hoy y ayer. Las obras se pagan con el saldo municipal.

Construye la [b]Casa de Gobierno[/b] desde Gobierno (coste 0 ç, solo una por ciudad) para desbloquear el botón [b]Leyes[/b]. Pulsa la Casa de Gobierno en el mapa y abre [b]Seguridad[/b] para comprar mejoras para el edificio. Construye el [b]Banco Central[/b] desde Gobierno y púlsalo para abrir [b]Economía[/b]: inflación, tipo de cambio y reservas de euros y oro.

La inflación actualiza el índice de los precios automáticos cada 1 de enero. Los importes que fijas en Leyes y las tarifas de tranvía conservan su valor hasta que los cambies."""],
	["Leyes municipales", SCALES, GOLD, """El panel de [b]Leyes[/b] permanece bloqueado hasta que construyas la [b]Casa de Gobierno[/b] en Gobierno. Si la demueles, el panel se vuelve a bloquear.

Abre Leyes para consultar las reglas vigentes por ámbito. Despliega [b]Leyes derogadas[/b] para activar una regla inactiva. Compara la propuesta con el valor vigente y pulsa [b]Aplicar cambio[/b] para ponerla en vigor. Usa [b]Derogar[/b] para eliminar la regla vigente.

Busca por nombre o ámbito en [b]Activas[/b] y [b]Derogadas[/b]. En [b]Inmigración[/b] puedes regular la entrada y la acogida de familias. En [b]Población[/b] puedes activar Control natal. En [b]Protección social[/b] puedes ajustar la pensión pública, la prestación por desempleo, la ayuda por menor y la renta básica universal. En [b]Salud[/b] puedes ajustar el sueldo funerario. En [b]Trabajo[/b] puedes fijar el salario mínimo y la edad de jubilación. En [b]Fiscalidad[/b] puedes establecer impuestos sobre ventas y salarios. En [b]Seguridad[/b] puedes ajustar las penas por delito, el sueldo policial y los patrulleros por comisaría.

Si intentas salir de Leyes con cambios pendientes, puedes seguir editando o descartarlos."""],
	["Tiempo y partidas guardadas", CLOCK, ASH, """Usa los controles junto a la fecha para [b]pausar[/b] o cambiar la velocidad. Puedes planificar y construir en pausa. Reanuda el reloj para que avancen los trayectos, turnos y cierres diarios.

En [b]Partida[/b], elige [b]Guardar partida[/b] para conservar el progreso. Si vuelves al menú principal, puedes guardar y salir. Para continuar, selecciona la ciudad en la pantalla de carga."""],
]


func _ready() -> void:
	%CloseHelp.pressed.connect(close_requested.emit)
	for index in TOPICS.size():
		var topic: Array = TOPICS[index]
		_add_topic(topic[0], topic[1], topic[2], topic[3], index == 0)


func open() -> void:
	show()
	%CloseHelp.grab_focus()


func _add_topic(title: String, icon_path: String, accent: String, description: String, expanded: bool) -> void:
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
	toggle.add_theme_color_override("font_color", Color(accent))
	toggle.add_theme_color_override("font_hover_color", Color(EMBER))
	toggle.add_theme_color_override("font_pressed_color", Color(accent))
	toggle.add_theme_color_override("font_hover_pressed_color", Color(EMBER))
	toggle.icon = _icon(icon_path, 26, accent)
	toggle.add_theme_constant_override("h_separation", 10)
	toggle.set_meta("title", title)
	body.add_child(toggle)

	var content := RichTextLabel.new()
	content.bbcode_enabled = true
	content.text = description
	content.fit_content = true
	content.scroll_active = false
	content.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_theme_font_size_override("normal_font_size", 19)
	content.add_theme_constant_override("line_separation", 4)
	content.add_theme_color_override("default_color", Color(BONE))
	body.add_child(content)

	toggle.toggled.connect(_set_topic_expanded.bind(toggle, content))
	toggle.set_pressed_no_signal(expanded)
	_set_topic_expanded(expanded, toggle, content)


func _set_topic_expanded(expanded: bool, toggle: Button, content: RichTextLabel) -> void:
	content.visible = expanded
	toggle.text = ("▾  " if expanded else "▸  ") + toggle.get_meta("title")


static func _icon(path: String, height: int, color: String = "#FFFFFF") -> ImageTexture:
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" fill="none" stroke="%s" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">' % color
	svg += '<path d="%s"/>' % path
	var image := Image.new()
	image.load_svg_from_string(svg + "</svg>", height / 24.0)
	return ImageTexture.create_from_image(image)
