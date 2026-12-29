# Splitscreen race on an original track of Arctic, Mars, Dino Island or
# Car Craze (Xalax), built like the Sandy Island race
# (gameplay/original_track_race.gd, inherited, not changed).
#
# Original, source-backed parts (per world bundle):
#  - terrain heights and textures (world-terrains-v1, worlds/world_terrain.gd);
#  - scenery placements (world-objects-v1/<world>, worlds/world_scenery.gd);
#  - checkpoint graph, gate polygons and start gate of "CP Supervisor Track N",
#    decoded from the .WRL records (worlds/world_checkpoints.gd);
#  - eight start poses "Track N Pos 1..8" and the opponents' line
#    "AI Supervisor Track N" in decoded main-lap order;
#  - prebuilt cars of the world (cars-v1).
#
# Rebuild decisions, NOT original: lap count, countdown, handling, opponent
# steering (as for Sandy); Arctic Track 3 AI lap repair (see _repair_open_loop().
extends "res://gameplay/original_track_race.gd"

const WorldCatalog = preload("res://worlds/world_catalog.gd")
const WorldTerrain = preload("res://worlds/world_terrain.gd")
const WorldScenery = preload("res://worlds/world_scenery.gd")
const WorldCheckpoints = preload("res://worlds/world_checkpoints.gd")
const WorldTracker = preload("res://worlds/world_race_tracker.gd")

var world_id: String = "arctic"
var world_info: Dictionary = {}
var terrain_id: String = ""
var gate_objects: int = 0
var ai_loop_repaired: Array = []
var _world_cars: Array = []


func _track_label() -> String:
	var info: Dictionary = WorldCatalog.info(world_id)
	return "%s - Track %d" % [str(info.get("name", world_id)), track_number]


func _sky_colors() -> Dictionary:
	if world_info.is_empty():
		return super._sky_colors()
	return {"top": world_info.sky_top, "horizon": world_info.sky_horizon}


func _build_track() -> Dictionary:
	world_id = str(_race_config.get("world", "arctic"))
	track_number = int(_race_config.get("track", 1))
	if is_bonus() and world_id == "carcraze":
		track_number = 5 # its bonus layers use the terrain of track 5
	challenge_index = -1
	if not WorldCatalog.has_world(world_id):
		return {"ok": false, "error": "Welt %s gibt es nicht." % world_id}
	world_info = WorldCatalog.info(world_id)
	if not WorldCatalog.TRACKS.has(track_number):
		return {"ok": false, "error": "Track %d gibt es in %s nicht." % [track_number, world_info.name]}
	terrain_id = str(world_info.terrain[track_number])
	region = WorldTerrain.new()
	region.name = "WorldTerrain"
	add_child(region)
	var terrain: Dictionary = region.load_terrain(terrain_id)
	if not terrain.get("ok", false):
		return {"ok": false, "error": "Gelaende %s nicht ladbar: %s" % [terrain_id, str(terrain.get("error", ""))]}
	terrain_bounds = terrain.bounds
	terrain_textured = bool(terrain.textured)
	var objects: Dictionary = _load_world_objects()
	if not objects.get("ok", false):
		return objects
	var supervisor: String = "CP Supervisor Track %d" % track_number
	explore_layers = _layer_filter(world_id)
	WorldScenery.layer_filter = explore_layers
	var spinner_records: Array = _spinner_records() # also reads the wall surfaces
	var scenery: Dictionary = WorldScenery.build(region, objects.data, "" if is_explore() else supervisor, Vector3.ZERO,
		1.0e9, spinner_records) # original COLD shapes everywhere: bridges and buildings are road
	scenery_placed = int(scenery.get("placed", 0))
	gate_objects = int(scenery.get("gate_objects", 0))
	spinners = int(scenery.get("spinners", 0))
	if not scenery.get("ok", false):
		push_warning("Originalobjekte: %s" % str(scenery.get("error", "")))
	var loaded: Dictionary = WorldCheckpoints.load_group(str(world_info.objects), supervisor)
	if not loaded.get("ok", false):
		return {"ok": false, "error": "Tore: %s" % str(loaded.get("error", ""))}
	group = loaded.group
	var poses: Dictionary = _read_start_poses(objects.data)
	if not poses.get("ok", false):
		return poses
	var line: Dictionary = _read_ai_line(objects.data)
	if not line.get("ok", false):
		return line
	_draw_gates()
	_add_sun()
	var gravity: Dictionary = SourceGravity.new().load_gravity()
	source_gravity_ok = gravity.get("ok", false)
	if source_gravity_ok:
		source_gravity = float(gravity.source_gravity)
	fall_limit_y = terrain_bounds.position.y - 20.0
	region.read_friction(world_records)
	_build_mobiles(objects.data, world_records)
	course_definition = {"ok": true, "checkpoints": [], "original": true}
	return {"ok": true, "error": "", "world": world_id, "track": track_number, "terrain": terrain_id,
		"gates": group.nodes.size(), "marker": int(group.marker_checkpoint_index),
		"start_slots": start_poses.size(), "route_length": route.length, "route_points": route.segments,
		"source_gravity": source_gravity_ok, "terrain_vertices": int(terrain.get("vertices", 0)),
		"terrain_textured": terrain_textured, "scenery_placed": scenery_placed, "gate_objects": gate_objects,
		"ai_loop_repaired": ai_loop_repaired, "original": true}


# The scenery has placed the gates already, only the start lights need their switch.
func _place_gate_models() -> int:
	for gate: Node in region.get_node("OriginalScenery").get_children():
		if str(gate.get_meta(&"lr2_gate", "")).to_upper().contains("START_LIGHTS") and not is_battle() and not is_bonus():
			start_signal.add_gate(gate, str(gate.get_meta(&"lr2_gate")).to_upper())
	return gate_objects


# cSpinner and cPatch records of this world (records.json), see worlds/world_spinner.gd.
var spinners: int = 0
var world_records: Array = []
func _spinner_records() -> Array:
	var resolved: Dictionary = WorldCache.resolve_world_objects_bundle_for(str(world_info.objects))
	world_records = read_records(str(resolved.get("root", "")))
	WorldScenery.wall_surfaces = WorldScenery.read_wall_surfaces(world_records)
	WorldScenery.slippery = WorldScenery.read_friction(world_records)
	return world_records.filter(func(r): return str(r.get("class", "")) in ["cSpinner", "cPatch", "cWaterFall"])


func _load_world_objects() -> Dictionary:
	var resolved: Dictionary = WorldCache.resolve_world_objects_bundle_for(str(world_info.objects))
	if not resolved.get("ok", false):
		return {"ok": false, "error": "Weltobjekte: %s" % str(resolved.get("error", ""))}
	# Raw left-handed data, converted once to Godot axes (shared/lh_to_godot.gd).
	var data: Variant = LH.load_objects(resolved.root + "objects.json")
	if typeof(data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "Weltobjekte nicht lesbar"}
	return {"ok": true, "error": "", "data": data}


# Like the Sandy reader, but a main lap that does not close is repaired
# before the line is built (only Arctic Track 3 in the exported data).
func _read_ai_line(data: Dictionary) -> Dictionary:
	var name: String = "AI Supervisor Bonus" if is_bonus() else "AI Supervisor Track %d" % track_number
	ai_line = {}
	for candidate: Dictionary in data.get("ai_lines", []):
		if str(candidate.get("supervisor", "")) == name:
			ai_line = candidate.duplicate(true)
	if ai_line.is_empty():
		return {"ok": false, "error": "%s fehlt" % name}
	if not ai_line.get("main_loop_closed", false):
		var repaired: Dictionary = _repair_open_loop(ai_line)
		if not repaired.get("ok", false):
			return {"ok": false, "error": "%s schliesst sich nicht: %s" % [name, str(repaired.get("error", ""))]}
		ai_line.main_loop = repaired.loop
		ai_line.main_loop_closed = true
	var sections: Dictionary = {}
	for section: Dictionary in ai_line.sections:
		sections[int(section.index)] = section
	var widths: Array = []
	for section_index: Variant in ai_line.main_loop:
		var section: Dictionary = sections.get(int(section_index), {})
		if section.is_empty():
			return {"ok": false, "error": "%s: Abschnitt %s fehlt" % [name, str(section_index)]}
		for point: Dictionary in section.points:
			widths.append(minf(float(point.width_a), float(point.width_b)))
	widths.sort()
	var half_width: float = float(widths[widths.size() / 2]) if not widths.is_empty() else 8.0
	route = RoutePath.new()
	var built: Dictionary = route.build_source(sections, ai_line.main_loop, 3.0, half_width * 0.6, 6.0)
	if not built.get("ok", false):
		return {"ok": false, "error": "%s: %s" % [name, str(built.get("error", ""))]}
	guard_routes.clear()
	if is_bonus():
		for i: int in range(ai_count):
			guard_routes.append(_guard_route(sections, i))
	return {"ok": true, "error": ""}


# The guards of a bonus game roam a net of sections with many forks. [A] every
# guard gets its own fixed round through the net, starting in another part of
# it; the original picks a way at every fork.
var guard_routes: Array = []


func _guard_route(sections: Dictionary, number: int):
	var rng := RandomNumberGenerator.new()
	rng.seed = number + 1
	var starts: Array = sections.keys()
	var start: int = starts[starts.size() * number / ai_count]
	var best: Array = []
	for _try: int in range(300):
		var order: Array = [start]
		while true:
			var next: Array = ai_line.successors.get(str(order[-1]), []).map(func(s): return int(s)).filter(func(s): return s == start or not order.has(s))
			if next.is_empty():
				break
			var chosen: int = next[rng.randi() % next.size()]
			if chosen == start:
				if order.size() > best.size():
					best = order
				break
			order.append(chosen)
	var line = RoutePath.new()
	return line if not best.is_empty() and line.build_source(sections, best, 3.0, route.road_half_width, 6.0).get("ok", false) else route


# Guards start on their line, 2 above it (0x455900).
func _spawn_transform(slot: int, total: int) -> Transform3D:
	if not is_bonus() or slot < player_count:
		return super._spawn_transform(slot, total)
	var at: Dictionary = guard_routes[slot - player_count].source[0]
	return Transform3D(Basis.looking_at(Vector3(at.direction.x, 0.0, at.direction.z).normalized()), at.position + Vector3.UP * 2.0)


func _configure_ai(ai) -> void:
	super._configure_ai(ai)
	if is_bonus():
		ai.track = guard_routes[_ai_configured - 1]


# Fallback only: since export 563ebcd the bundle carries implied_successors and
# closes Arctic T3 (109->37) and Car Craze T5 (74->31) itself, so this repair
# no longer runs on the current data. Rebuild repair, NOT original: the decoded main lap ends in a section with
# no successor. If another section ends on the very same point (< 0.05), the
# line continues with that section's first non-alternate successor, then
# follows first successors until the lap start comes round. Arctic Track 3:
# section 109 ends exactly where section 105 ends, 105 continues with 37.
func _repair_open_loop(line: Dictionary) -> Dictionary:
	var by_index: Dictionary = {}
	for section: Dictionary in line.sections:
		by_index[int(section.index)] = section
	var successors: Dictionary = line.get("successors", {})
	var loop: Array = []
	for value: Variant in line.main_loop:
		loop.append(int(value))
	if loop.is_empty():
		return {"ok": false, "error": "leere Hauptrunde"}
	var start: int = loop[0]
	ai_loop_repaired = []
	for _guard: int in range(by_index.size() + 2):
		var last: int = loop[loop.size() - 1]
		var next_list: Array = successors.get(str(last), [])
		var next: int = 0
		if next_list.is_empty():
			var end: Array = by_index[last].points[-1].position
			var end_v := Vector3(end[0], end[1], end[2])
			for other: Dictionary in line.sections:
				if int(other.index) == last:
					continue
				var oe: Array = other.points[-1].position
				if end_v.distance_to(Vector3(oe[0], oe[1], oe[2])) < 0.05:
					for candidate: Variant in successors.get(str(int(other.index)), []):
						if not bool(by_index.get(int(candidate), {}).get("alternate", false)):
							next = int(candidate)
							break
				if next != 0:
					ai_loop_repaired.append({"dead_end": last, "same_end_as": int(other.index), "continue": next})
					break
		else:
			for candidate: Variant in next_list:
				if not bool(by_index.get(int(candidate), {}).get("alternate", false)):
					next = int(candidate)
					break
			if next == 0:
				next = int(next_list[0])
		if next == 0 or not by_index.has(next):
			return {"ok": false, "error": "Sackgasse nach Abschnitt %d" % last}
		if next == start:
			return {"ok": true, "loop": loop}
		if loop.has(next):
			return {"ok": false, "error": "Schleife ohne Rueckkehr zum Start"}
		loop.append(next)
	return {"ok": false, "error": "zu lang"}


const FOYER_SCENE: String = "res://gameplay/world_foyer.tscn"


# Race started from a foyer gate: it counts as soon as everyone is home; the
# result menu leads back into the foyer in front of this track's gate.
func _after_tick(delta: float) -> void:
	_battle_league_tick(delta)
	_unstick_opponents(delta)
	# A bonus game ends through its result / award menu, not by driving back.
	if is_bonus() or not bool(_race_config.get("foyer", false)) or _handed_off or not _everyone_home():
		return
	# Adventure race from a foyer gate: a win counts for the progress
	# (FUN_00411b10, only place 1; track 5 = boss).
	if not _adventure_recorded:
		_adventure_recorded = true
		var progress = preload("res://progression/game_progress.gd").new()
		progress.load_file()
		var open_before: bool = progress.track_unlocked(_world_number(), 5)
		progress.record_race(_world_number(), track_number, place_of(0))
		_judge_opponents(progress)
		_world_completed = not open_before and progress.track_unlocked(_world_number(), 5)
		progress.save()


# Before the result (0x40E9C0): the boss has the last word, a won track 1..4 is
# celebrated on the podium (script MARS/PODIUM.TXT) with whoever came 2nd and
# 3rd. Beating the last boss (CARCRAZE/END MOVIE.TXT) ends the story.
func _win_film() -> bool:
	if not bool(_race_config.get("foyer", false)) or is_bonus():
		return false
	if track_number == 5:
		var film: String = WorldFilms.find(world_id, "boss_win" if place_of(0) == 1 else "boss_lose")
		if film != "":
			_play_over_race(WorldFilms.FOLDERS[world_id], film)
		return film != ""
	var order: Array[int] = standings()
	if not players[order[0]].human or order.size() < 3:
		return false
	var cast := {}
	for place: int in [1, 2]:
		var player: Dictionary = players[order[place]]
		cast[["2nd_place", "3rd_place"][place - 1]] = {"player": order[place], "look": "PLAYER" if player.human else str(_rival(player.vehicle).look)}
	_play_over_race("MARS", "PODIUM.TXT", cast, order[0])
	return true


# Beating the Xalax boss (Car Craze = world 4, track 5, place 1), 0x4117A0.
func is_ending() -> bool:
	return bool(_race_config.get("foyer", false)) and _world_number() == 4 and track_number == 5 and place_of(0) == 1


# After the end film the race runs once more under the credits (0x40E830).
# [A] a key ends them (not in the original); a race shorter than the credits
# starts over (there the computer drives the cars on).
var credits: Control = null
var _credits_seen: bool = false


func _show_result() -> void:
	if not is_ending() or _credits_seen or replay.length() <= 0.0:
		super._show_result()
		return
	_credits_seen = true
	credits = preload("res://ui/credits_roll.gd").new()
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	layer.add_child(credits)
	_start_replay()


func _replay_ended() -> bool:
	if credits == null:
		return true
	replay.start()
	return false


func _replay_shown(delta: float) -> void:
	super._replay_shown(delta)
	if credits != null:
		credits.roll(delta)


func _tick_replay(delta: float) -> void:
	super._tick_replay(delta)
	if credits != null and credits.done:
		_stop_replay()
	if credits != null and replay.time < 0.0:
		credits.get_parent().queue_free()
		credits = null


# Rebuild assist, NOT original: an opponent that makes no progress along its
# line for STUCK_SECONDS while racing is put back on the line UNSTICK_AHEAD
# units further on (like the human reset key, which uses the nearest point).
const STUCK_SECONDS: float = 3.0
const UNSTICK_AHEAD: float = 12.0
var unstick_count: int = 0
var _stuck: Dictionary = {}


func _line_changed(index: int) -> void:
	_stuck.erase(index)


func _unstick_opponents(delta: float) -> void:
	if route == null or is_bonus():
		return
	for player: Dictionary in players:
		if player.human or player.finished or player.race.snapshot().phase != "racing":
			continue
		var line = player.ai.track # its own line, maybe the pit lane
		var pos: Vector3 = player.vehicle.global_position
		# Progress = nearest line index; bouncing in place (e.g. below a jump
		# ramp the car is too slow for) does not count as moving on.
		var at: int = line.nearest_index(pos, int(_stuck.get(player.index, {}).get("best", -1)))
		var entry: Dictionary = _stuck.get(player.index, {"best": at, "for": 0.0})
		var gained: int = posmod(at - int(entry.best), line.centerline.size())
		if gained > 0 and gained < line.centerline.size() / 2:
			entry = {"best": at, "for": 0.0}
		else:
			entry["for"] = float(entry["for"]) + delta
		if float(entry["for"]) >= STUCK_SECONDS:
			var ahead: int = _drivable_index(line.index_ahead(int(entry.best), UNSTICK_AHEAD), pos.y, line)
			var tangent := Vector3(line.tangents[ahead].x, 0.0, line.tangents[ahead].z)
			if tangent.length() > 0.001:
				var target: Vector3 = line.centerline[ahead] + Vector3.UP * 1.0
				# The jump must not hide a gate from the tracker: it would wait for
				# that gate forever. Feed the skipped stretch of the line as motion.
				var i: int = int(entry.best)
				while i != ahead:
					var n: int = (i + 1) % line.centerline.size()
					_observe_motion(player.index, line.centerline[i], line.centerline[n])
					i = n
				player.vehicle.reset_motion(target, Basis.looking_at(tangent.normalized(), Vector3.UP).get_euler().y)
				player.last_position = target
				unstick_count += 1
				entry = {"best": ahead, "for": 0.0}
			else:
				entry["for"] = 0.0
		_stuck[player.index] = entry


# First line point from `from` on where a car put down would stay: a flat
# stretch (|tangent.y| < 0.3) no more than 8 units above the stuck car, so a car
# stuck at a loop (Car Craze T1) lands behind it.
func _drivable_index(from: int, height: float, line = route) -> int:
	var i: int = from
	for _step: int in range(line.centerline.size() / 2):
		if absf(line.tangents[i].y) < 0.3 and line.centerline[i].y <= height + 8.0:
			return i
		i = (i + 1) % line.centerline.size()
	return from


func _start_explore() -> void:
	_handed_off = true
	ready_for_race = false
	get_tree().root.set_meta(RACE_CONFIG_META, explore_config(player_count, world_id))
	if change_scenes:
		LoadingScreen.change(get_tree(), WORLD_SCENE)


# Films between a finished race or bonus game and the foyer.
func films_after() -> Array:
	if is_bonus():
		return super.films_after()
	if players.is_empty() or not players[0].finished:
		return []
	if track_number == 5 and not _film_shown:
		return ["boss_win" if place_of(0) == 1 else "boss_lose"]
	return ["world_completed"] if _world_completed else []


func back_to_foyer() -> Dictionary:
	_handed_off = true
	get_tree().root.set_meta(RACE_CONFIG_META, {"world": world_id, "humans": player_count, "ai": 0,
		"return_track": -1 if is_bonus() or is_explore() else track_number, "place": best_human_place()})
	ready_for_race = false
	if change_scenes:
		WorldFilms.play(get_tree(), world_id, films_after(), FOYER_SCENE)
	return {"ok": true, "error": ""}


func return_to_main_menu() -> Dictionary:
	if bool(_race_config.get("foyer", false)):
		if not (_adventure_recorded and is_ending()):
			return back_to_foyer()
		_handed_off = true # the story is told: main menu
		return _to_main_menu() if change_scenes else {"ok": true, "error": ""}
	return super.return_to_main_menu()


func _create_tracker():
	var tracker = WorldTracker.new()
	var configured: Dictionary = tracker.configure(group, race_laps, race_countdown_seconds)
	if not configured.get("valid", false):
		push_warning("Tracker: %s" % str(configured.get("error", "")))
		return null
	return tracker


# Prebuilt cars of this world (cars-v1) for the humans; an own car from the car
# builder and the opponents take the inherited path.
func _add_vehicle_visual(vehicle: Node3D, color: Color) -> void:
	if not _rival(vehicle).is_empty():
		super._add_vehicle_visual(vehicle, color)
		return
	if _world_number() == 3 and preload("res://ui/key_codes.gd").on(9):
		var hover: Node3D = OriginalCar.build_named("HOVER1")
		if hover != null:
			hover.position = Vector3(0, -DriveProfile.RIDE_HEIGHT, 0)
			vehicle.add_child(hover)
			original_cars += 1
			PlayerFigure.seat_driver(vehicle, "CASSIOPEIA")
			return
	if str(vehicle.name).begins_with("PlayerVehicle"):
		var chosen: Dictionary = preload("res://progression/custom_cars.gd").new().selected_car(int(str(vehicle.name).trim_prefix("PlayerVehicle")))
		if not chosen.is_empty():
			super._add_vehicle_visual(vehicle, color)
			return
	if _world_cars.is_empty():
		_world_cars = OriginalCar.every_car().filter(func(c): return str(c.world) == str(world_info.cars) and c.bricks.size() > 1)
	var car: Node3D = null
	if not _world_cars.is_empty():
		car = OriginalCar.build_named(_world_cars[original_cars % _world_cars.size()].name)
	if car == null:
		super._add_vehicle_visual(vehicle, color)
		return
	car.position = Vector3(0, -DriveProfile.RIDE_HEIGHT, 0)
	vehicle.add_child(car)
	original_cars += 1


func _world_number() -> int:
	return maxi(0, WORLD_IDS.find(world_id))


var _adventure_recorded: bool = false
var _world_completed: bool = false # this win opened the boss gate


func restart_race() -> Dictionary:
	_adventure_recorded = false
	_stuck.clear()
	return super.restart_race()
