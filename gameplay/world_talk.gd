# People of a world: they stand around while exploring and in the foyers, and
# talk, challenge or open a jump point when a car is near and the player asks.
#
# Original (values only): cScriptTrigger = position +52, radius +64, script +68,
# second script +196; it fires inside the radius when the action button goes
# down (0x47EAB0). A script with $hotspot n leads to world n (0x43AD60). The
# four challengers stand at default_<name>pos; the second script plays while
# their race is not open yet. $savepositions puts the car back afterwards.
# In Sandy Bay an arrow shows the way: to the newest challenger, once all four
# are beaten to a jump point, the newest one or the one chosen after a talk with
# $sparkymenu (0x411D40, 0x43AC30, 0x4117F0).
# A speech bubble turns 3 above the figure a car could talk to (0x47ED20),
# four pictures of 10 steps each.
# [A] the button is "fire", the figures only move near a car, elsewhere
# $sparkymenu opens the pause menu.
# A new game starts with a drive (stage 1 and 2 of progression/sandy_adventure.gd):
# the arrow leads to Sparky at the beach (INTRO2) and back to the town hall
# (INTRO3), where all four challengers stand; only then they take their places.
extends Node3D

const LH = preload("res://shared/lh_to_godot.gd")
const Films = preload("res://gameplay/story/world_films.gd")
const Stage = preload("res://gameplay/story/film_stage.gd")
const FilmActor = preload("res://gameplay/story/film_actor.gd")
const ScriptSource = preload("res://gameplay/story/script_source.gd")
const CutsceneScript = preload("res://gameplay/story/cutscene_script.gd")
const Adventure = preload("res://progression/sandy_adventure.gd")
const PlayerSettings = preload("res://shared/player_settings.gd")
const JUMP_WORLDS := ["", "arctic", "dino", "mars", "carcraze"]
const LIVELY_DISTANCE: float = 80.0

var race # original_track_race.gd or a scene built on it
var talkers: Array = [] # {script, folder, file, second, position, radius, challenge}
var figures: Dictionary = {} # name -> FilmActor
var film = null
var launched: Dictionary = {}

var _world: String
var _data: Dictionary
var _records: Array
var _layers
var _places: Dictionary = {}
var _down: Array = [true, true, true, true]
var _word: String = ""
var bubble := preload("res://gameplay/speech_bubble.gd").new()
var _stage: int = 0
var guided: int = 2 # world whose jump point the arrow shows, at first Dino Island


func setup(owner_race, world_id: String, data: Dictionary, records: Array, layers) -> void:
	name = "WorldTalk"
	race = owner_race
	_world = world_id
	_data = data
	_records = records
	var strings = preload("res://gameplay/story/lego_strings.gd").new()
	strings.load_language("ger")
	_word = strings.text("TALK")
	add_child(bubble)
	_layers = layers
	var progress = preload("res://progression/game_progress.gd").new()
	if progress.load_file() and int(progress.unlock_order.back()) > 0:
		guided = int(progress.unlock_order.back())
	_populate()


# Puts everybody where the stage of the story wants them.
func _populate() -> void:
	for figure in figures.values():
		figure.free()
	figures.clear()
	talkers.clear()
	_places.clear()
	var layers = _layers
	var island = Adventure.new()
	island.load_saved()
	if _world == "sandy" and island.stage == 0: # the first film is over when the drive begins
		island.stage = 1
		island.save()
	_stage = island.stage
	var minifigs: Array = _data.get("minifigs", [])
	if _world == "sandy":
		var prefix: String = "intro3_" if _stage == 2 else "default_"
		for record: Dictionary in _records:
			var place: String = str(record.name).strip_edges().to_lower()
			if record.has("transform") and place.begins_with(prefix) and place.ends_with("pos"):
				_places[place.trim_prefix(prefix).trim_suffix("pos")] = Stage._raw_pose(record.transform)
			elif record.has("transform") and _stage == 1 and place == "intro2_sparkypos":
				_places.sparky = Stage._raw_pose(record.transform)
		if _stage == 1:
			minifigs = minifigs + [{"name": "sparky", "kind_u32_34": FilmActor.KINDS.find_key(FilmActor.NAMED.SPARKY)}]
	for entry: Dictionary in minifigs:
		var key: String = str(entry.name).strip_edges().to_lower()
		if (layers != null and key != "sparky" and not layers.active(entry)) \
				or (_stage < 2 and _world == "sandy" and Adventure.CHALLENGES.any(func(c): return c.challenge.begins_with(key.to_upper() + "CHALLENGE"))):
			continue
		var figure = FilmActor.new()
		if figure.build(key, str(FilmActor.KINDS.get(int(entry.kind_u32_34), "")), "cb_idle"):
			add_child(figure)
			figure.transform = _places[key] if _places.has(key) else Stage._pose(entry)
			figure.advance(0.0)
			figures[key] = figure
		else:
			figure.free()
	for record: Dictionary in _records:
		if str(record["class"]) == "cScriptTrigger" and (layers == null or layers.active(record)):
			_read_trigger(Marshalls.base64_to_raw(str(record.payload_base64)))


func _exit_tree() -> void:
	FilmActor.release()


func _read_trigger(b: PackedByteArray) -> void:
	var radius: float = b.decode_float(64)
	var file: String = _file(b, 68)
	var waits: bool = _stage in [1, 2] and file == Adventure.INTRO_SCRIPTS[_stage]
	if radius < 1.0 or file.begins_with("INTRO") and not waits \
			or _stage < Adventure.FIRST_CHALLENGE_STAGE and Adventure.CHALLENGES.any(func(c): return c.challenge == file):
		return
	var script = CutsceneScript.new()
	var folder: String = Films.FOLDERS[_world]
	if file == "SPARKY FOYER.TXT": # shared by all worlds, beside their folders
		folder = "ARCTIC"
		file = "../" + file
	if not script.parse(str(ScriptSource.read_script(folder, file).get("text", ""))).ok or not figures.has(script.trigger):
		return
	talkers.append({"script": script, "folder": folder, "file": file, "second": _file(b, 196), "radius": radius,
		"position": LH.pos(Vector3(b.decode_float(52), b.decode_float(56), b.decode_float(60))),
		"challenge": Adventure.CHALLENGES.find_custom(func(c): return c.challenge == file) if _world == "sandy" else -1})


# File name as the script bundles spell it, below the world's folder.
static func _file(b: PackedByteArray, at: int) -> String:
	var path: String = b.slice(at, at + 128).get_string_from_ascii().replace("\\", "/").to_upper()
	return ("jump point/SANDY ISLAND/" if path.contains("/JUMP POINT/") else "") + path.get_file()


# The talker a car stands by, {} without one.
func near(at: Vector3) -> Dictionary:
	for talker: Dictionary in talkers:
		if at.distance_to(talker.position) < talker.radius:
			return talker
	return {}


# Target of the arrow (ui/guide_arrow.gd), {} = none.
func guide() -> Dictionary:
	if _world != "sandy" or film != null:
		return {}
	for talker: Dictionary in talkers:
		if talker.file.begins_with("INTRO") or talker.challenge >= 0 and talker.challenge == _stage - Adventure.FIRST_CHALLENGE_STAGE \
				or _stage >= Adventure.FINAL_STAGE and talker.script.hotspot == guided:
			return {"position": talker.position, "normal": Vector3.UP, "radius": 0.0}
	return {}


func note_for(index: int) -> String:
	if near(race.players[index].vehicle.global_position).is_empty():
		return ""
	var settings: Dictionary = PlayerSettings.of(index)
	var key: String = PlayerSettings.button_name(settings.pad.fire) if int(race.players[index].pad_device) >= 0 else PlayerSettings.key_name(settings.keys.fire)
	return "%s: %s" % [key, _word]


func _show_bubble(delta: float) -> void:
	bubble.show_over(Vector3.INF, delta)
	for index: int in race.player_count:
		var talker: Dictionary = near(race.players[index].vehicle.global_position)
		if not talker.is_empty() and film == null:
			bubble.show_over(figures[talker.script.trigger].position, 0.0)


func tick(delta: float) -> void:
	_show_bubble(delta)
	for index: int in race.player_count:
		var at: Vector3 = race.players[index].vehicle.global_position
		for figure in figures.values():
			if figure.position.distance_to(at) < LIVELY_DISTANCE:
				figure.advance(delta / race.player_count)
		var device: int = int(race.players[index].pad_device)
		var down: bool = PlayerSettings.key_down(index, "fire") \
			or device >= 0 and Input.is_joy_button_pressed(device, PlayerSettings.of(index).pad.fire)
		var pressed: bool = down and not _down[index]
		_down[index] = down
		if pressed and film == null:
			var talker: Dictionary = near(at)
			if not talker.is_empty():
				start(talker, index)
				return


func start(talker: Dictionary, index: int) -> void:
	if talker.script.hotspot > 0:
		var back: Dictionary = race.explore_config(race.player_count)
		back.start_at = str(talker.script.trigger).replace("_sparky", "_carpos")
		_leave({"world": JUMP_WORLDS[talker.script.hotspot], "back": back})
		return
	var file: String = talker.file
	if talker.challenge >= 0:
		var island = Adventure.new()
		island.load_saved()
		if island.is_enabled(talker.challenge):
			_leave({"challenge": talker.challenge})
			return
		file = talker.second
	_play(talker.folder, file, index)


func _leave(to: Dictionary) -> void:
	launched = to
	race._handed_off = true
	race.ready_for_race = false
	if not race.change_scenes:
		return
	if to.has("world"):
		Films.enter_world(get_tree(), to.world, race.player_count, {"scene": race.SANDY_SCENE, "race": to.back})
	else:
		get_tree().root.set_meta(&"lr2_story_config", Adventure.challenge_film(to.challenge, race.player_count, true))
		race.LoadingScreen.change(get_tree(), Films.STORY_SCENE)


# A talk plays in the running world; the race stands still meanwhile.
func _play(folder: String, file: String, index: int) -> void:
	film = load(Films.STORY_SCENE).instantiate()
	film.process_mode = Node.PROCESS_MODE_ALWAYS
	film.scripts = [file]
	film.folder = folder
	film.player_name = PlayerSettings.of(index).name
	film.running_world = {"id": _world, "objects": _data, "records": _records, "places": _places, "player": index}
	film.done.connect(_over.bind(index))
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	get_tree().paused = true
	layer.add_child(film)
	if film != null: # an unreadable script is over at once
		_show_world(false)


func _show_world(shown: bool) -> void:
	race._view_root.visible = shown
	for player: Dictionary in race.players:
		player.vehicle.visible = shown
	for key: String in figures:
		figures[key].visible = shown or not film.current_cast().has(key)


func _over(index: int) -> void:
	var script = film.current
	var stage = film.stage
	if script != null and stage != null and not script.saves_positions and stage._places.has(script.car_position.to_lower()):
		var pose: Transform3D = stage._places[script.car_position.to_lower()]
		race.players[index].vehicle.reset_motion(pose.origin, pose.basis.get_euler().y)
		race.players[index].last_position = pose.origin
	_show_world(true)
	var layer: Node = film.get_parent()
	if script != null and (script.fades or film.cut): # 0x47FC21
		var black := ColorRect.new()
		black.color = Color.BLACK
		black.set_anchors_preset(Control.PRESET_FULL_RECT)
		layer.add_child(black)
		var tween: Tween = black.create_tween()
		tween.tween_property(black, "color:a", 0.0, preload("res://gameplay/story/film_stage.gd").FADE_TIME)
		tween.tween_callback(layer.queue_free)
		film.queue_free()
	else:
		layer.queue_free()
	film = null
	get_tree().paused = false
	race._menu_down = true # Escape that ended the talk must not open the pause
	_down.fill(true)
	if script != null and _stage in [1, 2] and script.name.to_lower() == ["intro2", "intro3"][_stage - 1]:
		var island = Adventure.new()
		island.load_saved()
		island.stage = maxi(island.stage, _stage + 1)
		island.save()
		_populate()
	if script != null and script.counts.has("$sparkymenu"):
		race.open_pause()
		if _world == "sandy" and _stage >= Adventure.FINAL_STAGE:
			race.race_menu.open_jump_points()
