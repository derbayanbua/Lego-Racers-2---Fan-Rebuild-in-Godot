# Verification for the races on Arctic, Mars, Dino Island and Car Craze.
#
#  - decoder cross-check: SANDY records decoded by worlds/world_checkpoints.gd
#    equal sandy-checkpoints-v1 for all 44 gates;
#  - every track of the selected worlds: gate graph decodes, the main lap is
#    accepted by the tracker in decoded direction, two laps finish;
#  - live race per track (2 humans + 2 opponents): original start places and
#    facing, terrain/textures/scenery present, opponents cross >= 2 gates.
#  - one screenshot per world (track 1) to work/check-world-<w>.png
#    when a window is rendered.
# Args after "--": --worlds=arctic,mars  --tracks=1,2  --frames=2400
extends SceneTree

const SCENE: String = "res://gameplay/world_track_race.tscn"
const CONFIG_META: StringName = &"lr2_race_config"
const Checkpoints = preload("res://worlds/world_checkpoints.gd")
const Catalog = preload("res://worlds/sandy_checkpoint_catalog.gd")
const WorldCatalog = preload("res://worlds/world_catalog.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
const Tracker = preload("res://worlds/world_race_tracker.gd")
const LH = preload("res://shared/lh_to_godot.gd")

var checks := 0
var failed := false
var worlds: Array = ["arctic", "mars", "dino", "carcraze"]
var tracks: Array = [1, 2, 3, 4, 5]
var frames: int = 4200
var trace: bool = false
var report: Array = []


func _initialize() -> void: call_deferred("run")


func check(value: bool, message: String) -> void:
	if not value:
		failed = true
		push_error(message)
		print("CHECK_FAIL ", message)
		return
	checks += 1


func run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--worlds="):
			worlds = Array(arg.substr(9).split(","))
		elif arg.begins_with("--tracks="):
			tracks = Array(arg.substr(9).split(",")).map(func(s): return int(s))
		elif arg == "--trace":
			trace = true
		elif arg.begins_with("--frames="):
			frames = int(arg.substr(9))
	_check_sandy_cross()
	for world: String in worlds:
		for track: int in tracks:
			_check_graph(world, track)
	for world: String in worlds:
		for track: int in tracks:
			await _check_live(world, track)
	for line: String in report:
		print(line)
	_check_unknown()
	if failed:
		print("WORLD_TRACK_RACE_TESTS_FAIL checks=%d" % checks)
		quit(1)
		return
	print("WORLD_TRACK_RACE_TESTS_OK checks=%d" % checks)
	quit(0)


func _say(line: String) -> void:
	print(line)
	report.append(line)


func _check_unknown() -> void:
	check(not WorldCatalog.has_world("sandy"), "Sandy keeps its own scene")


func _check_sandy_cross() -> void:
	var loaded: Dictionary = Catalog.load_catalog()
	check(loaded.get("ok", false), "Sandy catalogue loads")
	if not loaded.get("ok", false): return
	var same: int = 0
	for ref: Dictionary in loaded.catalog.groups:
		var decoded: Dictionary = Checkpoints.load_group("sandy", ref.supervisor_name)
		check(decoded.get("ok", false), "Sandy %s decodes: %s" % [ref.supervisor_name, decoded.get("error", "")])
		if not decoded.get("ok", false): continue
		check(int(decoded.group.marker_checkpoint_index) == int(ref.marker_checkpoint_index), "Sandy marker matches")
		var by: Dictionary = {}
		for n: Dictionary in decoded.group.nodes: by[int(n.index)] = n
		for n: Dictionary in ref.nodes:
			var d: Dictionary = by.get(int(n.index), {})
			# f32 values: compared to 1e-6 relative (Godot's JSON reader is not
			# always correctly rounded in the last bit).
			var ok: bool = not d.is_empty() and _same(d.preview_vertices, n.preview_vertices) and _same(d.preview_plane_normal, n.preview_plane_normal) \
				and _same(d.preview_plane_point, n.preview_plane_point) and _same([d.progress_anchor], [n.progress_anchor]) \
				and _same([d.crossing_geometry.stored_distance_threshold], [n.crossing_geometry.stored_distance_threshold])
			for s: int in range(4):
				ok = ok and int(d.slots[s].target_index) == int(n.slots[s].target_index) and _same([d.slots[s].factor], [n.slots[s].factor])
			if ok: same += 1
	check(same == 44, "All 44 Sandy gates decode identical to sandy-checkpoints-v1 (%d)" % same)


func _same(a: Variant, b: Variant) -> bool:
	if a is Array and b is Array:
		if a.size() != b.size(): return false
		for i: int in range(a.size()):
			if not _same(a[i], b[i]): return false
		return true
	return absf(float(a) - float(b)) <= 1e-6 * maxf(1.0, absf(float(b)))


func _check_graph(world: String, track: int) -> void:
	var info: Dictionary = WorldCatalog.info(world)
	var supervisor: String = "CP Supervisor Track %d" % track
	var loaded: Dictionary = Checkpoints.load_group(str(info.objects), supervisor)
	check(loaded.get("ok", false), "%s T%d gates decode: %s" % [world, track, loaded.get("error", "")])
	if not loaded.get("ok", false): return
	var group: Dictionary = loaded.group
	var lap: Array[int] = Checkpoints.main_lap(group)
	var tracker = Tracker.new()
	var configured: Dictionary = tracker.configure(group, 2, 0.0)
	check(configured.get("valid", false), "%s T%d tracker configures: %s" % [world, track, configured.get("error", "")])
	if not configured.get("valid", false): return
	var geometry: Dictionary = {}
	for node: Dictionary in tracker._kernel_nodes:
		geometry[int(node.index)] = node.crossing_geometry
	tracker.tick(0.1)
	var forward: bool = true
	var crossings: int = 0
	for _round: int in range(3):
		for gate: int in lap:
			if tracker.snapshot().phase == "finished": break
			var g: Dictionary = geometry[gate]
			var p := Vector3(g.plane_point[0], g.plane_point[1], g.plane_point[2])
			var n := Vector3(g.plane_normal[0], g.plane_normal[1], g.plane_normal[2]).normalized()
			if not tracker.observe_motion(p - n * 0.8, p + n * 0.8).get("crossed", false):
				forward = false
			crossings += 1
			tracker.tick(0.5)
	check(forward, "%s T%d: every gate accepts the decoded lap direction" % [world, track])
	check(tracker.snapshot().phase == "finished", "%s T%d finishes after two laps (lap %d gates, marker %d)" % [world, track, lap.size(), group.marker_checkpoint_index])
	_say("GRAPH %s T%d gates=%d lap=%d marker=%d crossings=%d" % [world, track, group.nodes.size(), lap.size(), group.marker_checkpoint_index, crossings])


func _check_live(world: String, track: int) -> void:
	var cfg: Dictionary = {"humans": 2, "ai": 2, "laps": 1, "track": track, "world": world}
	root.set_meta(CONFIG_META, cfg)
	var node = load(SCENE).instantiate()
	root.add_child(node)
	var ok: bool = false
	for _i: int in range(6000):
		if node.ready_for_race or not node.startup_error.is_empty():
			ok = node.ready_for_race
			break
		await process_frame
	check(ok, "%s T%d race starts: %s" % [world, track, node.startup_error])
	if not ok:
		node.queue_free()
		await process_frame
		return
	check(node.players.size() == 4 and node._human_indices().size() == 2, "%s T%d: 2 humans + 2 opponents" % [world, track])
	check(node.start_poses.size() == 8, "%s T%d: eight original start places" % [world, track])
	check(node.terrain_textured, "%s T%d: terrain carries original textures" % [world, track])
	check(node.scenery_placed > 0, "%s T%d: original scenery placed" % [world, track])
	check(node.original_cars == 4, "%s T%d: world cars on all four vehicles" % [world, track])
	var resolved: Dictionary = WorldCache.resolve_world_objects_bundle_for(str(WorldCatalog.info(world).objects))
	var objects: Variant = JSON.parse_string(FileAccess.get_file_as_string(resolved.root + "objects.json"))
	var start_clear: Array = []
	for player: Dictionary in node.players:
		var slot: int = int(player.index) + 1
		var expected: Dictionary = {}
		for entry: Dictionary in objects.start_positions:
			if entry.get("track") != null and int(entry.track) == track and int(entry.slot) == slot:
				expected = entry
		# Raw left-handed bundle values -> Godot axes (x, y, -z), the scene's
		# one conversion (shared/lh_to_godot.gd).
		var p: Vector3 = LH.vec(expected.get("position", [0, 0, 0]))
		check(player.spawn.origin.distance_to(p) < 0.001, "%s T%d Pos %d" % [world, track, slot])
		var f: Vector3 = LH.vec(expected.get("forward", [0, 0, 1]))
		check((-player.spawn.basis.z).dot(f.normalized()) > 0.99, "%s T%d Pos %d facing" % [world, track, slot])
		check(player.race.snapshot().supervisor_name == "CP Supervisor Track %d" % track, "supervisor")
		start_clear.append(snappedf(p.y - node.region.height_at(p.x, p.z), 0.1))
	# Nobody steers the humans here; their parked cars would block the
	# opponents behind them on the grid (Arctic T1 Pos 4 behind Pos 2), so
	# they are taken out of the collision for the drive test only.
	for player: Dictionary in node.players:
		if player.human:
			player.vehicle.collision_layer = 0
			player.vehicle.collision_mask = 0
			player.vehicle.process_mode = Node.PROCESS_MODE_DISABLED
	var best: Dictionary = {}
	var shot_done: bool = track != tracks[0]
	# Time budget: at least the given frames, and enough for half a lap at
	# 8 units/s (Car Craze T5: 3 gates on a long lap, gate 1 -> 2 is ~700 units).
	var budget: int = maxi(frames, int(node.route.length * 0.5 / 8.0 * 60.0))
	for frame: int in range(budget):
		await physics_frame
		if trace and frame % 120 == 0:
			for player: Dictionary in node.players:
				if not player.human:
					var vv = player.vehicle
					print("TRACE f=%d #%d pos=%s vel=%s floor=%s wall=%s up=%s" % [frame, player.index, str(vv.global_position.round()), str(vv.velocity.round()), str(vv.is_on_floor()), str(vv.is_on_wall()), str(vv.global_transform.basis.y.round())])
					for ci: int in range(vv.get_slide_collision_count()):
						var col = vv.get_slide_collision(ci)
						var who = col.get_collider()
						print("  HIT %s parent=%s n=%s at=%s" % [str(who.name) if who else "?", str(who.get_parent().name) if who and who.get_parent() else "", str(col.get_normal().snapped(Vector3(0.01,0.01,0.01))), str(col.get_position().round())])
		for player: Dictionary in node.players:
			best[player.index] = maxi(int(best.get(player.index, 0)), int(player.race.snapshot().crossing_count))
		if not shot_done and frame == 420 and DisplayServer.get_name() != "headless":
			await process_frame
			var img: Image = root.get_viewport().get_texture().get_image()
			if img != null:
				var path: String = ProjectSettings.globalize_path("res://work/check-world-%s.png" % world)
				img.save_png(path)
				_say("SHOT %s" % path)
			shot_done = true
	var ai_gates: Array = []
	for player: Dictionary in node.players:
		if not player.human:
			var pos: Vector3 = player.vehicle.global_position
			_say("  AI %s T%d #%d start=%s end=%s moved=%.0f speed=%.1f floor=%s" % [world, track, player.index,
				str(player.spawn.origin.round()), str(pos.round()), pos.distance_to(player.spawn.origin),
				player.vehicle.velocity.length(), str(player.vehicle.is_on_floor())])
			ai_gates.append(int(best[player.index]))
			check(int(best[player.index]) >= 2, "%s T%d: opponent %d crosses >= 2 original gates (%d)" % [world, track, player.index, int(best[player.index])])
	_say("LIVE %s T%d terrain=%s gates=%d marker=%d scenery=%d gate_objects=%d ai_gates=%s start_clearance=%s repaired=%s sea=%s spinners=%d unstuck=%d budget=%d route=%.0f" % [
		world, track, node.terrain_id, node.group.nodes.size(), node.group.marker_checkpoint_index, node.scenery_placed,
		node.gate_objects, str(ai_gates), str(start_clear), str(node.ai_loop_repaired), str(node.water.sea_level), node.spinners, node.unstick_count, budget, node.route.length])
	node.queue_free()
	await process_frame
	await process_frame
