# Tyre marks, ice cracks, dust, turbo flames and shadows (gameplay/wheel_effects.gd).
extends SceneTree

const Effects = preload("res://gameplay/wheel_effects.gd")
const GroundLook = preload("res://worlds/ground_look.gd")

var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	_check(Effects.strength(8.0) == 0.0 and Effects.strength(11.5) == 0.5 and Effects.strength(40.0) == 1.0, "strength of a mark")
	_check(is_equal_approx(Effects.puff_size(30.0, 0.5), 1.0) and is_equal_approx(Effects.puff_size(99.0, 0.5), 1.0) and is_equal_approx(Effects.puff_size(10.0, 1.0), 0.4), "size of the dust")
	_check(Effects.shadow_size(Vector3(1, 1, 1)).is_equal_approx(Vector2(1.0, 0.75)) and Effects.shadow_size(Vector3(5, 1, 5)).is_equal_approx(Vector2(2.5, 2.5)), "size of a shadow")
	# world: [terrain, dust somewhere, marks somewhere]
	var worlds := {"sandy": ["sandy-sandy-island", true, true], "dino": ["dino-adventurers", true, true], "arctic": ["arctic-robs-love-child", true, false],
		"mars": ["mars-okses-lovechild", true, false], "carcraze": ["carcraze-track02", true, false]}
	var body := StaticBody3D.new()
	body.name = "WorldTerrainCollision"
	for world: String in worlds:
		var look := GroundLook.new()
		var root: String = str(preload("res://assets/world_cache_root.gd")._resolve_bundle("world-objects-v1/" + world).get("root", ""))
		_check(look.setup(worlds[world][0], preload("res://gameplay/original_track_race.gd").read_records(root)), world + ": ground is read")
		var dust: int = 0
		var marks: int = 0
		for x: int in range(-250, 251, 25):
			for z: int in range(-250, 251, 25):
				var here: Dictionary = look.at(body, Vector3(x, 0, z))
				dust += int(here.dust >= 0.1)
				marks += int(here.flags & GroundLook.MARKS != 0)
		_check((dust > 0) == worlds[world][1] and (marks > 0) == worlds[world][2], "%s: %d dusty, %d marked" % [world, dust, marks])
		if world == "arctic":
			var ice := StaticBody3D.new()
			ice.set_meta(GroundLook.META, 13)
			_check(look.at(ice, Vector3.ZERO).flags == GroundLook.CRACKS, "ice cracks")
			ice.free()
	body.free()

	root.set_meta(&"lr2_race_config", {"humans": 2, "ai": 1, "laps": 2, "track": 1, "world": "sandy"})
	var race = load("res://gameplay/original_track_race.tscn").instantiate()
	root.add_child(race)
	for _i: int in range(1500):
		await physics_frame
		if race.ready_for_race and race.players[0].race.snapshot().phase == "racing":
			break
	for _i: int in range(30):
		await physics_frame
	var fx = race.wheel_effects
	for key: String in ["skid", "icecracks", "furrow", "furrow_edge", "shadow", "fly_shadow", "mini_shadow", "rageflame1", "rageflame8"]:
		_check(fx.texture_source.call(key) != null, "picture " + key)
	var car = race.players[0].vehicle
	_check(fx.shadows.size() == 3 and fx.shadows[0].quads.mesh.get_surface_count() == 1, "a shadow for every car")
	var size: Vector2 = fx.shadows[0].half
	_check(size.x > 0.8 and size.x < 4.0 and size.y > 1.0 and size.y < 5.0, "its size: " + str(size))
	_check(car.wheel_touch.all(func(t): return not t.is_empty()), "the wheels touch the ground")

	# A slide straight on, by hand: contacts every step, 2 units apart.
	fx.set_physics_process(false)
	fx.clear()
	var look := {"flags": GroundLook.MARKS | GroundLook.CRACKS, "dust": 1.0, "colour": Color.WHITE}
	for i: int in range(80):
		fx._mark("9 2", {"at": Vector3(0, 0, i), "normal": Vector3.UP}, 15.0, look, true)
	_check(fx.pieces.skid.size() == 3 and fx.pieces.icecracks.size() == 3, "pieces of the strips: %d %d" % [fx.pieces.skid.size(), fx.pieces.icecracks.size()])
	var strip: Dictionary = fx.marks["9 2skid"]
	_check(is_equal_approx(strip.a.distance_to(strip.b), 0.3) and is_equal_approx(strip.at.y, 0.1), "width and height of a mark")
	fx._mark("9 2", {"at": Vector3(0, 0, 80), "normal": Vector3.UP}, 7.0, look, true)
	_check(not fx.marks.has("9 2skid") and fx.pieces.skid.size() == 3, "no more sliding: the mark ends and stays")
	for i: int in range(200):
		for j: int in range(33):
			fx._mark("%d 0" % i, {"at": Vector3(j, 0, i), "normal": Vector3.UP}, 15.0, look)
	_check(fx.pieces.skid.size() == Effects.MARK_PIECES, "oldest marks go")
	fx._puff(Vector3.ZERO, 9.0, look)
	_check(fx.puffs.is_empty(), "too slow for dust")
	fx._puff(Vector3.ZERO, 20.0, look)
	for _i: int in range(Effects.PUFF_STEPS + 2):
		fx._step_puffs(1)
	_check(fx.puffs.is_empty(), "dust settles")
	for i: int in range(20):
		fx.flame("9 2", Vector3(0, 0, i), true)
	_check(fx.flames.size() == 1 and fx.flames[0].points.size() == 7, "flame points three units apart")
	fx._step_flames(0.1)
	_check(fx.flames[0].drawn.mesh.get_surface_count() == 1, "flames are drawn")
	fx.flame("9 2", Vector3(0, 0, 60), true)
	_check(fx.flames.size() == 2, "a jump begins a new trail")
	fx.flame("9 2", Vector3.ZERO, false)
	for _i: int in range(4):
		fx._step_flames(1.0)
	_check(fx.flames.is_empty(), "flames burn out")
	fx.clear()
	fx.set_physics_process(true)
	car.velocity = -car.global_basis.z * 25.0
	car.turbo_strength = 0.5
	var burning: bool = false
	for _i: int in range(20):
		await physics_frame
		car.turbo_strength = 0.5
		burning = burning or not fx.flames.is_empty()
	_check(burning, "turbo sets the wheels' line on fire")
	fx.clear()
	car.turbo_strength = 0.0
	car.velocity = -car.global_basis.z * 25.0
	car.source_parameters.car_scalar_218 = 0.4
	for _i: int in range(20):
		await physics_frame
		car.turbo_strength = 0.0
		car.velocity = -car.global_basis.z * 25.0
		burning = burning and fx.flames.all(func(f): return f.small)
	_check(burning and not fx.flames.is_empty(), "small flames with a power award above 50 mph: %s" % [fx.flames.map(func(f): return f.small)])
	car.source_parameters.car_scalar_218 = 0.0
	# Bricks: one flies off, lies and fades for 7 s; back it spirals for 3 s.
	var bricks: Array = race._brick_body(car).get_children().filter(func(b): return b is Node3D and not str(b.name).begins_with("Wheel") and b.position.length() > 0.01)
	var brick: Node3D = bricks[0]
	var home: Transform3D = brick.transform
	fx.clear()
	await process_frame
	fx.knock_off(brick, Vector3.ZERO)
	brick.visible = false
	_check(fx.kinds() == ["loose", "stealth"], "a brick flies off: " + str(fx.kinds()))
	var loose: RigidBody3D = fx.items[0].nodes[0]
	var from: Vector3 = loose.global_position
	_check(from.distance_to(brick.global_position) < 0.1 and loose.linear_velocity.length() < 33.0, "from its place on the car")
	for _i: int in range(180):
		await physics_frame
	_check(loose.global_position.distance_to(from) > 0.5 and absf(loose.global_position.y - from.y) < 30.0, "it lies about: " + str(loose.global_position - from))
	for _i: int in range(260):
		await physics_frame
	_check(fx.kinds().is_empty() and not is_instance_valid(loose), "gone after 7 s")
	brick.visible = true
	fx.put_back(brick, 3.0)
	for _i: int in range(60):
		await physics_frame
	_check(brick.position.distance_to(home.origin) > 0.8 and fx.stars.size() > 10, "it comes back in a spiral with stars: %.2f, %d" % [brick.position.distance_to(home.origin), fx.stars.size()])
	for _i: int in range(160):
		await physics_frame
	_check(brick.transform == home and fx.items.is_empty() and fx.stars.is_empty(), "and sits in its place")
	print("WHEEL_EFFECTS_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
