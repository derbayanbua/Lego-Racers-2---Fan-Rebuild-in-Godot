# Local race with 1-4 human players in splitscreen and optional computer
# opponents.
#
# This is an explicit REBUILD feature, not reconstructed original splitscreen.
# No original layout, camera, HUD, input mapping or standings presentation is
# claimed. The base class races on the self-contained generated circuit
# (worlds/rebuild_splitscreen_track.gd); gameplay/original_track_race.gd
# overrides the track hooks to race on an ORIGINAL Sandy Island track.
#
# Rendering follows docs/SPLITSCREEN_DESIGN.md: ONE World3D and ONE physics
# simulation; each human player owns a SubViewport with its own Camera3D and
# HUD. The SubViewports deliberately do NOT set own_world_3d, so they inherit
# the main viewport's World3D and render the same simulated scene. Computer
# opponents get no view.
#
# Input: one exclusive keyboard layout per human slot plus an optional pad per
# slot. A slot keeps its pad for as long as that pad stays connected.
#
# Track hooks a subclass may override:
#   _build_track(-> {"ok", "error", ...}   (may await)
#   _spawn_transform(slot, n)   -> Transform3D
#   _create_tracker(-> per-driver race state (snapshot/tick/reset)
#   _prepare_vehicle(vehicle)   -> per-vehicle setup after configure
#   _ai_route(-> RoutePath or null
#   _observe_motion(i, a, b)    -> feed one physics step of motion
#   _race_progress(i)           -> ranking key
#   _sky_colors(-> {"top", "horizon"}
extends Node3D

const VehicleBody = preload("res://vehicles/reference_vehicle_body.gd")
const SplitscreenTrack = preload("res://worlds/rebuild_splitscreen_track.gd")
const RaceSession = preload("res://gameplay/race/godot_race_session.gd")
const GamepadAdapter = preload("res://vehicles/gamepad_input_adapter.gd")
const AiDriver = preload("res://gameplay/ai_driver.gd")
const RoutePath = preload("res://gameplay/race/route_path.gd")
const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const ViewScaler = preload("res://worlds/render_view_scaler.gd")

const MAIN_MENU_SCENE_PATH: String = "res://ui/main_menu.tscn"
# Legacy: an int, number of human players for the generated circuit.
const PLAYER_COUNT_META: StringName = &"lr2_splitscreen_player_count"
# Dictionary {"humans": int, "ai": int, "laps": int, "track": int}.
const RACE_CONFIG_META: StringName = &"lr2_race_config"

const MIN_PLAYERS: int = 2
const MAX_PLAYERS: int = 4
const MAX_GENERATED_GRID: int = 4
const LATERAL_SPACING: float = 3.5

# Same explicit rebuild adapter values the integrated drive preview uses.
# These belong to this experiment, not to original tuning.
const SOURCE_PARAMETERS: Dictionary = {
	"steer_scale_198": 2.0,
	"drive_gain_1a4": 0.001,
	"brake_scale_1a8": 3.0,
	"surface_factor": 0.0,
	"profile_factor": 1.0,
	"owner_scalar_194": 0.0,
	"car_scalar_218": 0.0,
}
const REBUILD_TUNING: Dictionary = {
	"drive_to_acceleration": 0.025,
	"brake_to_deceleration": 6.0,
	"coast_deceleration": 2.0,
	"max_forward_speed": 12.0,
	"max_reverse_speed": 5.0,
	"steer_to_yaw_rate": 1.5,
	"steer_reference_speed": 4.0,
	"gravity": 22.0,
	"floor_snap_length": 0.6,
	"body_size": Vector3(1.4, 0.8, 2.1),
	"source_speed_factor": 1.0,
	"source_delta_factor": 1.0,
}
const GAMEPAD_TUNING: Dictionary = {
	"steer_deadzone": 0.15,
	"trigger_deadzone": 0.1,
	"activation_threshold": 0.5,
	"steering_sign": -1,
}

# Exclusive keyboard layout per human slot. Keys never overlap between slots.
const RaceHud = preload("res://ui/race_hud.gd")
const PlayerSettings = preload("res://shared/player_settings.gd")
const KEY_LAYOUTS: Array[Dictionary] = PlayerSettings.DEFAULT_KEYS

const PLAYER_COLORS: Array[Color] = [
	Color(0.95, 0.50, 0.08),
	Color(0.25, 0.60, 0.95),
	Color(0.35, 0.80, 0.35),
	Color(0.90, 0.85, 0.20),
]
const PLAYER_NAMES: Array[String] = ["Spieler 1", "Spieler 2", "Spieler 3", "Spieler 4"]
const AI_COLORS: Array[Color] = [
	Color(0.80, 0.20, 0.20), Color(0.60, 0.30, 0.75), Color(0.55, 0.55, 0.58),
	Color(0.20, 0.65, 0.65), Color(0.85, 0.45, 0.65), Color(0.45, 0.35, 0.20),
	Color(0.30, 0.30, 0.30),
]

# Countdown digits, a short start signal, then nothing until the race ends.
const START_SIGNAL_SECONDS: float = 1.2

var player_count: int = 2      # human players
var ai_count: int = 0
var min_humans: int = MIN_PLAYERS
var max_grid: int = MAX_GENERATED_GRID
var ai_skill: float = 0.85
var players: Array[Dictionary] = []
var world
var route
var course_definition: Dictionary = {}
var course_markers: Dictionary = {}
var ready_for_race: bool = false
var startup_error: String = ""
var vertical_split: bool = false
var race_laps: int = 2
var race_countdown_seconds: float = 3.0
var signal_step: float = 1.0 # seconds between the start sounds, 0 = none
var _under_way: bool = false
var camera_far: float = 500.0
var fall_limit_y: float = -INF

var _view_root: Control
var _status_label: Label
var _restart_down: bool = false
var _layout_down: bool = false
var _menu_down: bool = false
var _reset_down: Array[bool] = [false, false, false, false]
var _race_config: Dictionary = {}
# Optional weapon layer (gameplay/weapons/weapon_manager.gd); null = no weapons.
var weapons = null
const FilmCameras = preload("res://gameplay/film_cameras.gd")
var cameras := FilmCameras.new() # beside the track
var replay := preload("res://gameplay/race_replay.gd").new()
var _worth := PackedInt32Array() # how worth filming each car is
var _skip_down: bool = true
const LanSession = preload("res://network/lan_session.gd")
const LanRace = preload("res://network/lan_race.gd")
var lan = null # LanRace: the other players sit at other computers


func _ready() -> void:
	_read_config()
	if _race_config.has("lan"):
		var session: Node = LanSession.current(get_tree())
		if session == null or not session.in_race: # the host is gone already
			_to_main_menu.call_deferred()
			return
		lan = LanRace.new()
		lan.setup(self, session, _race_config)
	_build_view_root()
	var loaded: Dictionary = await _build_track()
	if not loaded.get("ok", false):
		_fail(str(loaded.get("error", "Strecke konnte nicht erzeugt werden")))
		return
	_build_environment()
	_build_checkpoint_markers()
	var spawned: Dictionary = _spawn_players()
	if not spawned.get("ok", false):
		_fail(str(spawned.get("error", "Spieler konnten nicht erzeugt werden")))
		return
	_build_weapons()
	_apply_layout()
	_start_music()
	ready_for_race = true
	for i: int in _local_indices():
		players[i].viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_update_cameras(1.0)
	_update_huds()
	if lan != null:
		lan.say_loaded()
	if is_demo():
		_film_only(true)
		_status_label.visible = true
		_status_label.text = _race_menu().t("HUD_PRESS").replace("~~X", "ENTER")
	if OS.get_cmdline_user_args().has(_smoke_flag()):
		call_deferred("_run_export_smoke", loaded)


func _exit_tree() -> void:
	if lan != null:
		lan.close()


func _read_config() -> void:
	var tree_root: Window = get_tree().root
	if tree_root.has_meta(RACE_CONFIG_META):
		var config: Variant = tree_root.get_meta(RACE_CONFIG_META)
		tree_root.remove_meta(RACE_CONFIG_META)
		if typeof(config) == TYPE_DICTIONARY:
			_race_config = config
	if tree_root.has_meta(PLAYER_COUNT_META):
		var requested: Variant = tree_root.get_meta(PLAYER_COUNT_META)
		tree_root.remove_meta(PLAYER_COUNT_META)
		if typeof(requested) == TYPE_INT and not _race_config.has("humans"):
			_race_config["humans"] = int(requested)
	player_count = clampi(int(_race_config.get("humans", 2)), min_humans, MAX_PLAYERS)
	ai_count = clampi(int(_race_config.get("ai", 0)), 0, maxi(max_grid - player_count, 0))
	if typeof(_race_config.get("laps")) == TYPE_INT and int(_race_config.laps) >= 1:
		race_laps = int(_race_config.laps)


# ---------------------------------------------------------------- track hooks

# Default track: the self-contained generated circuit. No private or
# original-derived asset, so the standalone export runs like the editor.
func _build_track() -> Dictionary:
	world = SplitscreenTrack.new()
	world.name = "SplitscreenTrack"
	add_child(world)
	var loaded: Dictionary = world.build()
	if not loaded.get("ok", false):
		return loaded
	course_definition = {"ok": true, "checkpoints": world.checkpoints, "spawn_transform": world.start_transform, "synthetic": true}
	if ai_count > 0:
		route = RoutePath.new()
		var points: Array = []
		for point: Vector3 in world.centerline:
			points.append(point)
		var built: Dictionary = route.build(points, 2.0, SplitscreenTrack.ROAD_HALF_WIDTH, SplitscreenTrack.APRON_WIDTH)
		if not built.get("ok", false):
			return built
	return loaded


func _spawn_transform(slot: int, total: int) -> Transform3D:
	return world.spawn_transform_for(slot, total, LATERAL_SPACING)


func _create_tracker():
	var race = RaceSession.new()
	var checkpoint_ids: Array = []
	for checkpoint: Dictionary in course_definition.checkpoints:
		checkpoint_ids.append(str(checkpoint.id))
	var race_config: Dictionary = race.configure({
		"countdown_seconds": race_countdown_seconds,
		"laps": race_laps,
		"ordered_ids": checkpoint_ids,
	})
	if not race_config.get("valid", false):
		return null
	return race


func _prepare_vehicle(_vehicle) -> void:
	pass


func _ai_route():
	return route


# The generated circuit reports gate crossings through trigger areas.
func _observe_motion(_index: int, _previous: Vector3, _current: Vector3) -> void:
	pass


func _sky_colors() -> Dictionary:
	return {"top": Color(0.29, 0.50, 0.78), "horizon": Color(0.72, 0.80, 0.88)}


func _track_label() -> String:
	return "Splitscreen"


# Command-line flag that runs the exported-build smoke test for this mode.
func _smoke_flag() -> String:
	return "--verify-splitscreen"


# ----------------------------------------------------------------- export smoke

# Exported-build smoke test, same pattern the Track 2 diagnostic uses: the
# standalone export excludes assets/imported_private/**, so this confirms the
# splitscreen really stands on its own there. Writes a marker file because an
# exported windowed build has no usable stdout.
func _run_export_smoke(track_report: Dictionary) -> void:
	# Frozen vehicles get no gravity, so they only settle onto the road once
	# the countdown has expired. Wait for racing, then let them touch down.
	for _i: int in range(900):
		await get_tree().physics_frame
		if players[0].race.snapshot().phase == "racing":
			break
	for _i: int in range(60):
		await get_tree().physics_frame
	var grounded: int = 0
	var details: Dictionary = {
		"players": players.size(),
		"views": _human_indices().size(),
		"segments": int(track_report.get("segments", 0)),
		"gates": int(track_report.get("checkpoints", 0)),
		"min_offset_advance": float(track_report.get("min_offset_advance", 0.0)),
		"track_synthetic": bool(track_report.get("synthetic", false)),
		"original_derived": bool(track_report.get("original_derived", true)),
		"private_assets_required": false,
	}
	var shared: World3D = get_viewport().find_world_3d()
	var views_ok: int = 0
	for index: int in _human_indices():
		var player: Dictionary = players[index]
		if player.viewport.find_world_3d() == shared and player.camera.current:
			views_ok += 1
	for player: Dictionary in players:
		if player.vehicle.grounded():
			grounded += 1
	details.views_sharing_world = views_ok
	details.vehicles_on_track = grounded
	var ok: bool = views_ok == _human_indices().size() and grounded == players.size() \
		and details.gates > 0 and details.min_offset_advance > 0.0 and not details.original_derived
	var marker: String = ("EXPORTED_SPLITSCREEN_OK " if ok else "EXPORTED_SPLITSCREEN_FAIL ") + JSON.stringify(details)
	print(marker)
	var file := FileAccess.open("exported-splitscreen-smoke.txt", FileAccess.WRITE)
	if file != null:
		file.store_string(marker + "\n")
		file.close()
	get_tree().quit(0 if ok else 1)


# ------------------------------------------------------------------- building

func _build_view_root() -> void:
	_view_root = Control.new()
	_view_root.name = "SplitscreenViews"
	_view_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(_view_root)
	_status_label = Label.new()
	_status_label.name = "SplitscreenStatus"
	_status_label.add_theme_font_size_override("font_size", 20)
	_status_label.add_theme_color_override("font_color", Color.WHITE)
	_status_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_status_label.add_theme_constant_override("outline_size", 6)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_status_label)
	_status_label.text = "%s wird geladen ..." % _track_label()
	get_viewport().size_changed.connect(_apply_layout)


func _build_environment() -> void:
	var environment := WorldEnvironment.new()
	environment.name = "Surroundings"
	var settings := Environment.new()
	# Procedural sky: generated by the engine, so it adds no asset to the
	# export and gives the low chase camera a real horizon.
	var colours: Dictionary = _sky_colors()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = colours.top
	sky_material.sky_horizon_color = colours.horizon
	sky_material.ground_bottom_color = Color(0.22, 0.34, 0.22)
	sky_material.ground_horizon_color = Color(0.62, 0.70, 0.60)
	var sky := Sky.new()
	sky.sky_material = sky_material
	settings.background_mode = Environment.BG_SKY
	settings.sky = sky
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	settings.ambient_light_energy = 0.9
	environment.environment = settings
	add_child(environment)


func _opponent_name(_vehicle: Node, number: int) -> String:
	return "Gegner %d" % number


func _spawn_players() -> Dictionary:
	var total: int = player_count + ai_count
	var ai_route = _ai_route() if ai_count > 0 else null
	if ai_count > 0 and ai_route == null:
		return {"ok": false, "error": "Computergegner brauchen eine Fahrlinie"}
	for index: int in range(total):
		var human: bool = index < player_count
		var vehicle = VehicleBody.new()
		vehicle.name = ("PlayerVehicle%d" % (index + 1)) if human else ("OpponentVehicle%d" % (index - player_count + 1))
		add_child(vehicle)
		var configured: Dictionary = vehicle.configure(_source_parameters(), _vehicle_tuning())
		if not configured.get("valid", false):
			return {"ok": false, "error": str(configured.get("error", "Fahrzeug ungueltig"))}
		_prepare_vehicle(vehicle)
		var spawn: Transform3D = _spawn_transform(index, total)
		vehicle.global_transform = spawn
		# Freeze at spawn, before the first physics tick: a track that builds
		# in one frame would otherwise let the car drift during the countdown.
		vehicle.set_race_frozen(true)
		var colour: Color = PLAYER_COLORS[index] if human else AI_COLORS[(index - player_count) % AI_COLORS.size()]
		_add_vehicle_visual(vehicle, colour)
		if human:
			preload("res://shared/player_figure.gd").add_driver(vehicle, index)
		var race = _create_tracker()
		if race == null:
			return {"ok": false, "error": "Rennablauf ungueltig"}
		var entry: Dictionary = {
			"index": index,
			"human": human,
			"name": PlayerSettings.of(index).name if human else _opponent_name(vehicle, index - player_count + 1),
			"color": colour,
			"vehicle": vehicle,
			"race": race,
			"spawn": spawn,
			"ai": null,
			"last_position": spawn.origin,
			"pad_device": -1,
			"finished": false,
			"finish_time": 0.0,
			"place": 0,
		}
		if human and (lan == null or index == lan.me):
			var view: Dictionary = _build_player_view(index)
			entry.camera = view.camera
			entry.hud = view.hud
			entry.banner = view.banner
			entry.container = view.container
			entry.viewport = view.viewport
		elif not human:
			# Lanes spread the opponents across the road instead of one file.
			var lane: float = (float((index - player_count) % 3) - 1.0) * 0.3
			entry.ai = AiDriver.new(ai_route, ai_skill, float(_vehicle_tuning().max_forward_speed), lane)
			_configure_ai(entry.ai)
		players.append(entry)
	return {"ok": true, "error": ""}


# Drive values per race type; subclasses with original worlds use the
# original car profile (vehicles/source_drive_profile.gd).
func _source_parameters() -> Dictionary:
	return SOURCE_PARAMETERS.duplicate(true)


func _vehicle_tuning() -> Dictionary:
	return REBUILD_TUNING.duplicate(true)


# Original music per world (shared/music.gd); the rebuild circuit plays Sandy Bay.
func _start_music() -> void:
	var music: Node = get_node_or_null("/root/Music")
	if music != null:
		music.play_race(str(_race_config.get("world", "sandy")), int(_race_config.get("track", 1)) == 5 and _race_config.has("world"), bool(_race_config.get("bonus", false)))


# Hook for race types with original AI rules; the rebuild circuit keeps its AI.
func _configure_ai(_ai) -> void:
	pass


# Purely decorative. The collider stays the BoxShape3D from REBUILD_TUNING
# .body_size, so nothing here changes how the car drives or collides.
func _add_vehicle_visual(vehicle: Node3D, color: Color) -> void:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	var chassis := MeshInstance3D.new()
	var chassis_box := BoxMesh.new()
	chassis_box.size = Vector3(1.4, 0.5, 2.1)
	chassis.mesh = chassis_box
	chassis.position = Vector3(0, -0.05, 0)
	chassis.material_override = paint
	vehicle.add_child(chassis)
	var cabin := MeshInstance3D.new()
	var cabin_box := BoxMesh.new()
	cabin_box.size = Vector3(1.0, 0.42, 0.95)
	cabin.mesh = cabin_box
	cabin.position = Vector3(0, 0.33, 0.12)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = color.lightened(0.35)
	cabin.material_override = glass
	vehicle.add_child(cabin)
	var nose := MeshInstance3D.new()
	var nose_box := BoxMesh.new()
	nose_box.size = Vector3(0.9, 0.15, 0.2)
	nose.mesh = nose_box
	nose.position = Vector3(0, 0.22, -0.95)
	var front := StandardMaterial3D.new()
	front.albedo_color = Color(1, 1, 0.8)
	nose.material_override = front
	vehicle.add_child(nose)
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color(0.11, 0.11, 0.13)
	for side: float in [-1.0, 1.0]:
		for front_axle: float in [-1.0, 1.0]:
			var wheel := MeshInstance3D.new()
			var cylinder := CylinderMesh.new()
			cylinder.top_radius = 0.34
			cylinder.bottom_radius = 0.34
			cylinder.height = 0.24
			wheel.mesh = cylinder
			# Lay the cylinder on its side so it rolls around the X axis.
			wheel.rotation = Vector3(0, 0, PI * 0.5)
			wheel.position = Vector3(side * 0.72, -0.18, front_axle * 0.68)
			wheel.material_override = rubber
			vehicle.add_child(wheel)


func _build_player_view(index: int) -> Dictionary:
	var container := SubViewportContainer.new()
	container.name = "View%d" % (index + 1)
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view_root.add_child(container)
	var viewport := SubViewport.new()
	# No own_world_3d: inherit the single shared World3D and physics simulation.
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED # until all is built, the loading bar draws in between
	viewport.handle_input_locally = false
	# Per-view anti-aliasing, 3D render scale and filtering from the graphics
	# options (shared/graphics_settings.gd); view distance scales the far plane.
	GraphicsSettings.apply_to_viewport(viewport, GraphicsSettings.current())
	container.add_child(viewport)
	var camera := Camera3D.new()
	camera.far = camera_far * float(GraphicsSettings.profile().view_distance)
	viewport.add_child(camera)
	camera.current = true
	var hud := Label.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 20)
	hud.add_theme_color_override("font_color", Color.WHITE)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 6)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.add_child(hud)
	# Centred overlay for countdown, start signal and the final standings.
	var banner := Label.new()
	banner.set_anchors_preset(Control.PRESET_FULL_RECT)
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner.add_theme_font_size_override("font_size", 64)
	banner.add_theme_color_override("font_color", Color.WHITE)
	banner.add_theme_color_override("font_outline_color", Color.BLACK)
	banner.add_theme_constant_override("outline_size", 10)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.add_child(banner)
	if RaceHud.available():
		var display := RaceHud.new()
		display.setup(self, index)
		viewport.add_child(display)
		hud.visible = false # its lines stay readable for checks
		banner.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		banner.add_theme_font_override("font", preload("res://ui/original_font.gd").font())
		banner.add_theme_constant_override("outline_size", 0)
		var arrow := preload("res://ui/guide_arrow.gd").new()
		add_child(arrow)
		arrow.setup(self, index)
	return {"container": container, "viewport": viewport, "camera": camera, "hud": hud, "banner": banner}


func _human_indices() -> Array[int]:
	var result: Array[int] = []
	for player: Dictionary in players:
		if player.human:
			result.append(int(player.index))
	return result


# Players at this computer, each has a view of its own.
func _local_indices() -> Array[int]:
	if lan == null:
		return _human_indices()
	var own: Array[int] = [lan.me]
	return own


func _view_count() -> int:
	return player_count if lan == null else 1


# This computer drives the race; false = it shows what the host tells.
func _leads() -> bool:
	return lan == null or lan.host


func _may_restart() -> bool:
	return lan == null or lan.host and lan.running


# 1 player: full screen. 2: horizontal split by default, vertical on F2.
# 3: one wide view on top, two below. 4: 2x2.
func _apply_layout() -> void:
	if _view_root == null or players.is_empty():
		return
	var total: Vector2 = _view_root.size
	if total.x <= 0.0 or total.y <= 0.0:
		total = Vector2(get_viewport().size)
	var rects: Array[Rect2] = _layout_rects(total)
	var humans: Array[int] = _local_indices()
	for slot: int in range(humans.size()):
		var container: SubViewportContainer = players[humans[slot]].container
		var rect: Rect2 = rects[slot]
		players[humans[slot]].view_shape = (rect.size.y / total.y) / (rect.size.x / total.x) * 0.75
		# Native pixel size per view (worlds/render_view_scaler.gd); at a 1:1
		# window the container keeps owning the SubViewport size (stretch).
		ViewScaler.fit(container, players[humans[slot]].viewport, rect, ViewScaler.pixel_scale(get_viewport()))
	if _status_label != null:
		_status_label.position = Vector2(0, total.y - 34.0)
		_status_label.size = Vector2(total.x, 28.0)


func _layout_rects(total: Vector2) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var half_x: float = total.x * 0.5
	var half_y: float = total.y * 0.5
	match _local_indices().size():
		1:
			rects.append(Rect2(Vector2.ZERO, total))
		2:
			if vertical_split:
				rects.append(Rect2(Vector2.ZERO, Vector2(half_x, total.y)))
				rects.append(Rect2(Vector2(half_x, 0), Vector2(total.x - half_x, total.y)))
			else:
				rects.append(Rect2(Vector2.ZERO, Vector2(total.x, half_y)))
				rects.append(Rect2(Vector2(0, half_y), Vector2(total.x, total.y - half_y)))
		3:
			rects.append(Rect2(Vector2.ZERO, Vector2(total.x, half_y)))
			rects.append(Rect2(Vector2(0, half_y), Vector2(half_x, total.y - half_y)))
			rects.append(Rect2(Vector2(half_x, half_y), Vector2(total.x - half_x, total.y - half_y)))
		_:
			rects.append(Rect2(Vector2.ZERO, Vector2(half_x, half_y)))
			rects.append(Rect2(Vector2(half_x, 0), Vector2(total.x - half_x, half_y)))
			rects.append(Rect2(Vector2(0, half_y), Vector2(half_x, total.y - half_y)))
			rects.append(Rect2(Vector2(half_x, half_y), Vector2(total.x - half_x, total.y - half_y)))
	return rects


func _build_checkpoint_markers() -> void:
	for checkpoint: Dictionary in course_definition.checkpoints:
		var marker := Node3D.new()
		add_child(marker)
		marker.global_position = checkpoint.get("ground_position", checkpoint.position - Vector3.UP * 1.25)
		# Flatten the gate facing: the raw tangent is tilted on the climbs, and
		# an inclined gate would lean its posts over the road.
		var facing: Vector3 = checkpoint.plane_normal
		facing.y = 0.0
		if facing.length() < 0.001:
			facing = Vector3.FORWARD
		marker.look_at(marker.global_position + facing.normalized(), Vector3.UP)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.4, 0.6, 0.9)
		course_markers[checkpoint.id] = material
		for side: float in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(0.3, checkpoint.height, 0.3)
			post.mesh = box
			post.position = Vector3(side * checkpoint.width * 0.5, checkpoint.height * 0.5, 0)
			post.material_override = material
			marker.add_child(post)
		var label := Label3D.new()
		label.text = "Tor %d" % (course_definition.checkpoints.find(checkpoint) + 1)
		label.position = Vector3(0, checkpoint.height + 0.7, 0)
		label.font_size = 64
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		marker.add_child(label)
		var area := Area3D.new()
		area.collision_layer = 0
		area.collision_mask = 1
		marker.add_child(area)
		var shape := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = checkpoint.radius
		shape.shape = sphere
		shape.position.y = 1.0
		area.add_child(shape)
		area.body_entered.connect(_checkpoint_entered.bind(str(checkpoint.id)))
		area.body_exited.connect(_checkpoint_exited.bind(str(checkpoint.id)))


func _player_for_body(body: Node3D) -> int:
	for index: int in range(players.size()):
		if players[index].vehicle == body:
			return index
	return -1


func _checkpoint_entered(body: Node3D, checkpoint_id: String) -> void:
	if not ready_for_race:
		return
	var index: int = _player_for_body(body)
	if index >= 0:
		players[index].race.observe_checkpoint(checkpoint_id, true)


func _checkpoint_exited(body: Node3D, checkpoint_id: String) -> void:
	if not ready_for_race:
		return
	var index: int = _player_for_body(body)
	if index >= 0:
		players[index].race.observe_checkpoint(checkpoint_id, false)


# ----------------------------------------------------------------- simulation

func _physics_process(delta: float) -> void:
	if not ready_for_race:
		return
	if replay.time >= 0.0:
		_tick_replay(delta)
		return
	_assign_pads()
	if lan != null and not _lan_tick(delta):
		return
	for index: int in range(players.size()):
		var player: Dictionary = players[index]
		var vehicle = player.vehicle
		var current: Vector3 = vehicle.global_position
		_observe_motion(index, player.last_position, current)
		player.last_position = current
		player.race.tick(delta)
		var state: Dictionary = player.race.snapshot()
		var racing: bool = state.phase == "racing"
		if state.phase == "finished" and not player.finished:
			player.finished = true
			player.finish_time = float(state.elapsed_seconds)
			player.place = _next_place()
		if player.ai == null and (player.finished or is_demo()) and not player.get("asked_driver", false):
			player.asked_driver = true
			player.ai = _autopilot() if hud_kind() in ["race", "time"] else null
		racing = racing or player.finished and player.ai != null # the computer drives on (0x449640)
		vehicle.set_race_frozen(not racing or player.get("held", false))
		if player.human and not player.finished and not is_demo():
			player.look_back = _action_down(index, "drop")
			if racing:
				vehicle.set_raw_input(_player_input(index))
			if current.y < fall_limit_y:
				reset_player(index)
		elif player.ai == null:
			pass
		elif player.ai.source_rules and not player.get("ai_rests", true):
			player.ai_rests = true # thinks 30 times a second like the original
		else:
			player.ai_rests = false
			if player.ai.source_rules:
				player.ai.other_cars = players.filter(func(p): return p.index != index).map(func(p): return p.vehicle.global_position)
				player.ai.other_sizes = players.filter(func(p): return p.index != index).map(func(p): return p.vehicle.model_radius)
				player.ai.other_velocities = players.filter(func(p): return p.index != index).map(func(p): return p.vehicle.velocity)
				player.ai.gate = player.race.gate_ahead() if player.race.has_method("gate_ahead") else {}
				player.ai.pickups = weapons.pickups_for(index) if weapons != null else []
				player.ai.obstacles = _obstacles(index)
			var decision: Dictionary = player.ai.compute(vehicle, delta * (2.0 if player.ai.source_rules else 1.0), racing)
			if decision.get("reset", false):
				var pose: Transform3D = decision.transform
				vehicle.reset_motion(pose.origin, pose.basis.get_euler().y)
				player.last_position = pose.origin
			elif racing:
				vehicle.set_raw_input(int(decision.packed))
	if not _under_way and players[0].race.snapshot().phase != "countdown":
		_under_way = true
		_on_start()
	if weapons != null:
		weapons.tick(delta)
	_handle_global_keys()
	if not ready_for_race:
		return # Escape already left the scene this tick.
	_help_catch_up()
	if not is_demo():
		_update_huds()
	_worth = cameras.importance(players, weapons.states if weapons != null else [], standings()[0], delta)
	_keep_for_replay(delta)
	if is_demo():
		_tick_demo()
		return
	_watch_result(delta)
	_after_tick(delta)
	if lan != null:
		lan.send_state(delta)


func _keep_for_replay(delta: float) -> void:
	if players[0].race.snapshot().phase != "countdown" and not _result_shown:
		replay.record(players.map(func(p: Dictionary) -> Node3D: return p.vehicle), _worth, delta, weapons, get("mobiles"))


# True when the race goes on here: at the host, once everybody has loaded.
func _lan_tick(delta: float) -> bool:
	if lan.host:
		if lan.ready_to_go():
			return true
		_status_label.visible = true
		_status_label.text = "Warte auf die Mitspieler ..."
	else:
		players[lan.me].look_back = _action_down(lan.me, "drop")
		lan.say_input(_player_input(lan.me), _action_down(lan.me, "fire"), players[lan.me].look_back)
		if lan.show(delta):
			if not _under_way and players[0].race.snapshot().phase != "countdown":
				_under_way = true
				_on_start()
			_update_huds()
			_worth = cameras.importance(players, weapons.states if weapons != null else [], standings()[0], delta)
			_keep_for_replay(delta)
			_watch_result(delta)
			_shown_tick(delta)
	_handle_global_keys()
	return false


# Hook: who lies behind drives stronger.
func _help_catch_up() -> void:
	pass


# Hook: _after_tick of a computer that only shows the race.
func _shown_tick(_delta: float) -> void:
	pass


# What an opponent steers clear of besides cars: flying weapons and loose
# objects. A weapon has no model of its own, its size stays the 2^31 every object
# starts with (0x4A2E66), so the way never passes it.
func _obstacles(index: int) -> Array:
	var found: Array = weapons.flying_for(index).map(func(at): return {"position": at, "weapon": true, "size": 2147483648.0}) if weapons != null else []
	var mobiles: Variant = get("mobiles")
	if mobiles != null:
		found.append_array(mobiles.loose.map(func(entry): return {"position": entry.body.global_position, "weapon": false, "size": entry.size}))
	return found


# The replay runs until its end or a confirming key, then the result menu is back.
func _tick_replay(delta: float) -> void:
	var going: bool = replay.step(players.map(func(p: Dictionary) -> Node3D: return p.vehicle), delta)
	if going:
		_worth = replay.worth()
		_replay_shown(delta)
	var skip: bool = _any_button()
	if not going and _replay_ended() or skip and not _skip_down:
		_stop_replay()
	_skip_down = skip


# Hook: false when it goes on from the start.
func _replay_ended() -> bool:
	return true


func _stop_replay() -> void:
	replay.stop()
	_film_only(false)
	_open_result()


# Hook: what else of a car follows its movement (wheels, bricks, figures).
func _replay_shown(_delta: float) -> void:
	pass


func _start_replay() -> void:
	for player: Dictionary in players:
		player.vehicle.simulation_enabled = false
	cameras.clear()
	_film_only(true)
	_skip_down = true
	replay.start()


# The race is on: the second piece of music cuts in (0x40BDFB).
func _on_start() -> void:
	var music: Node = get_node_or_null("/root/Music")
	if music != null:
		music.go()


# Views without displays.
func _film_only(on: bool) -> void:
	for index: int in _local_indices():
		for part: Node in players[index].viewport.get_children():
			if part is Control and (part != players[index].hud or not RaceHud.available()):
				part.visible = not on


static func _any_button() -> bool:
	for key: int in [KEY_ENTER, KEY_SPACE, KEY_ESCAPE, KEY_BACKSPACE]:
		if Input.is_physical_key_pressed(key):
			return true
	for device: int in Input.get_connected_joypads():
		for button: int in [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_START]:
			if Input.is_joy_button_pressed(device, button):
				return true
	return false


# Demo run (original mode 8, started by the menu after 45 s without input): the
# computer drives every car, no display; any key, the finish or 60 s end it.
const DEMO_SECONDS: float = 60.0


func is_demo() -> bool:
	return bool(_race_config.get("demo", false))


func _tick_demo() -> void:
	var skip: bool = _any_button()
	if skip and not _skip_down or players[0].finished or players[0].race.snapshot().elapsed_seconds > DEMO_SECONDS:
		if return_to_main_menu().get("ok", false):
			ready_for_race = false
	_skip_down = skip


# Driver that takes a player's car over; null = it stops.
func _autopilot():
	var line = _ai_route()
	return null if line == null else AiDriver.new(line, ai_skill, float(_vehicle_tuning().max_forward_speed), 0.0)


# Hook for tracks with weapon pickups; the generated track has none.
func _build_weapons() -> void:
	pass


# Called once per physics tick after standings and HUD are updated.
func _after_tick(_delta: float) -> void:
	pass


func _process(delta: float) -> void:
	if ready_for_race:
		_update_cameras(delta)


# A slot keeps its device id for as long as that device stays connected, and
# a device never serves two slots. Taking the n-th entry of the connected list
# instead would hand player 1 player 2's pad the moment player 1 unplugs,
# which docs/SPLITSCREEN_DESIGN.md rules out.
func _assign_pads() -> void:
	var connected: Array = _connected_pads()
	var claimed: Dictionary = {}
	var own: Array[int] = _local_indices()
	for player: Dictionary in players:
		if not own.has(player.index):
			continue
		var device: int = int(player.pad_device)
		if device >= 0 and connected.has(device) and not claimed.has(device):
			claimed[device] = true
		else:
			# Only this slot is neutralised; the others keep their devices.
			player.pad_device = -1
	# Free slots first take the pad whose id equals their human ordinal
	# (controller 0 -> player 1, controller 1 -> player 2), then any free pad.
	var ordinal: int = -1
	for player: Dictionary in players:
		if not own.has(player.index):
			continue
		ordinal += 1
		if int(player.pad_device) < 0 and connected.has(ordinal) and not claimed.has(ordinal):
			claimed[ordinal] = true
			player.pad_device = ordinal
	for player: Dictionary in players:
		if not own.has(player.index) or int(player.pad_device) >= 0:
			continue
		for device: int in connected:
			if not claimed.has(device):
				claimed[device] = true
				player.pad_device = device
				break


# Test hook: verify_splitscreen_race.gd injects synthetic device ids here,
# since headless runs have no pads and Input cannot fake a connection.
var pad_override: Variant = null


func _connected_pads() -> Array:
	return Input.get_connected_joypads() if pad_override == null else pad_override


# Turbo (own notes turbo): byte 1 bit 4 calls up the tank. [A]
# keys and pad button: shared/player_settings.gd.


func _player_input(index: int) -> int:
	if _is_elsewhere(index):
		return lan.inputs[index].packed
	return _drive_input(index) | (_turbo_bit(index) << 8)


func _turbo_bit(index: int) -> int:
	return 0x10 if _action_down(index, "turbo") else 0


# Keys of a player at another computer; the own ones rest while the menu is open.
func _is_elsewhere(index: int) -> bool:
	return lan != null and (index != lan.me or _lan_menu_open())


func _lan_menu_open() -> bool:
	return lan != null and race_menu != null and race_menu.visible


func _action_down(index: int, action: String) -> bool:
	if _is_elsewhere(index):
		return lan.pressed(index, action)
	var device: int = int(players[index].pad_device)
	return PlayerSettings.key_down(index, action) or device >= 0 and Input.is_joy_button_pressed(device, PlayerSettings.of(index).pad[action])


func _drive_input(index: int) -> int:
	var keyboard: int = _keyboard_input(index)
	if keyboard != 0:
		return keyboard
	var sample: Dictionary = GamepadAdapter.poll_pad(players[index].pad_device, GAMEPAD_TUNING, _connected_pads(), PlayerSettings.of(index).pad)
	if not sample.get("valid", false) or not sample.get("connected", false):
		return 0
	return int(sample.get("packed_input", 0))


func _keyboard_input(index: int) -> int:
	var layout: Dictionary = PlayerSettings.of(index).keys
	var raw: int = 0
	if Input.is_physical_key_pressed(layout.forward):
		raw |= 4
	if Input.is_physical_key_pressed(layout.back):
		raw |= 1
	if Input.is_physical_key_pressed(layout.brake):
		raw |= 2
	var steer: int = 0
	if Input.is_physical_key_pressed(layout.left):
		steer += 127
	if Input.is_physical_key_pressed(layout.right):
		steer -= 127
	return (raw << 8) | ((steer & 255) << 16)


# ------------------------------------------------------------------ standings

func _gate_ground_position(gate_id: String) -> Vector3:
	for checkpoint: Dictionary in course_definition.checkpoints:
		if str(checkpoint.id) == gate_id:
			return checkpoint.ground_position
	return Vector3.ZERO


# Progress is gates passed overall; ties break on the distance still to run to
# the next gate. A finished player has no meaningful next gate, so that case is
# answered before the distance is ever formed.
func _race_progress(index: int) -> Dictionary:
	var player: Dictionary = players[index]
	var state: Dictionary = player.race.snapshot()
	var gates: int = course_definition.checkpoints.size()
	if state.phase == "finished":
		return {"finished": true, "passed": int(state.completed_laps) * gates,
			"remaining": 0.0, "finish_time": float(player.finish_time)}
	var passed: int = int(state.completed_laps) * gates + int(state.next_checkpoint_index)
	var remaining: float = player.vehicle.global_position.distance_to(_gate_ground_position(str(state.next_checkpoint_id)))
	return {"finished": false, "passed": passed, "remaining": remaining, "finish_time": 0.0}


func standings() -> Array[int]:
	var order: Array[int] = []
	for index: int in range(players.size()):
		order.append(index)
	order.sort_custom(_ahead_of)
	return order


func _ahead_of(a: int, b: int) -> bool:
	var first: Dictionary = _race_progress(a)
	var second: Dictionary = _race_progress(b)
	if first.finished != second.finished:
		return first.finished
	if first.finished:
		return first.finish_time < second.finish_time
	if first.passed != second.passed:
		return first.passed > second.passed
	return first.remaining < second.remaining


func place_of(index: int) -> int:
	return standings().find(index) + 1


func _format_time(seconds: float) -> String:
	var whole: int = int(seconds)
	return "%d:%02d,%d" % [whole / 60, whole % 60, int((seconds - float(whole)) * 10.0)]


func _next_place() -> int:
	var taken: int = 0
	for player: Dictionary in players:
		if player.finished and player.place > 0:
			taken += 1
	return taken + 1


# ---------------------------------------------------------------- controls

func _handle_global_keys() -> void:
	if _lan_menu_open(): # the race goes on behind it
		_menu_down = true # the key that closes the menu does not open it again
		return
	var restart_down: bool = Input.is_physical_key_pressed(KEY_F5)
	if restart_down and not _restart_down and _may_restart():
		restart_race()
	_restart_down = restart_down
	var layout_down: bool = Input.is_physical_key_pressed(KEY_F2)
	if layout_down and not _layout_down:
		vertical_split = not vertical_split
		_apply_layout()
	_layout_down = layout_down
	# Edge-triggered like F5/F2. Held down, this used to request a scene change
	# on every physics frame and then keep updating the dying scene.
	# Start on any connected pad behaves like Escape. [assumption] no original pad map.
	var menu_down: bool = Input.is_physical_key_pressed(KEY_ESCAPE)
	for device: int in Input.get_connected_joypads():
		menu_down = menu_down or Input.is_joy_button_pressed(device, JOY_BUTTON_START)
	if menu_down and not _menu_down:
		_menu_down = true
		open_pause()
		return
	_menu_down = menu_down
	# Per-player unstick: each human slot resets only its own car.
	const RESET_KEYS: Array[int] = [KEY_1, KEY_2, KEY_3, KEY_4]
	var own: Array[int] = _local_indices()
	for slot: int in range(own.size()):
		var down: bool = Input.is_physical_key_pressed(RESET_KEYS[slot])
		if down and not _reset_down[slot]:
			if _leads():
				reset_player(own[slot])
			else:
				lan.say_reset()
		_reset_down[slot] = down


func reset_player(index: int, line_index: int = -1) -> Dictionary:
	if not ready_for_race or index < 0 or index >= players.size():
		return {"valid": false, "error": "player index out of range"}
	var player: Dictionary = players[index]
	var pose: Transform3D = player.spawn
	# With a driving line, put the car back where it was on the course rather
	# than on the grid, so unsticking never costs a whole lap.
	var line = _ai_route()
	if line != null and player.race.snapshot().phase == "racing":
		var nearest: int = line.drivable_index(line_index if line_index >= 0 else line.nearest_index(player.vehicle.global_position))
		var tangent: Vector3 = Vector3(line.tangents[nearest].x, 0.0, line.tangents[nearest].z)
		if tangent.length() > 0.001:
			pose = Transform3D(Basis.looking_at(tangent.normalized(), Vector3.UP), line.centerline[nearest] + Vector3.UP * 1.0)
	player.last_position = pose.origin
	return player.vehicle.reset_motion(pose.origin, pose.basis.get_euler().y)


func restart_race() -> Dictionary:
	if not ready_for_race:
		return {"valid": false, "error": "splitscreen not ready"}
	if lan != null:
		if race_menu != null:
			race_menu.close()
		if lan.host:
			lan.say_restart()
	for player: Dictionary in players:
		player.vehicle.set_race_frozen(false)
		player.vehicle.make_whole()
		var spawn: Transform3D = player.spawn
		player.vehicle.reset_motion(spawn.origin, spawn.basis.get_euler().y)
		player.last_position = spawn.origin
		var reset: Dictionary = player.race.reset()
		if not reset.get("valid", false):
			return reset
		player.finished = false
		player.finish_time = 0.0
		player.place = 0
		player.erase("safe_index")
		player.erase("line_points")
		player.vehicle.simulation_enabled = true
		player.asked_driver = false
		if player.human and not is_demo():
			player.ai = null
		elif player.ai != null:
			player.ai.restart()
	if weapons != null:
		weapons.reset()
	_result_shown = false
	_result_wait = -1.0
	if replay.time >= 0.0: # the host starts again while this one still watches
		_film_only(false)
	replay.clear()
	cameras.clear()
	_under_way = false
	_start_music()
	return {"valid": true, "error": ""}


# ----------------------------------------------------------- pause / result
# Original pause menu 0x23 and result menu 0x29 (ui/race_menu_overlay.gd).
const RaceMenu = preload("res://ui/race_menu_overlay.gd")
const LoadingScreen = preload("res://ui/loading_screen.gd")
const RESULT_DELAY: float = 5.0 # [O] 0x40C235, filmed from beside the track
var race_menu = null
var _result_wait: float = -1.0
var _result_shown: bool = false


func _race_menu():
	if race_menu == null:
		race_menu = RaceMenu.new()
		add_child(race_menu)
		race_menu.chosen.connect(_on_race_menu)
	return race_menu


# Mode for the quit text; subclasses with league/battle/bonus override.
func _menu_mode() -> String:
	return "race"


func _can_restart() -> bool:
	return true


func _in_adventure() -> bool:
	return false


# Whether the result menu offers "Explore" (adventure outside Sandy Bay).
func _explorable_after() -> bool:
	return false


# Whether the pause menu offers "Explore" (foyer).
func _can_explore() -> bool:
	return false


func _start_explore() -> void:
	pass


# Whether the result menu offers "Next Race" (league).
func _has_next_race() -> bool:
	return false


func _next_race() -> void:
	pass


# Result menu heading (0x29: END_OF_RACE / END_OF_BTLE / league score) and
# extra lines (league score board).
func _result_heading() -> String:
	return "END_OF_RACE"


func _result_lines() -> Array:
	return []


# Award choice after a won adventure bonus game (overridden by world races).
func _award_due() -> bool:
	return false


func _on_award(_kind: String) -> void:
	pass


func open_pause() -> void:
	_race_menu().open_pause(_menu_mode(), _can_restart() and _may_restart(), _can_explore())
	get_tree().paused = lan == null


func _on_guide(_world: int) -> void:
	pass


func _on_race_menu(action: String) -> void:
	race_menu.close()
	get_tree().paused = false
	if action.begins_with("award_"):
		_on_award(action.substr(6))
		_open_result(false)
		return
	if action.begins_with("guide_"):
		_on_guide(int(action.substr(6)))
		return
	match action:
		"restart", "play_again":
			restart_race()
		"replay":
			_start_replay()
		"explore":
			_start_explore()
		"leave":
			_to_main_menu()
		"next_race":
			_result_shown = false
			_result_wait = -1.0
			_next_race()
		"quit", "continue":
			if lan != null and lan.host:
				ready_for_race = false
				lan.session.to_lobby()
				return
			if lan != null:
				lan.session.leave()
			if return_to_main_menu().get("ok", false):
				ready_for_race = false


func _watch_result(delta: float) -> void:
	if _result_shown or not _everyone_home():
		return
	if _result_wait < 0.0:
		_result_wait = RESULT_DELAY
	_result_wait -= delta
	if _result_wait <= 0.0:
		_result_shown = true
		if not _win_film():
			_show_result()


func _show_result() -> void:
	if _award_due():
		_race_menu().open_award()
	else:
		_open_result()


# Hook: a film between the race and its result, calls _show_result at its end.
func _win_film() -> bool:
	return false


# The action replay is offered except after a battle or a bonus game (0x4B9280).
func _open_result(next: bool = _has_next_race()) -> void:
	var lines: Array = _result_lines()
	if hud_kind() == "race" and _view_count() == 1 and (lan != null or lines.is_empty()): # the display makes way for the menu
		var own: Dictionary = players[_local_indices()[0]]
		lines = ["Platz %d   %s" % [own.place, _format_time(float(own.finish_time))]] + lines
	if not _leads():
		lines.append("Der Gastgeber entscheidet, wie es weitergeht.")
	_race_menu().open_result(next, _result_heading(), lines, replay.length() > 0.0 and hud_kind() not in ["battle", "bonus"],
		_in_adventure(), _explorable_after())
	if not _leads(): # everybody watches the replay for themselves, the rest is the host's
		race_menu.entries = race_menu.entries.filter(func(e: Dictionary) -> bool: return e.action in ["replay", "continue"])


func return_to_main_menu() -> Dictionary:
	return _to_main_menu()


func _to_main_menu() -> Dictionary:
	get_tree().paused = false
	ready_for_race = false
	if not ResourceLoader.exists(MAIN_MENU_SCENE_PATH):
		return {"ok": false, "error": "main menu scene missing"}
	# Splitscreen comes back to the splitscreen menu (ui/original_menu.gd _restore_return_point).
	if player_count >= 2:
		get_tree().root.set_meta(&"lr2_menu_return", {"screen": "two_player" if not _race_config.has("lan") else "lan", "humans": 2})
	var next: String = MAIN_MENU_SCENE_PATH
	if _race_config.has("test_car"): # back into the car builder
		get_tree().root.set_meta(&"lr2_builder_car", _race_config.test_car)
		next = "res://ui/car_builder.tscn"
	var changed: int = get_tree().change_scene_to_file(next)
	return {"ok": changed == OK, "error": "" if changed == OK else "scene change failed"}


# ------------------------------------------------------------------ cameras/HUD

# Original chase camera (0x449750 with the values of 0x443C00): looks at a point
# 3 above the car from 5 behind it, 8 while the turbo burns, and follows 0.04 of
# the way per step, faster when the car rolls backwards. Looking behind turns the
# view round on the spot. On foot 6 (0x450E40). Half the distance high, in split
# screens 0.7 of that (0x449AC1).
const VIEW_LIFT: float = 3.0
const KeyCodes = preload("res://ui/key_codes.gd")


# Upright angle of a view: its longer side spans 90 degrees (0x4BA3B0). shape =
# height by width on the original's 4:3 screen; [A] wider screens show more at
# the sides instead of less above.
static func view_angle(shape: float, across: float = 90.0) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(across * 0.5)) * minf(shape, 1.0)))


# View from above (0x449797): 24 and more with the speed over the car, a little
# ahead of it, the top of the picture always to the same side of the world. Not
# under a roof ([A] felt upwards, the original asks its tunnel areas).
func _overhead(player: Dictionary, vehicle: Node3D, camera: Camera3D, delta: float) -> bool:
	var world: int = call("_world_number") if has_method("_world_number") else 0
	var car: Vector3 = vehicle.global_position
	var height: float = vehicle.velocity.length() * 2.23741 * 0.4 + 24.0
	if world == 2:
		height = minf(height, 32.0)
	var way := PhysicsRayQueryParameters3D.create(car + Vector3.UP * 1.5, car + Vector3.UP * height)
	way.exclude = players.map(func(p: Dictionary) -> RID: return p.vehicle.get_rid())
	var free: bool = vehicle.ride_up().y > 0.9 and get_world_3d().direct_space_state.intersect_ray(way).is_empty()
	var above: bool = player.get("above", false)
	player.above_wait = float(player.get("above_wait", 0.0)) + delta * 30.0 if free != above else 0.0
	var fresh: bool = player.above_wait >= 5.0
	if fresh:
		above = free
		player.above = free
		player.above_wait = 0.0
	if not above:
		return false
	var ahead: Vector3 = -vehicle.global_basis.z * Vector3(0.5, 0.0, 0.66666) * height * (1.0 if _view_count() == 1 else 0.5)
	var eye: Vector3 = car + Vector3.UP * height + (-ahead if player.get("look_back", false) else ahead)
	var top := Vector3.LEFT if world == 0 or hud_kind() in ["battle", "bonus"] else Vector3.RIGHT if world == 3 else Vector3.FORWARD
	camera.global_transform = Transform3D(Basis(top.cross(Vector3.UP), top, Vector3.UP), eye if fresh else camera.global_position.lerp(eye, 1.0 - pow(0.9, delta * 30.0)))
	return true


func _update_cameras(delta: float) -> void:
	var filmed: bool = replay.time >= 0.0 or is_demo() or _everyone_home() and not _result_shown
	for index: int in _local_indices():
		var player: Dictionary = players[index]
		var vehicle = player.vehicle
		var camera: Camera3D = player.camera
		if filmed and _worth.size() == players.size():
			var angle: float = cameras.film(index, index, _worth, players.map(func(p: Dictionary) -> Node3D: return p.vehicle), camera, delta)
			camera.fov = view_angle(float(player.get("view_shape", 0.75)), angle)
			continue
		var across: float = 90.0
		if KeyCodes.on(KeyCodes.WIDE) and not KeyCodes.on(KeyCodes.OVERHEAD):
			across = lerpf(float(player.get("across", 90.0)), 90.0 + 50.0 * minf(vehicle.velocity.length() * 2.23741 / 130.0, 1.0), 1.0 - pow(0.75, delta * 30.0))
		player.across = across
		camera.fov = view_angle(float(player.get("view_shape", 0.75)), across)
		if KeyCodes.on(KeyCodes.OVERHEAD) and _overhead(player, vehicle, camera, delta):
			continue
		var up: Vector3 = vehicle.ride_up()
		var forward: Vector3 = -vehicle.global_basis.z
		forward = (forward - up * forward.dot(up)).normalized()
		var target: Vector3 = vehicle.global_position + up * VIEW_LIFT
		var drill: Node3D = weapons.ridden(index) if weapons != null and weapons.has_method("ridden") else null
		if drill != null:
			camera.look_at_from_position(drill.global_position + drill.global_basis.z * 2.0, drill.global_position - drill.global_basis.z * 10.0, up)
			continue
		if player.get("look_back", false):
			camera.look_at_from_position(target, target - forward * 10.0, up)
			continue
		var wanted: float = 6.0 if vehicle.on_foot else 8.0 if vehicle.turbo_strength > 0.0 else 5.0
		var distance: float = float(player.get("view_distance", wanted))
		distance = move_toward(distance, wanted, (10.0 if distance < wanted else 3.0) * delta)
		player.view_distance = distance
		var height: float = distance * (0.5 if _view_count() == 1 else 0.35)
		if player.race.snapshot().phase == "countdown":
			distance *= 1.5
			height = 0.0
		var follow: float = 0.04 + clampf(-vehicle.velocity.dot(forward) * 0.01, 0.0, 0.4)
		var eye: Vector3 = camera.global_position.lerp(target - forward * distance + up * height, 1.0 - pow(1.0 - follow, delta * 30.0))
		eye = target + (eye - target).limit_length(distance * 1.5)
		if eye.distance_squared_to(target) > 0.01:
			var steep: bool = absf((target - eye).normalized().dot(up)) >= 0.99
			camera.look_at_from_position(eye, target, forward if steep else up)
		else:
			camera.global_position = eye


func _everyone_home() -> bool:
	for index: int in _human_indices():
		if not players[index].finished:
			return false
	return true


func _update_huds() -> void:
	var order: Array[int] = standings()
	var everyone_home: bool = _everyone_home()
	for index: int in _local_indices():
		var player: Dictionary = players[index]
		var state: Dictionary = player.race.snapshot()
		var lines: PackedStringArray = PackedStringArray()
		lines.append("%s  [%s]" % [player.name, _control_label(index)])
		match state.phase:
			"countdown":
				lines.append("Start in %.1f" % float(state.countdown_remaining_seconds))
			"racing":
				if _can_restart() and not bool(_race_config.get("bonus", false)): # neither has places or laps
					lines.append("Platz %d / %d   Runde %d / %d" % [
						order.find(index) + 1, players.size(),
						mini(int(state.completed_laps) + 1, race_laps), race_laps])
				lines.append("Zeit %s   Tempo %.0f" % [
					_format_time(float(state.elapsed_seconds)),
					Vector3(player.vehicle.velocity.x, 0.0, player.vehicle.velocity.z).length()])
			"finished":
				lines.append("Platz %d   %s" % [player.place, _format_time(float(player.finish_time))])
			_:
				lines.append(str(state.phase))
		if weapons != null:
			lines.append(weapons.hud_line(index))
		player.hud.text = "\n".join(lines)
		player.hud.add_theme_color_override("font_color", player.color)
		player.banner.text = _banner_text(index, state, order, everyone_home)
		player.banner.visible = player.hud.visible or state.phase != "finished" or hud_kind() != "race" # there the display shows the result
		player.banner.add_theme_color_override("font_color",
			Color.WHITE if everyone_home else player.color)
	if _status_label != null:
		_status_label.visible = players[0].race.snapshot().phase == "countdown" or not RaceHud.available()
		_status_label.text = "F5 Neustart   F2 Ansicht wechseln   1-%d Auto freisetzen   Esc Menue" % _human_indices().size() if lan == null else "1 Auto freisetzen   Esc Menue"


# ------------------------------------------------------------------ what the
# display of a view (ui/race_hud.gd, ui/guide_arrow.gd) asks for.

# "race", "time" (time attack), "battle", "bonus" or "free".
func hud_kind() -> String:
	return "race"


func hud_record() -> Dictionary:
	return {}


# Three corners of the track map, x and z.
func map_corners() -> Array:
	return []


# {position, normal, radius} the arrow points at, {} = no arrow.
func guide_target(_index: int) -> Dictionary:
	return {}


func _banner_text(index: int, state: Dictionary, order: Array[int], everyone_home: bool) -> String:
	if everyone_home:
		var lines: PackedStringArray = PackedStringArray(["ZIEL"])
		for place: int in range(order.size()):
			var other: Dictionary = players[order[place]]
			# Opponents still on course when the last human finishes have no
			# finishing time yet; every recorded time is shown as it is.
			var has_time: bool = other.finished or float(other.finish_time) > 0.0
			var time_text: String = _format_time(float(other.finish_time)) if has_time else "unterwegs"
			lines.append("%d.  %s   %s" % [place + 1, other.name, time_text])
		return "\n".join(lines)
	match state.phase:
		"countdown":
			return str(maxi(int(ceil(float(state.countdown_remaining_seconds))), 1))
		"racing":
			if float(state.elapsed_seconds) <= START_SIGNAL_SECONDS:
				return "LOS!"
			return ""
		"finished":
			return "PLATZ %d" % players[index].place
	return ""


func _control_label(index: int) -> String:
	if players[index].pad_device >= 0:
		return "Controller %d" % (int(players[index].pad_device) + 1)
	return PlayerSettings.drive_label(index)


# [A] strength and length of the shake; the player's setting scales it.
func _rumble(index: int, strength: float) -> void:
	if players[index].human and players[index].pad_device >= 0:
		var s: float = clampf(strength, 0.0, 1.0) * PlayerSettings.of(index).vibration / PlayerSettings.VIBRATION_STEPS
		if s > 0.0:
			Input.start_joy_vibration(players[index].pad_device, s * 0.6, s, 0.25)


func _fail(message: String) -> void:
	ready_for_race = false
	startup_error = message
	if _status_label != null:
		_status_label.text = "%s konnte nicht starten:\n%s" % [_track_label(), message]
	push_error(message)
	if lan != null:
		lan.failed(message)
