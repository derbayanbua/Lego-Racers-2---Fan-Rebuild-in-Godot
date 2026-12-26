# People to talk to (gameplay/world_talk.gd): every trigger finds its figure,
# script and text, a talk plays in the running world and gives it back, the
# challengers and jump points lead on. Args after "--": --worlds=arctic,mars
extends SceneTree

const Progress = preload("res://progression/game_progress.gd")
const Adventure = preload("res://progression/sandy_adventure.gd")
const RaceScript = preload("res://gameplay/original_track_race.gd")
const META: StringName = &"lr2_race_config"
const EXPECTED := {"sandy": 25, "arctic": 6, "dino": 6, "mars": 6, "carcraze": 0}
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	run.call_deferred()


func _start(scene: String, config: Dictionary):
	root.set_meta(META, config)
	var node = load(scene).instantiate()
	node.change_scenes = false
	root.add_child(node)
	while not node.ready_for_race and node.startup_error.is_empty():
		await process_frame
	_check(node.ready_for_race, "%s starts: %s" % [str(config), node.startup_error])
	for _i: int in range(30):
		await physics_frame
	return node


func run() -> void:
	create_timer(300.0, true, false, true).timeout.connect(func(): print("WORLD_TALK FAILED: timeout"); quit(1))
	var worlds: Array = EXPECTED.keys()
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--worlds="):
			worlds = Array(arg.substr(9).split(","))
	var island = Adventure.new()
	island.stage = 4 # workman and postman wait
	island.save()
	for world: String in worlds:
		var explore: Dictionary = RaceScript.explore_config(2, "" if world == "sandy" else world)
		var node = await _start("res://gameplay/%s.tscn" % ("original_track_race" if world == "sandy" else "world_track_race"), explore)
		_check(node.talk.talkers.size() == EXPECTED[world], "%s: %d people to talk to" % [world, node.talk.talkers.size()])
		for talker: Dictionary in node.talk.talkers:
			await _talk(node, talker)
		if world == "sandy":
			await _press(node)
		node.queue_free()
		await process_frame
		if world == "sandy":
			continue
		var foyer = await _start("res://gameplay/world_foyer.tscn", {"humans": 1, "ai": 0, "world": world})
		# The people are on the static layer, active here too; Sparky is on the foyer's.
		var sparkys: Array = foyer.talk.talkers.filter(func(t): return t.file.ends_with("SPARKY FOYER.TXT"))
		_check(sparkys.size() == 1, "%s foyer: Sparky" % world)
		for talker: Dictionary in foyer.talk.talkers:
			await _talk(foyer, talker)
			var menu: bool = paused and foyer.race_menu != null and str(foyer.race_menu.entries).contains("explore")
			_check(menu == sparkys.has(talker), "%s foyer: only Sparky's help opens the menu (%s)" % [world, talker.file])
			paused = false
		foyer.queue_free()
		await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(island.save_path))
	print("WORLD_TALK_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)


func _talk(node, talker: Dictionary) -> void:
	var talk = node.talk
	var file: String = talker.file
	_check(not talk.near(talker.position).is_empty(), "%s within reach" % file)
	var car = node.players[0].vehicle
	var before: Vector3 = car.global_position
	talk.start(talker, 0)
	if talker.script.hotspot > 0:
		_check(talk.launched.world == talk.JUMP_WORLDS[talker.script.hotspot] and node._handed_off, "%s leads on" % file)
		_check(talk.launched.back.start_at.ends_with("jump_carpos"), "%s way back" % file)
		node._handed_off = false
		node.ready_for_race = true
		return
	if talker.challenge in [0, 1]:
		_check(talk.launched == {"challenge": talker.challenge}, "%s starts the challenge" % file)
		node._handed_off = false
		node.ready_for_race = true
		return
	await process_frame
	await process_frame
	var film = talk.film
	if film != null and not film.current.subtitles.is_empty():
		film.clock = maxf(film.clock, film.current.subtitles[0].time + 0.1) # some lines come late
		await process_frame
	_check(film != null and paused and not node._view_root.visible and not car.visible, "%s plays, the world waits" % file)
	if film == null:
		return
	_check(film.load_errors.is_empty() and film.stage.problems.is_empty() and film.box.text != "", "%s: %s %s" % [file, film.load_errors, film.stage.problems])
	_check(film.stage.camera.current and film.current_cast().size() >= 2, "%s camera" % file)
	film._finish()
	await process_frame
	_check(talk.film == null and node._view_root.visible and car.visible and talk.figures.values().all(func(f): return f.visible), "%s gives the world back" % file)
	if talker.script.saves_positions:
		_check(car.global_position.distance_to(before) < 0.5, "%s: car stays" % file)
	else:
		_check(car.global_position.distance_to(talker.position) < 30.0, "%s: car by the figure" % file)


# The real way: car in the circle, note on the screen, key.
func _press(node) -> void:
	paused = false
	var talker: Dictionary = node.talk.talkers.filter(func(t): return t.file == "GENERICMALE1.TXT")[0]
	node.players[1].vehicle.reset_motion(talker.position, 0.0)
	node.players[0].vehicle.reset_motion(talker.position + Vector3.UP * 200.0, 0.0) # high above everyone
	for _i: int in range(5):
		await physics_frame
	_check(node.players[1].banner.text.contains("Sprechen"), "note for the player who is near: " + node.players[1].banner.text)
	_check(node.talk.bubble.visible and node.talk.bubble.texture != null, "speech bubble over the figure")
	_check(not node.players[0].banner.text.contains("Sprechen"), "none for the other one: " + node.players[0].banner.text)
	var key := InputEventKey.new()
	key.physical_keycode = node.PlayerSettings.of(1).keys.fire
	key.pressed = true
	Input.parse_input_event(key)
	for _i: int in range(5):
		await physics_frame
	_check(node.talk.film != null and node.talk.film.player_name == node.PlayerSettings.of(1).name, "the key starts the talk")
	key.pressed = false
	Input.parse_input_event(key)
	if node.talk.film != null:
		node.talk.film._finish()
	await process_frame
