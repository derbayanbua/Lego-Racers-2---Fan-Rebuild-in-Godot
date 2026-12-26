# Interactive integration harness. Synthetic handling, source-derived heights.
# This is a Phase2 driving experiment, not a complete race or original vehicle.
extends Node3D
const MAIN_MENU_SCENE_PATH: String = "res://ui/main_menu.tscn"
const PREVIEW_LAUNCH_CONTEXT_META: StringName = &"lr2_preview_launch_context"
const MENU_RETURN_STATE_META: StringName = &"lr2_menu_return_state"
const MENU_RETURN_SLOT_META: StringName = &"lr2_menu_return_slot"
const VehicleBody = preload("res://vehicles/reference_vehicle_body.gd")
const SandyWorld = preload("res://worlds/sandy_preview_world.gd")
const SourceMapOverlay = preload("res://ui/source_map_overlay.gd")
var source_map_overlay: Control
const SandyAmbient = preload("res://worlds/sandy_track2_ambient.gd")
const SandyGravity = preload("res://worlds/sandy_world_gravity.gd")
var source_gravity_report: Dictionary = {}
const SandyHazards = preload("res://worlds/sandy_track2_hazards.gd")
var source_hazard_query: RefCounted
var source_hazard_report: Dictionary = {}
var source_hazard_contact: Dictionary = {}
var source_hazard_recovery_profile: Dictionary = {}
var source_hazard_last_recovery: Dictionary = {}
var source_hazard_recovery_count: int = 0
var source_ambient_report: Dictionary = {}
var preview_environment: Environment
const SharedPool = preload("res://gameplay/items/shared_item_pool.gd")
const ItemRuntime = preload("res://gameplay/items/rebuild_item_runtime.gd")
const ItemFixture = preload("res://worlds/item_effect_fixture.gd")
const NativeItemSource = preload("res://assets/native_item_source.gd")
const NativeItemAudioMonitor = preload("res://gameplay/native_item_audio_monitor.gd")
const CarFeedbackAudioMonitor = preload("res://audio/source_car_feedback_audio_monitor.gd")
var car_feedback_audio_monitor: Node
const Session = preload("res://gameplay/reference_session.gd")
const RaceSession = preload("res://gameplay/race/godot_race_session.gd")
const RebuildTrack2Objective = preload("res://gameplay/race/rebuild_track2_objective.gd")
const Track2ObjectiveGuide = preload("res://gameplay/race/track2_objective_guide.gd")
const PreviewCourse = preload("res://worlds/preview_course.gd")
const ProfileStoreClass = preload("res://progression/profile_store.gd")
const PreviewAudioBank = preload("res://audio/preview_audio_bank.gd")
const PreviewImageBank = preload("res://assets/preview_image_bank.gd")
const SourceRegionView = preload("res://gameplay/source_region_view.gd")
const MipSourcePanel = preload("res://gameplay/mip_source_panel.gd")
const SourceModelView = preload("res://gameplay/source_model_view.gd")
const SandyTrack2Preview = preload("res://gameplay/sandy_track2_preview.gd")
const GamepadAdapter = preload("res://vehicles/gamepad_input_adapter.gd")
const OriginalTextureCorpus = preload("res://assets/original_texture_corpus.gd")

var world
var vehicle
var camera: Camera3D
var hud: Label
var session
var shared_pool
var ready_for_drive: bool = false
var automated_input: bool = false
var automated_packed: int = 4 << 8
var spawn_transform: Transform3D
var race_spawn_transform: Transform3D
var startup_error: String = ""
var held_item: Dictionary = {}
var item_runtime: RefCounted
var item_fixture: Node3D
var item_fixture_enabled: bool = false
var native_item_mode: bool = false
var native_item_type: int = 6
var _native_broadcast_down: bool = false
var _native_owner_motion_down: bool = false
var _companion_item_down: bool = false
var native_item_source: Dictionary = {}
var native_item_audio_monitor: Node
var item_fixture_pickup: Vector3
var item_feedback: String = ""
var _fixture_down: bool = false
var _native_fixture_down: bool = false
var _item_fixture_generation: int = 0
var _fire_down: bool = false
var _item_down: bool = false
var _release_down: bool = false
var _repair_down: bool = false
var _reset_down: bool = false
var _start_down: bool = false
var race
var race_active: bool = false
var race_countdown_seconds: float = 3.0
var race_laps: int = 2
var course_definition: Dictionary = {}
var course_markers: Dictionary = {}
var course_marker_nodes: Array[Node3D] = []
var _race_finish_cleaned: bool = false
var persistence_enabled: bool = true
var profile_root: String = "res://work/profiles"
var profile_store
var profile: Dictionary = {}
var profile_writable: bool = true
var profile_message: String = ""
var audio_bank
var audio_enabled: bool = false
var audio_message: String = "Audio-Vorschau aus"
var _save_down: bool = false
var _load_down: bool = false
var _audio_down: bool = false
var _recovery_down: bool = false
var _next_audio_down: bool = false
var image_bank
var image_catalog: Array = []
var image_index: int = -1
var image_page: int = 0
var image_panel: PanelContainer
var image_label: Label
var image_view: TextureRect
var _image_down: bool = false
var _image_next_down: bool = false
var _image_previous_down: bool = false
var original_texture_panel: PanelContainer
var original_texture_search: LineEdit
var original_texture_label: Label
var original_texture_view: TextureRect
var original_texture_sources: Array[Dictionary] = []
var original_texture_matches: Array[Dictionary] = []
var original_texture_index: int = -1
var original_texture_level: int = 0
var original_texture_active: bool = false
var _original_texture_down: bool = false
var _original_texture_previous_down: bool = false
var _original_texture_next_down: bool = false
var _original_texture_level_down: bool = false
var _original_texture_level_up: bool = false
var _original_texture_escape_down: bool = false
var _original_texture_restore_frozen: bool = false
var source_view
var source_view_active: bool = false
var mip_panel
var _mip_source_down: bool = false
var _mip_level_down: bool = false
var _source_view_down: bool = false
var _source_restore_frozen: bool = false
var model_view
var model_view_active: bool = false
var _model_view_down: bool = false
var _model_restore_frozen: bool = false
var _model_next_down: bool = false
var _model_mesh_down: bool = false
var _model_triangle_down: bool = false
var source_track2_view
var source_track2_objective
var source_track2_guide
var start_source_track2_on_launch: bool = false
var track2_only_launch: bool = false
var source_track2_active: bool = false
var source_track2_start_transform: Transform3D
var source_track2_saved_transform: Transform3D
var _track2_startup_pending: bool = false
var _source_track2_previous_position: Vector3 = Vector3.ZERO
var _source_track2_down: bool = false
var _source_track2_world_colliders: Array[Dictionary] = []
var _source_track2_saved_floor_block_on_wall: bool = true
var _source_track2_return_collision_policy_active: bool = false
var gamepad_connected: bool = false
var gamepad_device_id: int = -1
var gamepad_tuning: Dictionary = {"steer_deadzone":0.18,"trigger_deadzone":0.08,"activation_threshold":0.15,"steering_sign":-1}
var menu_return_state: int = 2
var menu_return_slot: int = 0
var _returning_to_menu: bool = false
var menu_return_button: Button

func _ready() -> void:
 var launch_context: Variant = get_tree().root.get_meta(PREVIEW_LAUNCH_CONTEXT_META,{})
 if launch_context is Dictionary:
  menu_return_state = int(launch_context.get("return_state",2))
  menu_return_slot = int(launch_context.get("return_slot",0))
  persistence_enabled = bool(launch_context.get("persistence_enabled",true))
  start_source_track2_on_launch = bool(launch_context.get("start_source_track2",false))
  track2_only_launch = start_source_track2_on_launch
  get_tree().root.remove_meta(PREVIEW_LAUNCH_CONTEXT_META)
 var layer := CanvasLayer.new()
 add_child(layer)
 hud = Label.new()
 hud.position = Vector2(24,20)
 hud.add_theme_font_size_override("font_size",22)
 layer.add_child(hud)
 source_map_overlay = SourceMapOverlay.new()
 layer.add_child(source_map_overlay)
 hud.text = "Phase 2 – Fahrversuch wird geladen ..."
 _setup_menu_return_button(layer)
 world = SandyWorld.new() if not track2_only_launch else Node3D.new()
 world.name = "SyntheticPreviewWorld" if not track2_only_launch else "UnusedSyntheticWorld"
 add_child(world)
 if track2_only_launch:
  # The menu's Track 2 route loads its own source terrain from the external world cache.
  # Do not make that route depend on the unrelated synthetic-course fixture, which is
  # intentionally excluded from standalone exports.
  spawn_transform = Transform3D.IDENTITY
  race_spawn_transform = spawn_transform
 else:
  var loaded: Dictionary = world.load_terrain()
  if not loaded.get("ok",false):
   _fail(loaded.get("error","Terrain konnte nicht geladen werden"))
   return
  var course = PreviewCourse.new()
  add_child(course)
  course_definition = await course.build_course(world)
  if not course_definition.get("ok",false):
   _fail(course_definition.get("error","Testkurs konnte nicht erzeugt werden"))
   return
  var spawn: Dictionary = await world.resolve_spawn({"normalized_xz":Vector2(0.5,0.5),"clearance":1.2,"edge_margin":3.0,"min_floor_normal_y":0.35,"physics_frames":2})
  if not spawn.get("ok",false):
   _fail(spawn.get("error","Spawn konnte nicht ermittelt werden"))
   return
  spawn_transform = spawn.transform
 vehicle = VehicleBody.new()
 add_child(vehicle)
 var source := {"steer_scale_198":2.0,"drive_gain_1a4":0.001,"brake_scale_1a8":3.0,"surface_factor":0.0,"profile_factor":1.0,"owner_scalar_194":0.0,"car_scalar_218":0.0}
 # All these values belong to this experimental adapter, not original tuning.
 var tuning := {"drive_to_acceleration":0.025,"brake_to_deceleration":6.0,"coast_deceleration":2.0,"max_forward_speed":12.0,"max_reverse_speed":5.0,"steer_to_yaw_rate":1.5,"steer_reference_speed":4.0,"gravity":22.0,"floor_snap_length":0.6,"body_size":Vector3(1.4,0.8,2.1),"source_speed_factor":1.0,"source_delta_factor":1.0}
 var configured: Dictionary = vehicle.configure(source,tuning)
 if not configured.get("valid",false):
  _fail(configured.get("error","Fahrzeugkonfiguration fehlgeschlagen"))
  return
 vehicle.global_transform = spawn_transform
 _add_vehicle_visual()
 shared_pool = SharedPool.new([{"type":4,"state":0},{"type":4,"state":0}])
 session = Session.new(15.0,3.0,0.0,[1,1,4],2)
 camera = Camera3D.new()
 add_child(camera)
 camera.current = true
 camera.far = 500.0
 var environment := WorldEnvironment.new()
 var settings := Environment.new()
 settings.background_mode = Environment.BG_COLOR
 settings.background_color = Color(0.12,0.17,0.23)
 settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
 settings.ambient_light_color = Color.WHITE
 settings.ambient_light_energy = 0.6
 preview_environment = settings
 environment.environment = settings
 add_child(environment)

 race = RaceSession.new()
 if not track2_only_launch:
  var checkpoint_ids: Array = []
  for checkpoint: Dictionary in course_definition.checkpoints:
   checkpoint_ids.append(checkpoint.id)
  var race_config: Dictionary = race.configure({"countdown_seconds":race_countdown_seconds,"laps":race_laps,"ordered_ids":checkpoint_ids})
  if not race_config.get("valid",false):
   _fail(race_config.get("error","Rennablauf konnte nicht konfiguriert werden"))
   return
  race_spawn_transform = course_definition.spawn_transform
  _build_checkpoint_markers()
 profile_store = ProfileStoreClass.new()
 var initial_profile: Dictionary = profile_store.default_profile("local_preview")
 if not initial_profile.get("valid",false):
  _fail(initial_profile.get("error","Profil konnte nicht angelegt werden"))
  return
 profile = initial_profile.profile
 if persistence_enabled:
  var profile_config: Dictionary = profile_store.configure(profile_root)
  if profile_config.get("valid",false):
   load_profile_now()
  else:
   profile_writable = false
   profile_message = "Profilspeicherung nicht verfügbar"
 else:
  profile_message = "Profil nur für diesen Test"
 audio_bank = PreviewAudioBank.new()
 add_child(audio_bank)
 var audio_loaded: Dictionary = audio_bank.load_bank()
 if not audio_loaded.get("ok",false):
  audio_message = "Audio-Vorschau nicht verfügbar"
 image_bank = PreviewImageBank.new()
 var images: Dictionary = image_bank.load_bank()
 if images.get("ok",false):
  image_catalog = images.catalog
 _setup_original_image_panel()
 _setup_original_texture_panel()
 mip_panel = MipSourcePanel.new()
 add_child(mip_panel)
 ready_for_drive = true
 _update_camera(1.0)
 if start_source_track2_on_launch:
  _track2_startup_pending = true
  var track2_launch: Dictionary = await toggle_source_track2()
  _track2_startup_pending = false
  if not track2_launch.get("ok",false):
   _fail(str(track2_launch.get("error","Track 2 konnte nicht geöffnet werden")))

func _add_vehicle_visual() -> void:
 var body_mesh := MeshInstance3D.new()
 var box := BoxMesh.new()
 box.size = Vector3(1.4,0.65,2.1)
 body_mesh.mesh = box
 var paint := StandardMaterial3D.new()
 paint.albedo_color = Color(0.95,0.5,0.08)
 body_mesh.material_override = paint
 vehicle.add_child(body_mesh)
 var nose := MeshInstance3D.new()
 var nose_box := BoxMesh.new()
 nose_box.size = Vector3(0.9,0.15,0.2)
 nose.mesh = nose_box
 nose.position = Vector3(0,0.4,-0.8)
 var front := StandardMaterial3D.new()
 front.albedo_color = Color(1,1,0.8)
 nose.material_override = front
 vehicle.add_child(nose)

func _update_source_hazard_contact() -> void:
 if source_track2_active and source_hazard_report.get("ok",false):
  # [D] Identity XYZ/initial-anchor projection; no dynamic anchor tracking or HP rule.
  source_hazard_contact = source_hazard_query.query_source_point(vehicle.global_position)
  if source_hazard_contact.get("hit",false) and source_hazard_recovery_profile.get("ok",false):
   source_hazard_last_recovery = source_hazard_query.recover_hazard_contact(vehicle.global_position)
   if source_hazard_last_recovery.get("accepted",false):
    # Source setters change pose only. Keep velocity, input and objective state.
    vehicle.global_transform = Transform3D(Basis(source_hazard_last_recovery.source_quaternion),source_hazard_last_recovery.source_position)
    _source_track2_previous_position = vehicle.global_position # [D] Ignore artificial checkpoint sweep.
    source_hazard_recovery_count += 1

func _physics_process(delta: float) -> void:
 if not ready_for_drive or _track2_startup_pending:
  return
 _update_source_hazard_contact()
 if not automated_input:
  var model_down: bool = Input.is_physical_key_pressed(KEY_K)
  if model_down and not _model_view_down:
   toggle_source_model_preview()
  _model_view_down = model_down
  var next_model_down: bool = Input.is_physical_key_pressed(KEY_L)
  if model_view_active and next_model_down and not _model_next_down:
   model_view.cycle_model()
  _model_next_down = next_model_down
  var mesh_down: bool = Input.is_physical_key_pressed(KEY_U)
  if model_view_active and mesh_down and not _model_mesh_down:
   model_view.cycle_source_mesh()
  _model_mesh_down = mesh_down
  var triangle_down: bool = Input.is_physical_key_pressed(KEY_H)
  if model_view_active and triangle_down and not _model_triangle_down:
   model_view.pick_source_triangle()
  _model_triangle_down = triangle_down
  var source_down: bool = Input.is_physical_key_pressed(KEY_V)
  if source_down and not _source_view_down:
   toggle_source_region_preview()
  _source_view_down = source_down
  var source_track2_down: bool = Input.is_physical_key_pressed(KEY_F4)
  if source_track2_down and not _source_track2_down:
   if track2_only_launch and source_track2_active:
    var menu_result: Dictionary = return_to_main_menu()
    if menu_result.get("ok",false):
     return
   else:
    toggle_source_track2()
  _source_track2_down = source_track2_down
  var original_texture_down := Input.is_physical_key_pressed(KEY_Y)
  if original_texture_down and not _original_texture_down:
   toggle_original_texture_browser()
  _original_texture_down = original_texture_down
  if original_texture_active:
   var previous_source := Input.is_physical_key_pressed(KEY_LEFT)
   var next_source := Input.is_physical_key_pressed(KEY_RIGHT)
   var previous_level := Input.is_physical_key_pressed(KEY_DOWN)
   var next_level := Input.is_physical_key_pressed(KEY_UP)
   var close_browser := Input.is_physical_key_pressed(KEY_ESCAPE)
   if not original_texture_search.has_focus():
    if previous_source and not _original_texture_previous_down: cycle_original_texture_source(-1)
    if next_source and not _original_texture_next_down: cycle_original_texture_source(1)
    if previous_level and not _original_texture_level_down: cycle_original_texture_level(-1)
    if next_level and not _original_texture_level_up: cycle_original_texture_level(1)
   if close_browser and not _original_texture_escape_down: toggle_original_texture_browser(false)
   _original_texture_previous_down = previous_source
   _original_texture_next_down = next_source
   _original_texture_level_down = previous_level
   _original_texture_level_up = next_level
   _original_texture_escape_down = close_browser
   return
 if source_view_active or model_view_active:
  return
 if race_active and not source_track2_active:
  race.tick(delta)
  _sync_race_freeze()
 if source_track2_active and source_track2_objective != null:
  var source_objective_state: Dictionary = source_track2_objective.snapshot()
  if source_objective_state.get("configured",false):
   _advance_source_track2_objective(delta)
   _sync_source_track2_objective_freeze()
 var packed: int = automated_packed if automated_input else _live_input()
 vehicle.set_raw_input(packed)
 var source_fire_requested: bool = false
 if item_fixture_enabled and item_runtime != null:
  # [D] Same provisional source-time mapping as the driving adapter.
  # [O] Gate subtraction uses the original update argument, not proven seconds.
  if native_item_mode:
   # [D] Host kind1/primary F mapping, not original keyboard or AI selection.
   var packet: Dictionary = item_runtime.advance_actor_source_controls("local-preview",0x800 if Input.is_physical_key_pressed(KEY_F) else 0,0)
   source_fire_requested = packet.get("valid",false) and packet.get("fire_requested",false)
  item_runtime.advance_source_tick(delta * float(vehicle.rebuild_tuning.source_delta_factor))
  if native_item_mode and float(vehicle.rebuild_tuning.source_delta_factor) > 0.0:
   item_runtime.set_actor_source_pose("local-preview",vehicle.global_position,vehicle.global_basis)
   # [D] Host input/time/rounding projection; original engine clock and x87 RC
   # initialization remain unknown. The native kernel takes explicit inputs.
   var motion_generation: int = vehicle.input_generation
   var native_instances: Dictionary = item_runtime.snapshot().instances
   for instance_token: int in native_instances:
    var owner_id: String = native_instances[instance_token].owner
    var native_update: Dictionary = item_runtime.advance_native_instance_tick(instance_token,delta * float(vehicle.rebuild_tuning.source_delta_factor),owner_id == "local-preview" and Input.is_physical_key_pressed(KEY_F),60.0,"nearest_even")
    if not native_update.get("events",[]).is_empty():
     item_feedback = "Source-Item %s: %d Ereignis(se)" % [owner_id,native_update.events.size()]
     _apply_native_motion_events(native_update.events,motion_generation)
   item_runtime.drain_events()
   _consume_native_item_media()
 if not automated_input:
  var fixture_down: bool = Input.is_physical_key_pressed(KEY_F2)
  if fixture_down and not _fixture_down:
   toggle_item_fixture()
  _fixture_down = fixture_down
  var native_fixture_down: bool = Input.is_physical_key_pressed(KEY_F3)
  if native_fixture_down and not _native_fixture_down:
   toggle_item_fixture(true)
  _native_fixture_down = native_fixture_down
  var broadcast_down: bool = Input.is_physical_key_pressed(KEY_F7)
  if broadcast_down and not _native_broadcast_down:
   toggle_item_fixture(true,2)
  _native_broadcast_down = broadcast_down
  var owner_motion_down: bool = Input.is_physical_key_pressed(KEY_F11)
  if owner_motion_down and not _native_owner_motion_down:
   toggle_item_fixture(true,1)
  _native_owner_motion_down = owner_motion_down
  var companion_down: bool = Input.is_physical_key_pressed(KEY_F8)
  if companion_down and not _companion_item_down:
   advance_fixture_target_item(1 if Input.is_physical_key_pressed(KEY_SHIFT) else 2)
  _companion_item_down = companion_down
  var item_down := Input.is_physical_key_pressed(KEY_I)
  var fire_down: bool = Input.is_physical_key_pressed(KEY_F)
  var release_down := Input.is_physical_key_pressed(KEY_O)
  var reset_down := Input.is_physical_key_pressed(KEY_R)
  var start_down := Input.is_physical_key_pressed(KEY_ENTER)
  var save_down := Input.is_physical_key_pressed(KEY_F6)
  var load_down := Input.is_physical_key_pressed(KEY_F9)
  var audio_down := Input.is_physical_key_pressed(KEY_M)
  var recovery_down := Input.is_physical_key_pressed(KEY_F10)
  var next_audio_down := Input.is_physical_key_pressed(KEY_N)
  var mip_source_down := Input.is_physical_key_pressed(KEY_B)
  var mip_level_down := Input.is_physical_key_pressed(KEY_J)
  var image_down := Input.is_physical_key_pressed(KEY_T)
  var image_next_down := Input.is_physical_key_pressed(KEY_PAGEDOWN)
  var image_previous_down := Input.is_physical_key_pressed(KEY_PAGEUP)
  if item_down and not _item_down:
   if item_fixture_enabled:
    pickup_fixture_item(Input.is_physical_key_pressed(KEY_SHIFT))
   else:
    var selected: Dictionary = request_preview_item()
    if selected.get("accepted",false):
     held_item = selected.claim.duplicate(true)
  if item_fixture_enabled and (source_fire_requested if native_item_mode else (fire_down and not _fire_down)):
   fire_fixture_item()
  var repair_down: bool = Input.is_physical_key_pressed(KEY_Q)
  if repair_down and not _repair_down and item_fixture_enabled:
   repair_fixture_car()
  _repair_down = repair_down
  _fire_down = fire_down
  if release_down and not _release_down and item_fixture_enabled:
   var released_native: Dictionary = item_runtime.release("local-preview")
   # [D] Host teardown stops only the cancelled pooled instance.
   # Native class2/6 release handlers themselves contain no sound stop.
   if is_instance_valid(native_item_audio_monitor):
    var released_token: int = int(released_native.get("instance_token",-1))
    if released_token >= 0:
     native_item_audio_monitor.stop_instance("local-preview",released_token)
   item_runtime.drain_events()
   _consume_native_item_media()
   item_feedback = "Testitem freigegeben"
  elif release_down and not _release_down and not held_item.is_empty():
   var released: Dictionary = session.release_shared_item(shared_pool,"local-preview",held_item.token)
   if released.get("released",false):
    held_item.clear()
  if reset_down and not _reset_down:
   if source_track2_active:
    reset_source_track2_vehicle()
   else:
    restart_race() if race_active else reset_vehicle()
  if save_down and not _save_down:
   save_profile_now()
  if load_down and not _load_down:
   load_profile_now()
  if audio_down and not _audio_down:
   toggle_preview_audio()
  if recovery_down and not _recovery_down:
   recover_profile_backup()
  if next_audio_down and not _next_audio_down:
   next_preview_audio()
  if mip_source_down and not _mip_source_down:
   cycle_mip_source()
  if mip_level_down and not _mip_level_down:
   mip_panel.next_mip()
  _mip_source_down = mip_source_down
  _mip_level_down = mip_level_down
  if image_down and not _image_down:
   cycle_original_image()
  if image_next_down and not _image_next_down:
   page_original_image(1)
  if image_previous_down and not _image_previous_down:
   page_original_image(-1)
  if Input.is_physical_key_pressed(KEY_ESCAPE):
   mip_panel.close_panel()
   image_panel.hide()
   image_index = -1
  _image_down = image_down
  _image_next_down = image_next_down
  _image_previous_down = image_previous_down
  _recovery_down = recovery_down
  _next_audio_down = next_audio_down
  _save_down = save_down
  _load_down = load_down
  _audio_down = audio_down
  _item_down = item_down
  _release_down = release_down
  if start_down and not _start_down:
   if source_track2_active:
    var objective_phase: String = str(source_track2_objective.snapshot().get("phase","idle")) if source_track2_objective != null else "idle"
    if objective_phase == "idle" or objective_phase == "finished":
     start_source_track2_objective()
   else:
    restart_race()
  _start_down = start_down
  _reset_down = reset_down
 var fall_limit: float = source_track2_view.bounds.position.y - 30.0 if source_track2_active else (-30.0 if track2_only_launch else world.get_terrain_bounds().position.y - 30.0)
 if vehicle.global_position.y < fall_limit:
  if source_track2_active:
   reset_source_track2_vehicle()
  else:
   restart_race() if race_active else reset_vehicle()
 if source_track2_active:
  _observe_source_track2_motion(vehicle.global_position)

func _keyboard_input() -> int:
 var raw: int = 0
 if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP): raw |= 4
 if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN): raw |= 1
 if Input.is_physical_key_pressed(KEY_SPACE): raw |= 2
 var steer: int = 0
 if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT): steer += 127
 if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT): steer -= 127
 return (raw << 8) | ((steer & 255) << 16)

func reset_vehicle() -> void:
 _reset_item_fixture()
 vehicle.reset_motion(spawn_transform.origin,0.0)

func reset_source_track2_vehicle() -> void:
 if not source_track2_active or source_track2_view == null:
  return
 _reset_item_fixture()
 vehicle.floor_block_on_wall = _source_track2_saved_floor_block_on_wall
 _source_track2_return_collision_policy_active = false
 vehicle.reset_motion(source_track2_start_transform.origin,source_track2_start_transform.basis.get_euler().y)
 vehicle.global_basis = source_track2_start_transform.basis
 source_track2_view.reset_progression()
 if source_track2_objective != null and source_track2_objective.snapshot().get("configured",false):
  source_track2_objective.reset()
  _sync_source_track2_objective_freeze()
 _source_track2_previous_position = vehicle.global_position

func start_source_track2_objective(countdown_seconds: float = 3.0) -> Dictionary:
 if not source_track2_active or source_track2_view == null or vehicle == null:
  return {"valid":false,"error":"Track 2 Rebuild objective requires an active source-world preview"}
 if not is_finite(countdown_seconds) or countdown_seconds < 0.0:
  return {"valid":false,"error":"countdown_seconds must be finite and nonnegative"}
 _reset_item_fixture()
 vehicle.floor_block_on_wall = _source_track2_saved_floor_block_on_wall
 _source_track2_return_collision_policy_active = false
 vehicle.reset_motion(source_track2_start_transform.origin,source_track2_start_transform.basis.get_euler().y)
 vehicle.global_basis = source_track2_start_transform.basis
 var progression_reset: Dictionary = source_track2_view.reset_progression()
 if not progression_reset.get("valid",false):
  return {"valid":false,"error":str(progression_reset.get("error","source checkpoint reset failed"))}
 _source_track2_previous_position = vehicle.global_position
 if source_track2_objective == null:
  source_track2_objective = RebuildTrack2Objective.new()
 var configured: Dictionary = source_track2_objective.configure(source_track2_view.group,{"countdown_seconds":countdown_seconds,"require_source_completion":true})
 if configured.get("valid",false):
  if source_track2_objective.snapshot().phase == "racing":
   source_track2_view.progression.start_timer()
  _sync_source_track2_objective_freeze()
 return configured

func _advance_source_track2_objective(delta: float) -> Dictionary:
 var before: Dictionary = source_track2_objective.snapshot()
 var result: Dictionary = source_track2_objective.tick(delta)
 var after: Dictionary = source_track2_objective.snapshot()
 if result.get("valid",false) and after.phase == "racing":
  source_track2_view.progression.start_timer()
  # [D] Host elapsed seconds -> provisional source units, as for the item adapter.
  var advance: float = float(after.elapsed_seconds)-float(before.elapsed_seconds)
  source_track2_view.progression.advance_timer(advance*float(vehicle.rebuild_tuning.source_delta_factor))
 return result

func _sync_source_track2_objective_freeze() -> void:
 if vehicle == null or source_track2_objective == null:
  return
 var state: Dictionary = source_track2_objective.snapshot()
 if not state.get("configured",false):
  return
 vehicle.set_race_frozen(str(state.phase) != "racing")

func _observe_source_track2_motion(current: Vector3) -> Dictionary:
 if not source_track2_active or source_track2_view == null:
  return {"valid":false,"crossed":false,"error":"Track 2 preview is inactive"}
 var result: Dictionary = source_track2_view.observe_vehicle_motion(_source_track2_previous_position,current)
 _source_track2_previous_position = current
 var checkpoint_state: Dictionary = source_track2_view.progression.snapshot()
 if not _source_track2_return_collision_policy_active and int(checkpoint_state.get("current_index",0)) == 9:
  vehicle.floor_block_on_wall = false
  _source_track2_return_collision_policy_active = true
 if result.get("crossed",false) and source_track2_objective != null:
  var objective_state: Dictionary = source_track2_objective.snapshot()
  if objective_state.get("configured",false):
   var objective_update: Dictionary = source_track2_objective.observe_progression(result,int(objective_state.generation))
   if objective_update.get("reason","") == "objective_finished" and objective_update.get("accepted",false):
    _reset_item_fixture()
    _record_finished_track2_objective(result)
   _sync_source_track2_objective_freeze()
 return result

func _record_finished_track2_objective(final_observation: Dictionary) -> Dictionary:
 if not profile_writable or profile_store == null or source_track2_objective == null or source_track2_view == null:
  profile_message = "Rebuild-Ziel erreicht; Profil nicht schreibbar"
  return {"valid":false,"error":"profile is not writable"}
 var report: Dictionary = source_track2_view.report
 var provenance := {
  "world_id":"SANDY",
  "supervisor_name":str(report.get("supervisor_name","")),
  "source_world_sha256":str(report.get("source_world_sha256","")),
  "checkpoint_catalog_sha256":str(report.get("checkpoint_catalog_sha256","")),
 }
 var result: Dictionary = profile_store.record_track2_objective(
  profile,
  "sandy_track2_return",
  provenance,
  source_track2_objective.result(),
  final_observation
 )
 if not result.get("valid",false):
  profile_message = "Rebuild-Ziel erreicht; Ergebnis nicht gespeichert"
  return result
 profile = result.profile.duplicate(true)
 if persistence_enabled:
  var saved: Dictionary = save_profile_now()
  if not saved.get("valid",false):
   profile_message = "Rebuild-Ziel erreicht; Speichern fehlgeschlagen"
   return saved
 else:
  profile_message = "Rebuild-Ziel nur im Testspeicher"
 return result

func _process(delta: float) -> void:
 if source_map_overlay != null and vehicle != null:
  source_map_overlay.update_source_point(vehicle.global_position,source_track2_active and not model_view_active and not source_view_active)
 if not ready_for_drive or _track2_startup_pending:
  return
 if model_view_active:
  model_view.update_view(delta)
  hud.text = "MODELLQUELLE - GEOMETRIEVORSCHAU\n%s\n%d Punkte / %d Dreiecke\nOriginalpositionen / neutrales Diagnosematerial\nOriginalachsen, Material und Weltplatzierung ungeprüft\nPfeile: Kamera drehen / zoomen   L: Modell wechseln   K: zurück zur Fahrt" % [model_view.report.source_filename,model_view.report.vertices,model_view.report.triangles] + "\n" + model_view.source_mesh_caption()
  return
 if source_view_active:
  source_view.update_view(delta)
  hud.text = "WELTAUSSCHNITT – QUELLVORSCHAU\nOriginalhöhen / vorläufige Geometrie und Materialien\nRote Rahmen: Checkpointquellen, Platzierung noch ungeprüft\n%d Punkte / %d Dreiecke / %d Checkpointquellen\nPfeile: Kamera drehen und zoomen   V: zurück zur Fahrt" % [source_view.report.vertices,source_view.report.triangles,source_view.checkpoint_count]
  return
 if source_track2_active:
  _update_camera(delta)
  var source_speed: float = Vector2(vehicle.velocity.x,vehicle.velocity.z).length()
  var checkpoint_state: Dictionary = source_track2_view.progression.snapshot()
  var objective_state: Dictionary = source_track2_objective.snapshot() if source_track2_objective != null else {"phase":"idle"}
  var exit_hint: String = "F4: zurück zum Menü" if track2_only_launch else "F4: zurück zum Testkurs"
  var finished_result: Dictionary = {}
  if objective_state.get("phase","") == "finished" and source_track2_objective != null:
   var stored_result: Variant = source_track2_objective.result().get("result",{})
   if stored_result is Dictionary:finished_result = stored_result
  var presentation: Dictionary = track2_objective_hud_presentation(objective_state,finished_result,profile_message,exit_hint)
  var objective_line: String = str(presentation.objective_line)
  var completion_status: String = str(presentation.completion_status)
  var objective_controls: String = str(presentation.controls)
  var timer_state: Dictionary = checkpoint_state.get("timer",{})
  if timer_state.get("configured",false):
   objective_line += "\nQuellzeit (Diagnose): %.3f / letzte %.3f / beste %s Einheiten" % [float(timer_state.total_source_units),float(timer_state.last_lap_source_units),str(timer_state.best_lap_source_units)]
  var guide_state: Dictionary = {"valid":false,"available":false,"hint":""}
  if source_track2_guide != null and vehicle != null:
   guide_state = source_track2_guide.update_objective(objective_state,vehicle.global_position,vehicle.rotation.y)
  var guide_line: String = str(guide_state.get("hint","")) if guide_state.get("valid",false) else ""
  hud.text = "SANDY – QUELLGELÄNDE / REBUILD-FAHRTEST\n%s\n%s\n%s\n%s\n%s\nTempo: %.1f Versuchseinheiten\nQuellknoten: %d / 9   Quellfortschritt: %.3f   Durchfahrten: %d\nZiel: Marker → Quellknoten → Marker (explizite Rebuild-Regel; keine belegte Originallaplogik)\nOriginal-Höhenwerte in vorläufiger Geometrie; neutrales Material und experimentelle Fahrphysik\nRebuild-Rückwegpolicy nach Knoten 9; Originalphysik ungeprüft\n%s   V: Quellregion-Vorschau" % [objective_line,guide_line,completion_status,_track2_profile_best_suffix(),objective_controls,source_speed,checkpoint_state.current_index,checkpoint_state.source_progress,checkpoint_state.crossing_count,exit_hint]
  if source_hazard_contact.get("hit",false):
   hud.text += "\nOriginal-Gefahrenkontakt: %s" % str(source_hazard_contact.get("matching_record_offsets",[]))
  if source_hazard_recovery_profile.get("ok",false):
   hud.text += "\nGefahren-Rücksetzung: Startankerprofil (kein dynamisches Original-Ankertracking) | %d" % source_hazard_recovery_count
  hud.text += _item_fixture_hud()
  return
 image_panel.position = Vector2(maxf(12.0,get_viewport().get_visible_rect().size.x - image_panel.size.x - 20.0),maxf(12.0,get_viewport().get_visible_rect().size.y - image_panel.size.y - 20.0))
 _update_camera(delta)
 var speed: float = Vector2(vehicle.velocity.x,vehicle.velocity.z).length()
 var state: Dictionary = race.snapshot()
 var progress: String = "Freie Fahrt – Enter: Testlauf starten"
 if race_active:
  if state.phase == "countdown":
   progress = "Start in %.1f" % state.countdown_remaining_seconds
  elif state.phase == "finished":
   progress = "Ziel! Zeit: %.2f s – Enter: neuer Testlauf" % state.elapsed_seconds
  else:
   progress = "Runde %d / %d – nächstes Tor: %s – Zeit: %.2f s" % [mini(state.completed_laps + 1,race_laps),race_laps,"Tor %d" % (state.next_checkpoint_index + 1),state.elapsed_seconds]
 hud.text = "PHASE 2 – FAHRVERSUCH / TESTKURS\n%s\nWASD / Pfeile / Pad: fahren   Leertaste / LT: bremsen   R: zurücksetzen\nI: reservieren   O: freigeben (noch keine Itemwirkung)\nTempo: %.1f Versuchseinheiten   Item: %s\nSynthetischer Kurs und Fahrverhalten / Originalhöhen / neutrale Grafik\nF4: Sandy-Quellgelände fahren   F6: speichern   F9: laden   F10: Sicherung   M/N: Klangproben   T: Bilder   B/J: Texturquellen   Y: Texturkatalog   V: Welt   K: Modell\n%s – %s" % [progress,speed,"reserviert" if not held_item.is_empty() else "frei",_profile_hud_text(),audio_message]
 hud.text += _item_fixture_hud()

static func track2_objective_hud_presentation(objective_state: Dictionary,finished_result: Dictionary,profile_status: String,exit_hint: String)->Dictionary:
 var phase: String = str(objective_state.get("phase","idle"))
 var objective_line: String = "Freie Fahrt – Enter: Rebuild-Ziellauf starten"
 var completion_status: String = ""
 var controls: String = "WASD / Pfeile / Pad: fahren   Leertaste / LT: bremsen   Enter: Ziellauf starten   R: zurücksetzen"
 match phase:
  "countdown":
   objective_line = "Rebuild-Start in %.1f" % float(objective_state.get("countdown_remaining_seconds",0.0))
   controls = "WASD / Pfeile / Pad: fahren   Leertaste / LT: bremsen   Enter: nach Ziel neu versuchen   R: zurücksetzen"
  "racing":
   objective_line = "Rebuild-Ziellauf - nächster Knoten %s - Zeit %.2f s" % [str(objective_state.get("next_checkpoint_index","?")),float(objective_state.get("elapsed_seconds",0.0))]
   controls = "WASD / Pfeile / Pad: fahren   Leertaste / LT: bremsen   Enter: nach Ziel neu versuchen   R: zurücksetzen"
  "finished":
   var elapsed: Variant = finished_result.get("elapsed_seconds",objective_state.get("elapsed_seconds",0.0))
   var elapsed_seconds: float = float(elapsed) if typeof(elapsed)==TYPE_INT or typeof(elapsed)==TYPE_FLOAT else 0.0
   objective_line = "Rebuild-Ziel erreicht – Zeit %.2f s" % elapsed_seconds
   completion_status = "Ergebnis: %s" % (profile_status if not profile_status.is_empty() else "Speicherstatus nicht verfügbar")
   controls = "Enter: neuer Rebuild-Versuch   R: zurücksetzen   %s" % exit_hint
  "blocked":
   objective_line = "Start abgebrochen – R: Ziellauf zurücksetzen"
   controls = "R: Ziellauf zurücksetzen   %s" % exit_hint
 return {"objective_line":objective_line,"completion_status":completion_status,"controls":controls}
func _update_camera(delta: float) -> void:
 var target: Vector3 = vehicle.global_position
 var desired: Vector3 = target + vehicle.global_basis.z * 7.0 + Vector3.UP * 4.5
 camera.global_position = camera.global_position.lerp(desired,clampf(delta * 6.0,0.0,1.0))
 camera.look_at(target + Vector3.UP * 0.25)

func _fail(message: String) -> void:
 ready_for_drive = false
 startup_error = message
 hud.text = "Fahrversuch konnte nicht starten:\n" + message
 push_error(message)

func restart_race() -> Dictionary:
 if not ready_for_drive:
  return {"valid":false,"error":"preview not ready"}
 _reset_item_fixture()
 var closed: Dictionary = session.close_shared_reservation()
 if not closed.get("valid",false):
  return closed
 held_item.clear()
 vehicle.set_race_frozen(false)
 vehicle.reset_motion(race_spawn_transform.origin,race_spawn_transform.basis.get_euler().y)
 var result: Dictionary = race.reset()
 if not result.get("valid",false):
  return result
 race_active = true
 _race_finish_cleaned = false
 _sync_race_freeze()
 return result

func _sync_race_freeze() -> void:
 var state: Dictionary = race.snapshot()
 vehicle.set_race_frozen(state.phase != "racing")
 if state.phase == "finished" and not _race_finish_cleaned:
  _reset_item_fixture()
  session.close_shared_reservation()
  held_item.clear()
  _race_finish_cleaned = true
  _record_finished_profile()
 for checkpoint_id in course_markers:
  var material: StandardMaterial3D = course_markers[checkpoint_id]
  material.albedo_color = Color(0.2,1.0,0.35) if checkpoint_id == state.next_checkpoint_id else Color(0.4,0.6,0.9)

func _build_checkpoint_markers() -> void:
 for checkpoint: Dictionary in course_definition.checkpoints:
  var marker := Node3D.new()
  course_marker_nodes.append(marker)
  add_child(marker)
  marker.global_position = checkpoint.get("ground_position",checkpoint.position - Vector3.UP * 1.25)
  var direction: Vector3 = checkpoint.plane_normal
  marker.look_at(marker.global_position + direction,Vector3.UP)
  var material := StandardMaterial3D.new()
  material.albedo_color = Color(0.4,0.6,0.9)
  course_markers[checkpoint.id] = material
  for side: float in [-1.0,1.0]:
   var post := MeshInstance3D.new()
   var box := BoxMesh.new()
   box.size = Vector3(0.3,checkpoint.height,0.3)
   post.mesh = box
   post.position = Vector3(side * checkpoint.width * 0.5,checkpoint.height * 0.5,0)
   post.material_override = material
   marker.add_child(post)
  var label := Label3D.new()
  label.text = "Tor %d" % (course_definition.checkpoints.find(checkpoint) + 1)
  label.position = Vector3(0,checkpoint.height + 0.7,0)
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

func _checkpoint_entered(body: Node3D,checkpoint_id: String) -> void:
 if ready_for_drive and race_active and body == vehicle:
  race.observe_checkpoint(checkpoint_id,true)
  _sync_race_freeze()

func _checkpoint_exited(body: Node3D,checkpoint_id: String) -> void:
 if ready_for_drive and race_active and body == vehicle:
  race.observe_checkpoint(checkpoint_id,false)

func _exit_tree() -> void:
 _clear_item_fixture("exit")
 if session != null:
  session.close_shared_reservation()
 if audio_bank != null:
  audio_bank.set_preview_enabled(false)
 audio_enabled = false

func _setup_menu_return_button(layer: CanvasLayer) -> void:
 menu_return_button = Button.new()
 menu_return_button.name = "ReturnToMainMenuButton"
 menu_return_button.text = "Zurück zum Menü"
 menu_return_button.tooltip_text = "Beendet diese Rebuild-Fahrprobe und kehrt zum Hauptmenü zurück."
 menu_return_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
 menu_return_button.offset_left = -250.0
 menu_return_button.offset_top = 20.0
 menu_return_button.offset_right = -24.0
 menu_return_button.offset_bottom = 66.0
 menu_return_button.focus_mode = Control.FOCUS_ALL
 layer.add_child(menu_return_button)
 menu_return_button.pressed.connect(return_to_main_menu)
 var fixture_button: Button = Button.new()
 fixture_button.name = "ItemFixtureButton"
 fixture_button.text = "Item-Testfixture (F2)"
 fixture_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
 fixture_button.offset_left = -250.0
 fixture_button.offset_top = 76.0
 fixture_button.offset_right = -24.0
 fixture_button.offset_bottom = 116.0
 layer.add_child(fixture_button)
 fixture_button.pressed.connect(toggle_item_fixture)
 var native_button: Button = Button.new()
 native_button.name = "NativeItemFixtureButton"
 native_button.text = "Source-Item Typ 6 (F3)"
 native_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
 native_button.offset_left = -250.0
 native_button.offset_top = 124.0
 native_button.offset_right = -24.0
 native_button.offset_bottom = 164.0
 layer.add_child(native_button)
 native_button.pressed.connect(_toggle_native_item_fixture)

func return_to_main_menu() -> Dictionary:
 if _returning_to_menu:
  return {"ok":false,"error":"menu return already in progress"}
 if not is_inside_tree():
  return {"ok":false,"error":"preview is not inside the scene tree"}
 _returning_to_menu = true
 _clear_item_fixture("menu")
 var tree_root: Window = get_tree().root
 tree_root.set_meta(MENU_RETURN_STATE_META,menu_return_state)
 tree_root.set_meta(MENU_RETURN_SLOT_META,menu_return_slot)
 if session != null:
  session.close_shared_reservation()
 held_item.clear()
 if vehicle != null:
  vehicle.set_raw_input(0)
  vehicle.set_race_frozen(true)
 if race_active and race != null:
  race.reset()
 race_active = false
 if audio_bank != null:
  audio_bank.set_preview_enabled(false)
 audio_enabled = false
 var error: Error = get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)
 if error != OK:
  tree_root.remove_meta(MENU_RETURN_STATE_META)
  tree_root.remove_meta(MENU_RETURN_SLOT_META)
  _returning_to_menu = false
  if vehicle != null:
   vehicle.set_race_frozen(false)
  return {"ok":false,"error":"menu scene change failed","code":error}
 return {"ok":true,"scene":MAIN_MENU_SCENE_PATH,"return_state":menu_return_state,"return_slot":menu_return_slot}

func _toggle_native_item_fixture() -> Dictionary:
 return toggle_item_fixture(true)

func toggle_item_fixture(use_native: bool = false, requested_native_type: int = 6) -> Dictionary:
 if not ready_for_drive or vehicle == null or _track2_startup_pending:
  return {"valid":false,"error":"preview not ready"}
 if item_fixture_enabled:
  var same_mode: bool = native_item_mode == use_native and (not use_native or native_item_type == requested_native_type)
  _clear_item_fixture("exit")
  if same_mode:
   return {"valid":true,"enabled":false}
 native_item_mode = use_native
 native_item_type = requested_native_type
 native_item_source = NativeItemSource.describe("res://work/extracted",native_item_type) if use_native else {}
 if use_native and int(native_item_source.get("native_pool_type",0)) != native_item_type:
  native_item_mode = false
  return {"valid":false,"error":"native item source contract unavailable"}
 session.close_shared_reservation()
 held_item.clear()
 item_runtime = ItemRuntime.new()
 # [D] Isolated diagnostic seed, not original global clock seed/replay.
 item_runtime.configure_source_item_rng(22)
 # [D] Diagnostic parameters only, NOT original range or damage. This bridge
 # reports type-6 callback receipt; no damage/weapon identity is inferred.
 item_runtime.configure_fixture(10.0,1.0,3)
 item_fixture = ItemFixture.new()
 add_child(item_fixture)
 var fixture_origin: Vector3 = item_fixture.to_local(vehicle.global_position)
 var setup: Dictionary
 if source_track2_active:
  var target_ground: Dictionary = _fixture_ground_at(fixture_origin + ItemFixture.TARGET_OFFSET)
  var pickup_ground: Dictionary = _fixture_ground_at(fixture_origin + ItemFixture.PICKUP_OFFSET)
  if not target_ground.get("ok",false) or not pickup_ground.get("ok",false):
   _clear_item_fixture("exit")
   item_feedback = "Testfixture außerhalb der Terrainabdeckung"
   return {"valid":false,"error":"fixture anchors outside terrain coverage"}
  setup = item_fixture.configure_grounded_fixture(fixture_origin,target_ground.point,pickup_ground.point)
 else:
  setup = item_fixture.configure_fixture(fixture_origin)
 if not setup.get("ok",false):
  _clear_item_fixture("exit")
  return {"valid":false,"error":setup.get("error","")}
 item_fixture_pickup = item_fixture.to_global(setup.pickup_position)
 item_runtime.register_actor("local-preview",vehicle.global_position)
 item_runtime.register_actor("fixture-target",item_fixture.to_global(item_fixture.target_position()))
 if use_native:
  # [D] Explicit identity pose for the scalar test owner; local pose is the actual Godot body.
  item_runtime.set_actor_source_pose("fixture-target",item_fixture.to_global(item_fixture.target_position()),Basis.IDENTITY)
  item_runtime.set_actor_source_pose("local-preview",vehicle.global_position,vehicle.global_basis)
  # [D] Explicit local input-controller kind and empty initial packet baseline.
  var controls: Dictionary = item_runtime.configure_actor_source_controls("local-preview",{"player_kind_68":1,"primary_b0":0,"alternate_c4":0})
  if not controls.get("accepted",false):
   _clear_item_fixture("exit")
   return {"valid":false,"error":"source owner control profile rejected"}
 # [D] Explicit target car fixture; [O] scalar receiver branch/scale/gates.
 # No native weapon identity, impulse, part dispatch or gate-decay timing inferred.
 item_runtime.configure_actor_receiver("fixture-target",{"player_type":1,"gate_19c":0.0,"active_car_id":"fixture-car","hit_car_id":"fixture-car","durability":1.0,"threshold":0.0,"repair_gate":0.0})
 if use_native:
  # [D] Three explicit fixture registry children, not an original model assignment.
  item_runtime.configure_actor_receiver("local-preview",{"player_type":1,"gate_19c":0.0,"active_car_id":"fixture-owner-car","hit_car_id":"fixture-owner-car","durability":1.0,"threshold":0.0,"repair_gate":0.0})
  for actor_id: String in ["fixture-target","local-preview"]:
   var source_profile: Dictionary = item_runtime.configure_source_car_damage_profile(actor_id,[1,1,1],3)
   if not source_profile.get("accepted",false):
    _clear_item_fixture("exit")
    return {"valid":false,"error":"Source car damage profile configuration failed"}
 item_fixture_enabled = true
 _item_fixture_generation += 1
 _sync_item_fixture_feedback()
 item_feedback = "Testfixture aktiv: zum blauen Marker fahren"
 return {"valid":true,"enabled":true,"original_effect_mapping_verified":false}

func _fixture_ground_at(fixture_point: Vector3) -> Dictionary:
 var region: Node3D = source_track2_view.region
 var point: Vector3 = region.to_local(item_fixture.to_global(fixture_point))
 var sample: Dictionary = region.surface_at_preview_xz(Vector2(point.x,point.z))
 if not sample.get("ok",false):
  return sample
 return {"ok":true,"point":item_fixture.to_local(region.to_global(sample.local_position))}

func pickup_fixture_item(weighted: bool = false) -> Dictionary:
 if not item_fixture_enabled or item_runtime == null:
  return {"valid":false,"accepted":false,"reason":"fixture_inactive"}
 # [D] Manual pickup and two-unit proximity are explicit fixture choices.
 if vehicle.global_position.distance_to(item_fixture_pickup) > 2.0:
  item_feedback = "Zum blauen TEST-PICKUP fahren, dann I"
  return {"valid":true,"accepted":false,"reason":"outside_test_pickup"}
 item_runtime.set_actor_position("local-preview",vehicle.global_position)
 var result: Dictionary
 if native_item_mode and weighted:
  if source_track2_active and source_track2_objective != null and source_track2_objective.snapshot().get("configured",false):
   var progress: Dictionary = source_track2_view.progression.snapshot()
   # [D] Partial roster: only the actual local preview participant. Fixture target is not a racer.
   var roster: Array = [{"owner":"local-preview","lap_2c":int(progress.laps.lap_2c),"lap_limit_30":int(progress.laps.lap_limit),"progress_34":float(progress.source_progress),"rank_3c":1}]
   result = item_runtime.pickup_native_ranked("local-preview",0,roster)
  else:
   # [D] Fixed context outside a race attempt, isolated seed, not original global RNG.
   result = item_runtime.pickup_native_sampled("local-preview",0,4,2,0)
 else:
  result = item_runtime.pickup_native("local-preview",native_item_type) if native_item_mode else item_runtime.pickup("local-preview")
 item_feedback = ("Source-Item lädt – F stellt bereit; nächstes F aktiviert" if native_item_mode else "Testitem aufgenommen – F: Callback auslösen") if result.get("accepted",false) else "Kein Testitem aufgenommen"
 if weighted and native_item_mode:
  item_feedback = "Gewichtete Diagnose: Typ %s (%s); Source-Sampler, isolierter Diagnoseseed22" % [str(result.get("selected_type","?")),str(result.get("reason",""))]
  if result.has("source_rank"):
   item_feedback += "; Rang %d/%d (Teilnehmerauswahl: Rebuild)" % [int(result.source_rank),int(result.source_count)]
 item_runtime.drain_events()
 _consume_native_item_media()
 _sync_item_fixture_feedback()
 return result

func repair_fixture_car() -> Dictionary:
 if not native_item_mode or item_runtime == null:
  return {"valid":true,"accepted":false,"reason":"native_fixture_required"}
 if vehicle.global_position.distance_to(item_fixture_pickup) > 2.0:
  item_feedback = "Diagnose-Reparatur: zum blauen Testmarker fahren"
  return {"valid":true,"accepted":false,"reason":"outside_test_repair"}
 # [D] Manual contact at existing testmarker with amount4; not original pit rate/placement.
 var repaired: Dictionary = item_runtime.repair_contact("local-preview",4.0)
 item_feedback = "Diagnose-Reparatur ausgeführt (Testprofil, logische Teile)" if repaired.get("accepted",false) else "Diagnose-Reparatur: Kontaktgate aktiv"
 item_runtime.drain_events()
 _consume_native_item_media()
 return repaired

func advance_fixture_target_item(requested_type: int = 2) -> Dictionary:
 if not item_fixture_enabled or not native_item_mode or item_runtime == null:
  return {"valid":true,"accepted":false,"reason":"native_fixture_required"}
 # [D] Manual second-owner input on the existing scalar test actor, not NPC AI.
 var target_effect: Dictionary = item_runtime.snapshot().natives.get("fixture-target",{})
 var result: Dictionary = item_runtime.pickup_native("fixture-target",requested_type) if target_effect.is_empty() else item_runtime.fire_native("fixture-target")
 item_feedback = "Testziel-Item: aufnehmen / bereitstellen / aktivieren (F8)"
 item_runtime.drain_events()
 _consume_native_item_media()
 return result

func _companion_item_caption(state: Dictionary) -> String:
 var target_effect: Dictionary = state.get("natives",{}).get("fixture-target",{})
 return "\nF8: Testziel Typ2 | Shift-F8: Typ1 aufnehmen / bereitstellen / aktivieren (keine KI)\nTestziel-Poolstate: %d | Phase: %d | Typkapazität lokal: %d" % [int(target_effect.get("pool_state_184",0)),int(target_effect.get("phase_188",0)),int(native_item_source.get("native_pool_capacity",0))] + _native_hand_caption(state)

func _native_hand_caption(state: Dictionary) -> String:
 var owned: int = 0
 var background: int = 0
 for instance: Dictionary in state.get("instances",{}).values():
  if instance.owner == "local-preview":
   owned += 1
   if not instance.hand_eligible:
    background += 1
 var hand_free: bool = not state.get("hands",{}).has("local-preview")
 return "\nHand: %s | eigene Poolslots: %d | ohne Handbindung weiterlaufend: %d\nI am Marker: nächstes Item aufnehmen, wenn die Hand frei ist" % ["frei" if hand_free else "belegt",owned,background]
func fire_fixture_item() -> Dictionary:
 if not item_fixture_enabled or item_runtime == null:
  return {"valid":false,"accepted":false,"reason":"fixture_inactive"}
 item_runtime.set_actor_position("local-preview",vehicle.global_position)
 if native_item_mode:
  var native_result: Dictionary = item_runtime.fire_native("local-preview")
  if native_result.get("ready_only",false):
   item_feedback = "Source-Item bereit – nächstes F aktiviert"
  else:
   item_feedback = "Source-Typ %d aktiviert; Pool bleibt bis Ende gebunden" % native_item_type if native_result.get("armed",false) else "Kein freies Source-Item – I aufnehmen oder O abbrechen"
  item_runtime.drain_events()
  _consume_native_item_media()
  return native_result
 var result: Dictionary = item_runtime.fire("local-preview")
 item_feedback = ("TEST: %d Callback(s), Pool frei; R setzt Testziel/Gate zurück" % result.hits.size()) if result.get("accepted",false) else "Kein Testitem – zuerst am blauen Marker I"
 item_runtime.drain_events()
 _consume_native_item_media()
 _sync_item_fixture_feedback()
 return result

func _reset_item_fixture() -> void:
 if item_runtime != null:
  item_runtime.cleanup("reset")
  _consume_native_item_media()
 if is_instance_valid(native_item_audio_monitor):
  native_item_audio_monitor.stop_all()
 item_feedback = "Testfixture zurückgesetzt" if item_fixture_enabled else ""
 _sync_item_fixture_feedback()

func _consume_native_item_media() -> void:
 if item_runtime == null:
  return
 var events: Array = item_runtime.drain_media_events()
 if not events.is_empty():
  if not is_instance_valid(native_item_audio_monitor):
   native_item_audio_monitor = NativeItemAudioMonitor.new()
   add_child(native_item_audio_monitor)
  native_item_audio_monitor.consume(events)
 var car_events: Array = item_runtime.drain_car_feedback_events()
 if not car_events.is_empty():
  if not is_instance_valid(car_feedback_audio_monitor):
   car_feedback_audio_monitor = CarFeedbackAudioMonitor.new()
   add_child(car_feedback_audio_monitor)
  car_feedback_audio_monitor.consume(car_events)

func _native_item_audio_caption() -> String:
 if is_instance_valid(native_item_audio_monitor) and native_item_audio_monitor.snapshot().loaded:
  return "Quellklänge: Loop/Tonhöhe/Pegelprojektion; Raum-/Hörvergleich offen"
 return "Quellklangcache optional; keine Audioabnahme"
func _apply_native_motion_events(events: Array, generation: int) -> void:
 for event: Dictionary in events:
  # Only the real local actor has a physical body; fixture targets remain
  # scalar projections. No target collider or original actor placement is invented.
  var callback_type: int = int(event.get("type",0))
  if callback_type not in [1,6] or event.get("target","") != "local-preview":
   continue
  var receiver: Dictionary = event.get("receiver_result",{})
  if not receiver.get("accepted",false):
   continue
  var callback_count: int = int(event.get("receiver_callback_sequence",item_runtime.snapshot().actors["local-preview"].callback_count))
  var event_id: String = "native-hit:%d:%d:%d" % [_item_fixture_generation,generation,callback_count]
  # [D] Fixture mass and identity-axis/speed-unit adapter, not native profile data.
  var reaction: Dictionary
  if callback_type == 1:
   if not receiver.get("motion_allowed",false):
    continue
   if receiver.get("motion_kind","") == "source_type1_directional":
    reaction = vehicle.apply_source_type1_directional_motion(float(receiver.source_strength),receiver.source_direction,1.0,generation,event_id)
   elif receiver.get("motion_kind","") == "source_type1":
    reaction = vehicle.apply_source_type1_motion(1.0,generation,event_id)
   else:
    continue
  else:
   reaction = vehicle.apply_source_hit_motion(float(receiver.scaled_amount),1.0,generation,event_id)
  if reaction.get("accepted",false):
   item_feedback = "Source-Typ %d: physische Reaktion (Rebuild-Einheiten)" % callback_type

func _sync_item_fixture_feedback() -> void:
 if item_fixture_enabled and is_instance_valid(item_fixture) and item_runtime != null:
  item_fixture.update_receiver_feedback(item_runtime.snapshot().actors["fixture-target"].receiver_state)

func _clear_item_fixture(reason: String) -> void:
 if item_runtime != null:
  item_runtime.cleanup(reason)
  _consume_native_item_media()
 if is_instance_valid(native_item_audio_monitor):
  native_item_audio_monitor.stop_all()
 if is_instance_valid(car_feedback_audio_monitor):
  car_feedback_audio_monitor.stop_all()
 if is_instance_valid(item_fixture):
  item_fixture.clear_fixture()
  remove_child(item_fixture)
  item_fixture.queue_free()
 item_fixture = null
 item_fixture_enabled = false
 native_item_mode = false
 native_item_source.clear()
 item_feedback = ""

func _item_fixture_hud() -> String:
 if not item_fixture_enabled or item_runtime == null:
  return "\nF2: Item-Testfixture | F3: Source-Item Typ 6 | F7: Source-Item Typ 2 | F11: Source-Item Typ 1" + (" – " + item_feedback if not item_feedback.is_empty() else "")
 var state: Dictionary = item_runtime.snapshot()
 var target: Dictionary = state.actors["fixture-target"]
 var receiver: Dictionary = target.receiver_state
 item_fixture.update_receiver_feedback(receiver)
 if native_item_mode:
  var effect: Dictionary = state.get("native",{})
  var pending_parts: int = 0
  for flags: int in state.actors["local-preview"].receiver_state.get("part_flags",[]):
   if (flags & 2) != 0:
    pending_parts += 1
  var pool_state: int = int(effect.get("pool_state_184",0))
  var readiness: String = "lädt (%.2f Source-Einheiten)" % float(effect.get("readiness_18c",0.0)) if pool_state == 2 else ("bereit" if pool_state == 3 else ("aktiv" if pool_state != 0 else "frei"))
  var shown_type: int = int(effect.get("native_type",native_item_type))
  if shown_type == 1:
   return "\nSOURCE-ITEM TYP 1 – Testplatzierung, vorläufiges Zeitmapping\nI am Marker: aufnehmen | F: bereitstellen, danach für Ownercallback halten | O: abbrechen | F11: aus\nStatus: %s | Phase: %d | Sourcezeit: %.2f | Pool: %d\nOwnercallback: Vektor halbieren, vertikal +20 Source-Einheiten; kein Skalar-Schaden\n%s\n%s" % [readiness,int(effect.get("phase_188",0)),float(effect.get("time_194",0.0)),state.pool.claim_count,_native_item_audio_caption(),item_feedback] + _companion_item_caption(state)
  if shown_type == 2:
   return "\nSOURCE-ITEM TYP 2 – Testplatzierung, vorläufiges Zeitmapping\nI: am Marker aufnehmen | Shift-I: gewichtete Diagnose (Seed22) | F: bereitstellen / danach aktivieren | O: abbrechen | F7: aus\nStatus: %s | Phase: %d | Broadcasts: %d / 8 | Pool: %d\nSource-Broadcast ohne Radius; kein Typ6-Impuls\nTestziel-Skalar: %.4f / 15 | Medienbindung: unverifiziert\n%s" % [readiness,int(effect.get("phase_188",0)),int(effect.get("pulse_count_6ac",0)),state.pool.claim_count,receiver.durability,item_feedback] + _companion_item_caption(state) + "\n" + _native_item_audio_caption()
  return "\nSOURCE-ITEM TYP 6 – Testplatzierung, vorläufiges Zeitmapping\nSource-Carprofil 004409a0 / Testregistry 3 (keine Originalmodellbindung)\nI am Marker: aufnehmen | Shift-I: gewichtete Diagnose (Seed22) | F: bereitstellen / danach aktivieren | O: abbrechen | F3: aus\nQ am Marker: Diagnose-Reparatur (Testmenge 4, keine Originalbox)\nStatus: %s | Phase: %d | Radius: %.2f Source-Einheiten | Pool: %d\nTestziel-Skalar: %.4f / 15 | Medienbindung: %s\nLogische Testteile Ziel: %d / 3 | Fahrzeug: %d / 3 (keine Meshabtrennung)\nLogischer Wiederaufbau ausstehend: %d (keine Teileanimation)\n%s" % [readiness,int(effect.get("phase_1b0",0)),float(effect.get("radius_1a0",0.0)),state.pool.claim_count,receiver.durability,"unverifiziert" if not native_item_source.get("media_binding_verified",false) else "verifiziert",int(receiver.get("part_count",3)),int(state.actors["local-preview"].receiver_state.get("part_count",3)),pending_parts,item_feedback] + _companion_item_caption(state) + "\n" + _native_item_audio_caption()
 return "\nITEM-TESTFIXTURE – keine Originalwaffe/-platzierung\nI am blauen Marker: aufnehmen | F: Callback | O: freigeben | F2: aus\nTestziel-Callbacks: %d | Testzustand: %.4f / 1 | Gate: %.1f (Rebuild-Zeitmapping)\nPool: %d | %s" % [target.callback_count,receiver.durability,receiver.gate_19c,state.pool.claim_count,item_feedback]

func request_preview_item() -> Dictionary:
 if not ready_for_drive:
  return {"valid":false,"accepted":false,"error":"preview not ready"}
 if race_active and race.snapshot().phase != "racing":
  return {"valid":true,"accepted":false,"reason":"race_not_running"}
 var result: Dictionary = session.request_shared_item(shared_pool,"local-preview",5,null,null,null,0.0)
 if result.get("accepted",false):
  held_item = result.claim.duplicate(true)
 return result

func save_profile_now() -> Dictionary:
 if not persistence_enabled:
  return {"valid":false,"error":"persistence disabled for this test"}
 if not profile_writable or profile_store == null:
  profile_message = "Speicherung gesperrt: Profil konnte nicht geladen werden"
  return {"valid":false,"error":"profile is not writable"}
 var configured: Dictionary = profile_store.configure(profile_root)
 if not configured.get("valid",false):
  profile_writable = false
  profile_message = "Profilordner ungültig; Speicherung gesperrt"
  return configured
 var result: Dictionary = profile_store.save_profile(profile)
 profile_message = "Profil gespeichert" if result.get("valid",false) else "Profil konnte nicht gespeichert werden"
 return result

func load_profile_now() -> Dictionary:
 if not persistence_enabled or profile_store == null:
  return {"valid":false,"error":"persistence disabled for this test"}
 var configured: Dictionary = profile_store.configure(profile_root)
 if not configured.get("valid",false):
  profile_writable = false
  profile_message = "Profilordner ungültig; Speicherung gesperrt"
  return configured
 var result: Dictionary = profile_store.load_profile("local_preview")
 profile_writable = result.get("valid",false)
 if profile_writable:
  profile = result.profile.duplicate(true)
  profile_message = "Profil geladen" if result.get("exists",false) else "Neues lokales Profil"
 else:
  profile_message = "Profildatei nicht lesbar; Speicherung gesperrt"
 return result

func _record_finished_profile() -> Dictionary:
 var result: Dictionary = profile_store.record_finished_result(profile,course_definition.id,true,"EXPLICIT_REBUILD_TEST",race.result())
 if not result.get("valid",false):
  profile_message = "Ergebnis konnte nicht übernommen werden"
  return result
 profile = result.profile.duplicate(true)
 if persistence_enabled:
  return save_profile_now()
 return result

func _profile_hud_text() -> String:
 var record: Variant = profile.get("courses",{}).get(course_definition.get("id",""))
 var best: String = "" if record == null else " – Bestzeit %.2f s" % record.best_seconds
 return profile_message + best

func _track2_profile_best_suffix() -> String:
 var record: Variant = profile.get("objectives",{}).get("sandy_track2_return")
 if not record is Dictionary or record.is_empty():
  return ""
 return "Rebuild-Profilbestzeit %.2f s" % float(record.get("best_seconds",0.0))

func toggle_preview_audio() -> Dictionary:
 if audio_bank == null:
  return {"ok":false,"error":"audio unavailable"}
 if audio_enabled:
  audio_bank.set_preview_enabled(false)
  audio_enabled = false
  audio_message = "Audio-Vorschau aus"
  return {"ok":true,"enabled":false}
 var ids: PackedStringArray = audio_bank.get_preview_ids()
 if ids.is_empty():
  return {"ok":false,"error":"audio unavailable"}
 var settings: Dictionary = profile.get("settings",{})
 var gain: float = float(settings.get("master_volume",1.0)) * float(settings.get("sfx_volume",1.0)) * 0.25
 if gain <= 0.0:
  audio_message = "Audio-Lautstärke ist null"
  return {"ok":true,"enabled":false}
 audio_bank.set_preview_enabled(true)
 var result: Dictionary = audio_bank.play_next_preview(clampf(linear_to_db(gain),-60.0,0.0))
 audio_enabled = result.get("ok",false)
 audio_message = result.get("label","Audio-Vorschau an") if audio_enabled else "Audio-Vorschau nicht verfügbar"
 return result

func recover_profile_backup() -> Dictionary:
 if not persistence_enabled or profile_store == null:
  return {"valid":false,"error":"persistence disabled for this test"}
 var configured: Dictionary = profile_store.configure(profile_root)
 if not configured.get("valid",false):
  profile_writable = false
  profile_message = "Profilordner ungültig; Speicherung gesperrt"
  return configured
 var result: Dictionary = profile_store.recover_backup("local_preview")
 if result.get("valid",false):
  profile = result.profile.duplicate(true)
  profile_writable = true
  profile_message = "Sicherung wiederhergestellt"
 else:
  profile_message = "Sicherung konnte nicht wiederhergestellt werden"
 return result

func next_preview_audio() -> Dictionary:
 if not audio_enabled:
  audio_message = "Klangproben zuerst mit M aktivieren"
  return {"ok":false,"error":"audio preview disabled"}
 var settings: Dictionary = profile.get("settings",{})
 var gain: float = float(settings.get("master_volume",1.0)) * float(settings.get("sfx_volume",1.0)) * 0.25
 if gain <= 0.0:
  audio_bank.set_preview_enabled(false)
  audio_enabled = false
  audio_message = "Audio-Lautstärke ist null"
  return {"ok":false,"error":"audio volume is zero"}
 var result: Dictionary = audio_bank.play_next_preview(clampf(linear_to_db(gain),-60.0,0.0))
 if result.get("ok",false):
  audio_message = result.label
 return result

func _setup_original_image_panel() -> void:
 var layer := CanvasLayer.new()
 layer.layer = 2
 add_child(layer)
 image_panel = PanelContainer.new()
 image_panel.custom_minimum_size = Vector2(532,232)
 layer.add_child(image_panel)
 var column := VBoxContainer.new()
 image_panel.add_child(column)
 image_label = Label.new()
 image_label.add_theme_font_size_override("font_size",18)
 column.add_child(image_label)
 image_view = TextureRect.new()
 image_view.custom_minimum_size = Vector2(512,160)
 image_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
 image_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
 image_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
 column.add_child(image_view)
 image_panel.hide()

func _setup_original_texture_panel() -> void:
 var layer := CanvasLayer.new()
 layer.layer = 3
 add_child(layer)
 original_texture_panel = PanelContainer.new()
 original_texture_panel.position = Vector2(20,80)
 original_texture_panel.custom_minimum_size = Vector2(640,430)
 layer.add_child(original_texture_panel)
 var column := VBoxContainer.new()
 original_texture_panel.add_child(column)
 var title := Label.new()
 title.text = "Originale Texturen – private Quellenbibliothek"
 title.add_theme_font_size_override("font_size",20)
 column.add_child(title)
 original_texture_search = LineEdit.new()
 original_texture_search.placeholder_text = "Originalpfad durchsuchen (Teiltext genügt)"
 original_texture_search.text_submitted.connect(_on_original_texture_search_submitted)
 column.add_child(original_texture_search)
 original_texture_view = TextureRect.new()
 original_texture_view.custom_minimum_size = Vector2(600,300)
 original_texture_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
 original_texture_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
 original_texture_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
 column.add_child(original_texture_view)
 original_texture_label = Label.new()
 original_texture_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 column.add_child(original_texture_label)
 var controls := Label.new()
 controls.text = "Y: schließen   ←/→: Quelle   ↑/↓: gespeicherte Rasterstufe   Esc: zurück"
 column.add_child(controls)
 original_texture_panel.hide()

func toggle_original_texture_browser(force_open: bool = false) -> Dictionary:
 if original_texture_active and not force_open:
  original_texture_active = false
  original_texture_panel.hide()
  vehicle.set_race_frozen(_original_texture_restore_frozen)
  return {"ok":true,"active":false}
 if not ready_for_drive:
  return {"ok":false,"error":"Driving preview is not ready"}
 if source_view_active: toggle_source_region_preview()
 if model_view_active: toggle_source_model_preview()
 if original_texture_sources.is_empty():
  for entry: Dictionary in OriginalTextureCorpus.enumerate_sources():
   original_texture_sources.append(entry)
  original_texture_sources.sort_custom(func(a: Dictionary,b: Dictionary)->bool:return str(a.get("source",{}).get("path","")) < str(b.get("source",{}).get("path","")))
 if original_texture_sources.is_empty():
  original_texture_label.text = "Keine MIP-Quellen verfügbar: " + OriginalTextureCorpus.manifest_error()
  return {"ok":false,"error":"original texture corpus unavailable"}
 original_texture_search.text = ""
 original_texture_matches = original_texture_sources.duplicate(true)
 original_texture_index = 0
 original_texture_level = 0
 _original_texture_restore_frozen = vehicle.is_race_frozen()
 vehicle.set_race_frozen(true)
 mip_panel.close_panel()
 image_panel.hide()
 original_texture_panel.show()
 original_texture_active = true
 var shown := _show_original_texture_source()
 return {"ok":bool(shown.get("ok",false)),"active":true,"source_count":original_texture_sources.size()}

func _on_original_texture_search_submitted(query: String) -> void:
 original_texture_matches.clear()
 for entry: Dictionary in OriginalTextureCorpus.search_sources(query):
  original_texture_matches.append(entry)
 original_texture_matches.sort_custom(func(a: Dictionary,b: Dictionary)->bool:return str(a.get("source",{}).get("path","")) < str(b.get("source",{}).get("path","")))
 original_texture_index = 0 if not original_texture_matches.is_empty() else -1
 original_texture_level = 0
 _show_original_texture_source()

func cycle_original_texture_source(direction: int) -> Dictionary:
 if not original_texture_active or original_texture_matches.is_empty() or direction not in [-1,1]:
  return {"ok":false,"error":"No matching source or invalid direction"}
 original_texture_index = posmod(original_texture_index + direction,original_texture_matches.size())
 original_texture_level = 0
 return _show_original_texture_source()

func cycle_original_texture_level(direction: int) -> Dictionary:
 if not original_texture_active or original_texture_index < 0 or direction not in [-1,1]:
  return {"ok":false,"error":"No source selected or invalid direction"}
 var levels: Array = original_texture_matches[original_texture_index].get("levels",[])
 if levels.is_empty(): return {"ok":false,"error":"Selected source has no stored levels"}
 original_texture_level = posmod(original_texture_level + direction,levels.size())
 return _show_original_texture_source()

func _show_original_texture_source() -> Dictionary:
 original_texture_view.texture = null
 if original_texture_index < 0 or original_texture_index >= original_texture_matches.size():
  original_texture_label.text = "Keine passenden Texturquellen gefunden. Suchtext ändern und Enter drücken."
  return {"ok":false,"error":"no matching source"}
 var entry: Dictionary = original_texture_matches[original_texture_index]
 var loaded: Dictionary = OriginalTextureCorpus.load_stored_png(str(entry.get("id","")),original_texture_level)
 if not loaded.get("ok",false):
  original_texture_label.text = "Laden fehlgeschlagen: " + str(loaded.get("error","unknown"))
  return loaded
 original_texture_view.texture = ImageTexture.create_from_image(loaded.image)
 var raster_label := "Gespeicherte MIP-Stufe" if str(loaded.source_kind) == "MIP" else "Gespeicherte TGA-Rasterquelle"
 original_texture_label.text = "%s\nQuelle %d / %d – Stufe %d / %d – %d×%d\n%s, keine generierten Mips. Material-/Rendererbindung ungeprüft." % [str(loaded.source.path),original_texture_index+1,original_texture_matches.size(),original_texture_level+1,entry.get("levels",[]).size(),loaded.width,loaded.height,raster_label]
 return {"ok":true,"source_identity":loaded.source_identity,"level":original_texture_level,"width":loaded.width,"height":loaded.height}

func cycle_original_image() -> Dictionary:
 mip_panel.close_panel()
 if image_catalog.is_empty():
  return {"ok":false,"error":"original image preview unavailable"}
 image_index += 1
 image_page = 0
 if image_index >= image_catalog.size():
  image_index = -1
  image_panel.hide()
  return {"ok":true,"visible":false}
 return _show_original_image()

func page_original_image(direction: int) -> Dictionary:
 if image_index < 0 or direction not in [-1,1]:
  return {"ok":false,"error":"no original image selected or invalid page direction"}
 var entry: Dictionary = image_catalog[image_index]
 var pages: int = ceili(float(entry.width) / 256.0)
 image_page = posmod(image_page + direction,pages)
 return _show_original_image()

func _show_original_image() -> Dictionary:
 var entry: Dictionary = image_catalog[image_index]
 var texture: Texture2D = image_bank.get_preview_texture(entry.id)
 if texture == null:
  return {"ok":false,"error":"original image texture unavailable"}
 var width: int = mini(256,int(entry.width) - image_page * 256)
 var atlas := AtlasTexture.new()
 atlas.atlas = texture
 atlas.region = Rect2(image_page * 256,0,width,int(entry.height))
 image_view.texture = atlas
 var pages: int = ceili(float(entry.width) / 256.0)
 image_label.text = "Originalgrafik: %s\nAusschnitt %d / %d – PgUp/PgDn blättern, T weiter, Esc schließen" % [entry.source_filename,image_page + 1,pages]
 image_panel.show()
 return {"ok":true,"visible":true,"source_id":entry.id,"page":image_page,"pages":pages,"region":atlas.region}

func toggle_source_region_preview() -> Dictionary:
 if model_view_active:
  toggle_source_model_preview()
 if not ready_for_drive:
  return {"ok":false,"error":"driving preview not ready"}
 if source_view_active:
  source_view.hide()
  source_view.camera.current = false
  world.show()
  vehicle.show()
  for marker in course_marker_nodes: marker.show()
  camera.current = true
  vehicle.set_race_frozen(_source_restore_frozen)
  source_view_active = false
  return {"ok":true,"active":false}
 if source_view == null:
  source_view = SourceRegionView.new()
  add_child(source_view)
  var loaded: Dictionary = source_view.load_view()
  if not loaded.get("ok",false):
   source_view.queue_free()
   source_view = null
   return loaded
 mip_panel.close_panel()
 _source_restore_frozen = vehicle.is_race_frozen()
 vehicle.set_race_frozen(true)
 world.hide()
 vehicle.hide()
 for marker in course_marker_nodes: marker.hide()
 image_panel.hide()
 image_index = -1
 source_view.show()
 source_view.camera.current = true
 source_view_active = true
 return {"ok":true,"active":true,"report":source_view.report}

func toggle_source_track2() -> Dictionary:
 if not ready_for_drive:
  return {"ok":false,"error":"driving preview not ready"}
 _clear_item_fixture("exit")
 if source_track2_active:
  if track2_only_launch:
   return return_to_main_menu()
  vehicle.floor_block_on_wall = _source_track2_saved_floor_block_on_wall
  _source_track2_return_collision_policy_active = false
  source_track2_view.hide()
  source_track2_view.region.hide()
  source_track2_view.terrain_body.collision_layer = 0
  source_track2_view.terrain_body.collision_mask = 0
  for entry: Dictionary in _source_track2_world_colliders:
   if is_instance_valid(entry.node):
    entry.node.collision_layer = entry.layer
    entry.node.collision_mask = entry.mask
  _source_track2_world_colliders.clear()
  world.show()
  vehicle.reset_motion(source_track2_saved_transform.origin,source_track2_saved_transform.basis.get_euler().y)
  vehicle.set_race_frozen(false)
  camera.current = true
  source_track2_active = false
  vehicle.clear_source_gravity()
  source_gravity_report = {}
  preview_environment.ambient_light_color = Color.WHITE
  source_ambient_report = {}
  source_hazard_query = null
  source_hazard_report = {}
  source_hazard_contact = {}
  source_hazard_recovery_profile = {}
  source_hazard_last_recovery = {}
  source_hazard_recovery_count = 0
  source_track2_objective = null
  if source_track2_guide != null:
   source_track2_guide.clear()
  _source_track2_previous_position = Vector3.ZERO
  return {"ok":true,"active":false}
 if source_view_active:
  toggle_source_region_preview()
 if model_view_active:
  toggle_source_model_preview()
 if source_track2_view == null:
  source_track2_view = SandyTrack2Preview.new()
  add_child(source_track2_view)
  var loaded: Dictionary = source_track2_view.load_view()
  if not loaded.get("ok",false):
   source_track2_view.queue_free()
   source_track2_view = null
   return loaded
  source_track2_view.terrain_body.collision_layer = 0
  source_track2_view.terrain_body.collision_mask = 0
  source_track2_view.hide()
 if race_active:
  session.close_shared_reservation()
  held_item.clear()
  race.reset()
  race_active = false
  _race_finish_cleaned = true
 vehicle.set_race_frozen(false)
 source_track2_saved_transform = vehicle.global_transform
 _source_track2_saved_floor_block_on_wall = vehicle.floor_block_on_wall
 _source_track2_return_collision_policy_active = false
 _source_track2_world_colliders.clear()
 for body in world.find_children("*","StaticBody3D",true,false):
  _source_track2_world_colliders.append({"node":body,"layer":body.collision_layer,"mask":body.collision_mask})
  body.collision_layer = 0
  body.collision_mask = 0
 world.hide()
 for marker in course_marker_nodes:
  marker.hide()
 mip_panel.close_panel()
 image_panel.hide()
 original_texture_panel.hide()
 source_track2_view.terrain_body.collision_layer = 1
 source_track2_view.terrain_body.collision_mask = 1
 var spawn: Dictionary = await source_track2_view.resolve_start_transform()
 if not spawn.get("ok",false):
  source_track2_view.terrain_body.collision_layer = 0
  source_track2_view.terrain_body.collision_mask = 0
  for entry: Dictionary in _source_track2_world_colliders:
   if is_instance_valid(entry.node):
    entry.node.collision_layer = entry.layer
    entry.node.collision_mask = entry.mask
  _source_track2_world_colliders.clear()
  world.show()
  return spawn
 source_track2_start_transform = spawn.transform
 vehicle.reset_motion(spawn.transform.origin,spawn.transform.basis.get_euler().y)
 vehicle.global_basis = spawn.transform.basis
 source_track2_view.reset_progression()
 if source_track2_guide == null:
  source_track2_guide = Track2ObjectiveGuide.new()
  source_track2_guide.name = "Track2RebuildObjectiveGuide"
  add_child(source_track2_guide)
 var guide_config: Dictionary = source_track2_guide.configure(source_track2_view.group)
 if not guide_config.get("valid",false):
  source_track2_guide.clear()
 _source_track2_previous_position = vehicle.global_position
 source_track2_view.show()
 source_track2_active = true
 source_gravity_report = SandyGravity.new().load_gravity()
 if source_gravity_report.get("ok",false):
  var gravity_application: Dictionary = vehicle.configure_source_gravity(float(source_gravity_report.source_gravity))
  source_gravity_report["applied"] = gravity_application.get("valid",false)
  source_gravity_report["projection_error"] = gravity_application.get("error","")
 source_hazard_query = SandyHazards.new()
 source_hazard_report = source_hazard_query.load_hazards()
 # Source-record pose under explicit Rebuild slot/axis projection initializes the controller profile.
 source_hazard_recovery_profile = source_hazard_query.configure_initial_recovery(spawn.transform.origin,spawn.transform.basis.get_rotation_quaternion())
 source_hazard_last_recovery = {}
 source_hazard_recovery_count = 0
 source_hazard_contact = {}
 source_ambient_report = SandyAmbient.new().load_light()
 if source_ambient_report.get("ok",false):
  # [O] Selected source ambient RGB. Energy0.6 and Godot shading remain [D].
  preview_environment.ambient_light_color = source_ambient_report.source_rgb
 return {"ok":true,"active":true,"report":source_track2_view.report,"spawn":spawn,"lap_model_supported":false}

func cycle_mip_source() -> Dictionary:
 if not ready_for_drive or source_view_active or model_view_active:
  return {"ok":false,"error":"Driving preview is not active"}
 image_panel.hide()
 image_index = -1
 return mip_panel.cycle_source()

func toggle_source_model_preview() -> Dictionary:
 if not ready_for_drive:
  return {"ok":false,"error":"Driving preview not ready"}
 if model_view_active:
  model_view.hide()
  model_view.camera.current = false
  world.show()
  vehicle.show()
  for marker in course_marker_nodes: marker.show()
  camera.current = true
  vehicle.set_race_frozen(_model_restore_frozen)
  model_view_active = false
  return {"ok":true,"active":false}
 if source_view_active:
  toggle_source_region_preview()
 if model_view == null:
  model_view = SourceModelView.new()
  add_child(model_view)
  var loaded: Dictionary = model_view.load_view()
  if not loaded.get("ok",false):
   model_view.queue_free()
   model_view = null
   return loaded
 _model_restore_frozen = vehicle.is_race_frozen()
 vehicle.set_race_frozen(true)
 world.hide()
 vehicle.hide()
 for marker in course_marker_nodes: marker.hide()
 image_panel.hide()
 image_index = -1
 mip_panel.close_panel()
 model_view.show()
 model_view.camera.current = true
 model_view_active = true
 return {"ok":true,"active":true,"report":model_view.report}

func _live_input() -> int:
 var pads: Array[int] = Input.get_connected_joypads()
 if gamepad_device_id == -1 and not pads.is_empty(): gamepad_device_id = pads[0]
 var sample: Dictionary = GamepadAdapter.poll(gamepad_device_id,gamepad_tuning)
 return resolve_live_input(_keyboard_input(),sample)

func resolve_live_input(keyboard_packed: int,gamepad_sample: Dictionary) -> int:
 gamepad_connected = gamepad_sample.get("valid",false) and gamepad_sample.get("connected",false)
 if keyboard_packed != 0: return keyboard_packed
 if not gamepad_connected: return 0
 return int(gamepad_sample.get("packed_input",0))
