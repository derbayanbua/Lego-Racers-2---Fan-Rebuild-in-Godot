# Splitscreen race on an ORIGINAL Sandy Island track (Tracks 1-4).
#
# Original, source-backed parts:
#  - terrain heights and collision for the whole island
#    (sandy-island-terrain-v1; bit-identical to the Track 2 region on overlap);
#  - the checkpoint graph "CP Supervisor Track N" and the reconstructed source
#    crossing / progress / lap logic, one instance per driver; all 44 gates of
#    the four tracks are verified to sit on this terrain;
#  - the eight start poses "Track N Pos 1..8" and their facing: the bundle's
#    forward vector (matrix column 2) points along the original AI driving
#    direction at 31/32 start places, so cars face down the track;
#  - the opponents' racing line: the original "AI Supervisor Track N" sections
#    in their decoded main-lap order;
#  - which challenge races which track: Workman 1, Postman 2, Fireman 3,
#    Policeman 4 (REA, own notes);
#  - the source gravity component.
#
# Rebuild decisions, explicitly NOT original:
#  - lap count: the original reads it from session +0x14, filled from a
#    runtime table that is empty in the binary, and SANDY.WRL holds no
#    "Race Manager" record either;
#  - countdown length, vehicle handling and visuals;
#  - how the opponent driver steers along the original line.
extends "res://gameplay/splitscreen_race.gd"

const ModelMaterial = preload("res://shared/model_material.gd")

const SourceRegion = preload("res://worlds/sandy_source_region.gd")
const Catalog = preload("res://worlds/sandy_checkpoint_catalog.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
const SourceGravity = preload("res://worlds/sandy_world_gravity.gd")
const OriginalTracker = preload("res://gameplay/race/original_race_tracker.gd")
const TerrainMaterial = preload("res://worlds/island_terrain_material.gd")
const WorldObjects = preload("res://worlds/island_world_objects.gd")
const OriginalCar = preload("res://worlds/original_car_model.gd")
const LH = preload("res://shared/lh_to_godot.gd")

const SUPPORTED_TRACKS: Array[int] = [1, 2, 3, 4]
const GRID_SLOTS: int = 8
const DEFAULT_LAPS: int = 3
const Rivals = preload("res://gameplay/rivals.gd")
const PlayerFigure = preload("res://shared/player_figure.gd")
var _texts = null # original names of the opponents
const CHALLENGERS: Dictionary = {
	1: "Bauarbeiter", 2: "Postbote", 3: "Feuerwehrmann", 4: "Polizist",
}

var track_number: int = 2
var group: Dictionary = {}
var start_poses: Array[Transform3D] = []
var source_gravity: float = 0.0
var source_gravity_ok: bool = false
var region
var terrain_bounds: AABB
var terrain_textured: bool = false
var scenery_placed: int = 0
var original_cars: int = 0
var ai_line: Dictionary = {}

# Adventure hand-off: set when the hub starts this race as a challenge.
const HUB_SCENE: String = "res://ui/sandy_adventure_hub.tscn"
const RESULT_META: StringName = &"lr2_adventure_result"
const Adventure = preload("res://progression/sandy_adventure.gd")
var challenge_index: int = -1
var _challenge_recorded: bool = false
var _challenge_place: int = 99
var _recorded: Dictionary = {} # what the island made of the result
var _handed_off: bool = false


func _init() -> void:
	min_humans = 1
	max_grid = GRID_SLOTS
	camera_far = 2500.0
	race_laps = DEFAULT_LAPS


func _track_label() -> String:
	return "Sandy Island - Track %d (%s)" % [track_number, CHALLENGERS.get(track_number, "?")]


func _smoke_flag() -> String:
	# Started from the original menu by the exported menu-flow smoke.
	if OS.get_cmdline_user_args().has("--menu-flow-smoke"):
		return "--menu-flow-smoke"
	return "--verify-original-race"


func _in_adventure() -> bool:
	return _is_adventure()


func _explorable_after() -> bool:
	return _is_adventure() and _world_number() != 0


func _autopilot():
	var ai = super._autopilot()
	if ai != null:
		ai.use_source_rules(_world_number())
		ai.set_character(1, float(ai.SOURCE_G[ai.world_number]))
	return ai


func _replay_shown(delta: float) -> void:
	_spin_wheels(delta)
	_show_bricks(replay.time > 0.1) # whole again at the start


# Exported-build smoke test for the original race. The export excludes
# assets/imported_private/**, so passing here proves the build found the
# original data through LEGO_RACERS2_WORLD_CACHE outside the .pck.
func _run_export_smoke(track_report: Dictionary) -> void:
	for _i: int in range(1800):
		await get_tree().physics_frame
		if players[0].race.snapshot().phase == "racing":
			break
	for _i: int in range(120):
		await get_tree().physics_frame
	var grounded: int = 0
	for player: Dictionary in players:
		if player.vehicle.grounded():
			grounded += 1
	var details: Dictionary = {
		"track": int(track_report.get("track", 0)),
		"gates": int(track_report.get("gates", 0)),
		"start_slots": int(track_report.get("start_slots", 0)),
		"route_points": int(track_report.get("route_points", 0)),
		"terrain_vertices": int(track_report.get("terrain_vertices", 0)),
		"terrain_textured": bool(track_report.get("terrain_textured", false)),
		"scenery_placed": int(track_report.get("scenery_placed", 0)),
		"original_cars": original_cars,
		"via_menu": OS.get_cmdline_user_args().has("--menu-flow-smoke"),
		"players": players.size(),
		"vehicles_on_track": grounded,
		"world_cache": OS.get_environment("LEGO_RACERS2_WORLD_CACHE"),
	}
	var ok: bool = details.gates > 0 and details.start_slots == GRID_SLOTS and details.route_points > 0 \
		and details.terrain_vertices > 0 and details.terrain_textured and details.scenery_placed > 0 and original_cars == players.size() and grounded == players.size()
	var marker: String = ("EXPORTED_ORIGINAL_RACE_OK " if ok else "EXPORTED_ORIGINAL_RACE_FAIL ") + JSON.stringify(details)
	print(marker)
	var file := FileAccess.open("exported-original-race-smoke.txt", FileAccess.WRITE)
	if file != null:
		file.store_string(marker + "\n")
		file.close()
	get_tree().quit(0 if ok else 1)


func _build_track() -> Dictionary:
	track_number = int(_race_config.get("track", 2))
	challenge_index = int(_race_config.get("challenge", -1))
	if not SUPPORTED_TRACKS.has(track_number):
		return {"ok": false, "error": "Track %d gibt es auf Sandy Island nicht." % track_number}
	region = SourceRegion.new()
	region.name = "SandyIslandTerrain"
	preload("res://ui/loading_screen.gd").tick()
	add_child(region)
	var terrain: Dictionary = region.load_region(SourceRegion.ISLAND_BASE)
	if not terrain.get("ok", false):
		return {"ok": false, "error": "Inselgelaende nicht ladbar: %s" % str(terrain.get("error", ""))}
	terrain_bounds = terrain.bounds
	preload("res://ui/loading_screen.gd").tick()
	terrain_textured = _apply_terrain_material()
	preload("res://ui/loading_screen.gd").tick()
	explore_layers = _layer_filter("sandy")
	WorldObjects.layer_filter = explore_layers
	var scenery: Dictionary = WorldObjects.build(region)
	scenery_placed = int(scenery.get("placed", 0))
	if not scenery.get("ok", false):
		push_warning("Originalobjekte: %s" % str(scenery.get("error", "")))
	var supervisor: String = "CP Supervisor Track %d" % track_number
	var catalog: Dictionary = Catalog.load_catalog()
	if not catalog.get("ok", false):
		return {"ok": false, "error": "Checkpointkatalog: %s" % str(catalog.get("error", ""))}
	for candidate: Dictionary in catalog.catalog.groups:
		if candidate.supervisor_name == supervisor:
			group = candidate
	if group.is_empty():
		return {"ok": false, "error": "%s fehlt im Katalog" % supervisor}
	var objects: Dictionary = _load_world_objects()
	if not objects.get("ok", false):
		return objects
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
	_build_mobiles(objects.data, read_records(str(WorldCache._resolve_bundle("world-objects-v1/sandy").get("root", ""))))
	# Gates are drawn from the source polygons; crossings come from the source
	# kernel in _observe_motion(, so no trigger areas are needed.
	course_definition = {"ok": true, "checkpoints": [], "original": true}
	return {"ok": true, "error": "", "track": track_number, "gates": group.nodes.size(),
		"start_slots": start_poses.size(), "route_length": route.length,
		"route_points": route.segments, "source_gravity": source_gravity_ok,
		"terrain_vertices": int(terrain.get("vertices", 0)), "terrain_textured": terrain_textured, "scenery_placed": scenery_placed,
		"original": true}


# Original terrain textures (sandy-island-materials-v1). Without that bundle
# the terrain keeps its plain material; the race itself does not depend on it.
func _apply_terrain_material() -> bool:
	var built: Dictionary = TerrainMaterial.build()
	if not built.get("ok", false):
		push_warning("Gelaendetexturen: %s" % str(built.get("error", "")))
		return false
	var applied: bool = false
	for node: Node in region.find_children("*", "MeshInstance3D", true, false):
		(node as MeshInstance3D).material_override = built.material
		applied = true
	preload("res://worlds/ground_cover.gd").add(region, built.material, region.holes)
	return applied


func _load_world_objects() -> Dictionary:
	var resolved: Dictionary = WorldCache.resolve_world_objects_bundle()
	if not resolved.get("ok", false):
		return {"ok": false, "error": "Weltobjekte: %s" % str(resolved.get("error", ""))}
	# Raw left-handed data, converted once to Godot axes (shared/lh_to_godot.gd).
	var data: Variant = LH.load_objects(resolved.root + "objects.json")
	if typeof(data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "Weltobjekte nicht lesbar"}
	return {"ok": true, "error": "", "data": data}


# Eight start poses for this track, ordered by slot. Facing comes from the
# bundle's forward/up vectors (already in Godot axes: forward = S * raw matrix
# column 2), NOT from Basis(quaternion): the quaternion's Z column IS the
# forward direction, and a Godot body drives along -Z, so using the quaternion
# directly would start every car facing backwards.
static func _slot_of(entry: Dictionary) -> int:
	var s: Variant = entry.get("slot")
	if typeof(s) == TYPE_INT or typeof(s) == TYPE_FLOAT:
		return int(s)
	return str(entry.get("name", "")).to_int()


func _read_start_poses(data: Dictionary) -> Dictionary:
	start_poses.clear()
	if is_explore():
		return _read_explore_start(data)
	race_countdown_seconds = BattleManager.GRID_SECONDS if is_battle() else 0.0 if is_bonus() else StartSignal.GRID_SECONDS + StartSignal.LIGHTS_SECONDS
	signal_step = 0.0 if is_battle() else StartSignal.STEP
	if is_bonus():
		for entry: Dictionary in data.get("start_positions", []):
			if str(entry.name) == "Bonus Start":
				return _start_beside(entry)
		return {"ok": false, "error": "Bonus Start fehlt"}
	var entries: Array = []
	for entry: Dictionary in data.get("start_positions", []):
		# The bundle also holds 16 "Battle Pos N" places with no track number
		# (track = null); they belong to the battle arena, not to a race.
		var owner: Variant = entry.get("track")
		if is_battle():
			# Battle arena: the "Battle Pos 1..8" places (own notes §3.1);
			# the bundle holds them twice, the first eight are taken.
			if str(entry.get("name", "")).begins_with("Battle Pos") and entries.size() < GRID_SLOTS:
				entries.append(entry)
		elif (typeof(owner) == TYPE_INT or typeof(owner) == TYPE_FLOAT) and int(owner) == track_number:
			entries.append(entry)
	entries.sort_custom(func(a, b): return _slot_of(a) < _slot_of(b))
	if entries.size() != GRID_SLOTS:
		return {"ok": false, "error": "Track %d hat %d statt 8 Startplaetze" % [track_number, entries.size()]}
	for entry: Dictionary in entries:
		var p: Array = entry.position
		var f: Array = entry.forward
		var u: Array = entry.up
		var forward := Vector3(float(f[0]), float(f[1]), float(f[2]))
		var up := Vector3(float(u[0]), float(u[1]), float(u[2]))
		if forward.length() < 0.5 or up.length() < 0.5:
			return {"ok": false, "error": "Startplatz %s ohne gueltige Ausrichtung" % str(entry.get("name", ""))}
		var basis := Basis.looking_at(forward.normalized(), up.normalized())
		start_poses.append(Transform3D(basis, Vector3(float(p[0]), float(p[1]), float(p[2]))))
	return {"ok": true, "error": ""}


# Original opponent line: the AI supervisor's sections in decoded main-lap
# order, eight support points each, start to end in driving direction.
func _read_ai_line(data: Dictionary) -> Dictionary:
	var name: String = "AI Supervisor Track %d" % track_number
	for candidate: Dictionary in data.get("ai_lines", []):
		if str(candidate.get("supervisor", "")) == name:
			ai_line = candidate
	if ai_line.is_empty() or not ai_line.get("main_loop_closed", false):
		return {"ok": false, "error": "%s fehlt oder schliesst sich nicht" % name}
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
	return {"ok": true, "error": ""}


# The original gate polygons, drawn as translucent panels with an outline so
# children can see where to drive. Visual only.
const SHOW_GATE_PANELS: bool = false


# The original gates are visible models (own notes checkpoints darstellung):
# every cCheckPoint of this track's supervisor carries its model
# (START_LIGHTS at the start/finish, CP_SMALL / CP_MEDIUM / CP_LARGE). Placed
# like the scenery: converted position and quaternion from objects.json.
func _place_gate_models() -> int:
	var objects: Dictionary = _load_world_objects()
	var models: Dictionary = preload("res://assets/world_cache_root.gd")._resolve_bundle("source-models-gltf-v1")
	if not objects.get("ok", false) or not models.get("ok", false):
		return 0
	var supervisor: String = "CP Supervisor Track %d" % track_number
	var cache: Dictionary = {}
	var placed: int = 0
	for p: Dictionary in objects.data.get("placements", []):
		if str(p.get("class", "")) != "cCheckPoint" or str(p.get("parent", "")) != supervisor or not p.get("model_gltf_exists", false):
			continue
		var path: String = str(models.root) + str(p.model_gltf)
		if not cache.has(path):
			cache[path] = preload("res://shared/lh_to_godot.gd").load_gltf(path)
		if cache[path] == null:
			continue
		var node: Node3D = cache[path].duplicate()
		node.name = "Gate_%s" % str(p.name).validate_node_name()
		var q: Array = p.quaternion
		var pos: Array = p.position
		node.transform = Transform3D(Basis(Quaternion(float(q[0]), float(q[1]), float(q[2]), float(q[3]))), Vector3(float(pos[0]), float(pos[1]), float(pos[2])))
		add_child(node)
		if path.to_upper().contains("START_LIGHTS") and not is_battle() and not is_bonus():
			start_signal.add_gate(node)
		placed += 1
	for model: Variant in cache.values():
		if model != null:
			(model as Node).free()
	return placed


var gate_models_placed: int = 0


func _draw_gates() -> void:
	if is_explore():
		return
	gate_models_placed = _place_gate_models()
	var fill := StandardMaterial3D.new()
	fill.albedo_color = Color(1.0, 0.55, 0.10, 0.28)
	fill.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fill.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fill.cull_mode = BaseMaterial3D.CULL_DISABLED
	var edge := StandardMaterial3D.new()
	edge.albedo_color = Color(1.0, 0.85, 0.15)
	edge.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var outline := ImmediateMesh.new()
	outline.surface_begin(Mesh.PRIMITIVE_LINES, edge)
	var panels := ImmediateMesh.new()
	panels.surface_begin(Mesh.PRIMITIVE_TRIANGLES, fill)
	for node: Dictionary in group.nodes:
		var vertices: Array = node.get("preview_vertices", [])
		if vertices.size() < 3:
			continue
		var corners: Array[Vector3] = []
		for v: Array in vertices:
			corners.append(Vector3(float(v[0]), float(v[1]), float(v[2])))
		for index: int in range(corners.size()):
			outline.surface_add_vertex(corners[index])
			outline.surface_add_vertex(corners[(index + 1) % corners.size()])
		for index: int in range(1, corners.size() - 1):
			panels.surface_add_vertex(corners[0])
			panels.surface_add_vertex(corners[index])
			panels.surface_add_vertex(corners[index + 1])
	outline.surface_end()
	panels.surface_end()
	for mesh: ImmediateMesh in [panels, outline]:
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.name = "OriginalGates"
		# the original does not show orange panels. The
		# gate geometry stays (crossings, tests) but is hidden until the
		# original gate look is decoded.
		instance.visible = SHOW_GATE_PANELS
		add_child(instance)


func _build_environment() -> void:
	super()
	var colours: Dictionary = _sky_colors()
	preload("res://shared/world_look.gd").dress(get_node("Surroundings").environment, get_node("IslandSun"), colours.top, colours.horizon, _view_count(), _world_number())


func _add_sun() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "IslandSun"
	sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	sun.light_energy = 1.1
	add_child(sun)


func _spawn_transform(slot: int, _total: int) -> Transform3D:
	return start_poses[clampi(slot, 0, start_poses.size() - 1)]


func _create_tracker():
	var tracker = OriginalTracker.new()
	var configured: Dictionary = tracker.configure(group, race_laps, race_countdown_seconds)
	if not configured.get("valid", false):
		return null
	return tracker


func _prepare_vehicle(vehicle) -> void:
	if source_gravity_ok:
		vehicle.configure_source_gravity(source_gravity)
	vehicle.register_hits = _menu_mode() in ["race", "league", "battle"] and not bool(_race_config.get("time_attack", false))


# Original prebuilt Sandy car per vehicle (sandy-cars-v1); without the bundle
# the plain rebuild visual stays. Decorative only, the collider is unchanged.
# [assumption] the chassis bottom sits at the rebuild box bottom (y -0.3).
# A car built in the car builder (ui/car_builder.gd) and picked for player
# 1/2 replaces that human's prebuilt car; opponents keep the prebuilt ones.
# Own values of a car (0x428650, participant +0x338 / +0x33C / +0x340): grip,
# shield, engine. Everybody else has none.
const RIVAL_VALUES := {"SAM SANISTER": [1.0, 0.0, 0.1], "ROCKET RACER": [1.0, 0.5, 0.6]}
const TIME_ATTACK_VALUES := [0.4, 0.0, 0.4]


func _set_own_values(vehicle: Node3D) -> void:
	var values: Array = [0.0, 0.0, 0.0]
	if str(vehicle.name).begins_with("OpponentVehicle"):
		if _is_adventure() and track_number == 5 and not is_bonus():
			values = RIVAL_VALUES.get(_rival(vehicle).look, values)
	elif bool(_race_config.get("time_attack", false)) or is_demo():
		values = TIME_ATTACK_VALUES
	elif _is_adventure() and int(_race_config.get("humans", 1)) == 1:
		var progress = preload("res://progression/game_progress.gd").new()
		progress.load_file()
		values = ["grip", "shield", "power"].map(progress.award_value)
	if str(vehicle.name).begins_with("PlayerVehicle") and preload("res://ui/key_codes.gd").on(13):
		values = [1.0, values[1], 1.0]
	if values.max() <= 0.0:
		return
	vehicle.grip_bonus = values[0]
	vehicle.source_parameters.car_scalar_218 = 2.0 * float(values[2]) # drive x (1 + 2 x value), 0x442B79
	var damage: float = preload("res://progression/upgrade_effects.gd").award_damage_factor(values[1])
	vehicle.set_meta(&"lr2_damage_factor", damage)
	if _is_adventure(): # only there the shield softens hits (modes 6 and 7)
		vehicle.impact_factor = damage


func _add_vehicle_visual(vehicle: Node3D, color: Color) -> void:
	if "grip_bonus" in vehicle:
		_set_own_values(vehicle)
	var car: Node3D = null
	if str(vehicle.name).begins_with("PlayerVehicle"):
		var chosen: Dictionary = _race_config.test_car.car if _race_config.has("test_car") else \
				preload("res://progression/custom_cars.gd").new().selected_car(int(str(vehicle.name).trim_prefix("PlayerVehicle")))
		if not chosen.is_empty():
			car = preload("res://worlds/custom_car_model.gd").build(chosen)
			# Weight of an own car acts in every race mode (rebuild extension).
			var W = preload("res://progression/car_weight.gd")
			if GraphicsSettings.improved():
				if "rebuild_tuning" in vehicle:
					vehicle.rebuild_tuning = W.apply(vehicle.rebuild_tuning, chosen)
				vehicle.set_meta(&"lr2_weight_damage_factor", float(W.factors(chosen).damage))
			# Mandatory upgrades act in multiplayer only (rebuild deviation).
			if int(_race_config.get("humans", 1)) >= 2:
				_apply_upgrades(vehicle, chosen)
	var rival: Dictionary = _rival(vehicle)
	if not rival.is_empty() and BOSS_WALKS.has(rival.look):
		_add_figure(vehicle, "Boss", rival.look)
		vehicle.become_runner(rival.look)
		original_cars += 1
		return
	if not rival.is_empty():
		car = OriginalCar.build_named(rival.car)
	var stock_name: String = str(rival.get("car", ""))
	if car == null and not OriginalCar.car_names().is_empty():
		car = OriginalCar.build(original_cars)
		stock_name = str(OriginalCar.car_names()[posmod(original_cars, OriginalCar.car_names().size())])
	# Stock cars get fitting upgrade profiles in multiplayer (rebuild design).
	if not stock_name.is_empty() and _world_number() == 0 and int(_race_config.get("humans", 1)) >= 2:
		_apply_upgrades(vehicle, {"upgrades": preload("res://progression/stock_upgrades.gd").for_car(stock_name)})
	if car == null:
		super._add_vehicle_visual(vehicle, color)
		return
	# Optional realistic drivetrain of the chassis (progression/drivetrain.gd).
	var Drive = preload("res://progression/drivetrain.gd")
	if Drive.active() and "rebuild_tuning" in vehicle:
		var chassis: int = int(car.get_meta(&"lr2_chassis_id", -1))
		vehicle.rebuild_tuning = Drive.apply(vehicle.rebuild_tuning, chassis)
		vehicle.set_meta(&"lr2_drivetrain", Drive.of_chassis(chassis))
	_set_car(vehicle, car)
	original_cars += 1
	_seat_rival(vehicle, rival)


# The chassis sits at the car's origin (0x44BE40 moves only the wheels).
func _set_car(vehicle: Node3D, car: Node3D) -> void:
	car.position.y = -car.get_child(0).position.y
	vehicle.add_child(car)
	_fit_box(vehicle, car.get_child(0))
	if "model_radius" in vehicle and vehicle.runner.is_empty():
		var parts: Array = car.get_child(0).get_children().filter(func(n): return n is Node3D and not str(n.name).begins_with("Wheel"))
		# The chassis is the first part of an own car and the last of a prebuilt one.
		vehicle.model_radius = preload("res://gameplay/wheel_effects.gd").reach(parts[0 if str(car.name).begins_with("CustomCar_") else -1])


func _fit_box(vehicle: Node3D, body: Node) -> void:
	if not vehicle.has_method(&"fit_box"):
		return
	var boxes: Array[AABB] = []
	for brick: Node in body.get_children():
		if not brick is Node3D or str(brick.name).begins_with("Wheel") or not brick.visible:
			continue
		if not brick.has_meta(&"lr2_box"): # kept: a returning brick is still on its way
			brick.set_meta(&"lr2_box", brick.transform * preload("res://gameplay/wheel_effects.gd").extent(brick))
		boxes.append(brick.get_meta(&"lr2_box"))
	vehicle.fit_box(boxes)


# Character of an opponent (gameplay/rivals.gd), empty for a human's car.
func _rival(vehicle: Node) -> Dictionary:
	if not str(vehicle.name).begins_with("OpponentVehicle"):
		return {}
	return Rivals.of(_world_number(), track_number, player_count - 1 + int(str(vehicle.name).trim_prefix("OpponentVehicle")), _is_adventure())


func _is_adventure() -> bool:
	return bool(_race_config.get("adventure", false)) or bool(_race_config.get("foyer", false)) or _race_config.has("challenge")


func _opponent_name(vehicle: Node, number: int) -> String:
	if _texts == null:
		_texts = preload("res://ui/original_menu_assets.gd").new()
		_texts.load_strings()
	var rival: Dictionary = _rival(vehicle)
	var found: String = _texts.text(rival.text) if not str(rival.text).is_empty() else ""
	return found if not found.is_empty() else {"SPARKY": "Sparky", "bluemech": "Mech"}.get(rival.look, super._opponent_name(vehicle, number))


func _seat_rival(vehicle: Node3D, rival: Dictionary) -> void:
	if not rival.is_empty():
		PlayerFigure.seat_driver(vehicle, rival.look)


# The bosses of Arctic and Mars run instead of driving (roles 4 and 2).
const BOSS_WALKS := ["theberg", "bluemech"]


func _add_figure(vehicle: Node3D, node_name: String, look: String, worn: Array = []) -> void:
	var figure = PlayerFigure.FilmActor.new()
	figure.name = node_name
	vehicle.add_child(figure)
	if figure.build(node_name.to_upper(), look, "idle_loop", worn): # its origin is in the middle of the body
		var mesh: MeshInstance3D = figure.find_children("*", "MeshInstance3D", true, false)[0]
		figure.position.y = -DriveProfile.RIDE_HEIGHT - mesh.mesh.get_aabb().position.y
	if not vehicle.tree_exiting.is_connected(PlayerFigure.FilmActor.release):
		vehicle.tree_exiting.connect(PlayerFigure.FilmActor.release)


const WorldLife = preload("res://worlds/world_life.gd")
const BERG_STEPS := [[0, 1, "FOOTSTEP/GRASS07"], [15, 1, "FOOTSTEP/GRASS07"]] # as world_life.gd MARKS


# Drivers lean into the bend, running bosses and drivers without a car run.
# Display only.
func _tick_figures(vehicle: Node3D, delta: float) -> void:
	var driver = vehicle.get_node_or_null("Driver")
	if driver != null and not vehicle.on_foot:
		# [A] the side of the impact: the original reads a vector it never sets (0x447735).
		var impact: float = signf(vehicle.shake_normal.dot(vehicle.global_basis.z)) if vehicle.shake_left > 0.0 else 0.0
		PlayerFigure.lean(driver, float(vehicle.wheel_angle), delta, impact)
	var boss = vehicle.get_node_or_null("Boss")
	if boss != null:
		var run: String = "superrun_loop" if boss.player.has_animation("superrun_loop") else "run_loop" # 0x446069, 0x43E239
		var before: float = boss.player.current_animation_position if boss.idle == run else 1.0e6
		_play_figure(boss, run if vehicle.run_blend > 0.3 else "idle_loop", delta * (vehicle.run_rate if vehicle.run_blend > 0.3 else 1.0))
		if sounds != null and boss.idle == run: # 0x446790, 0x43E770; no quake, the original drops their strengths (0x4532B4)
			var now: float = boss.player.current_animation_position
			for mark: Array in WorldLife.MARKS.BLUE if run == "superrun_loop" else BERG_STEPS:
				var at: float = mark[0] / 30.0
				if at > before and at <= now or now < before and (at > before or at <= now):
					sounds.play(mark[2], vehicle.global_position, 0.5)
	var runner = vehicle.get_node_or_null("Runner")
	if vehicle.on_foot != (runner != null):
		for part: Node in vehicle.get_children():
			if part is Node3D and not part is CollisionShape3D:
				part.visible = not vehicle.on_foot
		if runner != null:
			runner.free()
			return
		var rival: Dictionary = _rival(vehicle)
		var number: int = int(str(vehicle.name).trim_prefix("PlayerVehicle")) - 1
		_add_figure(vehicle, "Runner", str(rival.get("look", "PLAYER")), [] if not rival.is_empty() else PlayerFigure.clothes(PlayerSettings.of(number).figure))
		runner = vehicle.get_node("Runner")
	if runner != null:
		# shortcut: one animation at a time, blend them by weight if the change shows.
		var turn: String = "" if absf(vehicle.run_turn) <= 0.1 else "leftturn_" if vehicle.run_turn > 0.0 else "rightturn_"
		var running: bool = vehicle.run_blend > 0.5
		_play_figure(runner, "inair_loop" if is_inf(vehicle.landing) else "run_%sloop" % turn if running else "idle_loop", delta * (vehicle.run_rate if running else 1.0))


func _play_figure(figure, animation: String, delta: float) -> void:
	if figure.player == null:
		return
	if figure.idle != animation and figure.player.has_animation(animation):
		figure.idle = animation
		figure.player.play(animation, figure.BLEND)
	figure.advance(delta)


# Engine/tyres/shield of a custom car (progression/upgrade_effects.gd; values
# are rebuild assumptions, the original ones are not found yet).
func _apply_upgrades(vehicle: Node3D, car_data: Dictionary) -> void:
	if not GraphicsSettings.improved():
		return
	var Rules = preload("res://progression/upgrade_rules.gd")
	var Effects = preload("res://progression/upgrade_effects.gd")
	var ups: Dictionary = Rules.of(car_data)
	if "rebuild_tuning" in vehicle:
		vehicle.rebuild_tuning = Effects.apply(vehicle.rebuild_tuning, ups)
	# A car with a shield part gets the original impact shield (MSHIELD 2.5 s).
	if int(ups.get("shield", 0)) > 0:
		vehicle.set_meta(&"lr2_shield", int(ups.shield))
	vehicle.set_meta(&"lr2_upgrades", ups)
	vehicle.set_meta(&"lr2_damage_factor", Effects.damage_factor(ups))


func _build_checkpoint_markers() -> void:
	pass


# Original weapon pickups (cWeaponPickup of the running world) and power-ups; config
# "weapons": false switches them off. Missing data leaves the race unarmed.
func _build_weapons() -> void:
	if not bool(_race_config.get("weapons", true)):
		return
	var manager = preload("res://gameplay/weapons/weapon_manager.gd").new()
	add_child(manager)
	var built: Dictionary = manager.setup(self, int(_race_config.get("weapon_seed", -1)))
	if not built.get("ok", false):
		if not str(built.get("error", "")).is_empty(): # else a place without weapons
			push_warning("Waffen: %s" % str(built.error))
		manager.queue_free()
		return
	weapons = manager


func _observe_motion(index: int, previous: Vector3, current: Vector3) -> void:
	if is_explore():
		return
	if previous.distance_to(current) > 40.0:
		return # A reset teleport is not a crossing.
	players[index].race.observe_motion(previous, current)


# Best finishing place among the human players (siblings race together; the
# challenge counts as won if either of them wins it).
func best_human_place() -> int:
	var best: int = 0
	for index: int in _human_indices():
		var place: int = int(players[index].place)
		if place >= 1 and (best == 0 or place < best):
			best = place
	return best


# A challenge race counts for the progress as soon as every human is home; the
# original WIN or LOSE scene and the result menu follow, then the hub.
func _after_tick(delta: float) -> void:
	_battle_league_tick(delta)
	if challenge_index < 0 or _challenge_recorded or not _everyone_home():
		return
	_challenge_recorded = true
	_challenge_place = mini(_challenge_place, best_human_place())
	# At once, so that no way out of the result menu loses the next challenger.
	var island = Adventure.new()
	island.save_path = str(get_tree().root.get_meta(&"lr2_adventure_save_path", island.save_path))
	island.load_saved()
	var now: Dictionary = island.record_result(challenge_index, best_human_place())
	island.save()
	if _recorded.is_empty() or now.get("advanced", false):
		_recorded = now
	_recorded.won = _challenge_place == 1
	# Adventure progress (FUN_00411b10: only a win counts).
	var progress = preload("res://progression/game_progress.gd").new()
	progress.load_file()
	progress.record_race(0, track_number, best_human_place())
	_judge_opponents(progress)
	progress.save()


var win_film = null
var _film_shown: bool = false


# A film over the finished race, before its result (0x40E9C0).
func _play_over_race(folder: String, file: String, cast: Dictionary = {}, winner: int = 0) -> void:
	_film_shown = true
	win_film = load(WorldFilms.STORY_SCENE).instantiate()
	win_film.process_mode = Node.PROCESS_MODE_ALWAYS
	win_film.scripts = [file]
	win_film.folder = folder
	win_film.player_name = PlayerSettings.of(0).name
	win_film.running_world = {"id": WorldFilms.FOLDERS.keys()[_world_number()], "objects": _film_world.objects, "records": _film_world.records, "places": {},
		"player": winner, "cast": cast}
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	_show_race(false)
	get_tree().paused = true
	win_film.done.connect(_after_win_film)
	layer.add_child(win_film)


func _show_race(shown: bool) -> void:
	_view_root.visible = shown
	for player: Dictionary in players:
		player.vehicle.visible = shown


func _after_win_film() -> void:
	win_film.get_parent().queue_free()
	win_film = null
	get_tree().paused = false
	_menu_down = true # the key that ended the film
	_show_race(true)
	_show_result()


func _win_film() -> bool:
	if challenge_index < 0:
		return false
	var info: Dictionary = Adventure.CHALLENGES[challenge_index]
	_play_over_race("SANDY ISLAND", info.win if best_human_place() == 1 else info.lose)
	return true


func hand_off_result() -> Dictionary:
	if challenge_index < 0 or _handed_off:
		return {"ok": false, "error": "not a challenge race or already handed off"}
	_handed_off = true
	var place: int = _challenge_place # the best of all tries
	ready_for_race = false
	if bool(_race_config.get("driving", false)):
		_drive_on()
	else:
		get_tree().root.set_meta(RESULT_META, {"challenge": challenge_index, "place": place, "recorded": _recorded})
		LoadingScreen.change.call_deferred(get_tree(), HUB_SCENE)
	return {"ok": true, "error": "", "won": place == 1, "place": place}


# Back on the road beside the challenger, where the race began.
func _drive_on() -> void:
	get_tree().root.set_meta(RACE_CONFIG_META, Adventure.drive_config(mini(player_count, 2), Adventure.CHALLENGES[challenge_index].car))
	if change_scenes:
		LoadingScreen.change.call_deferred(get_tree(), SANDY_SCENE)


# Escape inside a challenge returns to the island, not to the main menu; so
# does Sandy Bay's bonus game of the adventure, beside its vortex.
func return_to_main_menu() -> Dictionary:
	if _world_number() == 0 and is_bonus() and bool(_race_config.get("adventure", false)):
		get_tree().paused = false
		_handed_off = true
		ready_for_race = false
		var config: Dictionary = explore_config(player_count)
		config.start_at = "Bonus %d return" % int(_race_config.get("variant", 1))
		get_tree().root.set_meta(RACE_CONFIG_META, config)
		if change_scenes:
			WorldFilms.play(get_tree(), "sandy", films_after(), SANDY_SCENE)
		return {"ok": true, "error": ""}
	if challenge_index < 0 and not is_explore():
		return super.return_to_main_menu()
	if challenge_index >= 0 and _challenge_recorded:
		return hand_off_result()
	if challenge_index >= 0 and bool(_race_config.get("driving", false)):
		_drive_on()
		return {"ok": true, "error": ""}
	var changed: int = LoadingScreen.change(get_tree(), HUB_SCENE)
	return {"ok": changed == OK, "error": "" if changed == OK else "scene change failed"}


# Original ranking key: laps started plus source in-lap progress.
func _race_progress(index: int) -> Dictionary:
	var player: Dictionary = players[index]
	var state: Dictionary = player.race.snapshot()
	if state.phase == "finished":
		return {"finished": true, "passed": 0, "remaining": 0.0, "finish_time": float(player.finish_time)}
	return {"finished": false, "passed": int(roundf(float(state.ranking_value) * 100000.0)),
		"remaining": 0.0, "finish_time": 0.0}


# After an adventure race the next opponents drive better or worse
# (FUN_0040E490): the player's mean lap against the mean of the opponents'
# fastest and slowest laps. [ANALYZED] that the compared times are laps.
func _judge_opponents(progress) -> void:
	var fast: Array = []
	var slow: Array = []
	for player: Dictionary in players:
		var laps: Array = player.race.snapshot().lap_times_seconds
		if not player.human and not laps.is_empty():
			fast.append(laps.min())
			slow.append(laps.max())
	var own: Array = players[0].race.snapshot().lap_times_seconds
	if own.is_empty() or fast.is_empty():
		return
	var mean: Callable = func(times: Array) -> float: return times.reduce(func(a, b): return a + b) / times.size()
	progress.update_difficulty(mean.call(own), mean.call(fast), mean.call(slow))


func _configure_ai(ai) -> void:
	ai.use_source_rules(_world_number())
	ai.guard = is_bonus()
	if _is_adventure():
		var progress = preload("res://progression/game_progress.gd").new()
		progress.load_file()
		ai.g_override = progress.difficulty(_world_number(), 0 if is_bonus() else track_number)
	# Boss race (track 5 outside Sandy Bay): the first opponent is the boss.
	# Boss per world: Arctic = Berg, Mars = Mech (own notes, ANALYZED
	# via model/sound paths). Dino Island (Sam Sanister) and Xalax (Rocket Racer)
	# race in cars with the normal rules (wer_ist_der_boss, VERIFIED). Bosses
	# race in the adventure only (0x4288CD).
	if _world_number() in [1, 3] and track_number == 5 and _is_adventure() and not is_bonus():
		ai.use_boss_rules("berg" if _world_number() == 1 else "mech")
	_ai_configured += 1
	if ai.has_method("set_character"):
		var g: float = ai.g_override if ai.g_override >= 0.0 else float(ai.SOURCE_G[ai.world_number])
		ai.set_character(_ai_configured, g)


# The marked branches are the pit lanes. An opponent takes them on foot or with
# less than half its character value b of bricks left (FUN_004b6450); it changes
# lines where both share a section.
func _tick_pit_lanes() -> void:
	for player: Dictionary in players:
		if player.human or not player.ai.source_rules or player.ai._point < 0 or is_bonus():
			continue
		var ai = player.ai
		var broken: bool = player.vehicle.on_foot or player.vehicle.health / player.vehicle.HEALTH_MAX < 0.5 * ai.character_b
		if broken == (ai.track != route):
			continue
		var line = _branch_route() if broken else route
		var at: int = line.same_point(ai.track.source[ai._point]) if line != null else -1
		if at < 0:
			continue
		var seen: Array = []
		for p: Dictionary in player.get("line_points", []):
			var i: int = line.same_point(p)
			if i >= 0:
				seen.append(line.source[i])
		player.line_points = seen
		ai.track = line
		ai._point = at
		ai._index = -1
		ai.safe_index = int(line.source[at].at)
		_line_changed(player.index)


func _line_changed(_index: int) -> void:
	pass


# Boss with a weapon of his own (0x428BDC): Berg's ice spikes, Sam Sanister's
# clouds. The Mech and the Rocket Racer have none.
func boss_weapon(index: int) -> String:
	if index != player_count or track_number != 5 or not _is_adventure() or is_bonus():
		return ""
	return {1: "ice", 2: "cloud"}.get(_world_number(), "")


# ---------------------------------------------------------------------- pits
# cThePits of this track: a car or a driver on foot inside the box gets its
# bricks back (0x444530). [A] the car counts with its origin; the box model
# itself stays invisible.
const PIT_CENTRE := Vector3(0.2, 1.3, -0.1)
const PIT_HALF := Vector3(8.6, 6.7, 11.3)
var pits: Array[Transform3D] = [] # world -> box


func _read_pits(objects: Dictionary) -> void:
	for p: Dictionary in objects.get("placements", []):
		if str(p.get("class", "")) != "cThePits" or explore_layers != null and not explore_layers.active(p):
			continue
		var m: Array = p.matrix
		pits.append(Transform3D(Basis(Vector3(m[0], m[3], m[6]), Vector3(m[1], m[4], m[7]), Vector3(m[2], m[5], m[8])),
			Vector3(p.position[0], p.position[1], p.position[2])).affine_inverse())


func in_pit(at: Vector3) -> bool:
	return pits.any(func(pit: Transform3D) -> bool:
		var d: Vector3 = (pit * at - PIT_CENTRE).abs()
		return d.x < PIT_HALF.x and d.y < PIT_HALF.y and d.z < PIT_HALF.z)


func _tick_pits() -> void:
	for player: Dictionary in players:
		if in_pit(player.vehicle.global_position) and player.vehicle.repair():
			sounds.hum(player.index)


# [A] An opponent that slides past a gate still scores it: the gates are also
# observed along its line, one point behind the car, so it never waits for a
# gate for the rest of the race.
func _observe_ai_lines() -> void:
	for player: Dictionary in players:
		if player.human or not player.ai.source_rules or player.ai._point < 0:
			continue
		var line = player.ai.track
		var points: Array = player.get_or_add("line_points", [])
		var now: Dictionary = line.source[player.ai._point]
		if not points.is_empty() and is_same(points[-1], now):
			continue
		if not points.is_empty() and posmod(int(now.at) - int(points[-1].at), line.segments) > 20:
			points.clear() # put back or sorted in elsewhere
		points.append(now)
		if points.size() > 2:
			_observe_motion(player.index, points[0].position, points[1].position)
			points.pop_front()


var _ai_configured: int = 0
var _alt_route = null
var _alt_route_done: bool = false


# Fork rule of FUN_004b6450 (own notes §4): at a fork take a candidate with
# the branch mark (alternate_sections) when branching is allowed, else the
# candidate whose first point direction best matches the current heading
# (score 1 - max(0, dir . heading), smallest wins). Returns null when the line
# has no marked branch or the walk does not close.
func _branch_route():
	if _alt_route_done:
		return _alt_route
	_alt_route_done = true
	var alternates: Array = ai_line.get("alternate_sections", [])
	if alternates.is_empty() or ai_line.is_empty():
		return null
	var sections: Dictionary = {}
	for s: Dictionary in ai_line.sections:
		sections[int(s.index)] = s
	var succ: Dictionary = ai_line.get("successors", {})
	var start: int = int(ai_line.main_loop[0])
	var order: Array = [start]
	var current: int = start
	var used_branch: bool = false
	for _step: int in range(400):
		var options: Array = []
		for c in succ.get(str(current), []):
			options.append(int(c))
		if options.is_empty():
			return null
		var next: int = options[0]
		if options.size() >= 2:
			var marked: Array = options.filter(func(c): return alternates.has(c) or alternates.has(float(c)))
			if not marked.is_empty():
				next = int(marked[0])
				used_branch = true
			else:
				var heading: Vector3 = _section_dir(sections.get(current, {}), true)
				var best: float = INF
				for c: int in options:
					var score: float = 1.0 - maxf(0.0, _section_dir(sections.get(c, {}), false).dot(heading))
					if score < best:
						best = score
						next = c
		if next == start:
			break
		if order.has(next):
			return null
		order.append(next)
		current = next
	if not used_branch:
		return null
	var alt = RoutePath.new()
	if not alt.build_source(sections, order, 3.0, route.road_half_width, 6.0).get("ok", false):
		return null
	_alt_route = alt
	return alt


func _section_dir(section: Dictionary, last: bool) -> Vector3:
	var pts: Array = section.get("points", [])
	if pts.is_empty():
		return Vector3.ZERO
	var d: Array = pts[pts.size() - 1 if last else 0].get("direction", [0, 0, 0])
	return Vector3(float(d[0]), 0.0, float(d[2])).normalized()
const DriveProfile = preload("res://vehicles/source_drive_profile.gd")


func _source_parameters() -> Dictionary:
	return DriveProfile.PARAMETERS.duplicate(true)


func _vehicle_tuning() -> Dictionary:
	var t: Dictionary = REBUILD_TUNING.duplicate(true)
	# Original car (own notes, vehicles/reference_vehicle_body.gd).
	t.four_wheels = true
	t.drive_to_acceleration = 1.0
	t.steer_to_yaw_rate = 1.0
	t.max_forward_speed = 60.0
	t.max_reverse_speed = 15.0
	# [assumption] chassis box as wide and long as the wheel positions.
	t.body_size = Vector3(1.6, 0.6, 3.0)
	return t


# ------------------------------------------------------------ battle / league
# Battle (mode 3, gameplay/battle_manager.gd): arena start places, no laps,
# last car driving wins; weapon hits cost bricks (own notes
# trefferhandler). League (mode 2, progression/league_state.gd): wins counted
# per race, "Next Race" while races remain.
const BattleManager = preload("res://gameplay/battle_manager.gd")
const LeagueState = preload("res://progression/league_state.gd")
const LEAGUE_META: StringName = &"lr2_league"
var battle = null
var _battle_banner: String = ""
var league = null
var _league_recorded: bool = false


func is_battle() -> bool:
	return bool(_race_config.get("battle", false))


# A restart also starts the mode anew: battle bricks, bonus pickups, best time.
func restart_race() -> Dictionary:
	battle = null
	_battle_banner = ""
	if mobiles != null:
		mobiles.reset()
	if bonus != null:
		players[0].vehicle.simulation_enabled = true # the taxi may be waiting
		players[0].vehicle.gravity_factor = 1.0
		bonus.queue_free()
		bonus = null
	_bonus_recorded = false
	_laps_recorded = 0
	if ghost != null: # [A] a new start forgets the laps before
		ghost.free()
		ghost = null
	new_record_left = 0.0
	_challenge_recorded = false
	_film_shown = false
	var started: Dictionary = super.restart_race()
	for player: Dictionary in players:
		if player.ai != null and not is_bonus():
			player.ai.track = route
	_show_bricks(false)
	return started


# 0x40E640, in races only (0x40BE14; the option counts in modes 0, 1, 2, 6, 8):
# 1.1 in the middle of the field, 0.9 a quarter lap ahead, 1.3 a quarter behind.
func _help_catch_up() -> void:
	if not _menu_mode() in ["race", "league"] or bool(_race_config.get("time_attack", false)) or not GraphicsSettings.current().catch_up:
		return
	var at: Array = players.map(func(p: Dictionary) -> float: return p.race.snapshot().ranking_value)
	var middle: float = (at.max() + at.min()) * 0.5
	for i: int in range(players.size()):
		players[i].vehicle.catch_up = 1.1 + 0.8 * clampf(middle - at[i], -0.25, 0.25)


func _menu_mode() -> String:
	if is_explore():
		return "explore"
	if is_bonus():
		return "bonus"
	if is_battle():
		return "battle"
	if league != null:
		return "league"
	return "race"


func _ensure_battle() -> void:
	if battle == null and is_battle() and not players.is_empty():
		battle = BattleManager.new()
		battle.setup(players.size())


const StartSignal = preload("res://gameplay/start_signal.gd")
var start_signal := StartSignal.new()


func _tick_start_signal() -> void:
	var state: Dictionary = players[0].race.snapshot()
	if state.phase != "countdown":
		start_signal.show_at(StartSignal.LIGHTS_SECONDS + float(state.elapsed_seconds))
		return
	var time: float = StartSignal.LIGHTS_SECONDS - float(state.countdown_remaining_seconds)
	start_signal.show_at(time)
	for player: Dictionary in players:
		if player.human:
			start_signal.gas(player.index, _player_input(player.index) & (4 << 8) != 0, time)


func _on_start() -> void:
	super._on_start()
	if is_battle():
		return
	for player: Dictionary in players:
		var value: float = start_signal.take(player.index)
		if value > 0.0:
			player.vehicle.start_push(value)


# Foyers and free driving have the menu's music (0x43A5B6).
func _start_music() -> void:
	var music: Node = get_node_or_null("/root/Music")
	if is_explore() and music != null:
		music.play_menu()
	else:
		super._start_music()


# Up to 25 degrees about the rear axle, half a second each way (0x447C80).
func _lift_nose(vehicle: Node3D, delta: float) -> void:
	if vehicle.nose_left <= 0.0 and vehicle.nose_up <= 0.0:
		return
	vehicle.nose_left = maxf(vehicle.nose_left - delta, 0.0)
	vehicle.nose_up = move_toward(vehicle.nose_up, 1.0 if vehicle.nose_left > 0.0 else 0.0, 2.0 * delta)
	var turn := Basis(Quaternion(0.2 * vehicle.nose_up, 0.0, 0.0, 0.9).normalized())
	var axle := Vector3(0.0, DriveProfile.WHEEL_RADIUS - DriveProfile.RIDE_HEIGHT, DriveProfile.HARDPOINTS[2].z)
	for part: Node in vehicle.get_children():
		if str(part.name).begins_with("OriginalCar") or str(part.name).begins_with("CustomCar") or part.name == "Driver":
			if not part.has_meta(&"lr2_rest"):
				part.set_meta(&"lr2_rest", part.transform)
			part.transform = Transform3D(turn, axle - turn * axle) * part.get_meta(&"lr2_rest")


# What the host does not tell: the sound of a pit, seen by the bricks that come back.
func _shown_tick(delta: float) -> void:
	for player: Dictionary in players:
		if player.vehicle.health > float(player.get("shown_health", player.vehicle.HEALTH_MAX)):
			sounds.hum(player.index)
	_battle_league_tick(delta)


func _battle_league_tick(delta: float) -> void:
	if start_signal.lamp_count() > 0:
		_tick_start_signal()
	if _leads():
		_check_kill_volumes()
		_observe_ai_lines()
		_tick_pit_lanes()
		_tick_pits()
	_spin_wheels(delta)
	_show_bricks()
	_bonus_tick(delta)
	_explore_tick(delta)
	_ensure_battle()
	if battle != null:
		if _leads():
			_drive_battle(delta)
		if battle.state >= 4:
			for i: int in range(players.size()):
				if players[i].human and players[i].get("banner") != null:
					players[i].banner.text = race_menu_text(battle.outcome_key(i))
					players[i].banner.visible = true
	if league == null and bool(_race_config.get("league", false)) and get_tree().root.has_meta(LEAGUE_META):
		league = get_tree().root.get_meta(LEAGUE_META)
	if league != null and not _league_recorded and _everyone_home():
		_league_recorded = true
		league.record(place_of(0) == 1, standings()[0])
	# Time attack (mode 5) never ends by itself; every lap may be the new record (0x40BE19).
	new_record_left -= delta
	if bool(_race_config.get("time_attack", false)) and not players.is_empty():
		var state: Dictionary = players[0].race.snapshot()
		var laps: Array = state.lap_times_seconds
		if ghost == null and state.phase == "racing":
			ghost = preload("res://gameplay/ghost_car.gd").new()
			add_child(ghost)
			ghost.setup(players[0].vehicle)
		if ghost != null and replay.time < 0.0:
			ghost.step(players[0].vehicle, delta)
		if laps.size() > _laps_recorded:
			_laps_recorded = laps.size()
			ghost.lap(players[0].vehicle, laps.back() <= laps.min())
			var progress = preload("res://progression/game_progress.gd").new()
			progress.load_file()
			if progress.submit_time(_world_number(), track_number, "time_attack", float(laps.back()), players[0].name):
				progress.save()
				_record = {}
				new_record_left = 3.83 # 0x53075C


func _drive_battle(delta: float) -> void:
	var racing: bool = players[0].race.snapshot().phase == "racing"
	if racing and battle.state == 1:
		battle.state = 2
		battle.time = 0.0
	for i: int in range(players.size()):
		if racing and battle.state == 3: # whoever left a network game is out
			battle.set_bar(i, 0.0 if players[i].get("gone", false) else players[i].vehicle.health)
	_battle_banner = battle.step(delta)


func race_menu_text(key: String) -> String:
	return _race_menu().t(key)


# From gameplay/weapons/weapon_manager.gd; the car has lost its bricks by then.
func on_weapon_hit(victim: int, _type_id: int) -> void:
	if replay.time < 0.0:
		_rumble(victim, 1.0)


func _everyone_home() -> bool:
	if is_bonus():
		return bonus != null and bonus.finished
	if is_battle():
		return battle != null and battle.state >= 6
	return super._everyone_home()


func _result_heading() -> String:
	if is_bonus():
		return "END_OF_BNUS"
	if is_battle():
		return "END_OF_BTLE"
	if league != null:
		return league.score_heading_key()
	return "END_OF_RACE"


var _laps_recorded: int = 0
var new_record_left: float = 0.0 # seconds the message still shows


# Original world number 0..4 (Sandy Bay 0); world races override.
func _world_number() -> int:
	return 0


func _result_lines() -> Array:
	if challenge_index >= 0 and not _recorded.is_empty():
		if not _recorded.won:
			return ["Platz %d" % _challenge_place, "Nur Platz 1 schaltet weiter"]
		return ["Platz 1", "Der nächste Herausforderer wartet"] if _recorded.get("advanced", false) and int(_recorded.stage) < Adventure.FINAL_STAGE else ["Platz 1"]
	if league == null:
		return []
	if player_count > 2:
		return range(player_count).map(func(i: int) -> String: return "%s: %d" % [players[i].name, league.wins_of(i)])
	return ["%s: %d" % [PlayerSettings.of(0).name, league.wins_p1], "%s: %d" % [PlayerSettings.of(1).name, league.wins_p2()]]


func _has_next_race() -> bool:
	return league != null and league.has_next()


func _next_race() -> void:
	var next: Dictionary = league.current()
	if next.is_empty():
		return
	var config: Dictionary = league_race_config(next, int(_race_config.get("humans", 2)))
	var scene: String = "res://gameplay/original_track_race.tscn" if int(next.world) == 0 else "res://gameplay/world_track_race.tscn"
	ready_for_race = false
	if lan != null:
		lan.session.start(scene, config)
		return
	get_tree().root.set_meta(RACE_CONFIG_META, config)
	LoadingScreen.change(get_tree(), scene)


const WORLD_IDS := ["sandy", "arctic", "dino", "mars", "carcraze"] # original world numbers 0..4


static func league_race_config(entry: Dictionary, humans: int) -> Dictionary:
	var config: Dictionary = {"humans": humans, "ai": 4, "laps": int(entry.laps), "track": int(entry.track), "league": true}
	if int(entry.world) != 0:
		config.world = WORLD_IDS[int(entry.world)]
	return config


# ------------------------------------------------------------- bonus game
# Mode 4 (gameplay/bonus_game.gd): collect the world's bonus pickups.
const BonusGame = preload("res://gameplay/bonus_game.gd")
var bonus = null
var _bonus_recorded: bool = false


func is_bonus() -> bool:
	return bool(_race_config.get("bonus", false))


var talk_box: Control = null


# Somebody speaks (ui/talk_box.gd), over the race.
func speak(who: String, words: String, seconds: float) -> void:
	if talk_box == null:
		talk_box = preload("res://ui/talk_box.gd").new()
		var layer := CanvasLayer.new()
		layer.layer = 5
		add_child(layer)
		layer.add_child(talk_box)
	talk_box.say(who, words, seconds)


var _bonus_said: String = ""


func _bonus_tick(delta: float) -> void:
	if not is_bonus() or players.is_empty():
		return
	if bonus == null:
		bonus = BonusGame.new() if _world_number() != 0 else preload("res://gameplay/taxi_game.gd").new()
		add_child(bonus)
		var made: Dictionary = bonus.setup(WORLD_IDS[_world_number()], int(_race_config.get("variant", 1)) - 1, explore_layers)
		if not made.get("ok", false):
			push_warning("Bonusspiel: %s" % str(made.get("error", "")))
	if players[0].race.snapshot().phase != "racing":
		return
	bonus.action_down = _action_down(0, "fire")
	bonus.any_key = Input.is_anything_pressed()
	bonus.tick(delta, players[0].vehicle)
	players[0].held = bonus.holds_car()
	for player: Dictionary in players:
		if not player.human:
			player.ai.watch(player.vehicle, players[0].vehicle.global_position, delta)
	if players[0].get("banner") != null:
		players[0].banner.text = bonus.hint() if RaceHud.available() else bonus.hud_text() # the display has the counter
		players[0].banner.vertical_alignment = VERTICAL_ALIGNMENT_TOP # it stays, so off the car
	var said: String = "" if bonus.finished else bonus.note
	if said != _bonus_said:
		_bonus_said = said
		speak(bonus.speaker, said, INF)
	if bonus.finished and not _bonus_recorded:
		_bonus_recorded = true
		var progress = preload("res://progression/game_progress.gd").new()
		progress.load_file()
		var variant: int = int(_race_config.get("variant", 1)) - 1
		if bonus.won:
			sounds.announce("FANFARE/FF_CARBO")
			progress.submit_time(_world_number(), BonusGame.best_time_index(_world_number(), variant), "bonus", bonus.elapsed, players[0].name)
		progress.save()


# ---------------------------------------------------------------- exploring
# Free drive through a world (gameplay/explore.gd): no laps, no opponents.
const Explore = preload("res://gameplay/explore.gd")
const EXPLORE_STARTS := ["explore start", "explore pos 1", "cfoyerstartpos"] # last one: Sandy Bay [A]
var explore = null
var explore_layers = null


static func explore_config(humans: int, world: String = "") -> Dictionary:
	var config: Dictionary = {"humans": humans, "ai": 0, "laps": 99, "track": 1, "explore": true, "weapons": false}
	if not world.is_empty():
		config.merge({"world": world, "foyer": true})
	return config


func is_explore() -> bool:
	return bool(_race_config.get("explore", false))


# Layer configuration of the original for this mode. Sandy Bay has no "Explore",
# the island itself is its foyer.
func _configuration() -> String:
	if is_explore():
		return "Foyer" if _world_number() == 0 else "Explore"
	return "Battle" if is_battle() else ("Bonus" if is_bonus() else "Track %d" % track_number)


func _can_restart() -> bool:
	return not is_explore()


# Without a line the reset puts a car back to its last safe place.
func _ai_route():
	return null if is_explore() else super._ai_route()


func _read_explore_start(data: Dictionary) -> Dictionary:
	race_countdown_seconds = 0.0
	for wanted: String in [str(_race_config.get("start_at", "")).to_lower()] + EXPLORE_STARTS:
		for entry: Dictionary in data.get("foyer_positions", []):
			if str(entry.name).to_lower() == wanted:
				return _start_beside(entry)
		if wanted.begins_with("intro"): # places the short list of the world lacks
			for record: Dictionary in read_records(str(WorldCache._resolve_bundle("world-objects-v1/sandy").get("root", ""))):
				if str(record.name).to_lower() == wanted:
					return _start_beside({"position": LH.arr(record.transform.position), "forward": LH.arr(record.transform.forward)})
	return {"ok": false, "error": "Startplatz zum Erforschen fehlt"}


# One place for the first car, the others beside it.
func _start_beside(entry: Dictionary) -> Dictionary:
	var forward: Vector3 = Vector3(entry.forward[0], 0.0, entry.forward[2]).normalized()
	var at := Vector3(entry.position[0], entry.position[1] + 1.0, entry.position[2])
	for slot: int in range(GRID_SLOTS):
		start_poses.append(Transform3D(Basis.looking_at(forward), at + forward.cross(Vector3.UP) * 4.0 * slot))
	return {"ok": true, "error": ""}


func _explore_tick(delta: float) -> void:
	if not is_explore() or _handed_off:
		return
	talk.tick(delta)
	if _handed_off:
		return
	if explore == null:
		explore = Explore.new()
		add_child(explore)
		var made: Dictionary = explore.setup(str(_race_config.get("world", "sandy")), _world_number(), explore_layers, false)
		if not made.ok:
			push_warning(made.error)
	if Engine.get_physics_frames() % 120 == 0:
		for player: Dictionary in players:
			if player.vehicle.wheel_contacts == 4:
				player.spawn = Transform3D(Basis(Vector3.UP, player.vehicle.global_rotation.y), player.vehicle.global_position + Vector3.UP)
	var place: int = explore.tick(delta, players.map(func(p): return p.vehicle))
	if place >= 0:
		_enter_vortex(place)


const WorldFilms = preload("res://gameplay/story/world_films.gd")
const SANDY_SCENE: String = "res://gameplay/original_track_race.tscn"
const WORLD_SCENE: String = "res://gameplay/world_track_race.tscn"
# Verify suites switch scene changes off and read the metas instead.
var change_scenes: bool = true


# Bonus game of a vortex (adventure: a win offers the award choice).
func _enter_vortex(place: int) -> void:
	if _handed_off:
		return
	_handed_off = true
	ready_for_race = false
	var progress = preload("res://progression/game_progress.gd").new()
	progress.load_file()
	var variant: int = progress.enter_vortex(_world_number(), place) + 1
	progress.save()
	_start_bonus(variant)


func _start_bonus(variant: int) -> void:
	var world: String = WORLD_IDS[_world_number()]
	get_tree().root.set_meta(RACE_CONFIG_META, {"humans": 1, "ai": BonusGame.guards(world), "laps": 99, "track": 1,
		"world": world, "bonus": true, "variant": variant, "adventure": true, "foyer": true})
	if change_scenes:
		WorldFilms.play(get_tree(), world, ["bonus_intro_%d" % variant], SANDY_SCENE if _world_number() == 0 else WORLD_SCENE)


# Films between a finished race or bonus game and what follows.
func films_after() -> Array:
	return [] if bonus == null or not bonus.finished else ["bonus_win" if bonus.won else "bonus_lose"]


# Loose and travelling objects (worlds/world_mobiles.gd), after the gravity is known.
var mobiles = null
var water = null # world_water.gd
var life = null # world_life.gd
var sounds = null # race_sounds.gd
var wheel_effects = null # wheel_effects.gd
var talk = null # people to talk to, world_talk.gd
var _film_world: Dictionary = {} # for a film in the running race


func _build_mobiles(objects: Dictionary, records: Array) -> void:
	preload("res://shared/world_light.gd").set_world(records, explore_layers)
	mobiles = preload("res://worlds/world_mobiles.gd").new()
	region.add_child(mobiles)
	mobiles.floor_y = fall_limit_y
	mobiles.follows = not _leads()
	mobiles.build(records, objects, explore_layers, region, absf(source_gravity))
	sounds = preload("res://gameplay/race_sounds.gd").new()
	add_child(sounds)
	sounds.setup(self)
	wheel_effects = preload("res://gameplay/wheel_effects.gd").new()
	add_child(wheel_effects)
	wheel_effects.setup(self, str(get("terrain_id")) if "terrain_id" in self else "sandy-sandy-island", records)
	cameras.setup(records, objects.get("splines", []), explore_layers)
	_film_world = {"objects": objects, "records": records}
	var effects := preload("res://worlds/world_effects.gd").new()
	add_child(effects)
	effects.build(records, explore_layers, self)
	water = preload("res://worlds/world_water.gd").new()
	region.add_child(water)
	water.build(records, objects, explore_layers, region)
	life = WorldLife.new()
	region.add_child(life)
	life.build(records, objects, explore_layers, self)
	sounds.add_world(records, explore_layers, [mobiles, life])
	_read_map_corners(records)
	_read_pits(objects)
	if is_explore() or _can_explore():
		talk = preload("res://gameplay/world_talk.gd").new()
		add_child(talk)
		talk.setup(self, WORLD_IDS[_world_number()], objects, records, explore_layers)


static func read_records(root: String) -> Array:
	var data = JSON.parse_string(FileAccess.get_file_as_string(root + "records.json"))
	return data.records if data is Dictionary else []


func _banner_text(index: int, state: Dictionary, order: Array[int], everyone_home: bool) -> String:
	if talk != null: # exploring or in a foyer
		var found: String = "" if explore == null else explore.note
		return found if not found.is_empty() else talk.note_for(index)
	if not everyone_home and state.phase != "finished": # lights instead of digits
		return race_menu_text(_battle_banner) if not _battle_banner.is_empty() else ""
	return super._banner_text(index, state, order, everyone_home)


func _award_due() -> bool:
	if not is_bonus() or bonus == null or not bonus.won or not bool(_race_config.get("adventure", false)):
		return false
	var progress = preload("res://progression/game_progress.gd").new()
	progress.load_file()
	return progress.award_due(_world_number(), int(_race_config.get("variant", 1)) - 1)


# Award choice (menu 0x30) after a won adventure bonus game.
func _on_award(kind: String) -> void:
	var progress = preload("res://progression/game_progress.gd").new()
	progress.load_file()
	progress.take_award(_world_number(), int(_race_config.get("variant", 1)) - 1, kind)
	progress.save()


# Wheels turn with the car's speed (w = v / r) and the front wheels show the
# steering angle (fahrphysik raddrehzahl / lenkung; visual only).
const WHEEL_VISUAL_RADIUS: float = 0.5 # buggy_wheel.MD2


# Tracks and fans of a car run with its speed: 0.02 pictures per unit/s and
# 1/30 s, at most 0.6 (0x45EC40). Every car has its own copy of the material.
func _roll_belts(vehicle: Node3D, speed: float, delta: float) -> void:
	if not vehicle.has_meta(&"lr2_belts"):
		var copies: Dictionary = {}
		for mesh: MeshInstance3D in vehicle.find_children("*", "MeshInstance3D", true, false):
			for s: int in range(mesh.mesh.get_surface_count() if mesh.mesh != null and mesh.material_override == null else 0):
				var material: Material = mesh.get_active_material(s)
				if material != null and material.has_meta(&"belt"):
					if not copies.has(material):
						copies[material] = material.duplicate()
					mesh.set_surface_override_material(s, copies[material])
		vehicle.set_meta(&"lr2_belts", copies.values())
	var belts: Array = vehicle.get_meta(&"lr2_belts")
	if belts.is_empty():
		return
	var frame: float = float(vehicle.get_meta(&"lr2_belt", 0.0)) + clampf(speed * 0.02, -0.6, 0.6) * delta * 30.0
	vehicle.set_meta(&"lr2_belt", frame)
	for material: ShaderMaterial in belts:
		var pictures: Array = ModelMaterial.clip(material.get_meta(&"belt"))[1]
		material.set_shader_parameter("picture", pictures[posmod(int(floorf(frame)), pictures.size())])


func _spin_wheels(delta: float) -> void:
	for player: Dictionary in players:
		var vehicle = player.vehicle
		_tick_figures(vehicle, delta)
		_lift_nose(vehicle, delta)
		if not vehicle.has_meta(&"lr2_wheels"):
			var found: Array = []
			for i: int in range(4):
				var w: Node = vehicle.find_child("Wheel%d" % i, true, false)
				found.append(w)
			vehicle.set_meta(&"lr2_wheels", found)
		var wheels: Array = vehicle.get_meta(&"lr2_wheels")
		var fwd: Vector3 = -vehicle.global_basis.z
		var speed: float = vehicle.velocity.dot(fwd)
		_roll_belts(vehicle, speed, delta)
		var spin: float = -speed / WHEEL_VISUAL_RADIUS * delta
		var steer: float = float(vehicle.get("wheel_angle")) if "wheel_angle" in vehicle else 0.0
		for i: int in range(wheels.size()):
			var w = wheels[i]
			if w == null or not is_instance_valid(w):
				continue
			var spin_angle: float = float(w.get_meta(&"lr2_spin", 0.0)) + spin
			w.set_meta(&"lr2_spin", fmod(spin_angle, TAU))
			var yaw: float = steer if i < 2 else 0.0
			if not w.has_meta(&"lr2_rest_y"):
				w.set_meta(&"lr2_rest_y", w.position.y)
			# 0x4CD580: an eighth of the way to the spring's length per step.
			var length: float = lerpf(vehicle.wheel_lengths[i], float(w.get_meta(&"lr2_length", vehicle.wheel_lengths[i])), pow(0.875, delta * DriveProfile.SOURCE_RATE))
			w.set_meta(&"lr2_length", length)
			w.position.y = float(w.get_meta(&"lr2_rest_y")) + DriveProfile.WHEEL_RADIUS - length
			w.basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, spin_angle) * w.get_meta(&"lr2_side", Basis.IDENTITY)


# The car shows ceil((health - 3) / (12 / parts)) of its bricks: hits knock them
# off, a pit puts them back one by one (wheel_effects.gd shows how they fly). Visual: random loose bricks of the car
# model; the chassis and the wheels stay.
func _show_bricks(loud: bool = true) -> void:
	for player: Dictionary in players:
		var vehicle = player.vehicle
		if vehicle.shake_left > float(player.get("shook", 0.0)):
			_rumble(player.index, vehicle.shake_strength / 3.0)
		player.shook = vehicle.shake_left
		var before: float = float(player.get("shown_health", vehicle.HEALTH_MAX))
		if vehicle.health == before:
			continue
		player.shown_health = vehicle.health
		if loud and vehicle.health <= 0.0:
			sounds.play("FRONT END/DELETE", vehicle.global_position)
		var body: Node = _brick_body(vehicle)
		if body == null:
			continue
		# The chassis sits at the car origin (CCD record at 0/0/0); it never drops.
		var on: Array = []
		var off: Array = []
		for brick: Node in body.get_children():
			if brick is Node3D and not str(brick.name).begins_with("Wheel") and brick.position.length() > 0.01:
				(on if brick.visible else off).append(brick)
		var parts: int = on.size() + off.size()
		var wanted: int = clampi(ceili((vehicle.health - vehicle.HEALTH_RESERVE) * parts / 12.0), 0, parts)
		if loud and on.size() > wanted: # the same sound when a new brick has arrived
			sounds.play("FRONT END/NEWBRICK", vehicle.global_position)
		while on.size() > wanted:
			var lost: Node3D = on.pop_at(randi() % on.size())
			if loud and wheel_effects != null:
				wheel_effects.knock_off(lost, vehicle.velocity)
			lost.visible = false
		var seconds: float = 3.0
		while on.size() < wanted:
			on.append(off.pop_at(randi() % off.size()))
			on.back().visible = true
			if loud and wheel_effects != null:
				wheel_effects.put_back(on.back(), seconds)
				seconds += 0.1
		_fit_box(vehicle, body)


func _brick_body(vehicle: Node) -> Node:
	var body: Node = null
	for c: Node in vehicle.find_children("Body", "", true, false):
		body = c
	if body == null:
		for c: Node in vehicle.get_children():
			if str(c.name).begins_with("OriginalCar") or str(c.name).begins_with("CustomCar"):
				body = c.get_child(0) if c.get_child_count() > 0 else null
	return body


# Original track boundaries (worlds/kill_volumes.gd): inside a kill sphere or
# box the car goes straight back onto the AI line, 2.0 above it.
const KillVolumes = preload("res://worlds/kill_volumes.gd")
var kill_volumes = null
var kill_resets: int = 0


func _check_kill_volumes() -> void:
	if kill_volumes == null:
		kill_volumes = KillVolumes.new()
		var configuration: String = _configuration()
		var loaded: Dictionary = kill_volumes.load_world(str(_race_config.get("world", "sandy")), configuration)
		if not loaded.get("ok", false):
			push_warning("Begrenzungen: %s" % str(loaded.get("error", "")))
	if is_battle():
		return
	for i: int in range(players.size()):
		var vehicle = players[i].vehicle
		# [A] the player's car saves its respawn point like the opponents'.
		if players[i].human and int(vehicle.get("wheel_contacts")) == 4 and Engine.get_physics_frames() % 120 == 0 and _ai_route() != null:
			players[i]["safe_index"] = _ai_route().nearest_index(vehicle.global_position)
		if not kill_volumes.inside(vehicle.global_position):
			continue
		kill_resets += 1
		if players[i].human:
			reset_player(i, int(players[i].get("safe_index", -1)))
		elif players[i].ai != null:
			var pose: Transform3D = players[i].ai.recovery_transform(players[i].ai.safe_index if players[i].ai.safe_index >= 0 else players[i].ai.progress_index())
			pose.origin += Vector3.UP * (KillVolumes.RESET_LIFT - 1.0)
			vehicle.reset_motion(pose.origin, pose.basis.get_euler().y)


# ------------------------------------------------------------------ display

var _map_corners: Array = []


# The markers of this track (cMapMarker, group = track, slot 1..3); without
# them the corners of the land (0x42D336).
func _read_map_corners(records: Array) -> void:
	var land: AABB = terrain_bounds
	_map_corners = [Vector2(land.position.x, land.position.z), Vector2(land.position.x, land.end.z), Vector2(land.end.x, land.end.z)]
	for r: Dictionary in records:
		if str(r.get("class", "")) == "cMapMarker" and int(r.fields.group.value) == track_number and not is_battle():
			var at: Array = r.fields.position.value
			_map_corners[int(r.fields.slot.value) - 1] = Vector2(at[0], -at[2])


func map_corners() -> Array:
	return _map_corners


func _on_guide(world: int) -> void:
	talk.guided = world
	speak("SPARKY", race_menu.t("NPC_SP_FOLL"), 8.0) # 0x41196F


func hud_kind() -> String:
	if is_bonus():
		return "bonus"
	if is_battle():
		return "battle"
	if bool(_race_config.get("time_attack", false)):
		return "time"
	return "race" if _can_restart() and not is_explore() else "free"


func hud_record() -> Dictionary:
	if _record.is_empty():
		var progress = preload("res://progression/game_progress.gd").new()
		progress.load_file()
		_record = progress.best_time(_world_number(), track_number, "time_attack")
		if _record.is_empty():
			_record = {"name": "", "time": 0.0}
	return _record if float(_record.time) > 0.0 else {}


var _record: Dictionary = {}
var ghost = null # ghost_car.gd of a time attack


# In a battle the arrow shows the only opponent, never one of several (0x4305A0).
func guide_target(index: int) -> Dictionary:
	if is_explore():
		return talk.guide() if talk != null else {}
	if players[index].race.snapshot().phase != "racing" or is_bonus() or is_demo() or not _can_restart():
		return {}
	if not is_battle():
		return players[index].race.gate_ahead()
	if players.size() != 2:
		return {}
	return {"position": players[1 - index].vehicle.global_position, "normal": Vector3.UP, "radius": 0.0}


# Original layer filter for this race's configuration (worlds/world_layers.gd).
func _layer_filter(world: String):
	var layers = preload("res://worlds/world_layers.gd").new()
	var configuration: String = _configuration()
	if not layers.load_world(world, configuration).get("ok", false):
		return null
	return layers
