# Sounds of the cars and of the world around them.
#
# Original (values only, VERIFIED in the program): engine kind per chassis
# (0x440DC8), files (0x440EE0), pitch and volume over the wheel speed, skidding,
# turbo (0x444DB0), 3D range 30..150, start signal (0x40FE40), fanfares
# (0x44A9B0, 0x449570), steps on foot (0x450E70), the world's Sound records.
# The original has impact sounds for cars, but nothing ever sets them off.
extends Node

const WorldCache = preload("res://assets/world_cache_root.gd")
const OriginalCar = preload("res://worlds/original_car_model.gd")

const RANGE_MIN: float = 30.0
const RANGE_MAX: float = 150.0
const IDLE_SPEED: float = 12.0 # wheel speed below which the engine idles
const HOVER: int = 5
const SURFER: int = 6
# Engine kind by wheel model 0..13 of the chassis (jump table 0x4424A4).
const KIND_BY_WHEEL: Array[int] = [1, 4, 3, 3, 3, 3, 3, 3, 1, 0, 6, 0, 2, 5]
# kind: [running, idling]
const ENGINES: Array[Array] = [
	["ENGINES/LOOPED/2STRREV", "ENGINES/LOOPED/2STIDLE"],
	["ENGINES/LOOPED/SMALDREV", "ENGINES/LOOPED/SMALDIDL"],
	["ENGINES/LOOPED/BIGDREV", "ENGINES/LOOPED/BIGDIDLE"],
	["ENGINES/LOOPED/REVPET1", "ENGINES/LOOPED/IDLEPET2"],
	["ENGINES/LOOPED/REVPET2", "ENGINES/LOOPED/IDLEPET2"],
	["MARS/UFO02", "MARS/BLUEENG"],
	["ENGINES/LOOPED/LANDYAT", "CAR EFFECTS/LOOPED/GRAVEL"],
]
const SKID: String = "CAR EFFECTS/LOOPED/GRAVEL"
const TURBO: String = "ENGINES/LOOPED/RAGELOOP"
const TURBO_START: String = "ENGINES/LOOPED/RAGEBOOM"
const PIT_HUM: String = "COMMON/PITSHUM"
const PIT_HUM_SECONDS: float = 0.3
const STEPS := {3: "FOOTSTEP/GRASS04", 8: "FOOTSTEP/GRASS05"} # frame of RUN_LOOP
const STEP_FPS: float = 15.0

var race: Node = null
var root: String = ""
var played: Array[String] = [] # one-shot sounds, for the checks
var cars: Dictionary = {}      # player index -> loops and their state
var world: Array[AudioStreamPlayer3D] = []
var _streams: Dictionary = {}
var _count: int = -1
var _hidden: int = 0 # golden bricks still to be found


func setup(owner_race: Node) -> void:
	race = owner_race
	name = "RaceSounds"
	# sounds-v1 has no manifest, it sits beside the other bundles.
	root = str(WorldCache._resolve_bundle("source-models-gltf-v1").get("root", "")).trim_suffix("source-models-gltf-v1/") + "sounds-v1/"


# The world's Sound records: loops on the object they name as their parent.
func add_world(records: Array, layers, movers: Array) -> void:
	var by_name := {}
	for r: Dictionary in records:
		by_name[str(r.name)] = r
	for r: Dictionary in records:
		if str(r["class"]) != "Sound" or r.files.is_empty():
			continue
		var holder: Dictionary = by_name.get(str(r.parent), {})
		if holder.is_empty() or layers != null and not (layers.active(r) and layers.active(holder)):
			continue
		var b: PackedByteArray = Marshalls.base64_to_raw(str(r.payload_base64))
		var player: AudioStreamPlayer3D = _loop(str(r.files[0].wav).trim_prefix("sounds-v1/").trim_suffix(".wav"),
			b.decode_float(0x118), b.decode_float(0x11c))
		if player == null:
			continue
		player.volume_db = linear_to_db(b.decode_float(0xfc))
		player.pitch_scale = b.decode_float(0x104)
		var node: Node3D = null
		for moving: Node in movers:
			node = moving.nodes.get(str(r.parent), node)
		if node != null:
			node.add_child(player)
		else:
			add_child(player)
			player.position = preload("res://worlds/world_mobiles.gd").place_of(holder, by_name).origin
		world.append(player)
		player.play()


func _stream(file: String, loop: bool) -> AudioStreamWAV:
	var key: String = file + ("#" if loop else "")
	if not _streams.has(key):
		var path: String = root + file + ".wav"
		var stream: AudioStreamWAV = AudioStreamWAV.load_from_file(path) if FileAccess.file_exists(path) else null
		if stream != null and loop:
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_end = int(stream.get_length() * stream.mix_rate)
		_streams[key] = stream
	return _streams[key]


# Full up to `near`, then falling with near / distance, silent from `far` on.
func _loop(file: String, near: float = RANGE_MIN, far: float = RANGE_MAX) -> AudioStreamPlayer3D:
	return player_for(_stream(file, true), near, far)


static func player_for(stream: AudioStreamWAV, near: float = RANGE_MIN, far: float = RANGE_MAX) -> AudioStreamPlayer3D:
	if stream == null:
		return null
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.unit_size = near if near > 0.0 else RANGE_MIN
	player.max_distance = far if far > 0.0 else RANGE_MAX
	player.max_db = 0.0
	player.attenuation_filter_cutoff_hz = 20500.0 # no muffling
	return player


# One sound at a place of the world.
func play(file: String, at: Vector3, volume: float = 1.0) -> void:
	played.append(file)
	var player: AudioStreamPlayer3D = player_for(_stream(file, false))
	if player == null:
		return
	player.volume_db = linear_to_db(volume)
	add_child(player)
	player.position = at
	player.finished.connect(player.queue_free)
	player.play()


# One sound for everybody (signals and fanfares). Seconds the music steps back for a fanfare.
const FANFARES := {"FANFARE/FF_FLAP": 1.4, "FANFARE/FF_WIN": 3.9, "FANFARE/FF_LOSE": 3.6, "FANFARE/FF_GOLD": 5.0, "FANFARE/FF_CARBO": 2.55}
func announce(file: String, volume: float = 1.0) -> void:
	played.append(file)
	var music: Node = get_node_or_null("/root/Music")
	if music != null and FANFARES.has(file):
		music.duck(FANFARES[file])
	var stream: AudioStreamWAV = _stream(file, false)
	if stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = linear_to_db(volume)
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()


func hum(index: int) -> void:
	if cars.has(index):
		cars[index].hum = PIT_HUM_SECONDS


func _add_car(player: Dictionary) -> void:
	var car := {"loops": {}, "skid": 0.0, "turbo": 0.0, "hum": 0.0, "kind": -1, "frame": 0.0, "gate": null, "lap": 0, "done": false}
	cars[player.index] = car
	if player.has("viewport"): # plays at this computer
		player.viewport.audio_listener_enable_3d = true
	if player.vehicle.has_node("Boss"):
		return # runs, has no engine
	car.kind = kind_of(player.vehicle)
	var files := {"run": ENGINES[car.kind][0], "idle": ENGINES[car.kind][1], "skid": SKID, "turbo": TURBO, "hum": PIT_HUM}
	for key: String in files:
		var loop: AudioStreamPlayer3D = _loop(files[key])
		if loop != null:
			player.vehicle.add_child(loop)
			car.loops[key] = loop


static func kind_of(vehicle: Node) -> int:
	for model: Node in vehicle.find_children("*", "Node3D", true, false):
		if model.has_meta(&"lr2_chassis_id"):
			for car: Dictionary in OriginalCar.every_car():
				if int(car.chassis_id) == int(model.get_meta(&"lr2_chassis_id")):
					return KIND_BY_WHEEL[int(car.wheel_config.wheel_model_index)]
	return KIND_BY_WHEEL[0]


# {run: [pitch, volume], idle: [pitch, volume]} for a wheel speed (0x444DB0).
static func engine(kind: int, speed: float) -> Dictionary:
	var w: float = maxf(speed, IDLE_SPEED)
	match kind:
		0:
			return {"run": [0.3 + w / 90.0, 0.8], "idle": [0.7 + w / 90.0, 0.8 - w / 80.0]}
		1, 2:
			return {"run": [0.6 + w / 80.0, 0.8], "idle": [0.75 + w / 85.0, 0.8 - w / 80.0]}
		HOVER:
			return {"run": [0.5 + w / 80.0, 0.1 + w / 128.0], "idle": [0.8 + w / 85.0, 0.2 + w / 200.0]}
		SURFER:
			return {"run": [0.5 + w / 90.0, 0.1 + w / 60.0], "idle": [0.8 + w / 85.0, 0.0]}
	return {"run": [0.5 + w / 80.0, 0.8], "idle": [0.8 + w / 85.0, 0.8 - w / 80.0]}


func _set_loop(car: Dictionary, key: String, volume: float, pitch: float = 1.0) -> void:
	var loop: AudioStreamPlayer3D = car.loops.get(key, null)
	if loop == null:
		return
	if volume <= 0.0:
		loop.stop()
		return
	loop.volume_db = linear_to_db(minf(volume, 1.0))
	loop.pitch_scale = pitch
	if not loop.playing:
		loop.play()


func _physics_process(delta: float) -> void:
	if race == null or not race.ready_for_race:
		return
	for player: Dictionary in race.players:
		if not cars.has(player.index):
			_add_car(player)
		_tick_car(cars[player.index], player.vehicle, delta)
		if player.has("viewport"):
			_tick_signals(cars[player.index], player)
	if race.explore != null:
		if race.explore.bricks.size() < _hidden:
			announce("FANFARE/FF_GOLD")
		_hidden = race.explore.bricks.size()


func _tick_car(car: Dictionary, vehicle: Node3D, delta: float) -> void:
	var steps: float = delta * 30.0 # original updates
	car.hum = maxf(car.hum - delta, 0.0)
	_set_loop(car, "hum", 0.7 * car.hum / PIT_HUM_SECONDS)
	if vehicle.on_foot:
		for key: String in ["run", "idle", "skid", "turbo"]:
			_set_loop(car, key, 0.0)
		car.skid = 0.0
		_tick_steps(car, vehicle)
		return
	if car.kind < 0:
		return
	var speed: float = 0.0
	for w: float in vehicle.wheel_speeds:
		speed = maxf(speed, absf(w))
	var sound: Dictionary = engine(car.kind, speed)
	for key: String in sound:
		_set_loop(car, key, sound[key][1], sound[key][0])
	if car.kind != HOVER:
		var slip: float = maxf(vehicle.wheel_slip[2], vehicle.wheel_slip[3])
		if slip >= 3.0:
			car.skid = minf(car.skid + 0.1 * steps, 0.6)
			_set_loop(car, "skid", car.skid + 0.4, 0.8 + (slip - 3.0) / 1024.0)
		elif car.skid > 0.0:
			car.skid = maxf(car.skid - 0.2 * steps, 0.0)
		else:
			_set_loop(car, "skid", 0.0)
	if vehicle.turbo_strength > 0.0:
		if car.turbo == 0.0 and vehicle.turbo_strength > 0.25:
			play(TURBO_START, vehicle.global_position)
		car.turbo = minf(car.turbo + 0.1 * steps, 1.0)
	else:
		car.turbo = maxf(car.turbo - 0.1 * steps, 0.0)
	_set_loop(car, "turbo", car.turbo * 0.7)


func _tick_steps(car: Dictionary, vehicle: Node3D) -> void:
	var runner = vehicle.get_node_or_null("Runner")
	if runner == null or runner.player == null or not str(runner.player.current_animation).begins_with("run"):
		return
	var frame: float = runner.player.current_animation_position * STEP_FPS
	for mark: int in STEPS:
		if car.frame < mark and mark <= frame or frame < car.frame and (car.frame < mark or mark <= frame):
			play(STEPS[mark], vehicle.global_position, 0.5)
	car.frame = frame


# Start signal, gates, last lap and finish of a human player.
func _tick_signals(car: Dictionary, player: Dictionary) -> void:
	if race.has_method("is_explore") and (race.is_explore() or race.is_bonus()):
		return
	var state: Dictionary = player.race.snapshot()
	if player.index == (0 if race.get("lan") == null else race.lan.me):
		var counting: bool = state.phase == "countdown" and race.signal_step > 0.0
		var count: int = ceili(float(state.countdown_remaining_seconds) / race.signal_step) if counting else 0
		if count != _count:
			if count > 3:
				pass # still on the grid
			elif count > 0:
				announce("COMMON/321")
			elif _count > 0:
				announce("COMMON/GO")
			_count = count
	if player.finished:
		if not car.done:
			announce("FANFARE/FF_WIN" if player.place == 1 else "FANFARE/FF_LOSE")
		car.done = true
		return
	car.done = false
	var gate: Variant = state.get("next_checkpoint_index")
	var lap: int = int(state.get("current_lap", 0))
	if state.phase == "racing" and car.gate != null and gate != car.gate:
		if lap > car.lap and lap == int(state.configured_laps) and lap > 1:
			announce("FANFARE/FF_FLAP")
		else:
			announce("COMMON/CHECKPT", 0.75)
	car.gate = gate if state.phase == "racing" else null
	car.lap = lap
