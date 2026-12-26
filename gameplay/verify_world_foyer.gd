# Verification for the drivable foyers (gameplay/world_foyer.gd).
#  - foyer builds per world, arrival at foyer_carpos, gates for Tracks 1-4
#    (+ boss / Sandy where present), car stands on ground after settling;
#  - driving into a gate sets the same race config as the menu plus foyer flag;
#  - the race's way back sets return_track and the foyer then places the car
#    in front of that gate.
# Args after "--": --worlds=dino,mars
extends SceneTree

const FOYER: String = "res://gameplay/world_foyer.tscn"
const RACE: String = "res://gameplay/world_track_race.tscn"
const META: StringName = &"lr2_race_config"

var checks := 0
var failed := false
var worlds: Array = ["arctic", "mars", "dino", "carcraze"]


func _initialize() -> void: call_deferred("run")


func check(value: bool, message: String) -> void:
	if not value:
		failed = true
		push_error(message)
		print("CHECK_FAIL ", message)
		return
	checks += 1


func _start(scene: String, config: Dictionary):
	root.set_meta(META, config)
	var node = load(scene).instantiate()
	node.change_scenes = false
	root.add_child(node)
	for _i: int in range(6000):
		if node.ready_for_race or not node.startup_error.is_empty():
			break
		await process_frame
	return node


func run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--worlds="):
			worlds = Array(arg.substr(9).split(","))
	for world: String in worlds:
		await _check_world(world)
	if checks == 0: # a script that does not load must not look green
		failed = true
	print("WORLD_FOYER_TESTS_%s checks=%d" % ["FAIL" if failed else "OK", checks])
	quit(1 if failed else 0)


func _check_world(world: String) -> void:
	var node = await _start(FOYER, {"humans": 1, "ai": 0, "world": world})
	check(node.ready_for_race, "%s foyer starts: %s" % [world, node.startup_error])
	if not node.ready_for_race:
		node.queue_free(); await process_frame; return
	var tracks: Array = []
	for gate: Dictionary in node.gates:
		tracks.append(int(gate.track))
	for t: int in [1, 2, 3, 4]:
		check(tracks.has(t), "%s foyer has a gate to Track %d" % [world, t])
	check(node.players.size() == 1 and node.players[0].ai == null, "%s foyer: one human, no opponents" % world)
	var y0: float = node.players[0].vehicle.global_position.y
	for _f: int in range(240):
		await physics_frame
	var v = node.players[0].vehicle
	var fell: float = y0 - v.global_position.y
	var eye: Vector3 = node.players[0].camera.global_position - v.global_position
	check(eye.y > 0.0 and eye.length() > 3.0, "%s foyer: the camera stands behind and over the car: %s" % [world, eye])
	check(fell < 6.0, "%s foyer: car stays on the foyer floor (dropped %.1f)" % [world, fell])
	print("FOYER %s gates=%s scenery=%d arrival=%s dropped=%.2f on_floor=%s" % [world,
		str(node.gates.map(func(g): return "%s->T%d(%.0f)" % [g.via, g.track, g.distance])), node.scenery_placed,
		str(node.start_poses[0].origin.round()), fell, str(v.is_on_floor())])
	# Drive into the Track 2 gate: teleport next to it and let _after_tick fire.
	var gate2: Dictionary = {}
	for gate: Dictionary in node.gates:
		if int(gate.track) == 2: gate2 = gate
	v.global_position = gate2.position + Vector3(1.0, 0.0, 0.0)
	await physics_frame
	await physics_frame
	check(int(node.launched.get("track", -1)) == 2 and node.launched.get("scene") == RACE, "%s: gate 2 launches Track 2" % world)
	var cfg: Dictionary = root.get_meta(META, {}) if root.has_meta(META) else {}
	check(cfg.get("world") == world and int(cfg.get("track", 0)) == 2 and cfg.get("foyer") == true and int(cfg.get("laps", 0)) == {"arctic": 3, "dino": 2, "mars": 3, "carcraze": 4}[world] and int(cfg.get("ai", 0)) == 3, "%s: race config with the original laps plus foyer flag" % world)
	node.queue_free()
	await process_frame
	# Way back after the race.
	var race = await _start(RACE, cfg)
	check(race.ready_for_race, "%s Track 2 from the foyer starts" % world)
	if race.ready_for_race:
		race.back_to_foyer()
		var back: Dictionary = root.get_meta(META, {})
		check(int(back.get("return_track", 0)) == 2 and back.get("world") == world, "%s: race returns to the foyer at gate 2" % world)
		check(not race.is_ending(), "%s track 2 is not the story end" % world)
	race.queue_free()
	await process_frame
	var again = await _start(FOYER, root.get_meta(META, {}) if root.has_meta(META) else {})
	check(again.ready_for_race, "%s foyer after the race" % world)
	if again.ready_for_race:
		var g2: Vector3 = Vector3.ZERO
		for gate: Dictionary in again.gates:
			if int(gate.track) == 2: g2 = gate.position
		var d: float = Vector2(again.start_poses[0].origin.x - g2.x, again.start_poses[0].origin.z - g2.z).length()
		check(d > 10.0 and d < 20.0, "%s: back in front of gate 2 (%.1f)" % [world, d])
	again.queue_free()
	await process_frame
