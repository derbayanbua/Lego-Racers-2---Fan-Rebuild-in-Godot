# Stage of the story films: the original world, the figures and vehicles of
# the script and the scripted camera.
#
# Decoded from the original film player (FUN_0045bc58, 0045d480, 0045d690,
# 004d65d0, 004d0f60; notes in own notes):
#  - OBJECT_* shots: camera = object + offset in the object's frame; the offset
#    runs from $startrelative towards $endrelative with (end - offset) * 0.25 * dt;
#    the object's front follows with (new - old) * 2 * dt.
#  - look point: target + $targetoffset in the target's frame, following with
#    (new - old) * $tracking * dt.
#  - horizontal view angle 100 degrees; $zoom changes it, 20..100 degrees.
# Not staged: the original's close-up when something blocks the view.
# [A] marks choices of the rebuild.
extends Node3D

const WorldCache = preload("res://assets/world_cache_root.gd")
const WorldCatalog = preload("res://worlds/world_catalog.gd")
const WorldScenery = preload("res://worlds/world_scenery.gd")
const IslandObjects = preload("res://worlds/island_world_objects.gd")
const SourceRegion = preload("res://worlds/sandy_source_region.gd")
const LH = preload("res://shared/lh_to_godot.gd")
const FilmActor = preload("res://gameplay/story/film_actor.gd")
const PlayerFigure = preload("res://shared/player_figure.gd")
const PlayerSettings = preload("res://shared/player_settings.gd")
const FilmSpline = preload("res://gameplay/story/film_spline.gd")
const WORLDS := {"SANDY ISLAND": "sandy", "ADVENTURERS": "dino", "ARCTIC": "arctic", "MARS": "mars", "CARCRAZE": "carcraze"}
const INTRO_PLACES := {"intro2": {"sparky": "intro2_sparkypos"},
	"intro3": {"workman2": "intro3_workman2pos", "postman": "intro3_postmanpos", "fireman": "intro3_firemanpos", "policeman": "intro3_policemanpos"}}
const VIEW_ANGLE: float = 100.0
const FADE_TIME: float = 0.75
const CAR_HEIGHT: float = 0.6 # [A] named places are hip high, the car model starts at its wheels

var camera: Camera3D
var clock: float = 0.0
var fade: float = 0.0      # 0 = clear, 1 = black
var audible: bool = true
var problems: Array[String] = []
var actors: Array = []
var mobiles: Dictionary = {} # name -> Node3D
var world_id: String = ""
var layers = null
var shot: Dictionary = {}

var players: Array = [] # for the weather round the camera (worlds/world_effects.gd)
var _region: Node3D # null in a running world
var _around: Array = [] # water and sky
var _player: int = 0
var _drivers: Dictionary = {}
var _scenery_mask: int = 0
var _objects: Dictionary = {}
var _records: Array = []
var _places: Dictionary = {}  # name -> Transform3D
var _splines: Dictionary = {} # name -> raw record
var _models: Dictionary = {}  # glTF path -> loaded movable object
var _cast: Node3D             # everything of the running script
var _script
var _next: int = 0
var _rides: Dictionary = {}   # mobile name -> {spline, distance, speed, up}
var _spinners: Dictionary = {} # name -> {node, axis, speed}
var _sounds: Dictionary = {}
var _fade_step: float = 0.0
var _shake: float = 0.0 # seconds left of the quake
var _jolt := Vector3.ZERO
var _front := Vector3.ZERO
var _offset := Vector3.ZERO
var _look := Vector3.ZERO
var _fresh: bool = false


func _exit_tree() -> void:
	for model: Variant in _models.values():
		if model != null:
			model.free()
	_models.clear()
	FilmActor.release()


# Plays in a world that already stands (gameplay/world_talk.gd): {id, objects,
# records, places, player[, cast]}. Its own vehicles and scenery stay as they
# are. cast: actor name in lower case -> {look, player} for the drivers of a race.
func open_running(running: Dictionary) -> void:
	world_id = running.id
	_objects = running.objects
	_records = running.records
	_player = running.player
	_drivers = running.get("cast", {})
	_read_places()
	_places.merge(running.places, true)
	_add_camera()


# Builds the world of a script folder. Returns {ok, error}.
func open(folder: String) -> Dictionary:
	world_id = str(WORLDS.get(folder, ""))
	if world_id.is_empty():
		return {"ok": false, "error": "no world for " + folder}
	var bundle: Dictionary = WorldCache._resolve_bundle("world-objects-v1/" + world_id) if world_id == "sandy" \
		else WorldCache.resolve_world_objects_bundle_for(str(WorldCatalog.info(world_id).objects))
	if not bundle.get("ok", false):
		return {"ok": false, "error": str(bundle.get("error", ""))}
	var data: Variant = LH.load_objects(str(bundle.root) + "objects.json")
	var records: Variant = JSON.parse_string(FileAccess.get_file_as_string(str(bundle.root) + "records.json"))
	if not data is Dictionary or not records is Dictionary:
		return {"ok": false, "error": "world objects unreadable"}
	_objects = data
	_records = records.records
	_read_places()
	var ground: Dictionary = _build_ground()
	if not ground.get("ok", false):
		return ground
	layers = preload("res://worlds/world_layers.gd").new()
	layers.load_world(world_id, "Foyer")
	_add_camera()
	players = [{"human": true, "index": 0, "camera": camera}]
	_build_light()
	return {"ok": true, "error": ""}


func _add_camera() -> void:
	camera = Camera3D.new()
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.far = 4000.0
	camera.cull_mask &= ~(0xF << 16) # what belongs to the view of one player
	camera.fov = VIEW_ANGLE
	add_child(camera)
	camera.make_current()


func _read_places() -> void:
	for key: String in ["minifigs", "cinematic_cameras", "foyer_positions"]:
		for entry: Dictionary in _objects.get(key, []):
			_places[str(entry.name).strip_edges().to_lower()] = _pose(entry)
	for spline: Dictionary in _objects.get("splines", []):
		_splines[str(spline.name).strip_edges().to_lower()] = spline
	for record: Dictionary in _records:
		var key: String = str(record.name).strip_edges().to_lower()
		if str(record["class"]) == "cCinematicTarget":
			var b: PackedByteArray = Marshalls.base64_to_raw(str(record.payload_base64))
			_places[key] = Transform3D(Basis.IDENTITY, LH.pos(Vector3(b.decode_float(52), b.decode_float(56), b.decode_float(60))))
		elif record.has("transform") and not _places.has(key):
			_places[key] = _raw_pose(record.transform)


# Front = -z like every model in Godot axes.
static func _pose(entry: Dictionary) -> Transform3D:
	var back := -Vector3(entry.forward[0], entry.forward[1], entry.forward[2]).normalized()
	var up := Vector3(entry.up[0], entry.up[1], entry.up[2]).normalized()
	return Transform3D(Basis(up.cross(back), up, back), Vector3(entry.position[0], entry.position[1], entry.position[2]))


static func _raw_pose(t: Dictionary) -> Transform3D:
	return _pose({"position": LH.arr(t.position), "forward": LH.arr(t.forward), "up": LH.arr(t.up)})


func _build_ground() -> Dictionary:
	var built: Dictionary
	if world_id == "sandy":
		_region = SourceRegion.new()
		add_child(_region)
		built = _region.load_region(SourceRegion.ISLAND_BASE)
		var material: Dictionary = preload("res://worlds/island_terrain_material.gd").build()
		if material.get("ok", false):
			for mesh: MeshInstance3D in _region.find_children("*", "MeshInstance3D", true, false):
				mesh.material_override = material.material
			preload("res://worlds/ground_cover.gd").add(_region, material.material, _region.holes)
	else:
		var info: Dictionary = WorldCatalog.info(world_id)
		_region = preload("res://worlds/world_terrain.gd").new()
		add_child(_region)
		built = _region.load_terrain(str(info.terrain[1]))
	if not built.get("ok", false):
		return {"ok": false, "error": "terrain: %s" % str(built.get("error", ""))}
	return {"ok": true, "error": ""}


func _sky_colours() -> Array:
	var colours: Dictionary = WorldCatalog.info(world_id) if world_id != "sandy" else {}
	return [colours.get("sky_top", Color(0.29, 0.50, 0.78)), colours.get("sky_horizon", Color(0.72, 0.80, 0.88))]


func _build_light() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_energy = 1.1
	add_child(sun)
	var sky := Sky.new()
	var look := ProceduralSkyMaterial.new()
	look.sky_top_color = _sky_colours()[0]
	look.sky_horizon_color = _sky_colours()[1]
	look.ground_horizon_color = look.sky_horizon_color
	sky.sky_material = look
	var settings := Environment.new()
	settings.background_mode = Environment.BG_SKY
	settings.sky = sky
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	settings.ambient_light_energy = 0.9
	var environment := WorldEnvironment.new()
	environment.name = "Surroundings"
	environment.environment = settings
	add_child(environment)


# --- one script ---------------------------------------------------------------

func begin(script) -> void:
	_script = script
	_next = 0
	clock = 0.0
	fade = 0.0
	_fade_step = 0.0
	_shake = 0.0
	_jolt = Vector3.ZERO
	shot = {}
	actors.clear()
	mobiles.clear()
	_rides.clear()
	_spinners.clear()
	_sounds.clear()
	if _cast != null:
		_cast.free()
	_cast = Node3D.new()
	add_child(_cast)
	if _region != null:
		_choose_layers()
		_build_mobiles([])
	elif not _drivers.is_empty():
		_build_mobiles(_used_names())
	var car: String = script.car_position.to_lower()
	if _places.has(car):
		_add_car(_places[car])
	# Where the film before left the figures (positions of the stage table 0x530c9c).
	for key: String in INTRO_PLACES.get(script.name.to_lower(), {}):
		var place: String = INTRO_PLACES[script.name.to_lower()][key]
		if _places.has(place):
			_places[key] = _places[place]
	for entry: Dictionary in script.actors:
		_add_actor(entry)
	for key: String in script.sounds:
		_add_sound(key, script.sounds[key])
	advance(0.0)


# Names the script uses, in lower case.
func _used_names() -> Array:
	var names: Array = [_script.car_position, _script.figure_position]
	names.append_array(_script.actors.map(func(a): return a.name))
	for event: Dictionary in _script.events:
		names.append_array(event.args)
		names.append(event.target)
		if event.has("shot"):
			names.append_array(event.shot.objects)
	return names.map(func(n): return str(n).to_lower())


# The original shows the layers of the running mode. [A] The film's mode is
# the one that contains the layers of the places it uses.
func _choose_layers() -> void:
	var used := {}
	var names: Array = _used_names()
	for record: Dictionary in _records:
		if names.has(str(record.name).strip_edges().to_lower()):
			var layer: int = int(layers.layer_by_offset.get(int(record.record_offset), 0))
			if layer <= 31:
				used[layer] = true
	var modes: Array = ["explore", "foyer", "track 1", "track 2", "track 3", "track 4", "track 5", "bonus"]
	var best: int = 0
	var most: int = -1
	var statics: int = int(layers.configs.get("static", 0))
	for mode: String in modes:
		# Sandy stores "all layers" for tracks it does not have.
		if not layers.configs.has(mode) or int(layers.configs[mode]) == 0xFFFFFFF:
			continue
		var mask: int = statics | int(layers.configs[mode])
		var hits: int = used.keys().filter(func(l): return mask & (1 << l) != 0).size()
		if hits > most:
			most = hits
			best = mask
	for layer: int in used:
		best |= 1 << layer
	layers.mask = best
	preload("res://shared/world_light.gd").set_world(_records, layers)
	if has_node("Sun"): # a film in a running race uses the race's
		preload("res://shared/world_look.gd").dress($Surroundings.environment, $Sun, _sky_colours()[0], _sky_colours()[1], 1, _world_number())
	if best == _scenery_mask:
		return
	_scenery_mask = best
	var old: Node = _region.get_node_or_null("OriginalScenery")
	if old != null:
		old.free()
	if world_id == "sandy":
		IslandObjects.layer_filter = layers
		IslandObjects.build(_region)
		IslandObjects.layer_filter = null
	else:
		WorldScenery.layer_filter = layers
		WorldScenery.build(_region, _objects, "", Vector3.ZERO, 0.0,
			_records.filter(func(r): return str(r["class"]) in ["cSpinner", "cPatch", "cWaterFall"]))
		WorldScenery.layer_filter = null
	for node: Node in _around:
		node.free()
	var water = preload("res://worlds/world_water.gd").new()
	_region.add_child(water)
	water.build(_records, _objects, layers, _region)
	var effects = preload("res://worlds/world_effects.gd").new()
	add_child(effects)
	effects.build(_records, layers, self)
	_around = [water, effects]


func _world_number() -> int:
	return ["sandy", "arctic", "dino", "mars", "carcraze"].find(world_id)


# Movable objects and the vehicles of the jump films, children on their parent;
# with names only those.
func _build_mobiles(names: Array) -> void:
	var models: String = str(WorldCache._resolve_bundle("source-models-gltf-v1").get("root", ""))
	for record: Dictionary in _records:
		if str(record["class"]) != "cGeneralMobile" or record.files.is_empty() \
				or (not layers.active(record) if names.is_empty() else not names.has(str(record.name).strip_edges().to_lower())):
			continue
		var model: String = models + str(record.files[0].get("gltf", ""))
		if not _models.has(model):
			_models[model] = WorldScenery._load(model)
		if _models[model] == null:
			continue
		var node: Node3D = _models[model].duplicate()
		var key: String = str(record.name).strip_edges().to_lower()
		node.transform = _raw_pose(record.transform)
		mobiles.get(str(record.parent).strip_edges().to_lower(), _cast).add_child(node)
		mobiles[key] = node
	for record: Dictionary in _records:
		var parent: String = str(record.parent).strip_edges().to_lower()
		if str(record["class"]) == "cSpinner" and mobiles.has(parent):
			var axis: Array = record.fields.axis.value
			_spinners[str(record.name).strip_edges().to_lower()] = {"node": mobiles[parent],
				"axis": LH.vec(axis).normalized(), "speed": -deg_to_rad(float(record.fields.speed.value))}


func _add_car(at: Transform3D) -> void:
	var chosen: Dictionary = preload("res://progression/custom_cars.gd").new().selected_car(_player + 1)
	var car: Node3D = preload("res://worlds/custom_car_model.gd").build(chosen) if not chosen.is_empty() else null
	if car == null:
		car = preload("res://worlds/original_car_model.gd").build(0)
	if car == null:
		problems.append("car model")
		return
	car.transform = at.translated(Vector3.DOWN * CAR_HEIGHT)
	_cast.add_child(car)
	mobiles["player car"] = car


func _add_actor(entry: Dictionary) -> void:
	var key: String = str(entry.name).to_lower()
	var look: String = str(FilmActor.NAMED.get(str(entry.name).to_upper(), ""))
	var own: Dictionary = {}
	# A figure of the world wins over the game's actor of the same name.
	for figure: Dictionary in _objects.get("minifigs", []):
		if str(figure.name).strip_edges().to_lower() == key:
			own = figure
			look = str(FilmActor.KINDS.get(int(figure.kind_u32_34), ""))
	if look.is_empty():
		for record: Dictionary in _records:
			if str(record["class"]) == "cSkeleton" and str(record.name).strip_edges().to_lower() == key:
				look = str(record.files[0].path).get_file().get_basename().to_lower()
	var actor = FilmActor.new()
	actors.append(actor)
	_cast.add_child(actor)
	var who: int = _player
	if _drivers.has(key):
		look = _drivers[key].look
		who = _drivers[key].player
	var clothes: Array = PlayerFigure.clothes(PlayerSettings.of(who).figure) if look == "PLAYER" else []
	if look.is_empty() or not actor.build(str(entry.name), look, str(entry.idle), clothes):
		problems.append("actor " + str(entry.name))
	actor.visible = _places.has(key)
	if actor.visible:
		actor.transform = _places[key]
	if key == "player":
		var stand: String = _script.figure_position.to_lower()
		if _places.has(stand):
			actor.place(_places[stand])
		elif mobiles.has("player car"):
			actor.place(mobiles["player car"].transform.translated_local(PlayerFigure.seat(mobiles["player car"])))


static func sound_file(file: String) -> AudioStreamWAV:
	var path: String = str(WorldCache.resolve_world_objects_bundle().get("root", "")).trim_suffix("sandy-world-objects-v1/") + "sounds-v1/" + file + ".wav"
	return AudioStreamWAV.load_from_file(path) if FileAccess.file_exists(path) else null


func _add_sound(key: String, sound: Dictionary) -> void:
	var file: String = str(sound.sample).to_upper().replace("\\", "/").trim_prefix("GAME DATA/SOUNDS/").get_basename()
	var stream: AudioStreamWAV = sound_file(file)
	if stream == null:
		problems.append("sound " + file)
		return
	if sound.looped:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = int(stream.get_length() * stream.mix_rate)
	var speaker := AudioStreamPlayer3D.new()
	speaker.stream = stream
	speaker.unit_size = 15.0 # [A] distance of full loudness
	var owner_node: Node3D = _node(str(sound.object))
	(owner_node if owner_node != null else _cast).add_child(speaker)
	_sounds[key] = speaker


# --- running ------------------------------------------------------------------

func _node(key: String) -> Node3D:
	key = key.to_lower()
	for i: int in range(actors.size()):
		if str(_script.actors[i].name).to_lower() == key:
			return actors[i]
	return mobiles.get(key, null)


# Moment of any object, camera point or place; {} when the world has none.
func _where(key: String) -> Dictionary:
	var node: Node3D = _node(key)
	if node != null:
		return {"at": node.global_transform, "size": node.radius if "radius" in node else 5.0}
	if _places.has(key.to_lower()):
		return {"at": _places[key.to_lower()], "size": 1.0}
	return {}


func advance(delta: float) -> void:
	clock += delta
	while _next < _script.events.size() and float(_script.events[_next].time) <= clock:
		_run(_script.events[_next])
		_next += 1
	for key: String in _rides:
		var ride: Dictionary = _rides[key]
		ride.distance += ride.speed * delta
		mobiles[key].transform = ride.spline.pose(ride.distance, ride.up)
	for spinner: Dictionary in _spinners.values():
		spinner.node.rotate_object_local(spinner.axis, spinner.speed * delta)
	for actor in actors:
		actor.advance(delta)
	fade = clampf(fade + _fade_step * delta, 0.0, 1.0)
	_film(delta)


# Jumps ahead without sound; figures, vehicles and camera catch up.
func skip_to(time: float) -> void:
	audible = false
	while clock < time - 0.0001:
		advance(minf(0.05, time - clock))
	audible = true


func _run(event: Dictionary) -> void:
	var args: Array = event.args
	var first: String = str(args[0]).to_lower() if not args.is_empty() else ""
	var actor = null
	if str(event.target).is_valid_int() and int(event.target) < actors.size():
		actor = actors[int(event.target)]
	match str(event.command):
		"$cinematic":
			shot = event.shot
			shot.begin = float(event.time)
			_fresh = true
		"$position":
			if actor != null and _places.has(first):
				actor.place(_places[first])
			elif mobiles.has(str(event.target).to_lower()) and _places.has(first):
				_rides.erase(str(event.target).to_lower())
				mobiles[str(event.target).to_lower()].transform = _places[first]
			else:
				problems.append("position " + first)
		"$linkto":
			var node: Node3D = _node(first)
			if actor == null or node == null or args.size() < 4:
				problems.append("link " + first)
				return
			actor.path = null
			actor.link = {"node": node, "offset": LH.pos(Vector3(float(args[1]), float(args[2]), float(args[3])))}
			actor.visible = true
		"$animation":
			if actor != null and actor.player != null:
				actor.animate(str(args[0]), str(args[1]).to_float() if args.size() > 1 else 0.0, str(args[2]).to_float() if args.size() > 2 else 1.0)
		"$expression":
			if actor != null:
				actor.express(str(args[0]), str(args[1]).to_float() if args.size() > 1 else 0.0)
		"$motion":
			if actor != null and _splines.has(first):
				actor.follow(FilmSpline.new(_splines[first]))
			elif args.size() > 3 and mobiles.has(str(event.target).to_lower()) and _splines.has(str(args[1]).to_lower()):
				if str(args[3]).to_float() == 0.0:
					_rides.erase(str(event.target).to_lower()) # speed 0 stops where it is
					return
				_rides[str(event.target).to_lower()] = {"spline": FilmSpline.new(_splines[str(args[1]).to_lower()]),
					"distance": 0.0, "speed": str(args[3]).to_float(), "up": int(args[2]) != 0}
			else:
				problems.append("motion %s %s" % [event.target, " ".join(args)])
		"$spinner":
			if _spinners.has(first):
				_spinners[first].speed = -str(args[1]).to_float()
			else:
				problems.append("spinner " + first)
		"$sound":
			if _sounds.has(first):
				if audible or _script.sounds[first].looped:
					_sounds[first].play()
			else:
				problems.append("play " + first)
		"$rendersleep": # 0 wakes an object of the world, here the shuttle's rockets
			var effects: Node = _effects()
			if effects != null and effects.steam.has(first):
				effects.steam[first].on = str(args[1]).to_int() == 0
			else:
				problems.append("wake " + first)
		"$effect":
			_effect(args.map(func(a): return str(a).to_upper()))


# The sky and smoke round the film, of its own stage or of the running world.
func _effects() -> Node:
	return _around[1] if _around.size() > 1 else get_tree().root.find_child("WorldEffects", true, false)


func _effect(args: Array) -> void:
	match args:
		["FADE", "UP", ..]:
			fade = 1.0
			_fade_step = -1.0 / FADE_TIME
		["FADE", "DOWN", ..]:
			fade = 0.0
			_fade_step = 1.0 / FADE_TIME
		["FADE", ..]:
			fade = 0.0
			_fade_step = 0.0
		["SHAKE", ..]:
			_shake = 1.0 # with strength 10 (0x480CD0)
		["SMOKE", ..]:
			if args.size() > 1 and _places.has(args[1].to_lower()):
				var effects: Node = _effects()
				if effects != null:
					effects.add_smoke(_places[args[1].to_lower()].origin)


# --- camera -------------------------------------------------------------------

func _film(delta: float) -> void:
	if shot.is_empty():
		return
	var kinds: PackedStringArray = str(shot.type).split("_")
	var names: Array = shot.objects
	var target_name: String = str(names[1] if names.size() > 1 else names[0]) if not names.is_empty() else ""
	var from: Dictionary = _where(str(names[0])) if not names.is_empty() else {}
	var done: float = clampf((clock - float(shot.begin)) / maxf(_shot_length(), 0.001), 0.0, 1.0)
	var eye: Vector3
	match kinds[0]:
		"OBJECT":
			if from.is_empty():
				_lost(str(names))
				return
			var front: Vector3 = -from.at.basis.z
			if _fresh:
				_front = front
				_offset = shot.start
			elif front.y < 0.8:
				_front += (front - _front) * minf(2.0 * delta, 1.0)
			_offset += (shot.end - _offset) * 0.25 * delta
			eye = from.at.origin + Vector3(_offset.z * _front.x - _offset.x * _front.z, _offset.y, _offset.z * _front.z + _offset.x * _front.x)
		"FIXED":
			if from.is_empty():
				_lost(str(names))
				return
			eye = from.at.origin
		"PATH":
			if names.is_empty() or not _splines.has(str(names[0]).to_lower()):
				_lost(str(names))
				return
			var path = FilmSpline.new(_splines[str(names[0]).to_lower()]) if _fresh else shot.path
			shot.path = path
			eye = path.position_at(done * path.length)
	var target: Dictionary = {}
	if kinds[-1] == "PATH" and _splines.has(target_name.to_lower()):
		if _fresh:
			shot.target_path = FilmSpline.new(_splines[target_name.to_lower()])
		target = {"at": Transform3D(Basis.IDENTITY, shot.target_path.position_at(done * shot.target_path.length)), "size": 1.0}
	else:
		target = _where(target_name)
	if target.is_empty():
		_lost(target_name)
		return
	_look = target.at.origin if _fresh else _look + (target.at.origin - _look) * minf(float(shot.tracking) * delta, 1.0)
	var look: Vector3 = _look + target.at.basis * LH.pos(shot.offset)
	var angle: float = _view_angle(eye.distance_to(target.at.origin), float(target.size), done)
	camera.fov = angle if _fresh else lerpf(camera.fov, angle, 1.0 - pow(0.99, delta * 30.0))
	_fresh = false
	if _shake > 0.0: # the quake of the Shockwave (0x46FBA7)
		var most: float = 0.1 * _shake * delta * 30.0
		_jolt = pow(0.8, delta * 30.0) * (_jolt + Vector3(randf_range(-most, most), randf_range(-most, most), randf_range(-most, most)))
		_shake -= delta
	else:
		_jolt = Vector3.ZERO
	var ahead: Vector3 = look - eye
	eye += _jolt
	if ahead.length() > 0.01 and ahead.normalized().cross(Vector3.UP).length() > 0.001:
		camera.global_transform = Transform3D(Basis.looking_at(ahead, Vector3.UP), eye)
	else:
		camera.position = eye


func _lost(what: String) -> void:
	problems.append("shot %s %s" % [shot.type, what])
	shot = {}


func _shot_length() -> float:
	if float(shot.length) > 0.0:
		return shot.length
	for i: int in range(_next, _script.events.size()):
		if _script.events[i].has("shot"):
			return float(_script.events[i].time) - float(shot.begin)
	return maxf(_script.length - float(shot.begin), 0.0)


# Horizontal view angle of the running shot in degrees.
func _view_angle(distance: float, size: float, done: float) -> float:
	var seen: float = rad_to_deg(atan(size / maxf(distance, 0.001)))
	var angle: float = VIEW_ANGLE
	match str(shot.zoom):
		"CUSTOM_SIZE": angle = seen * float(shot.zoom_value)
		"DEFAULT_SIZE": angle = seen * 6.0
		"VALUE": angle = float(shot.zoom_value)
		"ZOOM_IN_HOLD": angle = seen * (20.0 - 14.0 * minf(done * 2.0, 1.0))
		"ZOOM_IN": angle = seen * (20.0 - 14.0 * done)
		"HOLD_ZOOM_OUT": angle = seen * (20.0 - 14.0 * minf((1.0 - done) * 2.0, 1.0))
		"ZOOM_OUT": angle = seen * (20.0 - 14.0 * (1.0 - done))
	return clampf(angle, 20.0, 100.0)