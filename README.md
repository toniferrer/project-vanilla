# ProjectVanilla

Simulación de ciudad en Godot. [project.godot](project.godot) configura el proyecto y [ui/main_menu.tscn](ui/main_menu.tscn) es la escena de inicio.

## Estructura

```text
ProjectVanilla/
├── assets/
├── buildings/
├── inhabitants/
├── laws/
├── saves/
├── ui/
└── world/
	├── economy/
	└── transport/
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
- [map.gd](world/map.gd) coordina el ciclo diario, el bienestar, las llegadas a la ciudad, las herramientas del mapa y la captura y restauración de la simulación.
- La luz del mapa y las ventanas de los edificios siguen la hora de la partida. La interfaz se dibuja en su propia capa.
- Los patios combinan césped, árboles y parterres. Se recalculan a partir de los espacios cerrados por edificios al construir, demoler o cargar una ciudad.
- [map_camera.gd](world/map_camera.gd) gestiona el desplazamiento con WASD o al arrastrar el mapa con el botón derecho, el zoom y los límites de la cámara.
- [external_connection.gd](world/external_connection.gd) dibuja el indicador azul de conexión exterior en el límite superior del mapa y define el punto de llegada y salida.

### Transporte

[world/transport/](world/transport/) contiene la infraestructura de movilidad y su representación en el mapa.

- [tram_line.gd](world/transport/tram_line.gd) gestiona las paradas y los horarios de cada línea, sus tranvías y vagones, los embarques, billetes y costes.
- Cada sentido tiene un andén con marquesina, viajeros visibles y su propio contador de espera. Las terminales muestran el andén del sentido de salida. Al seleccionar una línea se resaltan su recorrido y sus paradas.
- Cada vagón muestra 24 asientos en el mapa. Los ocupados se iluminan a medida que suben viajeros, empezando por el primer vagón. Solo se pueden retirar vagones si quedan plazas para todos. Al cargar una partida anterior con exceso de viajeros a bordo, se añaden los vagones necesarios.
- [pedestrian_street.gd](world/transport/pedestrian_street.gd) representa las calles peatonales y define su multiplicador de velocidad.
- [walking_trails.gd](world/transport/walking_trails.gd) acumula el tiempo de paso por el terreno, dibuja los caminos y los desvanece tras tres días de juego sin uso.

### Economía

[world/economy/](world/economy/) contiene las reglas de la economía municipal y las utilidades de moneda.

- [city_economy.gd](world/economy/city_economy.gd) gestiona el saldo municipal y las estadísticas de la ciudad, estima el PIB anual con hasta 30 cierres, actualiza la inflación y el cambio cada día y ajusta el índice de precios cada 1 de enero. También registra las emisiones y las reservas de euros y oro.
- [currency.gd](world/economy/currency.gd) define la unidad monetaria en centésimas y formatea los importes en ç.

### Habitantes

[inhabitants/](inhabitants/) contiene el comportamiento individual y el cálculo de rutas de los habitantes.

- [inhabitant.gd](inhabitants/inhabitant.gd) gestiona actividades, empleo fijo, movimiento, transporte y necesidades diarias. Los salarios, compras, billetes y alquileres por persona se abonan o cargan al saldo común de la familia.
- Cada familia tiene de una a cuatro personas, con al menos un adulto de 18 años o más. Sus miembros pueden vivir en distintos módulos del mismo edificio. Si se marcha el último adulto, también se marchan los demás miembros.
- Las partidas guardan el saldo una vez por familia. Al cargar una partida anterior se forman familias por edificio, llenando hasta cuatro plazas cuando sea posible y reservando un adulto por familia. Se suman los saldos individuales de sus miembros. Los menores sin plaza en una familia con un adulto abandonan la ciudad.
- Los habitantes por debajo de la edad legal compran comida y pagan su alquiler con el saldo familiar. Si pierden la edad legal para trabajar tras un cambio de ley, se cancelan sus empleos y trayectos al trabajo pendientes.
- Al acostarse, cada habitante duerme hasta completar su descanso. La partida conserva el tiempo de sueño pendiente.
- [inhabitant_overlap.gd](inhabitants/inhabitant_overlap.gd) agrupa los habitantes visibles que se solapan y dibuja sus recuentos sobre el mapa.
- [resident_routes.gd](inhabitants/resident_routes.gd) calcula rutas peatonales y viajes en tranvía, y selecciona destinos accesibles. Las solicitudes de habitantes calculan los rodeos peatonales con hasta cuatro tareas en segundo plano. La selección de destinos y las reservas se confirman en el hilo principal.

### Edificios

[buildings/](buildings/) contiene las escenas, la lógica y los recursos visuales propios de los edificios.

- [building_module.tscn](buildings/building_module.tscn) define la escena base del edificio y su entrada.
- Cada industria abre entre las 07:00 y las 09:00 y cada comercio entre las 09:00 y las 11:00. El horario se asigna al azar por establecimiento y marca cuándo pueden salir sus empleados hacia el trabajo. Se muestra al final del inspector y se conserva al guardar. Al cargar una partida anterior sin horarios, se asignan al azar.
- [building.gd](buildings/building.gd) comparte los identificadores de tipo, las reglas de unión de módulos, las entradas, la ocupación y la captura de cada módulo para el guardado. El mapa coordina los conjuntos y reconstruye sus referencias al cargar.
- [residential.gd](buildings/residential.gd) gestiona las plazas libres, las reservas para llegadas y la ocupación y restauración de residentes.
- [industrial.gd](buildings/industrial.gd) define los puestos de trabajo y lleva el saldo y las existencias de cada negocio industrial. Cada turno produce 20 unidades. Al cierre del día abastece primero a las tiendas, exporta el excedente al mismo precio y paga el alquiler según el número de módulos.
- [commercial.gd](buildings/commercial.gd) define el aforo y los puestos de trabajo con cupos independientes. Gestiona las existencias, la reposición local o importada y el margen bruto de las ventas de alimentos. Calcula el alquiler según el número de módulos.
- [service_queue.gd](buildings/service_queue.gd) registra los puestos de trabajo asignados y gestiona las plazas reservadas antes de viajar y la ocupación efectiva de los servicios de trabajo y compra.
- [rounded_building.gdshader](buildings/rounded_building.gdshader) dibuja tres variantes de cubierta y fachada por tipo de edificio, con detalles según el zoom. Los módulos de un mismo conjunto comparten variante. El shader también dibuja los remates y las entradas y redondea el perfil exterior de los edificios y de la vista previa.

### Leyes municipales

- [city_laws.gd](laws/city_laws.gd) define el catálogo, valida los valores y conserva las leyes vigentes de cada ciudad.
- [laws_panel.tscn](laws/laws_panel.tscn) define la ventana desplazable y [laws_panel.gd](laws/laws_panel.gd) genera sus controles a partir del catálogo.
- La edad legal para trabajar empieza en 6 años y puede ajustarse entre 0 y 100. Al derogarla se elimina la edad mínima. Las partidas anteriores aplican el valor inicial.
- Para añadir una ley numérica, asigna un identificador estable, indica el desplegable de su ámbito en `scope` y declara su título, descripción, límites, paso, formato y valor inicial. Usa `null` como valor inicial si debe empezar derogada. Para una edad, usa el paso `1` y el formato `"%d años"`.
- Consulta `active_value(id)` en el sistema que aplica la regla. El valor `null` indica que la ley está derogada. Si el sistema debe reaccionar al momento, escucha `changed(id)`. Por ejemplo, la lógica laboral podría consultar la edad de jubilación antes de asignar un turno y gestionar los puestos activos al cambiar la ley.
- El guardado registra los valores vigentes por identificador. Los guardados antiguos trasladan su tarifa común a vivienda e industria y dejan derogado el alquiler comercial. Las ciudades nuevas empiezan con una tarifa de 1 ç en vivienda e industria y sin alquiler comercial.
- El salario mínimo empieza derogado y se puede fijar entre 0 y 20 ç por turno completado. Industrias y comercios descuentan de su saldo el importe que recibe cada trabajador, que es el mayor entre el sueldo base de 5 ç y el mínimo vigente.

### Interfaz

[ui/](ui/) contiene las escenas, los controles y los recursos de estilo de la interfaz.

- [main_menu.tscn](ui/main_menu.tscn) define el menú inicial para crear y cargar partidas.
- [main_menu.gd](ui/main_menu.gd) gestiona el nombre de la ciudad, la lista de guardados y el acceso al mapa.
- [game_ui.tscn](ui/game_ui.tscn) define los paneles, indicadores y herramientas visibles del juego.
- [game_ui.gd](ui/game_ui.gd) actualiza los indicadores, conecta los controles con el mapa y detecta qué zonas de la interfaz están bajo el cursor.
- [economy_panel.tscn](ui/economy_panel.tscn) define el panel de Economía. [economy_panel.gd](ui/economy_panel.gd) presenta la cotización, las reservas y el efecto previsto de una emisión, y confirma las operaciones.
- [building_inspector_icons.svg](ui/building_inspector_icons.svg) reúne los iconos del inspector de edificios.
- [glass_theme.tres](ui/glass_theme.tres) define los estilos Liquid Glass compartidos por los controles.
- [glass_surface.gdshader](ui/glass_surface.gdshader) aplica desenfoque y refracción al fondo capturado para los paneles de cristal.

### Partidas guardadas

- [save_games.gd](saves/save_games.gd) lista, valida y escribe los guardados JSON versionados, y entrega al mapa el estado de la ciudad al cargar.
- Los archivos de las ciudades se guardan en `user://saves/`, dentro de los datos de usuario de Godot. Cada ciudad tiene su propio identificador y se guarda desde **Partida → Guardar partida**.
- Al cargar se conservan la infraestructura, la economía, el bienestar y el progreso diario. Los habitantes retoman su posición, trayecto y actividad, incluido el tiempo que les queda de trabajo, compra, visita o sueño. Las partidas anteriores sin estos datos restauran a los residentes en casa. Los recién llegados que aún van de camino conservan su posición y su plaza reservada. Los residentes que se marchan retoman su marcha hacia la conexión exterior.
- Las partidas conservan los saldos, las existencias, el coste de la mercancía y los datos diarios de las fábricas y tiendas. Los comercios reponen hasta tres unidades por plaza de cliente al cierre.
- Los habitantes revisan cada siete días si hay un puesto libre con un trayecto total más corto. Conservan su puesto hasta confirmar el nuevo. La partida guarda el puesto y el día de la última revisión. En partidas anteriores sin puestos guardados, se asigna uno al planificar el siguiente viaje al trabajo.

### Recursos y archivos del editor

- [assets/](assets/) contiene recursos gráficos compartidos. [icon.svg](assets/icon.svg) es el icono del juego.
- Los archivos `.uid` conservan los identificadores de recursos de Godot. Los archivos `.import` guardan sus ajustes de importación, como los del icono.
- `.godot/` contiene la caché local que genera el editor y está excluida del control de versiones.
- `export_templates/`, `feature_profiles/`, `script_templates/` y `text_editor_themes/` son carpetas auxiliares del editor para plantillas de exportación, perfiles de funciones, plantillas de scripts y temas del editor de código. Actualmente están vacías.

## Mantener el README actualizado

**Este README debe mantenerse siempre actualizado.** Antes de crear o mover un archivo, consulta la estructura para ubicarlo junto a los archivos con la misma responsabilidad. Al crear, mover, renombrar o eliminar un archivo, o al cambiar su responsabilidad principal, actualiza el inventario y sus enlaces en el mismo cambio.
