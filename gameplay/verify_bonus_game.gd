# Bonus games. Arctic (adventure): eight of ten pickups carried to the target
# within 360 s -> won, 5 s later finished, award choice due once, award stored. Xalax: flying pickups on
# the terrain of track 5, time over -> lost. Sandy Bay: the taxi.
extends SceneTree

const Progress = preload("res://progression/game_progress.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _start(config: Dictionary):
	root.set_meta(&"lr2_race_config", config)
	var race = load("res://gameplay/original_track_race.tscn" if config.world == "sandy" else "res://gameplay/world_track_race.tscn").instantiate()
	race.change_scenes = false
	root.add_child(race)
	var waited: int = 0
	while (not race.ready_for_race or race.players.is_empty() or race.players[0].race.snapshot().phase != "racing") and waited < 1500:
		await physics_frame
		waited += 1
	await _ticks(30)
	var full: float = race.bonus.time_left
	_check(race.bonus.waiting and race.players[0].vehicle.is_race_frozen() and race.bonus.note.length() > 10, "%s: waits for a button" % config.world)
	_fire(true)
	await _ticks(3)
	_fire(false)
	await _ticks(3)
	_check(not race.bonus.waiting and not race.players[0].vehicle.is_race_frozen() and race.bonus.time_left < full and race.bonus.time_left > full - 0.2, "%s: starts with the button" % config.world)
	return race


func _ticks(count: int) -> void:
	for i: int in range(count):
		await physics_frame


func _xalax() -> void:
	var race = await _start({"humans": 1, "ai": 0, "laps": 99, "track": 1, "world": "carcraze", "bonus": true, "variant": 2})
	_check(race.terrain_id == "carcraze-track05" and race.bonus.target == 10 and race.bonus.pickups.size() == 10, "Xalax: ten pickups on track 5's terrain")
	var before: Array = race.bonus.pickups.map(func(p): return p.position)
	await _ticks(60)
	var way: Array = range(10).map(func(i): return race.bonus.pickups[i].position.distance_to(before[i]))
	_check(race.bonus.halo.get_child_count() == 2 and range(10).all(func(i): return race.bonus.halo._shown[i].origin.distance_to(race.bonus.pickups[i].position) < 1.0), "two shells fly with every part")
	_check(way.min() > 3.0 and way.max() < 25.6, "pickups fly 25 a second along their curves: %s" % str(way))
	_check(race.players[0].vehicle.wheel_contacts > 0, "car stands on the ground")
	race.bonus.time_left = 14.0
	await _ticks(2)
	_check(race.bonus.warned == 4 and race.bonus._players.has(race.bonus.WARN_SOUND), "warnings at 30, 25, 20 and 15 s")
	race.bonus.time_left = 0.05
	var keys := {}
	for _i: int in range(60):
		await physics_frame
		keys[race.bonus.end_key()] = true
	_check(keys.size() == 2 and keys.has("HUD_EOR5") and race.players[0].vehicle.is_race_frozen(), "out of time blinks, the car stands: %s" % [keys])
	await _ticks(260)
	_check(race.bonus.warned == 20, "all warnings up to 0 s")
	_check(race.bonus.finished and not race.bonus.won and race.films_after() == ["bonus_lose"], "time over -> lost")
	race.free()


func _taxi() -> void:
	var race = await _start({"humans": 1, "ai": 0, "laps": 99, "track": 1, "world": "sandy", "bonus": true, "variant": 1, "adventure": true})
	var game = race.bonus
	var car = race.players[0].vehicle
	_check(game.target == 3 and game.pickups.size() == 7 and absf(game.time_left - 300.0) < 1.0, "taxi: seven passengers, three rides in 300 s")
	_check(game.pickups.all(func(p): return p.node.problems.is_empty()), "passengers have their figures")
	for ride: int in range(3):
		var waiting: Dictionary = game.pickups[ride]
		car.reset_motion(waiting.position + Vector3(8, 1, 0), 0.0)
		await _ticks(3)
		_check(game.riding == -1 and car.simulation_enabled and game.bubble.visible, "nobody boards unasked, speech bubble")
		_fire(true)
		await _ticks(3)
		_fire(false)
		_check(game.riding == ride and not car.simulation_enabled and game.note.length() > 10 and not game.note.contains("XXX"), "ride %d: boards and says where to" % ride)
		var clock: float = game.time_left
		await _ticks(270)
		_check(is_equal_approx(game.time_left, clock), "clock stands still while boarding")
		await _ticks(40)
		_check(car.simulation_enabled and game.marks().size() == 1 and waiting.node.global_position.distance_to(car.global_position) < 3.0, "sits in the car")
		car.reset_motion(game.goals[ride].origin + Vector3(8, 1, 0), 0.0)
		await _ticks(190)
		_check(game.collected == ride + 1 and game.riding == -1, "delivered")
	_check(game.won, "three rides -> won")
	await _ticks(320)
	_check(race._everyone_home() and race._award_due() and race.films_after() == ["bonus_win"], "award and film")
	race.return_to_main_menu()
	var next: Dictionary = root.get_meta(&"lr2_race_config")
	_check(next.get("explore") == true and next.get("start_at") == "Bonus 1 return", "back on the island beside the vortex")
	race.free()


func _fire(down: bool) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_E
	key.keycode = KEY_E
	key.pressed = down
	Input.parse_input_event(key)


# Puts the car on the next free parts that lie still.
func _fetch(race, count: int) -> void:
	var steep: Array = [] # a lost part may lie where a car slides off
	var tries: int = 0
	while tries < count + steep.size() and steep.size() < 3:
		tries += 1
		var free: Array = race.bonus.pickups.filter(func(p): return not p.taken and not p.has("velocity") and p.name not in steep)
		# on the ground below, as a driver gets there
		var at: Vector3 = free[0].position
		var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.DOWN * 20.0)
		query.exclude = race.players.map(func(q): return q.vehicle.get_rid())
		var hit: Dictionary = race.get_world_3d().direct_space_state.intersect_ray(query)
		print("PART %.2f above ground" % (at.y - hit.position.y if hit else INF))
		race.players[0].vehicle.reset_motion(hit.position + Vector3.UP * 0.6 if hit else at, 0.0)
		for _w: int in range(20): # until the car stands on its wheels
			await physics_frame
			if free[0].taken:
				break
		if not free[0].taken and race.bonus.carried.size() < 5:
			steep.append(free[0].name)
			print("PART MISSED at %s car %s" % [free[0].position, race.players[0].vehicle.global_position])


# Guards drive their rounds.
func _guards(world: String) -> void:
	var race = await _start({"humans": 1, "ai": 7, "laps": 99, "track": 1, "world": world, "bonus": true, "variant": 1})
	var way: Array = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var last: Array = race.players.slice(1).map(func(p): return p.vehicle.global_position)
	var resets: int = 0
	for _i: int in range(1200):
		await physics_frame
		for g: int in range(7):
			var at: Vector3 = race.players[g + 1].vehicle.global_position
			if at.distance_to(last[g]) < 3.0:
				way[g] += at.distance_to(last[g])
			last[g] = at
	resets = race.players.slice(1).reduce(func(sum, p): return sum + p.ai.resets, 0)
	print("GUARDS %s way=%s rounds=%s resets=%d" % [world, str(way), str(race.guard_routes.map(func(r): return int(r.length))), resets])
	_check(way.min() > 150.0, "%s: guards drive their rounds" % world)
	race.free()


func _initialize() -> void:
	var saved = Progress.new()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(saved.path))
	var race = await _start({"humans": 1, "ai": 3, "laps": 99, "track": 1, "world": "arctic",
		"bonus": true, "variant": 1, "adventure": true})
	_check(race.bonus != null and race.bonus.target == 8 and race.bonus.pickups.size() == 10, "Arctic: eight of ten bonus pickups")
	_check(race.players[0].spawn.origin.distance_to(Vector3(-104.66, 78.84, -257.53)) < 0.1, "starts at Bonus Start")
	var game = race.bonus
	var car = race.players[0].vehicle
	_check(game.goal.distance_to(Vector3(-98.54, 79.50, -243.77)) < 0.1, "parts belong to the target")
	for guard: Dictionary in race.players.slice(1): # out of the way
		guard.vehicle.simulation_enabled = false
		guard.vehicle.global_position.y -= 500.0
	await _fetch(race, 6)
	_check(game.carried.size() == 5 and game.collected == 0 and car.gravity_factor == -0.2, "five fit on the car, none counts yet (%d)" % game.carried.size())
	car.reset_motion(game.goal + Vector3(200, 60, 0), 0.0)
	await _ticks(60)
	_check(car.velocity.y > 2.0, "five balloons lift the car (%.1f)" % car.velocity.y)
	await _ticks(480)
	_check(game.carried.is_empty() and car.gravity_factor == 1.0 and game.pickups.all(func(p): return not p.taken), "after 8.5 s all are lost")
	await _ticks(600)
	_check(game.pickups.all(func(p): return not p.has("velocity")), "they land and wait")
	await _fetch(race, 2)
	var hunter = race.players[1]
	hunter.vehicle.global_position = car.global_position + Vector3(0, 0, 2.9)
	car.velocity = Vector3(0, 0, 8)
	await _ticks(20)
	_check(game.carried.is_empty(), "touching a guard loses them")
	hunter.vehicle.global_position.y -= 500.0
	hunter.ai.restart()
	var ahead: Vector3 = hunter.vehicle.global_position - hunter.vehicle.global_basis.z * 30.0
	hunter.ai.watch(hunter.vehicle, ahead, 0.1)
	_check(hunter.ai.chase_target == ahead, "guard chases what is ahead")
	hunter.ai.watch(hunter.vehicle, hunter.vehicle.global_position + hunter.vehicle.global_basis.z * 30.0, 0.1)
	_check(hunter.ai.chase_target == null, "and lets go of what is behind")
	hunter.ai.watch(hunter.vehicle, ahead, 0.1)
	_check(hunter.ai.chase_target == null, "then rests")
	for load: int in [4, 4]:
		await _fetch(race, load)
		car.reset_motion(game.goal + Vector3(12, 3, 0), 0.0)
		await _ticks(135)
	_check(game.warned == 0 and game._players.size() == 2, "Arctic: no warnings, sounds for delivering and losing")
	_check(game.collected == 8 and game.won, "eight delivered -> won (%d)" % game.collected)
	_check(game.hud_text().begins_with("8 / 8   5:") and race.players[0].banner.text == "" and not race.players[0].hud.text.contains("Runde"), "HUD counter and clock, no laps")
	_check(game.halo.kinds().has("sparks") and not game.finished, "parts burst at the goal")
	for i in range(320):
		await physics_frame
	_check(race.bonus.finished and race._everyone_home(), "finished 5 s after the last pickup")
	_check(race._result_heading() == "END_OF_BNUS", "result heading")
	_check(race._award_due(), "award choice due after an adventure win")
	race._on_award("shield")
	var p = Progress.new()
	p.load_file()
	_check(p.awards.shield == 1 and not p.award_due(1, 0), "award stored once")
	race.free()
	for world: String in ["arctic", "dino", "mars", "carcraze"]:
		await _guards(world)
	await _xalax()
	await _taxi()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.path))
	print("BONUS_GAME_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
