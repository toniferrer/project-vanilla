# Instrucciones para ProjectVanilla

- Consulta [AGENTS.md](AGENTS.md) al inicio de cada petición, aunque no se solicite ningún cambio.

## Importante antes de modificar nada

- Antes de hacer cualquier cambio en el proyecto, lee [README.md](README.md) para tener en cuenta todos los sistemas del juego.
- Todas las cosas que no tengas claras como tienen que ser o que hace preguntame, nunca des por supuesto algo.

## Estructura del proyecto

- Actualiza el inventario de [README.md](README.md) en el mismo cambio si creas, mueves, renombras o eliminas un archivo, o si cambia su responsabilidad principal.

## Interfaz del juego

- Mantén el estilo Liquid Glass en los cambios de interfaz. Usa paneles translúcidos de tono azul pizarra, bordes redondeados, reflejos suaves y texto claro que pueda leerse sobre el mapa y la cuadrícula.
- Usa `ui/glass_theme.tres` como tema compartido para paneles, botones, pestañas, deslizadores y ayudas emergentes. Reutiliza los estilos y las variantes existentes. Si un nuevo estilo es reutilizable, defínelo en ese tema.
- Reutiliza `GlassMaterial` para los paneles con efecto de cristal. El shader `ui/glass_surface.gdshader` dibuja el fondo translúcido y los reflejos fijos sin capturar, desenfocar ni refractar el mapa.
- Mantén visibles los estados de los controles, incluidos la selección, el foco de teclado y los botones deshabilitados. Conserva el tono rojizo de **Demoler** y los colores que identifican cada tipo de edificio.
- Mantén los textos de interfaz en español. Al añadir o mover un panel interactivo, revisa `covers_pointer()` en `ui/game_ui.gd` y comprueba que los clics sobre el panel no activen herramientas en el mapa.
- Verifica los cambios visuales en Godot con el mapa y la cuadrícula de construcción de fondo. Revisa la legibilidad, los desplegables abiertos y los controles tanto en una ventana amplia como en una más pequeña.
- En el panel de leyes cualquier ley tiene que ir dentro de un desplegable de su ambito, como actualmente se muestran las leyes sobre precio del alquiler.
- En toda la UI los saldos de dinero en negativo se tienen que mostrar en rojo y los positivos en verde.

## Precios e inflación

- Al crear o modificar un sistema de precios, aplica el índice acumulado de CityEconomy a los precios y costes automáticos en ç. El índice cambia el 1 de enero según la inflación anual. Usa el mismo precio efectivo en cobros, comprobaciones y textos de interfaz.
- Conserva los importes fijados por el jugador, incluidos los alquileres, el salario mínimo legal y las tarifas de tranvía. Conserva también los saldos, los registros históricos y el valor contable de las existencias. Las operaciones de reservas usan el tipo de cambio vigente.

## Guardado y carga de partidas

- Al cambiar la simulación, revisa qué estado debe persistir y actualiza la captura, la validación y la restauración en el mismo cambio. Guarda identificadores del archivo para las referencias entre entidades.
- Mantén la carga de partidas anteriores mediante valores por defecto para campos nuevos o migraciones cuando cambie el formato. Conserva también un mensaje claro para versiones incompatibles.
- Verifica en Godot que el estado cambiado sobreviva a guardar, salir y cargar. Al restaurar, comprueba que se recalculen los datos derivados y que se conserven los efectos económicos ya aplicados.
