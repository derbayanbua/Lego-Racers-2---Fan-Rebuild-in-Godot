# Original game music (music-v1, decoded from game data\music). Roles from the
# bundle manifest: menu.1 = menu; <world>.1 intro, .2 race, .3 boss intro,
# .4 boss race; bonus.1 = bonus game. The intro plays once; the race piece
# cuts in at the start signal and loops. File names per world: sandybay, arctic, dino, mars, xalax.
# Autoload "Music"; plays nothing headless (tests) or without the bundle.
extends Node

const WorldCache = preload("res://assets/world_cache_root.gd")
const WORLD_FILES := {"sandy": "sandybay", "arctic": "arctic", "dino": "dino", "mars": "mars", "carcraze": "xalax"}

var _player: AudioStreamPlayer
var _root: String = ""
var _current: String = ""
var _next: String = ""
var volume: float = 0.8
var _ducked: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	var Audio = preload("res://shared/audio_settings.gd")
	Audio.apply(Audio.load_settings())
	_player.bus = "Music"
	add_child(_player)
	var bundle: Dictionary = WorldCache._resolve_bundle("music-v1")
	_root = str(bundle.root) if bundle.get("ok", false) else ""


func _enabled() -> bool:
	return not _root.is_empty() and DisplayServer.get_name() != "headless"


func play_menu() -> void:
	_play("menu_1", "")


# world: sandy/arctic/dino/mars/carcraze; boss = track 5 race; bonus game.
func play_race(world: String, boss: bool = false, bonus: bool = false) -> void:
	if bonus:
		_play("bonus_1", "")
		return
	var w: String = str(WORLD_FILES.get(world, "sandybay"))
	if boss and w != "sandybay":
		_play(w + "_3", w + "_4")
	else:
		_play(w + "_1", w + "_2")


# A fanfare sounds: the music steps back to 0.11 until it is over (0x44ABD0).
func duck(seconds: float) -> void:
	_ducked = maxf(_ducked, seconds)
	_set_volume()


func _process(delta: float) -> void:
	if _ducked > 0.0:
		_ducked -= delta
		if _ducked <= 0.0:
			_set_volume()


func _set_volume() -> void:
	var loud: float = linear_to_db(maxf(volume, 0.0001))
	if _ducked > 0.0: # the option's volume counts in the original's 0.11
		loud = minf(loud, linear_to_db(0.11) - AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")))
	_player.volume_db = loud


func stop() -> void:
	_current = ""
	_next = ""
	if _player != null:
		_player.stop()


func _play(first: String, then_loop: String) -> void:
	if not _enabled() or first == _current:
		return
	var stream := _load(first)
	if stream == null:
		return
	_current = first
	_next = then_loop
	if then_loop.is_empty():
		_loop(stream)
	_player.stream = stream
	_set_volume()
	_player.play()


# Start signal: the intro makes way for the race piece.
func go() -> void:
	if _next.is_empty():
		return
	var stream := _load(_next)
	if stream == null:
		return
	_loop(stream)
	_current = _next
	_next = ""
	_player.stream = stream
	_player.play()


func _load(name: String) -> AudioStreamWAV:
	var path: String = _root + "tracks/%s.wav" % name
	return AudioStreamWAV.load_from_file(path) if FileAccess.file_exists(path) else null


func _loop(stream: AudioStreamWAV) -> void:
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = stream.data.size() / maxi(1, (2 if stream.format == AudioStreamWAV.FORMAT_16_BITS else 1) * (2 if stream.stereo else 1))
