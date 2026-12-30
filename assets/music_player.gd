extends Node
## Reproduce la música de fondo de todo el juego de forma continua,
## también al cambiar de escena (menú principal y mapa).

const MUSIC_PATH := "res://assets/distopia_music1.mp3"
const VOLUME_DB := -6.0

var _player: AudioStreamPlayer


func _ready() -> void:
	# Las ejecuciones sin pantalla no necesitan abrir la reproducción de audio.
	if DisplayServer.get_name() == "headless":
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	var stream := load(MUSIC_PATH) as AudioStreamMP3
	if stream != null:
		stream.loop = true
	_player.stream = stream
	_player.volume_db = VOLUME_DB
	add_child(_player)
	_player.play()


func _exit_tree() -> void:
	if _player != null:
		_player.stop()
		_player.stream = null
