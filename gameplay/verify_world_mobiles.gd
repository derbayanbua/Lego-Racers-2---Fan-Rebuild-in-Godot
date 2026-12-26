# Movable objects and surface friction of the original world data: which objects
# are loose, that they rest, give way to the car by their mass and go back on a
# restart; spline travel; snow and ice grip in Arctic.
extends SceneTree

var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _race(world: String, track: int):
	root.set_meta(&"lr2_race_config", {"humans": 1, "ai": 0, "laps": 3, "track": track, "world": world})
	var race = load("res://gameplay/original_track_race.tscn" if world == "sandy" else "res://gameplay/world_track_race.tscn").instantiate()
	root.add_child(race)
	for i: int in range(1500):
		await physics_frame
		if race.ready_for_race and race.players[0].race.snapshot().phase == "racing":
			break
	return race


func _initialize() -> void:
	for world: String in ["sandy", "arctic", "mars", "carcraze", "dino"]:
		for track: int in ([1] if world != "carcraze" else [3, 4]):
			var race = await _race(world, track)
			var m = race.mobiles
			print("MOBILES %s T%d placed=%d loose=%d moving=%d" % [world, track, m.placed, m.loose.size(), m._moving.size()])
			_check(m.placed > 0, "%s: objects placed" % world)
			var strayed: Array = m.loose.filter(func(e): return e.body.global_position.distance_to(e.home.origin) > 0.5)
			for e: Dictionary in strayed:
				print("STRAYED %s %s by %s" % [world, e.body.name, str(e.body.global_position - e.home.origin)])
			_check(strayed.is_empty(), "%s: untouched objects stay (%d of %d moved)" % [world, strayed.size(), m.loose.size()])
			if world == "arctic":
				await _arctic(race)
			if world == "carcraze" and track == 3:
				_check(m._turning.size() > 0, "stepping stones move")
			if not m.loose.is_empty():
				await _push(race, world)
			race.free()
	print("WORLD_MOBILES_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)


func _arctic(race) -> void:
	var region = race.region
	var values := {}
	for x: int in range(-500, 500, 20):
		for z: int in range(-500, 500, 20):
			values[snappedf(region.friction_at(Vector3(x, 0, z)), 0.1)] = true
	_check(is_equal_approx(values.keys().min(), 0.7) and is_equal_approx(values.keys().max(), 1.0), "Arctic snow 0.7, rock 1.0: %s" % str(values.keys()))
	var ice: Array = region.find_children("*", "StaticBody3D", true, false).filter(func(b): return b.get_meta(&"lr2_friction", 1.0) is float and b.get_meta(&"lr2_friction", 1.0) < 0.9)
	_check(ice.size() >= 1, "ice sheets are slippery")
	var ride: Dictionary = race.mobiles._links.filter(func(l): return l.node.name.contains("ICEBERG") or l.link.speed == 1.0)[0]
	var before: Vector3 = ride.node.position
	for i: int in range(120):
		await physics_frame
	_check(absf(ride.node.position.distance_to(before) - 2.0 * absf(ride.link.speed)) < 0.3, "floes drift: %.2f in 2 s" % ride.node.position.distance_to(before))


# Drives into the lightest and the heaviest loose object.
func _push(race, world: String) -> void:
	var car = race.players[0].vehicle
	var sorted: Array = race.mobiles.loose.duplicate()
	sorted.sort_custom(func(a, b): return a.body.mass < b.body.mass)
	if world == "mars": # the crates; the bridge struts lie far from their origin
		sorted = sorted.filter(func(e): return e.body.mass == 30.0)
	for entry: Dictionary in [sorted[0], sorted[-1]]:
		var body: RigidBody3D = entry.body
		var way := Vector3(0, 0, -1)
		car.reset_motion(entry.home.origin - way * 9.0 + Vector3.UP * 0.8, 0.0)
		car.velocity = way * 30.0
		var slowest: float = 30.0
		for i: int in range(45):
			await physics_frame
			slowest = minf(slowest, car.velocity.dot(way))
		var gone: float = body.global_position.distance_to(entry.home.origin)
		print("PUSH %s mass=%.0f moved=%.2f car_slowest=%.1f finite=%s" % [world, body.mass, gone, slowest, body.global_position.is_finite()])
		# 30 a second into 7000 kg leaves 3.75, stopped by friction 0.8 after 0.46.
		_check(gone > (0.1 if body.mass > 1000.0 else 1.0) and gone < 60.0, "%s: %.0f kg gives way (%.2f)" % [world, body.mass, gone])
	_check(race.mobiles.loose.size() - race.mobiles.loose.filter(func(e): return e.body.freeze).size() < 12, "%s: the rest sleeps on" % world)
	race.mobiles.reset()
	await physics_frame
	await physics_frame
	for e: Dictionary in sorted:
		if e.body.global_position.distance_to(e.home.origin) > 0.1:
			print("NOT BACK %s %s by %s sleeping=%s" % [world, e.body.name, str(e.body.global_position - e.home.origin), e.body.sleeping])
	_check(sorted.all(func(e): return e.body.global_position.distance_to(e.home.origin) < 0.1), "%s: back after a restart" % world)