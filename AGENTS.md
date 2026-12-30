# Instrucciones para ProjectVanilla

- Consulta [AGENTS.md](AGENTS.md) al inicio de cada petición, aunque no se solicite ningún cambio.

## Importante antes de modificar nada

- Antes de hacer cualquier cambio en el proyecto, lee [README.md](README.md) para tener en cuenta todos los sistemas del juego.
- Todas las cosas que no tengas claras como tienen que ser o que hace preguntame, nunca des por supuesto algo.

## Estructura del proyecto

- Actualiza el inventario de [README.md](README.md) en el mismo cambio si creas, mueves, renombras o eliminas un archivo, o si cambia su responsabilidad principal.

## Asignación de arte isométrico a módulos

- Cuando el usuario entregue un `.tscn` con arte isométrico y pida
  asignarlo a un módulo, identifica el módulo en el catálogo del juego
  y comprueba la escena con el formato descrito en README.md.
- Lee las texturas, los anclajes y la escala de la escena entregada.
  Comprueba que la huella y la orientación de la entrada coincidan con
  el módulo de destino. Pregunta si hay una discrepancia o si falta un
  dato necesario para colocar el recurso correctamente.
- Registra el arte en la configuración visual del módulo indicado.
  Usa un solo sprite visible por módulo, selecciona su textura según
  la orientación y comparte las texturas entre instancias del modelo.
- Usa la misma textura, escala y anclaje en la vista previa de
  construcción y en el módulo colocado. Conserva la huella, la
  entrada y las reglas de simulación del módulo.
- Si la vista isométrica aún no está disponible, registra el recurso
  solo si ya existe un punto de integración. Aclara cualquier ampliación
  de alcance antes de implementar el renderizador isométrico.
- En Godot, comprueba el encaje sobre la cuadrícula, la rotación,
  la posición de la entrada y el solapamiento con módulos vecinos.
  Actualiza el inventario de README.md cuando incorpores los recursos.
- Cuando el usuario entregue los PNG de un edificio, siempre habrá
  cuatro más con `night` en el nombre (uno por orientación). Esas
  texturas nocturnas son las que se deben mostrar en el juego cuando
  es de noche y hay alguien dentro del edificio; las diurnas se usan
  el resto del tiempo. Registra ambas en la configuración visual del
  módulo y en el inventario de README.md.

## Interfaz del juego

- Usa la paleta de colores definida en «Paleta de colores» (abajo) en todos los cambios de interfaz. Los paneles usan verde oliva apagado con bordes de carbón óxido, texto en hueso polvoriento y acentos en naranja óxido.
- **Toda la UI debe ser totalmente opaca (alpha = 1.0).** No uses transparencias ni efectos de cristal translúcido en paneles, botones, fondos ni ninguno otro elemento de interfaz.
- Usa `ui/glass_theme.tres` como tema compartido para paneles, botones, pestañas, deslizadores y ayudas emergentes. Reutiliza los estilos y las variantes existentes. Si un nuevo estilo es reutilizable, defínelo en ese tema. Todos los colores deben tener alpha = 1.0.
- El shader `ui/glass_surface.gdshader` dibuja los fondos de panel opacos con reflejos fijos. No uses transparencia en las superficies de la UI.
- Mantén visibles los estados de los controles, incluidos la selección, el foco de teclado y los botones deshabilitados. Conserva el tono rojizo de **Demoler** (usando rojo herrumbre `#A62C22`) y los colores que identifican cada tipo de edificio.
- Mantén los textos de interfaz en español. Al añadir o mover un panel interactivo, revisa `covers_pointer()` en `ui/game_ui.gd` y comprueba que los clics sobre el panel no activen herramientas en el mapa.
- Verifica los cambios visuales en Godot con el mapa y la cuadrícula de construcción de fondo. Revisa la legibilidad, los desplegables abiertos y los controles tanto en una ventana amplia como en una más pequeña.
- En el panel de leyes cualquier ley tiene que ir dentro de un desplegable de su ambito, como actualmente se muestran las leyes sobre precio del alquiler.
- En toda la UI los saldos de dinero en negativo se tienen que mostrar en rojo herrumbre `#A62C22` y los positivos en verde musgo claro `#6F8F4E`.

### Paleta de colores

#### Colores base (fondos y paneles)

- **Verde búnker** (fondo principal): `#2B3322` — El verde militar del icono, ligeramente más oscuro para no cansar la vista en pantallas completas y paneles de menú.
- **Verde oliva apagado** (tarjetas / ventanas): `#3F4733` — Ideal para el fondo de inventarios, diálogos o barras laterales.
- **Carbón óxido** (bordes y sombras UI): `#1C1F1A` — Para contornos pixelados, marcos de botones y sombras proyectadas (evita el negro puro `#000000` para que se integre mejor).

#### Acentos primarios (identidad del logo)

- **Naranja óxido** (acento principal): `#C85A17` — El tono medio de la D; perfecto para botones de acción principal (Jugar, Confirmar), barras de selección o pestañas activas.
- **Naranja brasa** (hover / destacado): `#F28C33` — El brillo cálido del borde superior de las letras; úsalo cuando el cursor pasa por encima de un botón o para resaltar un objeto seleccionado.
- **Cobre oscuro** (estado pulsado / bordes de botón): `#7A2E0E` — El sombreado más profundo del contorno; funciona bien para dar efecto de botón "hundido" o marcos internos.

#### Tipografía y neutros

- **Hueso polvoriento** (texto principal): `#E6DEC8` — Un blanco roto cálido que se lee muy bien sobre verde militar y naranja sin resultar tan clínico como el blanco puro.
- **Ceniza cálida** (texto secundario / deshabilitado): `#9A9685` — Para etiquetas, descripciones cortas o botones bloqueados.

#### Estados de juego (feedback en HUD)

- **Ámbar radiación** (alerta / energía): `#E5A93C` — Combina con el naranja del logo para advertencias, munición o indicadores de batería/energía.
- **Rojo herrumbre** (daño / peligro): `#A62C22` — Para vida baja, errores o acciones destructivas sin salirse de la gama tierra.
- **Verde musgo claro** (salud / éxito): `#6F8F4E` — Para barras de vida, recursos estables o confirmaciones positivas, manteniendo la armonía con el fondo militar.

## Precios e inflación

- Al crear o modificar un sistema de precios, aplica el índice acumulado de CityEconomy a los precios y costes automáticos en ç. El índice cambia el 1 de enero según la inflación anual. Usa el mismo precio efectivo en cobros, comprobaciones y textos de interfaz.
- Conserva los importes fijados por el jugador, incluidos los alquileres, el salario mínimo legal y las tarifas de tranvía. Conserva también los saldos, los registros históricos y el valor contable de las existencias. Las operaciones de reservas usan el tipo de cambio vigente.

## Guardado y carga de partidas

- Al cambiar la simulación, revisa qué estado debe persistir y actualiza la captura, la validación y la restauración en el mismo cambio. Guarda identificadores del archivo para las referencias entre entidades.
- Siempre que un cambio requiera incrementar `VERSION` en `saves/save_games.gd`, pregunta al usuario si quiere migrar las partidas de la versión inmediatamente anterior a la nueva. Haz la pregunta antes de modificar el formato y espera su respuesta.
- Si el usuario quiere migrar, implementa y verifica la migración de la versión anterior a la nueva. Si no quiere migrar, rechaza las partidas de formatos anteriores con un mensaje claro de versión incompatible. La validación del formato actual debe exigir todos los campos que la captura escribe y la restauración puede leerlos por acceso directo.
- Verifica en Godot que el estado cambiado sobreviva a guardar, salir y cargar. Al restaurar, comprueba que se recalculen los datos derivados y que se conserven los efectos económicos ya aplicados.
