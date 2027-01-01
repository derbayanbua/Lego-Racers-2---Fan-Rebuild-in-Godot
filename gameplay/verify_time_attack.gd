# Time attack never ends, every lap is measured against the record; the film of a
# Sandy Bay challenge comes before its result menu.
extends SceneTree

const Progress = preload("res://progression/game_progress.gd")
const Checkpoints = preload("res://worlds/world_checkpoints.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void: call_deferred("run")


func _start(config: Dictionary):
	root.set_meta(&"lr2_race_config", config)
	var race = load("res://gameplay/original_track_race.tscn").instantiate()
	race.change_scenes = false
	root.add_child(race)
	for _i: int in range(3000):
		await physics_frame
		if race.ready_for_race and race.players[0].race.snapshot().phase == "racing":
			break
	race.players[0].vehicle.process_mode = Node.PROCESS_MODE_DISABLED
	return race


# One lap gate by gate, `wait` steps at every gate.
func _lap(race, wait: int) -> void:
	var tracker = race.players[0].race
	var geometry := {}
	for n: Dictionary in tracker._kernel_nodes:
		geometry[int(n.index)] = n.crossing_geometry
	var before: int = tracker.snapshot().lap_times_seconds.size()
	for _round: int in range(2):
		for gate: int in Checkpoints.main_lap(race.group):
			if tracker.snapshot().lap_times_seconds.size() > before:
				return
			var g: Dictionary = geometry[gate]
			var at := Vector3(g.plane_point[0], g.plane_point[1], g.plane_point[2])
			var n := Vector3(g.plane_normal[0], g.plane_normal[1], g.plane_normal[2]).normalized()
			tracker.observe_motion(at - n * 0.8, at + n * 0.8)
			for _i: int in range(wait):
				await physics_frame


func run() -> void:
	var saved = Progress.new()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(saved.path))
	var race = await _start({"humans": 1, "ai": 0, "laps": 999, "track": 1, "time_attack": true})
	_check(race.race_laps == 999 and race.hud_record().is_empty(), "no last lap, no record yet")
	var records: Array = []
	_check(race.ghost != null and race.ghost.get_child_count() > 3 and not race.ghost.visible, "no ghost in the first lap")
	var ghosts: Array = []
	for wait: int in [20, 30, 10]: # good, slower, best
		await _lap(race, wait)
		for _i: int in range(3):
			await physics_frame
		ghosts.append([race.ghost.visible, snappedf(race.ghost._length, 0.01)])
		records.append([race.hud_record().get("time", 0.0), race.new_record_left > 0.0])
		for _i: int in range(240):
			await physics_frame
	var laps: Array = race.players[0].race.snapshot().lap_times_seconds
	_check(laps.size() == 3 and not race.players[0].finished and not race._result_shown, "three laps and still driving")
	_check(is_equal_approx(records[0][0], laps[0]) and records[0][1], "the first lap is a record: %s" % [records])
	_check(is_equal_approx(records[1][0], minf(laps[0], laps[1])) and is_equal_approx(records[2][0], laps.min()), "only a faster lap replaces it: %s of %s" % [records, laps])
	_check(range(3).all(func(i): return ghosts[i][0] and absf(ghosts[i][1] - laps.slice(0, i + 1).min()) < 0.1), "the ghost drives the fastest lap: %s of %s" % [ghosts, laps])
	var car: Node3D = race.players[0].vehicle
	var from := Vector3(5, 6, 7)
	var ghost = race.ghost
	ghost.lap(car, false)
	for i: int in range(31):
		car.global_position = from + Vector3(i, 0, 0)
		ghost.step(car, 1.0 / 30.0)
	ghost.lap(car, true)
	for _i: int in range(15):
		ghost.step(car, 1.0 / 30.0)
	_check(ghost.visible and ghost.global_position.distance_to(from + Vector3(15, 0, 0)) < 0.1, "half a second later it is where the car was: %s" % ghost.global_position)
	for _i: int in range(17):
		ghost.step(car, 1.0 / 30.0)
	_check(not ghost.visible, "gone after its lap")
	_check(race.new_record_left <= 0.0, "the message goes after 3.83 s")
	saved.load_file()
	_check(is_equal_approx(float(saved.best_time(0, 1, "time_attack").time), laps.min()), "stored at once")
	race.queue_free()
	await process_frame
	race = await _start({"humans": 1, "ai": 1, "laps": 1, "track": 1, "challenge": 0})
	await _lap(race, 1)
	var seen: Array = []
	for _i: int in range(3600):
		await physics_frame
		if race.win_film != null and race.win_film.stage != null:
			seen = [race.win_film.scripts[0], race.win_film.stage.problems.duplicate(), race._result_shown and (race.race_menu == null or not race.race_menu.visible)]
		if race.race_menu != null and race.race_menu.visible:
			break
	_check(seen == ["WORKMAN2WIN.TXT", [], true] and race.race_menu.visible, "won challenge: film, then the result: %s" % [seen])
	print("TIME_ATTACK_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), failures])
	quit(0 if failures.is_empty() else 1)
