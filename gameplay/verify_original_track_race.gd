# Verification for the splitscreen race on ORIGINAL Sandy Island tracks.
#
# Strict on what is source-backed: gate order of all four tracks against the
# original gate polygons, lap and finish logic, ranking key, start poses and
# their facing, supervisor identity. The physical drive of the opponents is
# checked with a deliberately modest threshold. No parity is claimed for lap
# count, countdown, handling or the opponent steering.
extends SceneTree

const SCENE: String = "res://gameplay/original_track_race.tscn"
const CONFIG_META: StringName = &"lr2_race_config"
const Tracker = preload("res://gameplay/race/original_race_tracker.gd")
const Catalog = preload("res://worlds/sandy_checkpoint_catalog.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
const LH = preload("res://shared/lh_to_godot.gd")

var checks := 0
var failed := false


func _initialize() -> void: call_deferred("run")


func check(value: bool, message: String) -> void:
	if not value:
		failed = true
		push_error(message)
		quit(1)
		return
	checks += 1


func _await_ready(node) -> bool:
	for _i: int in range(4000):
		if node.ready_for_race or not node.startup_error.is_empty():
			return node.ready_for_race
		await process_frame
	return false


func run() -> void:
	await _check_unknown_track()
	if failed: return
	_check_all_tracks_on_source_gates()
	if failed: return
	await _check_live_race(2, true)
	if failed: return
	await _check_live_race(4, false)
	if failed: return
	print("ORIGINAL_TRACK_RACE_TESTS_OK checks=%d" % checks)
	quit(0)


func _check_unknown_track() -> void:
	root.set_meta(CONFIG_META, {"humans": 1, "ai": 0, "track": 5})
	var node = load(SCENE).instantiate()
	root.add_child(node)
	var ok: bool = await _await_ready(node)
	check(not ok, "A track Sandy Island does not have must not start")
	check(node.startup_error.contains("Track 5"), "The refusal names the track")
	node.queue_free()
	await process_frame


func _main_lap(group: Dictionary) -> Array[int]:
	var by_index: Dictionary = {}
	for node: Dictionary in group.nodes:
		by_index[int(node.index)] = node
	var start: int = int(group.marker_checkpoint_index)
	var order: Array[int] = []
	var current: int = start
	for _guard: int in range(64):
		order.append(current)
		var next: int = 0
		for slot: Dictionary in by_index[current].slots:
			if int(slot.slot) == 0:
				next = int(slot.target_index)
		if next == 0 or next == start:
			break
		current = next
	return order


# Every gate of every main lap must be crossed in the decoded direction, two
# laps must finish, and the ranking must never fall while driving forward.
func _check_all_tracks_on_source_gates() -> void:
	var loaded: Dictionary = Catalog.load_catalog()
	check(loaded.get("ok", false), "Checkpoint catalogue loads")
	if not loaded.get("ok", false): return
	var expected_gates: Dictionary = {1: 8, 2: 9, 3: 11, 4: 16}
	var expected_lap: Dictionary = {1: 7, 2: 9, 3: 10, 4: 13}
	for track: int in [1, 2, 3, 4]:
		var group: Dictionary = {}
		for candidate: Dictionary in loaded.catalog.groups:
			if candidate.supervisor_name == "CP Supervisor Track %d" % track:
				group = candidate
		check(not group.is_empty(), "Track %d supervisor exists" % track)
		check(group.nodes.size() == expected_gates[track], "Track %d has %d gates" % [track, expected_gates[track]])
		var lap: Array[int] = _main_lap(group)
		check(lap.size() == expected_lap[track], "Track %d main lap visits %d gates" % [track, expected_lap[track]])
		var tracker = Tracker.new()
		check(tracker.configure(group, 2, 0.0).valid, "Track %d configures on the island path" % track)
		check(tracker.snapshot().supervisor_name == group.supervisor_name, "Track %d reports its own supervisor" % track)
		var geometry: Dictionary = {}
		for node: Dictionary in tracker._kernel_nodes:
			geometry[int(node.index)] = node.crossing_geometry
		tracker.tick(0.1)
		var crossings: int = 0
		var last_rank: float = -1.0
		var monotonic: bool = true
		var all_forward: bool = true
		for _round: int in range(3):
			for gate: int in lap:
				if tracker.snapshot().phase == "finished":
					break
				var g: Dictionary = geometry[gate]
				var p := Vector3(g.plane_point[0], g.plane_point[1], g.plane_point[2])
				var n := Vector3(g.plane_normal[0], g.plane_normal[1], g.plane_normal[2]).normalized()
				if not tracker.observe_motion(p - n * 0.8, p + n * 0.8).get("crossed", false):
					all_forward = false
				crossings += 1
				var rank: float = tracker.ranking_value()
				if rank < last_rank:
					monotonic = false
				last_rank = rank
				tracker.tick(0.5)
		check(all_forward, "Track %d: every gate accepts the decoded lap direction" % track)
		check(crossings == lap.size() * 2 + 1, "Track %d: two laps take start + 2 x %d crossings" % [track, lap.size()])
		check(tracker.snapshot().phase == "finished", "Track %d finishes after the configured laps" % track)
		check(monotonic, "Track %d: ranking never falls while driving forward" % track)
	# The historical Track-2-only contract of configure(stays intact.
	var Progression = load("res://gameplay/race/source_checkpoint_progression.gd")
	for candidate: Dictionary in loaded.catalog.groups:
		if candidate.supervisor_name == "CP Supervisor Track 4":
			check(not Progression.new().configure(candidate).valid, "configure() still rejects Track 4")
			check(Progression.new().configure_supervisor(candidate).valid, "configure_supervisor() accepts Track 4")


func _check_live_race(track: int, drive: bool) -> void:
	var ai: int = 6 if drive else 2 # the driven race fills the grid
	root.set_meta(CONFIG_META, {"humans": 2, "ai": ai, "laps": 1, "track": track})
	var node = load(SCENE).instantiate()
	root.add_child(node)
	var ok: bool = await _await_ready(node)
	check(ok, "Original Track %d race starts: %s" % [track, node.startup_error])
	if not ok: return
	check(node.players.size() == 2 + ai, "Track %d: two humans and %d opponents" % [track, ai])
	check(node._human_indices().size() == 2, "Track %d: only humans get a view" % track)
	check(node.start_poses.size() == 8, "Track %d: eight original start places" % track)
	var resolved: Dictionary = WorldCache.resolve_world_objects_bundle()
	var objects: Variant = JSON.parse_string(FileAccess.get_file_as_string(resolved.root + "objects.json"))
	for player: Dictionary in node.players:
		var slot: int = int(player.index) + 1
		var expected: Dictionary = {}
		for entry: Dictionary in objects.start_positions:
			# Battle places carry track = null; skip them.
			if entry.get("track") == null:
				continue
			if int(entry.track) == track and int(entry.slot) == slot:
				expected = entry
		check(not expected.is_empty(), "Track %d Pos %d exists" % [track, slot])
		# Raw left-handed bundle values -> Godot axes (x, y, -z), the scene's
		# one conversion (shared/lh_to_godot.gd).
		var p: Array = expected.position
		check(player.spawn.origin.distance_to(LH.vec(p)) < 0.001, "Driver stands on Track %d Pos %d" % [track, slot])
		var f: Array = expected.forward
		var facing: Vector3 = -player.spawn.basis.z
		check(facing.dot(LH.vec(f).normalized()) > 0.99, "Driver on Pos %d faces down the track" % slot)
		var state: Dictionary = player.race.snapshot()
		check(state.supervisor_name == "CP Supervisor Track %d" % track, "Driver races the original supervisor")
		check(state.phase == "countdown" and player.vehicle.is_race_frozen(), "Frozen in the countdown")
		check((player.ai == null) == player.human, "Opponents are computer driven, humans are not")
		if node.source_gravity_ok:
			check(player.vehicle.source_gravity_enabled, "Source gravity on every car")
	if drive:
		var best: Dictionary = {}
		for _frame: int in range(3000):
			await physics_frame
			for player: Dictionary in node.players:
				best[player.index] = maxi(int(best.get(player.index, 0)), int(player.race.snapshot().crossing_count))
		for player: Dictionary in node.players:
			if not player.human:
				check(int(best[player.index]) >= 2, "Track %d: opponent %d crosses at least two original gates" % [track, player.index])
		var order: Array[int] = node.standings()
		var seen: Dictionary = {}
		for index: int in order:
			check(not seen.has(index), "No driver appears twice in the standings")
			seen[index] = true
		check(seen.size() == 2 + ai, "Standings list every driver")
	node.queue_free()
	await process_frame
