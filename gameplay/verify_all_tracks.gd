# Quick start check over every race track: Sandy Island 1-4 and Arctic, Mars,
# Dino Island, Car Craze 1-5. Per track, single player like a foyer gate
# (1 human + 2 opponents): the race starts, both opponents drive and cross an
# original gate within DRIVE_FRAMES, the human's lap is fed gate by gate to the
# finish, and a foyer race hands back to the foyer (return_track meta).
# Args after "--": --only=sandy:2,mars:4  --frames=900
extends SceneTree

const SANDY_SCENE: String = "res://gameplay/original_track_race.tscn"
const WORLD_SCENE: String = "res://gameplay/world_track_race.tscn"
const CONFIG_META: StringName = &"lr2_race_config"
const Checkpoints = preload("res://worlds/world_checkpoints.gd")

var checks := 0
var failed := false
var drive_frames: int = 900
var only: Array = []
var report: Array = []


func _initialize() -> void: call_deferred("run")


func check(value: bool, message: String) -> bool:
	if not value:
		failed = true
		push_error(message)
		print("CHECK_FAIL ", message)
		return false
	checks += 1
	return true


func run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = Array(arg.substr(7).split(","))
		elif arg.begins_with("--frames="):
			drive_frames = int(arg.substr(9))
	var list: Array = []
	for t: int in [1, 2, 3, 4]:
		list.append(["sandy", t])
	for w: String in ["dino", "arctic", "mars", "carcraze"]:
		for t: int in [1, 2, 3, 4, 5]:
			list.append([w, t])
	for entry: Array in list:
		if only.is_empty() or only.has("%s:%d" % entry):
			await _run_track(entry[0], entry[1])
	for line: String in report:
		print(line)
	if checks == 0: # a script that does not load must not look green
		failed = true
	print("ALL_TRACKS_TESTS_%s checks=%d" % ["FAIL" if failed else "OK", checks])
	quit(1 if failed else 0)


func _run_track(world: String, track: int) -> void:
	var tag: String = "%s T%d" % [world, track]
	var sandy: bool = world == "sandy"
	var cfg: Dictionary = {"humans": 1, "ai": 2, "laps": 1, "track": track}
	if not sandy:
		cfg.merge({"world": world, "foyer": true})
	root.set_meta(CONFIG_META, cfg)
	var node = load(SANDY_SCENE if sandy else WORLD_SCENE).instantiate()
	if not sandy:
		node.change_scenes = false
		node._adventure_recorded = true # keeps the test profile's progress untouched
	root.add_child(node)
	var started: bool = false
	for _i: int in range(6000):
		if node.ready_for_race or not node.startup_error.is_empty():
			started = node.ready_for_race
			break
		await process_frame
	if not check(started, "%s starts: %s" % [tag, node.startup_error]):
		report.append("TRACK %s start=FAIL error=%s" % [tag, node.startup_error])
		node.queue_free()
		await process_frame
		return
	if world == "carcraze" and track == 1:
		# Opponent stuck at the loop entry: the unstick target lies behind the loop.
		var stuck_at: int = node.route.nearest_index(Vector3(172, 77, -50))
		var land: Vector3 = node.route.centerline[node._drivable_index(node.route.index_ahead(stuck_at, 12.0), 77.0)]
		check(land.y < 70.0 and land.x < 120.0, "%s: unstick lands behind the loop (%s)" % [tag, str(land.round())])
	var bricks: int = node.weapons.pickups.size() if node.weapons != null else 0
	check(bricks >= 11 and bricks <= 32, "%s: the track's own weapon bricks (%d)" % [tag, bricks])
	var human: Dictionary = node.players[0]
	# Nobody steers the human; parked, it would block the grid behind it.
	human.vehicle.collision_layer = 0
	human.vehicle.collision_mask = 0
	human.vehicle.process_mode = Node.PROCESS_MODE_DISABLED
	var best: Dictionary = {}
	check(node.start_signal.lamp_count() == 3, "%s: three start lights" % tag)
	var gates: int = node.find_children("*", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool:
		return m.mesh != null and range(m.mesh.get_surface_count()).any(func(s: int) -> bool:
			var material: Material = m.mesh.surface_get_material(s)
			return material != null and material.resource_name == "startlight3.tga#1")).size()
	check(gates == 1, "%s: the start gate stands there once (%d)" % [tag, gates])
	for _f: int in range(drive_frames + int((node.race_countdown_seconds - 3.0) * 60.0)): # 12 s of driving
		await physics_frame
		for p: Dictionary in node.players:
			best[p.index] = maxi(int(best.get(p.index, 0)), int(p.race.snapshot().crossing_count))
	var ai_info: Array = []
	for p: Dictionary in node.players:
		if p.human:
			continue
		var moved: float = p.vehicle.global_position.distance_to(p.spawn.origin)
		ai_info.append("#%d moved=%.0f gates=%d" % [p.index, moved, int(best[p.index])])
		check(int(best[p.index]) >= 1, "%s: opponent %d crosses an original gate (%d, moved %.0f)" % [tag, p.index, int(best[p.index]), moved])
	check(human.race.snapshot().phase == "racing", "%s: race is running after the countdown" % tag)
	# Feed the human's lap gate by gate (main lap from the decoded group).
	var geometry: Dictionary = {}
	for n: Dictionary in human.race._kernel_nodes:
		geometry[int(n.index)] = n.crossing_geometry
	var lap: Array[int] = Checkpoints.main_lap(node.group)
	for _round: int in range(3):
		for gate: int in lap:
			if human.race.snapshot().phase == "finished":
				break
			var g: Dictionary = geometry[gate]
			var at := Vector3(g.plane_point[0], g.plane_point[1], g.plane_point[2])
			var n := Vector3(g.plane_normal[0], g.plane_normal[1], g.plane_normal[2]).normalized()
			human.race.observe_motion(at - n * 0.8, at + n * 0.8)
			await physics_frame
	for _f: int in range(10):
		await physics_frame
	var finished: bool = check(human.finished, "%s: human reaches the finish (lap %d gates)" % [tag, lap.size()])
	var back: String = "-"
	if not sandy and finished:
		var meta: Dictionary = {}
		var film: Array = [] # problems, figures, podium
		# After 5 s of film the result menu opens; "Continue" leads on.
		var credits_ran: bool = false
		for _f: int in range(18000): # a film comes first, up to 77 s and what its long lines add
			await physics_frame
			if node.win_film != null and node.win_film.stage != null:
				film = [node.win_film.stage.problems.duplicate(), node.win_film.stage.actors.size(), node.win_film.stage.mobiles.has("racepodium")]
			if node.credits != null and not credits_ran: # over the replay, 159 lines
				credits_ran = node.replay.time >= 0.0 and node.credits.rows.size() == 159
				node.credits.moved = node.credits.end - 0.5
			if node.race_menu != null and node.race_menu.visible:
				break
		check(node._result_shown and node.replay.length() > 1.0, "%s: result menu and replay" % tag)
		var won: bool = node.standings()[0] == 0 and track <= 4
		check(credits_ran == node.is_ending() and node.credits == null, "%s: credits only after the last boss" % tag)
		if track == 5:
			check(film.size() == 3 and film[0] == [] and film[1] > 0, "%s: the boss film comes before the result: %s" % [tag, film])
		else:
			check(film == ([[], 3, true] if won else []), "%s: podium for a win only: won %s, %s" % [tag, won, film])
		node.race_menu.confirm()
		meta = root.get_meta(CONFIG_META, {})
		if node.is_ending():
			check(node._handed_off and not meta.has("return_track"), "%s: the won last boss race ends in the main menu" % tag)
		else:
			check(int(meta.get("return_track", 0)) == track and meta.get("world") == world, "%s: result hands back to the foyer gate" % tag)
		back = str(meta.get("return_track", "none"))
	report.append("TRACK %s start=ok %s finished=%s place=%d back=%s unstuck=%d" % [tag, " ".join(ai_info), str(finished),
		node.place_of(0), back, int(node.get("unstick_count") if node.get("unstick_count") != null else 0)])
	node.queue_free()
	await process_frame
	await process_frame
