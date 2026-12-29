# Track cameras, action replay and demo run (gameplay/film_cameras.gd,
# race_replay.gd).
extends SceneTree

const Cameras = preload("res://gameplay/film_cameras.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


class Car:
	extends Node3D
	var velocity := Vector3.ZERO


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var car := Car.new()
	var other := Car.new()
	var camera := Camera3D.new()
	for n: Node in [car, other, camera]:
		root.add_child(n)
	var c := Cameras.new()
	c.cameras = [{"at": Vector3(0, 5, 20), "front": Vector3(0, 0, -1)}, {"at": Vector3(0, 5, -30), "front": Vector3(0, 0, 1)},
		{"at": Vector3(0, 5, 8), "front": Vector3(0, 0, 1)}]
	var angle: float = c.film(0, 0, PackedInt32Array([4, 7]), [car, other], camera, 0.1)
	_check(camera.global_position == Vector3(0, 5, 20) and absf(angle - rad_to_deg(atan(2.0 / Vector3(0, 5, 20).length())) * 6.0) < 0.01, "nearest camera that has the car in front: %.2f" % angle)
	for _i: int in range(80):
		c.film(0, 0, PackedInt32Array([4, 7]), [car, other], camera, 0.1)
	# The nearest one is still the same, never twice running: onto the car.
	_check(camera.global_position.is_equal_approx(Vector3(0, 3, -2.5)), "after 7.5 s from the car: %s" % str(camera.global_position))
	other.position = Vector3(200, 0, 0)
	c.cameras.append({"at": Vector3(200, 5, 20), "front": Vector3(0, 0, -1)})
	for _i: int in range(50):
		c.film(0, 0, PackedInt32Array([4, 10]), [car, other], camera, 0.1)
	_check(camera.global_position.x == 200.0, "a hit is more important than the own car")
	c.cameras.clear()
	c.clear()
	angle = c.film(0, 0, PackedInt32Array([4, 7]), [car, other], camera, 0.1)
	_check(angle == 100.0 and camera.global_position.is_equal_approx(Vector3(0, 3, -2.5)), "without a camera on the nose of the car")
	for world: String in ["sandy", "dino"]:
		await _race(world)
	print("REPLAY_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)


func _race(world: String) -> void:
	var config := {"humans": 1, "ai": 2, "laps": 1, "track": 1, "demo": true}
	if world != "sandy":
		config.world = world
	root.set_meta(&"lr2_race_config", config)
	var race = load("res://gameplay/%s_track_race.tscn" % ("original" if world == "sandy" else "world")).instantiate()
	race.change_scenes = false
	root.add_child(race)
	while not race.ready_for_race and race.startup_error.is_empty():
		await process_frame
	_check(race.cameras.cameras.size() > 5, "%s: %d cameras" % [world, race.cameras.cameras.size()])
	var from: Vector3 = race.players[0].vehicle.global_position
	var places := {}
	var shot: Array = [0.0, 0]
	var pushed: RigidBody3D = race.mobiles.loose[0].body if not race.mobiles.loose.is_empty() else null
	for i: int in range(1200):
		await physics_frame
		if i == 700:
			race.weapons.give(1, 6) # Thunderball
			race.weapons.press_fire(1)
			if pushed != null:
				pushed.freeze = false
				pushed.linear_velocity = Vector3.UP * 5.0
		if shot[1] == 0 and not race.weapons.effects.is_empty():
			shot = [race.replay.length(), race.weapons.effects[0].id]
		if i % 30 == 0:
			places[race.players[0].camera.global_position.round()] = true
	var car = race.players[0].vehicle
	_check(car.global_position.distance_to(from) > 60.0, "%s: the computer drives the player's car (%.0f)" % [world, car.global_position.distance_to(from)])
	_check(places.size() > 1 and not race.players[0].banner.visible, "%s: %d places filmed from, no display" % [world, places.size()])
	# The same race as replay.
	_check(race.replay.length() > 10.0, "%s: %.1f s recorded" % [world, race.replay.length()])
	race._race_config.demo = false
	race._start_replay()
	for _i: int in range(6):
		await physics_frame
	_check(car.global_position.distance_to(from) < 10.0 and not car.simulation_enabled, "%s: starts over" % world)
	_check(shot[1] != 0 and race.weapons.effects.is_empty(), "%s: a shot in the race, none at the start of the replay" % world)
	if pushed != null:
		_check(pushed.global_transform == race.mobiles.loose[0].home, "%s: pushed object back in its place" % world)
	race.replay.time = float(shot[0]) + 0.02
	for _i: int in range(4):
		await physics_frame
	_check(race.weapons.effects.any(func(e): return e.id == shot[1]), "%s: the shot again" % world)
	race.replay.time = race.replay.length() - 0.05
	for _i: int in range(6):
		await physics_frame
	_check(race.replay.time < 0.0 and race.race_menu.visible, "%s: result menu after it" % world)
	if pushed != null:
		_check(pushed.global_transform != race.mobiles.loose[0].home and not race.mobiles.follows, "%s: pushed object where it was left" % world)
	_check(race.race_menu.entries.any(func(e): return e.action == "replay"), "%s: replay offered" % world)
	race.restart_race()
	_check(car.simulation_enabled and race.players[0].ai == null and race.replay.length() == 0.0, "%s: new race, player drives" % world)
	race.queue_free()
	await process_frame
