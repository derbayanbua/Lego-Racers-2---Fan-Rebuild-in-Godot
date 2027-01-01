# The whole adventure with its real scene changes: every film, drive, race, result
# menu and way back follows from the one before; only the driving is left out (the
# car is put at the goal, the race is won at once).
#   --part=sandy     new game in the menu .. four challengers .. jump to Dino Island
#   --part=dino|mars|arctic|carcraze   foyer, tracks 1 to 4, boss, next world or credits
# Marker: PLAYTHROUGH_CHECKS=<n> FAILURES=0
extends SceneTree

const Adventure = preload("res://progression/sandy_adventure.gd")
const Progress = preload("res://progression/game_progress.gd")
const META: StringName = &"lr2_race_config"
const WORLDS := ["sandy", "arctic", "dino", "mars", "carcraze"]
const ORDER := [0, 2, 3, 1, 4] # as the worlds open
const PATIENCE: int = 90000 # ms for one step
var checks: int = 0
var failures: Array = []
var films: Array = []
var _last: Node = null


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		print("PLAYTHROUGH FAILED: " + label)


func _initialize() -> void:
	_run.call_deferred()


func _progress():
	var p = Progress.new()
	p.load_file()
	return p


func _stage() -> int:
	var island = Adventure.new()
	island.load_saved()
	return island.stage


# Waits for the next scene after `_last` that is ready; films in between are
# noted and ended. null after PATIENCE.
func _next_scene(wanted: String) -> Node:
	var until: int = Time.get_ticks_msec() + PATIENCE
	while Time.get_ticks_msec() < until:
		await process_frame
		var scene: Node = current_scene
		if scene == null or scene == _last:
			continue
		if str(scene.get("startup_error")) not in ["", "<null>"]:
			_check(false, "%s does not start: %s" % [scene.scene_file_path, scene.startup_error])
			return null
		if "ready_for_race" in scene and not scene.ready_for_race:
			continue
		_last = scene
		if scene.scene_file_path.ends_with("story_scene.tscn"):
			_check(scene.load_errors.is_empty(), "film %s: %s" % [scene.scripts, scene.load_errors])
			films.append_array(scene.scripts)
			for _i: int in range(20):
				await process_frame
			while is_instance_valid(scene) and not scene.finished:
				scene._finish()
				await process_frame
			continue
		_check(scene.scene_file_path.ends_with(wanted), "%s opens, not %s" % [wanted, scene.scene_file_path])
		return scene if scene.scene_file_path.ends_with(wanted) else null
	_check(false, "%s opens within %d s" % [wanted, PATIENCE / 1000])
	return null


func _steps(count: int) -> void:
	for _i: int in range(count):
		await physics_frame


# Ends the running talk of a drive.
func _talk_over(race) -> void:
	while race.talk.film != null and is_instance_valid(race.talk.film):
		films.append_array(race.talk.film.scripts)
		race.talk.film._finish()
		await _steps(3)


# Wins the race that is open and leaves it through its result menu.
func _win(race, label: String) -> void:
	await _steps(10)
	race.players[0].finished = true
	race.players[0].finish_time = 1.0
	race.players[0].place = 1
	var until: int = Time.get_ticks_msec() + PATIENCE
	while Time.get_ticks_msec() < until and is_instance_valid(race):
		await process_frame
		if race.win_film != null and not race.win_film.finished:
			films.append_array(race.win_film.scripts)
			race.win_film._finish()
		elif race.get("credits") != null and not race.credits.done:
			_check(race.replay.time >= 0.0, label + ": the race runs under the credits")
			race.credits.done = true
		elif race.race_menu != null and race.race_menu.visible and race.race_menu.kind == "result":
			var way: Array = race.race_menu.entries.map(func(e): return e.action)
			_check(way.has("continue"), label + ": the result menu goes on: %s" % str(way))
			race.race_menu.cursor = way.find("continue")
			race.race_menu.confirm()
			return
	_check(false, label + ": the result menu opens")


func _sandy() -> void:
	change_scene_to_file("res://ui/main_menu.tscn")
	await _steps(10)
	var menu: Node = root.find_children("*", "Control", true, false).filter(func(n): return n.has_method(&"start_story"))[0]
	_last = current_scene
	menu.start_story(true)
	var race = await _next_scene("original_track_race.tscn")
	if race == null: return
	_check(films == ["INTRO1.TXT"] and _stage() == 1, "the first film, then the drive: %s, stage %d" % [films, _stage()])
	for file: String in ["INTRO2.TXT", "INTRO3.TXT"]:
		race.players[0].vehicle.reset_motion(race.guide_target(0).position + Vector3.UP, 0.0)
		await _steps(5)
		race.talk.start(race.talk.near(race.players[0].vehicle.global_position), 0)
		await _talk_over(race)
		_check(films.back() == file, "the arrow leads to %s, not %s" % [file, films.back()])
	for i: int in range(4):
		_check(_stage() == 3 + i, "challenger %d is next at stage %d" % [i, _stage()])
		race.players[0].vehicle.reset_motion(race.guide_target(0).position + Vector3.UP, 0.0)
		await _steps(5)
		race.talk.start(race.talk.near(race.players[0].vehicle.global_position), 0)
		race = await _next_scene("original_track_race.tscn")
		if race == null: return
		_check(race.challenge_index == i and race.track_number == int(Adventure.CHALLENGES[i].track), "challenger %d races his track" % i)
		await _win(race, "challenger %d" % i)
		race = await _next_scene("original_track_race.tscn")
		if race == null: return
		_check(race.is_explore(), "back on the road after challenger %d" % i)
	_check(_progress().world_unlocked(2) and _stage() == 7, "Dino Island is open, stage %d" % _stage())
	race.players[0].vehicle.reset_motion(race.guide_target(0).position + Vector3.UP, 0.0)
	await _steps(5)
	race.talk.start(race.talk.near(race.players[0].vehicle.global_position), 0)
	await _talk_over(race)
	var foyer = await _next_scene("world_foyer.tscn")
	_check(foyer != null and foyer.world_id == "dino", "the jump point leads to Dino Island")


func _world(world: String) -> void:
	var number: int = WORLDS.find(world)
	var p = Progress.new()
	for before: int in ORDER.slice(0, ORDER.find(number)):
		for track: int in range(1, 5 if before == 0 else 6):
			p.record_race(before, track, 1)
	# Arctic needs its stones, they are picked up while exploring.
	for other: int in ORDER:
		for n: int in range(3):
			p.add_bonus_item(other, n)
	p.save()
	_check(p.world_unlocked(number), world + " is open")
	root.set_meta(META, {"humans": 1, "ai": 0, "world": world})
	change_scene_to_file("res://gameplay/world_foyer.tscn")
	for track: int in range(1, 6):
		var foyer = await _next_scene("world_foyer.tscn")
		if foyer == null: return
		if track == 4:
			_check(foyer.enter_gate(5).get("locked", false), "the boss waits until all four tracks are won")
		var gate: Dictionary = foyer.gates.filter(func(g): return g.track == track)[0]
		foyer.players[0].vehicle.reset_motion(gate.position, 0.0)
		var race = await _next_scene("world_track_race.tscn")
		if race == null: return
		_check(race.world_id == world and race.track_number == track, "gate %d leads to its race" % track)
		await _win(race, "%s %d" % [world, track])
		_check(_progress().track_done(number, track), "%s %d is stored as won" % [world, track])
	var after = await _next_scene("main_menu.tscn" if world == "carcraze" else "world_foyer.tscn")
	_check(after != null, "after the boss")
	if world != "carcraze" and after != null:
		_check(_progress().world_unlocked(ORDER[ORDER.find(number) + 1]), "the next world is open")
		after.enter_gate(0) # back to Sandy Bay
		var home = await _next_scene("sandy_adventure_hub.tscn")
		_check(home != null, "the way home")
	print("films of %s: %s" % [world, films])


func _run() -> void:
	create_timer(440.0, true, false, true).timeout.connect(func(): print("PLAYTHROUGH FAILED: timeout"); quit(1))
	var part: String = "sandy"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--part="):
			part = arg.trim_prefix("--part=")
	var files: Array = [Adventure.new().save_path, Progress.new().path]
	for file: String in files:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	if part == "sandy":
		await _sandy()
	else:
		await _world(part)
	for file: String in files:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	print("PLAYTHROUGH_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
