# ProjectVanilla

Simulación de ciudad en Godot. [project.godot](project.godot) configura el proyecto y [ui/main_menu.tscn](ui/main_menu.tscn) es la escena de inicio.

## Estructura

```text
ProjectVanilla/
├── assets/
├── buildings/
├── crime/
├── inhabitants/
├── laws/
├── saves/
├── tools/
├── ui/
│   └── panels/
└── world/
	├── construction/
	├── economy/
	└── transport/
		└── navigation/
```

### Raíz

- [project.godot](project.godot) configura el inicio, la ventana, el renderizado y el icono del juego.
- [AGENTS.md](AGENTS.md) recoge las instrucciones del proyecto para trabajar con agentes de IA.
- [.editorconfig](.editorconfig) define las convenciones de edición de archivos.
- [.gitattributes](.gitattributes) define cómo trata Git los archivos de texto.
- [.gitignore](.gitignore) enumera los archivos y carpetas que Git debe ignorar.
- [README.md](README.md) describe la organización del proyecto y dónde va cada responsabilidad.

### Mundo y mapa

[world/](world/) contiene la escena de la ciudad, la lógica que coordina el mapa y la cámara.

- [map.tscn](world/map.tscn) reúne los nodos del mapa, la cámara y la interfaz.
- [ground_surface.gdshader](world/ground_surface.gdshader) dibuja el terreno con vegetación, aplica grano a la grava y da textura al césped de los patios según el zoom.
- [map.gd](world/map.gd) coordina el ciclo diario, el bienestar, las llegadas familiares, la demografía, las herramientas, la ejecución de obras y el montaje de las entidades al cargar una ciudad.
- [funeral_service.gd](world/funeral_service.gd) conserva los cuerpos, asigna las recogidas y sus reservas, gestiona los traslados por demolición y restaura el estado funerario de la ciudad.
- [building_connectivity.gd](world/construction/building_connectivity.gd) calcula la vecindad y los componentes de módulos unidos para el contorno y la demolición.
- [build_tool.gd](world/construction/build_tool.gd) gestiona el tipo de edificio seleccionado, el ajuste a la cuadrícula, la rotación y la vista previa de Construir. Al acercar la vista previa a un lateral libre de un módulo del mismo tipo, se centra en ese lateral si se puede construir ahí. Los módulos de parque se ajustan del mismo modo entre sí. Al pulsar y arrastrar, la herramienta previsualiza un rectángulo de módulos por filas desde la posición inicial. La vista previa muestra el coste total y, al soltar, se construye hasta el primer obstáculo o hasta el límite del presupuesto.
- [demolition_tool.gd](world/construction/demolition_tool.gd) resalta en rojo los módulos de edificio o parque, las calles peatonales y las líneas de tranvía de la selección. Un clic selecciona un elemento y al arrastrar se seleccionan los que toca el rectángulo. La demolición se ejecuta al soltar.
- Al demoler un módulo, cada parte separada del edificio recibe una entrada. Las familias desplazadas buscan plazas juntas en la ciudad y se marchan si ningún edificio tiene sitio para todos.
- La luz del mapa y las ventanas de los edificios siguen la hora de la partida. La interfaz se dibuja en su propia capa.
- Los patios combinan césped, árboles y parterres. Se recalculan a partir de los espacios cerrados por edificios al construir, demoler o cargar una ciudad.
- En **Construir → Servicios** se pueden colocar módulos de parque de una casilla por un precio base de 5 ç. Los módulos que comparten un borde forman un parque con césped y árboles generados para todo el conjunto, sin senderos ni parterres procedurales. La distribución se recalcula al añadir o demoler un módulo y se reproduce al cargar la partida. Los parques se pueden atravesar a pie; no tienen trazado procedural y conservan las huellas visuales y las rutas compartidas `walking_paths` generadas por el uso de los ciudadanos.
- [map_camera.gd](world/map_camera.gd) gestiona el desplazamiento con WASD o al arrastrar el mapa con el botón derecho, el zoom, los límites de la cámara y el seguimiento del ciudadano seleccionado. El desplazamiento manual interrumpe el seguimiento.
- A partir del 50 % de zoom, la vista cartográfica simplifica el terreno y los edificios y oculta los detalles decorativos y los peatones. Las vías de tranvía se dibujan como líneas grises, los andenes y los tranvías como rectángulos grises y las calles peatonales como líneas marrones planas. Las herramientas del mapa siguen disponibles.
- [external_connection.gd](world/external_connection.gd) dibuja el paso fronterizo peatonal con valla y portillo en el límite superior del mapa y define el punto de llegada y salida.

### Transporte

[world/transport/](world/transport/) contiene la infraestructura de movilidad y su representación en el mapa.

- Al añadir paradas o unir líneas de tranvía, la vía admite cambios de dirección de hasta 30° entre tramos consecutivos.

- [tram_line.gd](world/transport/tram_line.gd) gestiona las paradas y los horarios de cada línea, sus tranvías y vagones, los faros nocturnos, los embarques, billetes y costes. En la vista cartográfica la vía se dibuja como una línea gris y los andenes y vagones como rectángulos grises, sin viajeros, contador de espera ni faros.
- [tram_track.png](world/transport/tram_track.png) se repite a lo largo de las rectas y curvas de la vía. [tram_rails.gdshader](world/transport/tram_rails.gdshader) mantiene los raíles visibles sobre el pavimento en los cruces.
- [tram_platform.png](world/transport/tram_platform.png) muestra el andén de 78 × 27 píxeles con el borde hacia la vía y la marquesina al fondo. Cada sentido tiene su propio andén y contador de espera. En la zona descubierta caben dos filas de 12 viajeros a tamaño de peatón. Si se llena, el resto de viajeros se reparte en grupos fuera del andén, uno en cada extremo. Las terminales muestran el andén del sentido de salida. Al seleccionar una línea se resaltan su recorrido y sus paradas.
- [tram_wagon.png](world/transport/tram_wagon.png) es la vista cenital del vagón abierto con 24 asientos. Los viajeros aparecen sentados con su aspecto de peatón a medida que suben, empezando por el primer vagón. Solo se pueden retirar vagones si quedan plazas para todos. Al cargar una partida anterior con exceso de viajeros a bordo, se añaden los vagones necesarios.
- [pedestrian_street.gd](world/transport/pedestrian_street.gd) representa las calles peatonales con el mismo aspecto de tierra compactada que las huellas por pisada, sin bordes, y define su multiplicador de velocidad. En la vista cartográfica se dibujan como líneas marrones planas. [pedestrian_street.gdshader](world/transport/pedestrian_street.gdshader) añade grano y manchas procedurales a la tierra según el zoom.
- [walking_trails.gd](world/transport/walking_trails.gd) acumula el tiempo de paso por el terreno, dibuja los caminos y los desvanece tras tres días de juego sin uso.

### Economía

[world/economy/](world/economy/) contiene las reglas de la economía municipal y las utilidades de moneda.

- [city_economy.gd](world/economy/city_economy.gd) gestiona el saldo municipal y las estadísticas de la ciudad, estima el PIB anual con hasta 30 cierres, actualiza la inflación y el cambio cada día y ajusta el índice de precios cada 1 de enero. También registra las emisiones y las reservas de euros y oro.
- [daily_accounts.gd](world/economy/daily_accounts.gd) liquida pensiones, ventas, reposiciones, alquileres comerciales e industriales y aranceles al cierre diario.
- [currency.gd](world/economy/currency.gd) define la unidad monetaria en centésimas y formatea los importes en ç.

### Habitantes

[inhabitants/](inhabitants/) contiene el comportamiento individual y el cálculo de rutas de los habitantes.

- [inhabitant.gd](inhabitants/inhabitant.gd) gestiona actividades, empleo fijo, movimiento, transporte y necesidades diarias. Los salarios, compras, billetes y alquileres por persona se abonan o cargan al saldo común de la familia.
- [pedestrian.gdshader](inhabitants/pedestrian.gdshader) dibuja los peatones por lotes MultiMesh a partir de [pedestrian_atlas.png](inhabitants/pedestrian_atlas.png). El mapa envía los habitantes visibles en dos capas, una para los residentes y otra para las llegadas en la frontera. La altura depende de la edad, y la gorra, el bolso o la bufanda dependen del nombre.
- [generate_pedestrian_atlas.mjs](tools/generate_pedestrian_atlas.mjs) compone el atlas a partir del sprite base, los accesorios y la máscara de color de la ropa. Se ejecuta con Node.js.
- [pedestrian_sprite.png](inhabitants/pedestrian_sprite.png) es una propuesta de sprite cenital con fondo transparente para los habitantes.
- [pedestrian_sprite_v2.png](inhabitants/pedestrian_sprite_v2.png) es el sprite base con rostro visible que se utiliza para generar el atlas del juego.
- Cada módulo residencial admite tres familias de hasta cuatro personas. Sus miembros comparten vivienda y saldo. La población, la comida y el alquiler diario se calculan por persona.
- Cada familia entrante reserva una plaza durante el viaje desde la frontera. Llega con 50 ç en su cuenta común y con al menos un adulto de 18 a 67 años. Si el último adulto se marcha o muere, el resto de la familia abandona la ciudad.
- La salud empieza en 100, baja en los cierres sin comida y se recupera un punto cada siete días, a partir del primero. El inspector muestra la salud y la alimentación del día. El cierre aplica nacimientos, salud y mortalidad, y registra el balance demográfico. Cada adulto de una familia con menos de cuatro miembros tira un dado diario con probabilidad `índice × 2 / 36000` (`BIRTH_RATE_MULTIPLIER` en [map.gd](world/map.gd) duplica la tasa base); el porcentaje anual que muestra el panel de Población ya incluye ese multiplicador.
- Las partidas guardan el saldo una vez por familia. Al cargar una partida anterior se forman familias por edificio, llenando hasta cuatro plazas cuando sea posible y reservando un adulto por familia. Se suman los saldos individuales de sus miembros. Los menores sin plaza en una familia con un adulto abandonan la ciudad.
- Cada habitante come una unidad al día del stock compartido de su familia. Cuando quedan menos de 10 unidades, un miembro sale a comprar 15 en su tiempo libre, después del turno si trabaja. El comercio aparta las 15 unidades al confirmar el viaje. La reserva se libera al cancelar, se conserva al guardar y cargar y se consume al completar la compra. La compra se carga al saldo familiar y puede dejarlo en negativo. El inspector de vivienda muestra el stock junto al saldo y la partida guarda ambos. Las partidas anteriores empiezan con el stock vacío.
- Los habitantes por debajo de la edad legal pagan su alquiler con el saldo familiar. Si pierden la edad legal para trabajar tras un cambio de ley, se cancelan sus empleos y trayectos al trabajo pendientes.
- El mapa suspende el ciclo de física de los habitantes que duermen, descansan en casa, trabajan, compran o están de visita. Durante el descanso conserva la hora de dormir y la preparación nocturna de rutas. Al cargar, los habitantes retoman las esperas guardadas y el descanso se vuelve a programar según la hora de la ciudad.
- Los habitantes con empleo reutilizan los trayectos de ida y vuelta, también al cargar la partida. Entre medianoche y las 06:00 se reparten los cálculos pendientes de trayectos nuevos o afectados por cambios del mapa. Una demolición puede invalidar un trayecto al abrir un atajo. Quien ya tiene asignado el puesto registra su entrada al llegar al negocio.
- Las visitas y las compras comparten trayectos entre accesos fijos con las mismas preferencias efectivas de transporte. La partida guarda estos trayectos desde el primer uso y los reutiliza si son transitables al cargar. La elección de destino y las plazas de clientes se comprueban en cada visita. La revisión nocturna solo incluye trayectos pendientes con al menos dos usos. Si falta un trayecto o está bloqueado, se busca al preparar el viaje, también para el trabajo.
- Los habitantes esperan dentro de casa hasta tener un destino accesible. Si se quedan sin destino fuera, intentan volver a casa y retoman desde allí la búsqueda de trabajo, comida o una visita si sigue pendiente.
- Al llegar a 6 píxeles del acceso de su edificio de destino, los habitantes pueden iniciar la entrada si el tramo hasta la puerta está libre de obstáculos del mapa. La salida conserva su prioridad.
- En la zona visible y un margen de 96 píxeles del mapa, cada habitante mantiene espacio con los peatones cercanos. Si el paso está ocupado, se aparta o espera. Puede reducir a la mitad la separación tras 0,25 segundos de bloqueo en puertas y paradas de tranvía, y tras 0,6 segundos en el resto del recorrido. Tras más de 6 segundos consecutivos de bloqueo sin avance suficiente, puede superponerse con otros peatones durante 10 segundos de simulación. La partida conserva el tiempo de atasco o de superposición pendiente. Fuera de esa zona, los tramos aptos se actualizan por lotes. Las solicitudes con el mismo origen y destino pueden reutilizar un cálculo de ruta.
- [regional_walking_search.gd](world/transport/navigation/regional_walking_search.gd) mantiene el índice regional y busca recorridos peatonales con A*. Cada trabajador utiliza su propia instancia.
- [pedestrian_spacing.gd](world/transport/navigation/pedestrian_spacing.gd) mantiene el índice de peatones cercanos y comprueba su separación en los pasos.
- [resident_routes.gd](world/transport/navigation/resident_routes.gd) calcula rutas peatonales y viajes en tranvía, y selecciona destinos accesibles. Los habitantes van en línea recta si el paso está libre. Para los rodeos, la búsqueda usa regiones de 8×8, 32×32 y 128×128 casillas dentro del mapa completo. Las conexiones se comprueban al buscarlas, y la distancia del mejor recorrido permite descartar regiones sin perder el camino más corto ni mover el punto de acceso a la puerta. Las solicitudes calculan los rodeos con hasta ocho tareas en segundo plano. La selección de destinos y las reservas se confirman en el hilo principal.
- Las rutas peatonales entre puntos fijos comparten sus puntos en ambos sentidos. Cada habitante lleva su propio avance y la caché peatonal expulsa las rutas menos recientes al alcanzar un presupuesto estimado de 8 MiB por instancia de navegación, ampliado a 16 MiB si hay al menos 1 GiB de RAM disponible al empezar a usar la caché. Los hilos de búsqueda comparten una copia de solo lectura de la geometría por revisión. Los índices de A* se actualizan en las zonas afectadas por las obras. La caché comprueba si una construcción corta el recorrido o si una demolición abre un posible atajo.
- El planificador conserva trayectos transitables, agrupa viajes equivalentes en curso y selecciona un candidato de servicio y un modo de transporte mediante estimaciones antes de buscar el camino. También reutiliza tramos peatonales calculados hacia destinos comunes cuando puede conectarlos sin obstáculos dentro del margen de distancia. Las rutas resultantes se guardan en el formato habitual y las cachés temporales se reconstruyen al cargar.
- El mapa conserva la duración de cada paso de simulación y ajusta cuántos pasos puede ejecutar por fotograma. La velocidad elegida es un objetivo y puede bajar temporalmente cuando se acumula trabajo. Los peatones visibles se dibujan con interpolación y los tramos rectos fuera de la zona detallada se procesan en lotes más amplios a velocidades altas. Las pisadas se registran con su instante de simulación, se procesan fuera de física y las texturas de los senderos se actualizan por bloques. Guardar consume las pisadas pendientes para conservar la intensidad y la caducidad de las marcas.

### Edificios

[buildings/](buildings/) contiene las escenas, la lógica y los recursos visuales propios de los edificios.

- [building_module.tscn](buildings/building_module.tscn) define la escena base del edificio y su entrada.
- Las viviendas usan [residential_roof.png](buildings/residential_roof.png), [techo_envejecido.webp](buildings/techo_envejecido.webp), [techo_deteriorado.webp](buildings/techo_deteriorado.webp) o [techo_vegetacion.webp](buildings/techo_vegetacion.webp). La posición de la entrada asigna una variante visual a todo el edificio.
- [commercial_roof.png](buildings/commercial_roof.png) e [industrial_roof.png](buildings/industrial_roof.png) son las cubiertas de comercios e industrias. El shader encaja las cubiertas en los 48 × 48 píxeles del módulo. Para recuperar las cubiertas procedurales, desactiva `use_roof_textures` en la escena base.
- [Techo de tejas con cúpula central.png](<buildings/Techo de tejas con cúpula central.png>) es la cubierta cenital del Banco Central.
- Los comercios tienen turnos de 08:00–16:00 y 16:00–00:00 con una plaza por turno y módulo. Las industrias tienen turnos de 06:00–14:00, 14:00–22:00 y 22:00–06:00 con dos plazas por turno y módulo. El inspector muestra las plazas y el personal de cada turno. Al guardar se conserva el turno asignado. Al cargar una partida anterior, se reparten los trabajadores entre los turnos y quienes ya estaban trabajando completan su jornada.
- [building.gd](buildings/building.gd) comparte los identificadores de tipo, las reglas de unión de módulos, las entradas, la ocupación y la captura de cada módulo para el guardado. El mapa coordina los conjuntos y reconstruye sus referencias al cargar.
- [residential.gd](buildings/residential.gd) gestiona la colocación y restauración de residentes y dibuja el aviso de vivienda vacía. El mapa calcula la capacidad familiar y las reservas de cada edificio a partir de sus módulos.
- [cemetery.gd](buildings/cemetery.gd) define la capacidad y la plantilla del cementerio en **Construir → Salud**. Cada módulo cuesta 50 ç de base, almacena hasta 100 cuerpos y ofrece dos puestos por turno en tres turnos. Los trabajadores reservan una plaza por recogida y cobran al completar el turno, incluido el regreso de una recogida en curso.
- [cemetery.png](buildings/cemetery.png), [prison.png](buildings/prison.png) y [police_station.png](buildings/police_station.png) son las texturas transparentes de 256 × 256 píxeles del cementerio, la cárcel y la comisaría. Se muestran en la vista detallada y en la vista previa de colocación.
- [park.gd](buildings/park.gd) define el módulo de parque y genera los senderos y la vegetación de los conjuntos conectados.
- [central_bank.gd](buildings/central_bank.gd) define el módulo del Banco Central. En **Construir → Gobierno** se puede construir uno por ciudad por un precio base de 200 ç. Su presencia desbloquea **Economía** y al pulsar el edificio en el mapa se abre el panel.
- [police_station.gd](buildings/police_station.gd) define los puestos y el radio de cobertura de la comisaría. [prison.gd](buildings/prison.gd) define la capacidad por módulo de la cárcel.
- [security_camera.gd](buildings/security_camera.gd), [security_fence.gd](buildings/security_fence.gd) y [security_light.gd](buildings/security_light.gd) definen los módulos de seguridad y sus bonificaciones.
- [industrial.gd](buildings/industrial.gd) define los puestos de trabajo y lleva el saldo y las existencias de cada negocio industrial. Cada turno produce 20 unidades. Al cierre del día abastece primero a las tiendas, exporta el excedente al mismo precio y paga el alquiler según el número de módulos.
- [commercial.gd](buildings/commercial.gd) define el aforo y los puestos de trabajo con cupos independientes. Gestiona las existencias, la reposición local o importada y el margen bruto de las ventas de alimentos. Cada módulo nuevo aporta 150 unidades de comida sin coste de mercancía, también al ampliar una tienda. El alquiler se calcula según el número de módulos.
- [service_queue.gd](buildings/service_queue.gd) registra los puestos de trabajo asignados y gestiona las plazas reservadas antes de viajar y la ocupación efectiva de los servicios de trabajo y compra.
- Los tejados industriales muestran extractores. Las aspas giran cuando hay al menos un trabajador dentro de la fábrica.
- [rounded_building.gdshader](buildings/rounded_building.gdshader) dibuja las cubiertas y fachadas según el tipo de edificio y el zoom. Los módulos de un mismo conjunto comparten variante. El shader también dibuja los remates y las entradas y redondea el perfil exterior de los edificios y de la vista previa.

#### Formato de entrega de arte isométrico

Entrega una carpeta por modelo con un `.tscn` y sus PNG transparentes.
En la petición, indica el nombre o identificador del módulo del juego
al que quieres asignar el modelo.

- La raíz de la escena es un `Node2D`. Su origen representa el centro
  de la huella del módulo en el suelo.
- Cada orientación disponible tiene un `Sprite2D` con su PNG asignado,
  `centered = false` y un nombre que identifica el lado de la entrada.
  Deja visible solo la orientación inicial al abrir la escena.
- Cada sprite tiene `position = Vector2.ZERO` y `scale = Vector2.ONE`.
  El anclaje se mide en píxeles desde la esquina superior izquierda
  del PNG hasta el centro de la huella proyectada. El `offset` del
  sprite es el negativo de ese anclaje.
- Los metadatos de la raíz indican la huella en casillas, el lado de
  la entrada en la orientación inicial, los píxeles por metro y el
  ancho y alto en píxeles del rombo de una casilla. Indica también
  si el modelo representa un módulo individual o un conjunto.
- Si recortas el margen transparente de un PNG, actualiza su anclaje
  y su `offset` para que siga encajando en la misma casilla.

El `.tscn` permite revisar el modelo en el editor. El mapa reutiliza
las texturas y los datos de colocación del modelo para mostrar la
orientación activa de cada módulo.

### Criminalidad y seguridad

- [PCR-SYSTEM-SPEC.md](PCR-SYSTEM-SPEC.md) documenta el diseño y las reglas aprobadas.
- [crime_system.gd](crime/crime_system.gd) coordina el índice diario, los delitos, las persecuciones y las condenas. Al cierre se decide quién intentará delinquir y al mediodía se elige el objetivo. La simulación admite como máximo cinco delitos o huidas simultáneos.
- **Notificaciones** muestra un aviso cuando un sospechoso sale hacia su objetivo. Cada aviso de robo desaparece 24 horas de juego después de aparecer. La cámara lo sigue durante el trayecto, el delito y la huida. Si hay varios incidentes, sigue el primero que sigue activo. Mover la cámara manualmente interrumpe el seguimiento.
- La ciudad genera además intentos ocasionales de robo o vandalismo aunque el índice delictivo sea bajo. El primer intento se planifica al mediodía tras un intervalo aleatorio de 15 a 30 días. Si el intento no llega a ejecutarse, se vuelve a intentar al día siguiente. Al ejecutarse se sortea otro intervalo, tanto si el delito tiene éxito como si falla. La fecha y el trayecto pendiente se conservan al guardar y cargar.
- [security_manager.gd](crime/security_manager.gd) indexa los módulos de seguridad y conserva los niveles calculados por edificio.
- [police_manager.gd](crime/police_manager.gd) calcula los cupos de patrullas y la cobertura.
- [security_panel.tscn](ui/panels/security_panel.tscn) y [security_panel.gd](ui/panels/security_panel.gd) muestran los avisos, las estadísticas y el historial de seguridad.
- [prison_panel.tscn](ui/panels/prison_panel.tscn) y [prison_panel.gd](ui/panels/prison_panel.gd) muestran la ocupación y las condenas restantes en el inspector de una cárcel.
- [security_overlay.gd](ui/security_overlay.gd) dibuja los radios y los marcadores de seguridad y aplica el tinte a los edificios de la vista.
- En **Construir → Servicios** están las cámaras, las vallas y los focos. En **Construir → Gobierno** están las comisarías y las cárceles. El botón **Seguridad**, en la esquina inferior derecha, muestra a la vez las estadísticas, la leyenda y la capa de seguridad sobre el mapa.
- Cada cámara, tramo de valla y foco ocupa 12 × 12 píxeles y se coloca en su propia cuadrícula. La bonificación se aplica a los edificios con los que comparte borde. La cámara mantiene un radio de 384 píxeles y el foco de 240.
- Los edificios privados compran sus propias mejoras cada siete días si el riesgo y sus fondos lo permiten. El jugador puede comprar las mejoras municipales desde el inspector. Los precios de construcción, las mejoras, las multas y la alimentación en prisión siguen el índice de precios.
- La familia conserva la plaza de la persona encarcelada y deja de pagar el alquiler de esa plaza mientras dure la condena.
- [crime.gd](crime/crime.gd) define los tipos de delito y los datos de un incidente.
- [criminal_profile.gd](crime/criminal_profile.gd) reúne el índice, la habilidad, el estado y los antecedentes individuales.
- [security_upgrades.gd](crime/security_upgrades.gd) registra las mejoras instaladas y suma sus bonificaciones de seguridad.

### Leyes municipales

- [city_laws.gd](laws/city_laws.gd) define el catálogo, valida los valores y conserva las leyes vigentes de cada ciudad.
- [laws_panel.tscn](laws/laws_panel.tscn) y [laws_panel.gd](laws/laws_panel.gd) agrupan las leyes por ámbito, resumen los cambios pendientes y avisan antes de descartarlos al cerrar.
- [law_row.tscn](laws/law_row.tscn) y [law_row.gd](laws/law_row.gd) muestran el estado de cada ley y permiten comparar, aplicar o descartar una propuesta y derogar la ley vigente.
- La edad legal para trabajar empieza en 6 años y puede ajustarse entre 0 y 100. Al derogarla se elimina la edad mínima. Las partidas anteriores aplican el valor inicial.
- **Activas** y **Derogadas** son las dos pestañas del panel de leyes. Ambas agrupan las leyes en desplegables por ámbito. Al activar o derogar una ley, su fila pasa a la pestaña correspondiente.
- **Gobierno → Tipo de gobierno** muestra **Dictadura** como única opción vigente. Las partidas anteriores aplican este valor al cargar.
- La suspensión de nuevas llegadas impide admitir nuevos habitantes. Quienes ya están de camino a su vivienda reservada pueden entrar. Al derogarla, las llegadas vuelven a seguir las condiciones habituales.
- **Población → Control natal** empieza derogada y, cuando se activa, impide los nacimientos. **Salud → Sueldo funerario** parte de 5 ç por turno completado y respeta el salario mínimo general. Al derogarlo, se aplica una base de 5 ç ajustada por inflación.
- La edad de jubilación se puede fijar entre 0 y 100 años. Al alcanzar la edad fijada, el habitante deja de poder aceptar empleos y libera el puesto. Si ya está trabajando, termina el turno y cobra antes de liberar el puesto. Ambas leyes nuevas empiezan derogadas, también al cargar partidas anteriores.
- La pensión pública de jubilación empieza derogada. Con una edad de jubilación vigente, al cierre del día el ayuntamiento abona al saldo familiar el importe fijado por cada jubilado que permanece en la ciudad. El importe se puede fijar entre 0 y 20 ç y se conserva hasta que el jugador lo cambie.
- Para añadir una ley numérica, asigna un identificador estable, indica el desplegable de su ámbito en `scope` y declara su título, descripción, límites, paso, formato y valor inicial. Usa `null` como valor inicial si debe empezar derogada. Para una edad, usa el paso `1` y el formato `"%d años"`.
- Consulta `active_value(id)` en el sistema que aplica la regla. El valor `null` indica que la ley está derogada. Si el sistema debe reaccionar al momento, escucha `changed(id)`.
- El guardado registra los valores vigentes por identificador. Los guardados antiguos trasladan su tarifa común a vivienda e industria y dejan derogado el alquiler comercial. Las ciudades nuevas empiezan con una tarifa de 1 ç en vivienda e industria y sin alquiler comercial.
- El salario mínimo empieza derogado y se puede fijar entre 0 y 20 ç por turno completado. Industrias y comercios descuentan de su saldo el sueldo bruto, que es el mayor entre el sueldo base indexado de 5 ç y el mínimo vigente.
- En **Seguridad**, el sueldo policial empieza en 5 ç y se puede fijar entre 0 y 20 ç por turno completado. El ayuntamiento paga como mínimo el salario mínimo general. Si se deroga el sueldo policial, se usa el sueldo base de 5 ç ajustado por inflación.
- La ley de patrullas fija de 0 a 4 policías por módulo de comisaría y empieza en 2. Cuenta solo a los policías de servicio disponibles para patrullar. Los guardados antiguos convierten su porcentaje en un cupo por módulo redondeado hacia arriba.
- Cada módulo de comisaría tiene cuatro puestos en cada uno de los turnos 06:00–14:00, 14:00–22:00 y 22:00–06:00. Las nuevas contrataciones cubren el turno con menos personal. El inspector tiene un desplegable por turno con los agentes asignados y su estado actual. Los agentes preparan la salida según el trayecto. El turno nocturno continúa al cambiar de día y se paga al terminar, a las 06:00. La asignación y el turno en curso se conservan al guardar y cargar.
- La exención de alquiler elimina el cobro de vivienda de los menores de 18 años. El impuesto sobre salarios se retiene del sueldo bruto por turno una vez aplicado el salario mínimo y se ingresa en el ayuntamiento.
- El arancel grava la comida que los comercios importan al cierre, sobre el coste unitario actualizado por inflación. La bonificación descuenta parte del precio unitario de la comida a la familia y carga esa parte al ayuntamiento cuando se completa la compra. El comercio recibe el precio completo.
- La exención, el impuesto, el arancel y la bonificación empiezan derogados. Los tres porcentajes se pueden fijar entre 0 y 100 %.

### Interfaz

[ui/](ui/) contiene las escenas, los controles y los recursos de estilo de la interfaz.

- [main_menu.tscn](ui/main_menu.tscn) define el menú inicial para crear y cargar partidas.
- [main_menu.gd](ui/main_menu.gd) gestiona el nombre de la ciudad, la lista de guardados y el acceso al mapa.
- [game_ui.tscn](ui/game_ui.tscn) define los paneles, indicadores y herramientas visibles del juego.
- [hammer.svg](ui/hammer.svg) identifica el botón **Construcción**. El menú empieza recogido al crear o cargar una partida y se recoge al pulsar **−** o tras 30 segundos sin usarlo fuera del modo construcción.
- [game_ui.gd](ui/game_ui.gd) actualiza los indicadores, conecta los controles con el mapa y detecta qué zonas de la interfaz están bajo el cursor.
- [balances_panel.tscn](ui/panels/balances_panel.tscn) y [balances_panel.gd](ui/panels/balances_panel.gd) muestran el desglose de caja del ayuntamiento.
- [balance_text.gd](ui/balance_text.gd) formatea los saldos del HUD y de los inspectores según su signo y el tema compartido.
- [tram_panel.tscn](ui/panels/tram_panel.tscn) y [tram_panel.gd](ui/panels/tram_panel.gd) detallan la línea seleccionada y controlan su tarifa, trenes y vagones.
- [building_panel.tscn](ui/panels/building_panel.tscn) y [building_panel.gd](ui/panels/building_panel.gd) muestran el inspector de edificios, habitantes y cuentas de cada establecimiento. La escena de interfaz aplica el material de cristal compartido.
- En **Población → Familias con saldo negativo ayer** se despliegan los miembros de cada familia y su saldo al cierre del día. Al pulsar una familia que sigue en la ciudad, el mapa centra su vivienda y abre el inspector con sus miembros. Las partidas guardan el desglose. Las anteriores conservan el recuento disponible.
- Al pulsar el saldo municipal, **Balances** muestra los importes de hoy y ayer de las leyes vigentes con efecto directo en caja. El alquiler exento para menores se muestra como importe que se dejó de cobrar. Los alquileres de partidas anteriores sin desglose aparecen en **Otros alquileres**.
- La línea **Sueldos de la policía** muestra el gasto municipal bruto de hoy y ayer por turnos completados. El impuesto retenido se registra en su propia línea.
- [wiki_panel.tscn](ui/panels/wiki_panel.tscn) define el panel **Wiki**. [wiki_panel.gd](ui/panels/wiki_panel.gd) contiene la guía de primeros pasos y crea los desplegables sobre los sistemas del juego.
- [development_mode.tscn](ui/panels/development_mode.tscn) define el panel **Modo desarrollo**. Durante la partida, se abre con **F12** y se cierra con **F12** o **Cerrar**. Muestra cuántos habitantes calculan una ruta en un hilo, tienen una planificación iniciada o esperan en cola.
- [notifications.gd](ui/notifications.gd) muestra los avisos de falta de vivienda y de puestos de trabajo. Cada comercio que agota su stock de alimentos tiene un aviso identificado por la casilla de su entrada. El aviso se conserva al guardar y cargar y se retira al cierre del día.
- [economy_panel.tscn](ui/panels/economy_panel.tscn) define el panel de Economía. [economy_panel.gd](ui/panels/economy_panel.gd) presenta la cotización, las reservas y el efecto previsto de una emisión, y confirma las operaciones.
- [citizen_panel.tscn](ui/panels/citizen_panel.tscn) define el panel de detalle de un ciudadano. [citizen_panel.gd](ui/panels/citizen_panel.gd) actualiza la edad, el saldo, la situación laboral, el inicio previsto del turno, la alimentación y la salud. El mapa resalta y sigue al ciudadano mientras el panel está abierto.
- [building_inspector_icons.svg](ui/panels/building_inspector_icons.svg) reúne los iconos del inspector de edificios.
- [glass_theme.tres](ui/glass_theme.tres) define los estilos Liquid Glass compartidos por los controles.
- [glass_surface.gdshader](ui/glass_surface.gdshader) dibuja las superficies de cristal translúcido y los reflejos fijos del menú inicial, la interfaz de juego y la pantalla de carga sin capturar el fondo.

### Partidas guardadas

- [save_games.gd](saves/save_games.gd) lista y escribe los guardados JSON versionados, codifica referencias a puntos y entrega al mapa el estado de la ciudad al cargar.
- [save_validation.gd](saves/save_validation.gd) valida la estructura del guardado y las referencias entre entidades.
- [city_snapshot.gd](saves/city_snapshot.gd) captura las entidades y restaura las cuentas y las referencias de los trayectos.
- El formato 3 guarda la criminalidad, las mejoras, las persecuciones pendientes y las condenas. Al cargar se reconstruyen la cobertura y las plazas de cárcel. Se pueden seguir abriendo los formatos 1 y 2, que empiezan sin incidentes ni mejoras de seguridad.
- El formato 4 usa identificadores estables para ciudadanos y familias. Guarda la salud, el índice de natalidad, el balance demográfico, las familias en camino, los cuerpos y las recogidas. Los formatos 1 a 3 cargan con salud 100, natalidad permitida, sueldo funerario de 5 ç, índice inicial 1 y sin historial demográfico ni cuerpos. Las llegadas individuales pendientes se cancelan al cargar.
- El formato 5 guarda los módulos de seguridad de 12 × 12. Al cargar un guardado anterior, cada cámara, valla o foco se coloca en una celda dentro de su huella original. Se priorizan las celdas que mantienen el contacto con los edificios vecinos y, en caso de empate, las más cercanas al centro original. Si un borde no coincide con la cuadrícula, se mantiene la alineación con la cuadrícula.
- Los guardados nuevos comparten una tabla de secuencias de puntos entre los trayectos al trabajo, los viajes activos y las visitas frecuentes. El viaje activo indica el siguiente punto por su índice. Cada guardado se valida antes de sustituir al anterior. Se conserva una copia `.json.bak` del último guardado que se podía cargar, y se usa si el principal está dañado o falta. Al cargar partidas con más empleos asignados que plazas, se reasignan los puestos disponibles y el resto de afectados puede volver a buscar trabajo. Los archivos auxiliares `.json.meta` permiten listar las partidas y se regeneran a partir del guardado si faltan o han quedado desactualizados. Las partidas anteriores se pueden cargar y su ficha se genera al listarlas por primera vez.
- Los archivos de las ciudades se guardan en `user://saves/`, dentro de los datos de usuario de Godot. Cada ciudad tiene su propio identificador y se guarda desde **Partida → Guardar partida**. La pantalla de carga restaura las rutas guardadas y adelanta el cálculo de las pendientes para quienes ya van de camino y para los turnos de la próxima media hora del juego. La preparación tiene un límite de 1,5 segundos. Las solicitudes que sigan pendientes continúan en segundo plano.
- Al cargar se conservan la infraestructura, la economía, el bienestar y el progreso diario. Los habitantes retoman su posición, trayecto y actividad, incluido el tiempo que les queda de trabajo, compra, visita o sueño. Las partidas anteriores sin estos datos restauran a los residentes en casa. Los recién llegados que aún van de camino conservan su posición y su plaza reservada. Los residentes que se marchan retoman su marcha hacia la conexión exterior. Si acumulan más de 20 segundos consecutivos de simulación bloqueados, salen del mapa y liberan su plaza. El contador se conserva al guardar y cargar.
- Las partidas conservan los saldos, las existencias, el coste de la mercancía y los datos diarios de las fábricas y tiendas. Al cierre, los comercios reponen sus existencias hasta un objetivo de 150 unidades por módulo.
- Los habitantes revisan cada siete noches si hay un puesto libre con un trayecto total más corto. Conservan su puesto hasta confirmar el nuevo. La partida guarda el puesto y el día de la última revisión. En partidas anteriores sin puestos guardados, se asigna uno al planificar el siguiente viaje al trabajo.

### Recursos y archivos del editor

- [export_presets.cfg](export_presets.cfg) configura la exportación de Windows en `builds/`. Crea esa carpeta si aún no existe. Git ignora las exportaciones, incluido `Archivo.zip`, y los datos locales de `Godot/`.

- [assets/](assets/) contiene recursos gráficos compartidos. [icon.svg](assets/icon.svg) es el icono del juego.
- Los archivos `.uid` conservan los identificadores de recursos de Godot. Los archivos `.import` guardan sus ajustes de importación, como los del icono.
- `.godot/` contiene la caché local que genera el editor y está excluida del control de versiones.
- `export_templates/`, `feature_profiles/`, `script_templates/` y `text_editor_themes/` son carpetas auxiliares del editor para plantillas de exportación, perfiles de funciones, plantillas de scripts y temas del editor de código. Actualmente están vacías.

## Mantener el README actualizado

**Este README debe mantenerse siempre actualizado.** Antes de crear o mover un archivo, consulta la estructura para ubicarlo junto a los archivos con la misma responsabilidad. Al crear, mover, renombrar o eliminar un archivo, o al cambiar su responsabilidad principal, actualiza el inventario y sus enlaces en el mismo cambio.
