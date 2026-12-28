# Start of the adventure as it is played: lesson, drive to Sparky, drive to the
# town hall, first challenge, the next one opens on every way out.
# Marker: TUTORIAL_CHECKS=<n> FAILURES=0
extends SceneTree

const Adventure = preload("res://progression/sandy_adventure.gd")
const Progress = preload("res://progression/game_progress.gd")
const RACE: String = "res://gameplay/original_track_race.tscn"
const META: StringName = &"lr2_race_config"
var checks: int = 0
var failures: Array = []


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	_run.call_deferred()


func _open(config: Dictionary):
	root.set_meta(META, config)
	var race = load(RACE).instantiate()
	race.change_scenes = false
	root.add_child(race)
	while not race.ready_for_race and race.startup_error.is_empty():
		await process_frame
	check(race.ready_for_race, "starts: " + race.startup_error)
	for _i: int in range(5):
		await physics_frame
	return race


func _stage() -> int:
	var island = Adventure.new()
	island.load_saved()
	return island.stage


# Every speaker of the running film stands in front of the camera at some time.
func _watch(film) -> void:
	film.set_process(false)
	var seen := {}
	var speakers := {}
	while not film.finished and film.clock < film.current.length:
		film._process(0.1)
		var who: String = str(film._line.get("speaker", "")).to_lower()
		if who.is_empty():
			continue
		speakers[who] = true
		var figure = film.stage._node(who)
		var head: Vector3 = figure.global_position + Vector3.UP * 1.2
		if figure.visible and head.distance_to(film.stage.camera.global_position) < 25.0 and film.stage.camera.is_position_in_frustum(head):
			seen[who] = true
	check(not speakers.is_empty() and seen.size() == speakers.size(), "%s: seen %s of %s" % [film.current.name, seen.keys(), speakers.keys()])
	film._finish()
	await process_frame


func _run() -> void:
	create_timer(400.0, true, false, true).timeout.connect(func(): print("TUTORIAL FAILED: timeout"); quit(1))
	var island = Adventure.new()
	island.save()
	Progress.new().save()
	var first: Dictionary = Adventure.intro_film(1)
	root.set_meta(&"lr2_story_config", first)
	var story = load("res://gameplay/story/story_scene.tscn").instantiate()
	root.add_child(story)
	check(story.scripts == ["INTRO1.TXT"] and not story.current.can_skip, "the lesson cannot be skipped")
	story.queue_free()
	await process_frame

	var race = await _open(first.next_meta.value)
	var talk = race.talk
	check(_stage() == 1 and talk.figures.has("sparky") and not talk.figures.has("workman2") and not talk.figures.has("postman"), "Sparky waits, the challengers are not there yet")
	for file: String in ["INTRO2.TXT", "INTRO3.TXT"]:
		var way: Dictionary = race.guide_target(0)
		var here: Array = talk.talkers.filter(func(t): return t.file == file)
		check(here.size() == 1 and way.get("position") == here[0].position, "the arrow leads to " + file)
		check(talk.figures[here[0].script.trigger].global_position.distance_to(here[0].position) < here[0].radius, file + ": the figure stands there")
		race.players[0].vehicle.reset_motion(here[0].position + Vector3.UP, 0.0)
		for _i: int in range(3):
			await physics_frame
		check(talk.note_for(0).contains("Sprechen"), file + ": the note tells the key")
		talk.start(here[0], 0)
		await _watch(talk.film)
	check(_stage() == 3 and talk.figures.workman2.global_position.y > 100.0 and not talk.figures.has("sparky"), "the challengers take their places")
	var workman: Dictionary = talk.talkers.filter(func(t): return t.challenge == 0)[0]
	check(race.guide_target(0).get("position") == workman.position, "the arrow leads to the first challenger")
	talk.start(workman, 0)
	check(talk.launched == {"challenge": 0}, "he starts his race")
	race.queue_free()
	await process_frame

	# Lost, then won: the next challenger opens at once, whatever is chosen afterwards.
	var config: Dictionary = Adventure.challenge_film(0, 1, true).next_meta.value
	race = await _open(config)
	for place: int in [3, 1]:
		race.players[0].finished = true
		race.players[0].place = place
		race._after_tick(0.0)
		check(_stage() == (3 if place == 3 else 4), "place %d: stage %d" % [place, _stage()])
		check(race._result_lines().size() == 2 and race._result_lines()[0] == "Platz %d" % place, "the result menu says what it brings: %s" % str(race._result_lines()))
		if place == 3:
			race.restart_race()
	var progress = Progress.new()
	progress.load_file()
	check(progress.track_done(0, 1) and progress.track_unlocked(0, 2), "track 2 is open")
	check(race.hand_off_result().get("won", false) and root.get_meta(META).get("start_at") == "wk2carpos", "back on the road beside the workman")
	race.queue_free()
	await process_frame
	race = await _open(root.get_meta(META))
	var postman: Dictionary = race.talk.talkers.filter(func(t): return t.challenge == 1)[0]
	check(race.guide_target(0).get("position") == postman.position, "the arrow leads to the second challenger")
	race.talk.start(postman, 0)
	check(race.talk.launched == {"challenge": 1}, "the second race can be started")
	race.queue_free()
	await process_frame
	for file: String in [island.save_path, progress.path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	print("TUTORIAL_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)