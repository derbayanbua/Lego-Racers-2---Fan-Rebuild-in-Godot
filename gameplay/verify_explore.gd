# Exploring a world (gameplay/explore.gd): car on the ground at the original
# start, three golden bricks that count once, vortices easy/hard by the order
# of finding, and the way foyer -> explore -> bonus game / foyer.
# Args after "--": --worlds=arctic,mars
extends SceneTree

const Progress = preload("res://progression/game_progress.gd")
const RaceScript = preload("res://gameplay/original_track_race.gd")
const META: StringName = &"lr2_race_config"
var checks: int = 0
var failures: Array = []
var worlds: Array = ["sandy", "arctic", "dino", "mars", "carcraze"]


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	call_deferred("run")


func _start(scene: String, config: Dictionary):
	root.set_meta(META, config)
	var node = load(scene).instantiate()
	if "change_scenes" in node:
		node.change_scenes = false
	root.add_child(node)
	while not node.ready_for_race and node.startup_error.is_empty():
		await process_frame
	_check(node.ready_for_race, "%s starts: %s" % [str(config), node.startup_error])
	for _i: int in range(180):
		await physics_frame
	return node


func _progress():
	var p = Progress.new()
	p.load_file()
	return p


func run() -> void:
	create_timer(240.0, true, false, true).timeout.connect(func(): print("EXPLORE FAILED: timeout"); quit(1))
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--worlds="):
			worlds = Array(arg.substr(9).split(","))
	for w: int in range(5):
		for first: int in [0, 1]:
			var q = Progress.new()
			_check(q.enter_vortex(w, first) == 0 and q.enter_vortex(w, first) == 0, "first place is easy and stays easy")
			_check(not q.vortex_found(w, 1) and q.enter_vortex(w, 1 - first) == 1 and q.enter_vortex(w, first) == 0, "other place is hard")
			var again = Progress.new()
			again.from_dict(JSON.parse_string(JSON.stringify(q.to_dict())))
			_check(again.vortex_bits == q.vortex_bits and again.b_count() == 0, "stored, and no golden brick")
	for world: String in worlds:
		var p = Progress.new()
		p.save()
		await _world(world, RaceScript.WORLD_IDS.find(world))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p.path))
	print("EXPLORE_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)


# A vortex hangs over the ground (its record is the upper end of the whirl): the
# car has to reach it from the road, not from its middle.
func _drive_below(node, car, at: Vector3) -> void:
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.DOWN * 20.0)
	query.exclude = node.players.map(func(q): return q.vehicle.get_rid())
	var hit: Dictionary = node.get_world_3d().direct_space_state.intersect_ray(query)
	print("VORTEX %s above ground %.2f" % [at.round(), at.y - hit.position.y if hit else INF])
	car.reset_motion(hit.position + Vector3.UP if hit else at, 0.0)


func _world(world: String, number: int) -> void:
	var scene: String = "res://gameplay/original_track_race.tscn" if number == 0 else "res://gameplay/world_track_race.tscn"
	var config: Dictionary = RaceScript.explore_config(2, "" if number == 0 else world)
	var node = await _start(scene, config.duplicate())
	if not node.ready_for_race:
		return
	var cars: Array = node.players.map(func(q): return q.vehicle)
	_check(cars.size() == 2 and cars.all(func(c): return c.wheel_contacts > 0), "%s: both cars stand on the ground" % world)
	_check(node._menu_mode() == "explore" and not node._can_restart(), "%s: pause as exploring" % world)
	_check(node.explore.bricks.size() == 3 and node.explore.vortices.size() == 2, "%s: 3 bricks, 2 vortices" % world)
	_check(node.explore.bricks.all(func(b): return b.node.find_children("*", "MeshInstance3D", true, false).size() > 0), "%s: brick model" % world)
	_check(node.explore.bricks.all(func(b): return b.shards.size() == 6 and b.shards[5].find_children("*", "MeshInstance3D", true, false).size() > 0), "%s: six shards circle a brick" % world)
	_check(node.explore._fx.kinds() == ["vortex", "vortex"], "%s: both whirls turn" % world)
	for brick: Dictionary in node.explore.bricks.duplicate():
		var query := PhysicsRayQueryParameters3D.create(brick.position + Vector3.UP, brick.position + Vector3.DOWN * 60.0)
		query.exclude = cars.map(func(c): return c.get_rid())
		var hit: Dictionary = node.get_world_3d().direct_space_state.intersect_ray(query)
		var gap: float = brick.position.y - hit.position.y if hit else INF
		print("BRICK %s %d at %s above ground %.1f" % [world, brick.n + 1, str(brick.position.round()), gap])
		_check(gap < 6.0, "%s brick %d within reach of a car (%.1f)" % [world, brick.n + 1, gap])
		cars[1].reset_motion(brick.position, 0.0)
		await physics_frame
		await physics_frame
		_check(_progress().has_bonus_item(number, brick.n), "%s brick %d stored" % [world, brick.n + 1])
	_check(node.explore.bricks.is_empty() and node.players[0].banner.text.contains("3 / 3") and _progress().b_count() == 3, "%s: all three found" % world)
	var hard: Dictionary = node.explore.vortices.filter(func(v): return v.place == 1)[0]
	var easy: Dictionary = node.explore.vortices.filter(func(v): return v.place == 0)[0]
	_drive_below(node, cars[0], hard.position)
	await physics_frame
	await physics_frame
	var bonus: Dictionary = root.get_meta(META, {})
	_check(bonus.get("bonus") == true and bonus.get("variant") == 1 and bonus.get("world") == world, "%s: first vortex is the easy game" % world)
	node.queue_free()
	await process_frame
	if number == 0: # no foyer, the quit way is in verify_bonus_game.gd
		_check(_progress().vortex_found(0, 0) and not _progress().vortex_found(0, 1), "sandy: easy game found")
		return
	# The foyer shows the found game only and leads back to exploring.
	var foyer = await _start("res://gameplay/world_foyer.tscn", {"humans": 1, "ai": 0, "world": world})
	_check(not foyer.explore.vortices.is_empty() and foyer.explore.vortices.all(func(v): return v.place == 0) and foyer.explore.bricks.is_empty(), "%s foyer: only the found game" % world)
	foyer.open_pause()
	_check(str(foyer.race_menu.entries).contains("explore"), "%s foyer: pause offers Explore" % world)
	foyer._on_race_menu("explore")
	_check(root.get_meta(META, {}) == RaceScript.explore_config(1, world), "%s foyer: explore config" % world)
	foyer.queue_free()
	await process_frame
	node = await _start(scene, config.duplicate())
	_check(node.explore.bricks.is_empty(), "%s: found bricks stay away" % world)
	_drive_below(node, node.players[0].vehicle, easy.position)
	await physics_frame
	await physics_frame
	_check(root.get_meta(META, {}).get("variant") == 2, "%s: second vortex is the hard game" % world)
	node._handed_off = false
	node.return_to_main_menu()
	_check(root.get_meta(META, {}).get("return_track") == -1 and root.get_meta(META, {}).get("world") == world, "%s: quit goes back to the foyer" % world)
	node.queue_free()
	await process_frame