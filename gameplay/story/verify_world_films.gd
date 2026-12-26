# Story films of the worlds and the way through the adventure: every film is
# found and its lines exist, new/loaded games set the island, the hub opens the
# worlds by the original table, the last boss leads to the end film.
extends SceneTree

const Films = preload("res://gameplay/story/world_films.gd")
const Source = preload("res://gameplay/story/script_source.gd")
const Script_ = preload("res://gameplay/story/cutscene_script.gd")
const Adventure = preload("res://progression/sandy_adventure.gd")
const Progress = preload("res://progression/game_progress.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	create_timer(150.0, true, false, true).timeout.connect(func(): print("WORLD_FILMS FAILED: timeout"); quit(1))
	var strings = load("res://gameplay/story/lego_strings.gd").new()
	strings.load_language("ger")
	for world: String in Films.FOLDERS:
		var found: Dictionary = {}
		for film: String in ["foyer_intro", "boss_intro", "boss_win", "boss_lose", "world_completed",
				"bonus_intro_1", "bonus_intro_2", "bonus_win", "bonus_lose", "1", "2", "3", "4"]:
			if world == "sandy" and not film.begins_with("bonus"):
				continue # the island tells its story in sandy_adventure.gd
			var track: int = int(film) if film.is_valid_int() else 0
			var file: String = Films.find(world, "standard_intro" if track > 0 else film, track)
			_check(file != "" and not found.has(file), "%s has its own film %s" % [world, film])
			found[file] = true
			var script = Script_.new()
			var parsed: Dictionary = script.parse(str(Source.read_script(Films.FOLDERS[world], file).get("text", "")))
			_check(parsed.ok and script.length > 0.0 and script.subtitles.all(func(l): return strings.has(str(l.key))), "%s %s lines" % [world, file])
	_check(Films.find("carcraze", "boss_win") == "END MOVIE.TXT", "the last boss ends in the end film")
	_check(Films.find("dino", "no_such_film") == "", "unknown film")
	# Island stage of a stored game.
	var p = Progress.new()
	_check(Adventure.stage_from_progress(p) == 0, "new game starts before the intro")
	p.record_race(0, 1, 1)
	p.record_race(0, 2, 1)
	_check(Adventure.stage_from_progress(p) == 5, "two won races open the fireman")
	# Straight through: every world opens in turn without bonus items.
	p.record_race(0, 3, 1)
	p.record_race(0, 4, 1)
	for w: int in [2, 3, 1, 4]:
		_check(p.world_unlocked(w), "world %d opens in story order" % w)
		_check(not p.track_unlocked(w, 5), "boss gate %d is shut at first" % w)
		for t: int in range(1, 6):
			_check(p.track_unlocked(w, t), "world %d track %d opens" % [w, t])
			p.record_race(w, t, 1)
	_check(p.xalax_boss, "the last boss is beaten")
	# The end film runs and goes on to the menu.
	root.set_meta(&"lr2_story_config", {"scripts": ["END MOVIE.TXT"], "folder": "CARCRAZE", "next_scene": "res://ui/main_menu.tscn"})
	var story = load("res://gameplay/story/story_scene.tscn").instantiate()
	root.add_child(story)
	await process_frame
	_check(story.load_errors.is_empty() and story.current.subtitles.size() == 18, "end film with 18 lines")
	story.queue_free()
	# Hub: worlds locked without a progress that opens them.
	var hub = load("res://ui/sandy_adventure_hub.tscn").instantiate()
	root.add_child(hub)
	await process_frame
	var stored = Progress.new()
	stored.load_file()
	for w: Array in hub.WORLDS:
		var button: Button = hub.find_child("World_%s" % w[0], true, false)
		# A closed world stays selectable, its button leads to the refusal.
		_check(button != null and button.disabled != hub.adventure.intro_done() and button.text != "", "hub way to %s" % w[0])
	hub.queue_free()
	await process_frame
	# Real scene chain: foyer gate -> track film -> race.
	root.set_meta(&"lr2_race_config", {"humans": 1, "ai": 0, "world": "mars"})
	Films.LoadingScreen.change(self, Films.FOYER_SCENE)
	_check(await _scene_ready(Films.FOYER_SCENE), "foyer opens")
	current_scene.enter_gate(2)
	_check(await _scene_ready(Films.STORY_SCENE) and current_scene.scripts == ["TRACK2INTRO.TXT"], "gate 2 shows its film")
	current_scene._finish()
	_check(await _scene_ready("res://gameplay/world_track_race.tscn") and current_scene.track_number == 2 and current_scene.world_id == "mars", "then race 2 starts")
	var race = current_scene
	race.track_number = 5
	_check(race.films_after() == [], "a race left early shows no film")
	while race.players[1].race.snapshot().phase != "racing":
		await physics_frame
	race.players[0].finished = true
	_check(race.films_after() == ["boss_win"], "won boss race")
	# An opponent some gates ahead beats the player.
	for i: int in range(race.route.centerline.size() / 2):
		race.players[1].race.observe_motion(race.route.centerline[i], race.route.centerline[i + 1])
	_check(race.films_after() == ["boss_lose"], "lost boss race")
	# Choice of the jump film: races, golden bricks, bosses, visits.
	var visit = Progress.new()
	_check(str(Films.jump_film(visit, "mars")).contains("LOM GO AWAY") and not Films.jump_film(visit, "mars")[0], "first beat the island")
	for t: int in range(1, 5):
		visit.record_race(0, t, 1)
	_check(str(Films.jump_film(visit, "mars")).contains("LOM NO JUMP"), "too few golden bricks")
	_check(Films.jump_film(visit, "dino") == [true, "jump point/SANDY ISLAND/DINO JUMP FULL.TXT"], "the long flight first")
	for t: int in range(1, 13):
		visit.record_race([2, 3, 1][(t - 1) / 4], (t - 1) % 4 + 1, 1)
	_check(str(Films.jump_film(visit, "carcraze")).contains("CC DEFEAT BOSSES"), "bosses missing")
	for w: int in [1, 2, 3]:
		visit.record_race(w, 5, 1)
	_check(str(Films.jump_film(visit, "carcraze")).contains("CC JUMP FULL"), "Xalax opens")
	for world: String in Films.JUMPS:
		for film: String in ["JUMP FULL", "JUMP SHORT", "GO AWAY", "NO JUMP"] + (["DEFEAT BOSSES"] if world == "carcraze" else []):
			var jump = Script_.new()
			var read: Dictionary = jump.parse(str(Source.read_script("SANDY ISLAND", "jump point/SANDY ISLAND/%s %s.TXT" % [Films.JUMPS[world], film]).get("text", "")))
			_check(read.ok and (jump.yesno > 0.0) == film.begins_with("JUMP") and jump.subtitles.all(func(l): return strings.has(str(l.key))), "%s %s" % [world, film])
	# A refusal leads back to where the player came from.
	visit = Progress.new()
	visit.save()
	Films.enter_world(self, "arctic", 1, Films.HUB)
	_check(await _scene_ready(Films.STORY_SCENE) and str(current_scene.scripts).contains("ARCTIC GO AWAY") and current_scene.next_scene == Films.HUB.scene, "refusal, then the hub")
	# First visit of a world: the flight, then the world's film.
	for t: int in range(1, 5):
		visit.record_race(0, t, 1)
	visit.save()
	current_scene.finished = true
	Films.enter_world(self, "dino", 1)
	while str(current_scene.get("scripts")).contains("GO AWAY"):
		await process_frame
	_check(await _scene_ready(Films.STORY_SCENE) and str(current_scene.scripts).contains("DINO JUMP FULL") and current_scene.stage.world_id == "sandy", "flight to the dinosaurs")
	var asked: bool = await _question()
	# 8.75 in the script; the lines before it take longer to read (0x4808D0).
	_check(asked and current_scene.current.yesno > 8.75, "Sparky asks and waits")
	current_scene.answer(true)
	_check(not current_scene.finished, "yes: the flight goes on")
	current_scene._finish()
	await process_frame
	while current_scene == null or current_scene.scene_file_path != Films.STORY_SCENE or str(current_scene.scripts).contains("JUMP") or not current_scene.ready_for_race:
		await process_frame
	_check(current_scene.scripts == ["FOYER INTRO.TXT"] and current_scene.stage.world_id == "dino" and current_scene.load_errors.is_empty(), "then the foyer film")
	current_scene._finish()
	_check(await _scene_ready(Films.FOYER_SCENE), "then the foyer")
	var after = Progress.new()
	after.load_file()
	_check(after.visited == ["dino"] and str(Films.jump_film(after, "dino")).contains("SHORT"), "from now on the short flight")
	# Back to the island: "no" stays in the foyer, "yes" leads to the hub.
	for yes: bool in [false, true]:
		current_scene.enter_gate(0)
		_check(await _scene_ready(Films.STORY_SCENE) and await _question(), "question at the way back")
		current_scene.answer(yes)
		_check(yes != current_scene.finished, "answer %s" % yes)
		if yes:
			current_scene._finish()
		_check(await _scene_ready(Films.HUB.scene if yes else Films.FOYER_SCENE), "way after %s" % yes)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(visit.path))
	print("WORLD_FILMS_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)


func _question() -> bool:
	for _i: int in range(1200):
		await process_frame
		if current_scene._question.visible:
			return true
	return false


func _scene_ready(path: String) -> bool:
	for _i: int in range(3000):
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path and (not "ready_for_race" in current_scene or current_scene.ready_for_race):
			return true
	return false
