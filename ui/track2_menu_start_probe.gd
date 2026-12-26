extends Node
const HandProbe = preload("res://ui/native_hand_handoff_probe.gd")
const LapProbe = preload("res://ui/source_lap_finish_probe.gd")
const MapProbe = preload("res://ui/source_map_probe.gd")
const RankProbe = preload("res://ui/source_rank_item_probe.gd")
const FieldProbe = preload("res://ui/source_type1_field_probe.gd")
const GravityProbe = preload("res://ui/source_gravity_probe.gd")
const CarProbe = preload("res://ui/source_car_feedback_probe.gd")
const PacketProbe = preload("res://ui/source_fire_packet_probe.gd")
const AudioGain = preload("res://gameplay/items/source_audio_gain.gd")
const AudioPitch = preload("res://gameplay/items/source_audio_pitch.gd")

const PREVIEW_SCENE_PATH: String = "res://gameplay/drive_preview.tscn"
const MAIN_MENU_SCENE_PATH: String = "res://ui/main_menu.tscn"

var checks: int = 0
var failures: Array[String] = []

func run(menu: Node) -> void:
	var tree: SceneTree = get_tree()
	_check(menu == tree.current_scene and menu.scene_file_path == MAIN_MENU_SCENE_PATH, "default exported scene is the main menu")
	var menu_button: Button = menu.get("_preview_button") as Button
	_check(menu_button != null, "real Sandy Track 2 menu button exists")
	if menu_button == null:
		_finish(tree)
		return
	menu.preview_persistence_enabled = false
	menu_button.emit_signal("pressed")
	var preview: Node = null
	for frame in range(2400):
		await tree.physics_frame
		var current: Node = tree.current_scene
		if current != null and current != menu and current.scene_file_path == PREVIEW_SCENE_PATH:
			if current.ready_for_drive and current.source_track2_active and not current._track2_startup_pending and str(current.hud.text).begins_with("SANDY – QUELLGELÄNDE"):
				preview = current
				break
	_check(preview != null, "normal menu action reaches a ready active Track 2 preview")
	if preview == null:
		var current_scene: Node = tree.current_scene
		var failure_context: Dictionary = {"current_scene": current_scene.scene_file_path if current_scene != null else "<none>"}
		if current_scene != null and current_scene.has_method("get") and current_scene.get("hud") is Label:
			failure_context["hud"] = str(current_scene.get("hud").text)
		_finish(tree, failure_context)
		return
	_check(preview.track2_only_launch and preview.world.name == "UnusedSyntheticWorld", "menu-driven path bypasses the excluded synthetic terrain fixture")
	_check(preview.course_definition.is_empty() and preview.course_marker_nodes.is_empty(), "menu-driven Track 2 did not create the synthetic course")
	var world_report: Dictionary = preview.source_track2_view.report
	_check(bool(world_report.get("ok", false)) and int(world_report.get("vertices", 0)) == 54225 and int(world_report.get("triangles", 0)) == 107520, "exported menu path loaded the expected provisional Sandy terrain mesh")
	_check(int(world_report.get("checkpoint_sources", 0)) == 9 and int(world_report.get("terrain_collider_count", 0)) == 1, "exported menu path loaded nine source landmarks and one terrain collider")
	_check(not world_report.get("terrain_manifest_sha256", "").is_empty() and not world_report.get("checkpoint_catalog_sha256", "").is_empty(), "external terrain and checkpoint manifests resolved")
	_check(preview.source_track2_guide != null and str(preview.hud.text).contains("Startmarker 1") and str(preview.hud.text).contains("kein Routennavi"), "initial objective hint is available without claiming route navigation")
	if OS.get_cmdline_user_args().has("--verify-item-fixture"):
		await _verify_item_fixture(preview)
	if OS.get_cmdline_user_args().has("--verify-native-item"):
		var hand_probe: RefCounted = HandProbe.new()
		var hand_report: Dictionary = await hand_probe.run(preview,tree)
		checks += hand_report.checks
		for label: String in hand_report.failures:
			failures.append(label)
		await _verify_native_item(preview)
		await _verify_broadcast_item(preview)
		await _verify_multiple_native_owners(preview)
		await _verify_signed_late_hit(preview)
		await _verify_owner_motion_item(preview)
	if OS.get_cmdline_user_args().has("--verify-source-laps"):
		var lap_report: Dictionary = LapProbe.new().run(preview)
		checks += lap_report.checks
		for label: String in lap_report.failures: failures.append(label)
	if OS.get_cmdline_user_args().has("--verify-source-map"):
		var map_report: Dictionary = MapProbe.new().run(preview)
		checks += map_report.checks
		for label: String in map_report.failures: failures.append(label)
	if OS.get_cmdline_user_args().has("--verify-source-rank"):
		var rank_report: Dictionary = await RankProbe.new().run(preview,tree)
		checks += rank_report.checks
		for label: String in rank_report.failures: failures.append(label)
	if OS.get_cmdline_user_args().has("--verify-source-type1-field"):
		var field_report: Dictionary = await FieldProbe.new().run(preview,tree)
		checks += field_report.checks
		for label: String in field_report.failures: failures.append(label)
	if OS.get_cmdline_user_args().has("--verify-source-gravity"):
		var gravity_report: Dictionary = GravityProbe.new().run(preview)
		checks += gravity_report.checks
		for label: String in gravity_report.failures: failures.append(label)
	if OS.get_cmdline_user_args().has("--verify-car-feedback"):
		var car_report: Dictionary = await CarProbe.new().run(preview,tree)
		checks += car_report.checks
		for label: String in car_report.failures: failures.append(label)
	if OS.get_cmdline_user_args().has("--verify-source-fire-packets"):
		var packet_report: Dictionary = await PacketProbe.new().run(preview,tree)
		checks += packet_report.checks
		for label: String in packet_report.failures: failures.append(label)
	var car_monitor: Node = preview.car_feedback_audio_monitor
	var had_car_monitor: bool = is_instance_valid(car_monitor)
	if OS.get_cmdline_user_args().has("--verify-source-model"):
		await _verify_source_models(preview)
	var return_button: Button = preview.menu_return_button
	return_button.emit_signal("pressed")
	var returned: Node = null
	for frame in range(600):
		await tree.process_frame
		var current: Node = tree.current_scene
		if current != null and current.scene_file_path == MAIN_MENU_SCENE_PATH:
			returned = current
			break
	_check(returned != null and not is_instance_valid(preview), "preview return frees the scene and restores the main menu")
	if had_car_monitor:
		_check(not is_instance_valid(car_monitor),"menu return frees separate car feedback players")
	if tree.has_meta(&"lr2_item_probe_runtime"):
		var item_runtime: RefCounted = tree.get_meta(&"lr2_item_probe_runtime")
		_check(item_runtime.snapshot().closed and item_runtime.snapshot().pool.claim_count == 0 and item_runtime.snapshot().natives.is_empty(), "export menu teardown releases all held items")
		tree.remove_meta(&"lr2_item_probe_runtime")
	if tree.has_meta(&"lr2_item_probe_audio"):
		_check(not is_instance_valid(tree.get_meta(&"lr2_item_probe_audio")),"export menu teardown frees the item audio monitor and its players")
		tree.remove_meta(&"lr2_item_probe_audio")
	_finish(tree)

func _press(key: Key) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	for frame in range(3):
		await get_tree().physics_frame
	event = InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	for frame in range(3):
		await get_tree().physics_frame

func _verify_item_fixture(preview: Node) -> void:
	await _press(KEY_F2)
	_check(preview.item_fixture_enabled, "export F2 opens explicit item fixture")
	if not preview.item_fixture_enabled:
		return
	var runtime: RefCounted = preview.item_runtime
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	# Synthetic positioning, actual input and productive runtime. No human-drive claim.
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	await _press(KEY_I)
	_check(runtime.snapshot().pool.claim_count == 1, "export pickup claims pool")
	await _press(KEY_F)
	_check(runtime.snapshot().actors["fixture-target"].callback_count == 1 and runtime.snapshot().pool.claim_count == 0, "export callback and release")
	var first_car: Dictionary = runtime.snapshot().actors["fixture-target"].receiver_state
	_check(first_car.durability < 1.0 and first_car.gate_19c == 2.0, "export source scalar receiver changes fixture car")
	await _press(KEY_F)
	_check(runtime.snapshot().actors["fixture-target"].callback_count == 1, "export duplicate fire rejected")
	await _press(KEY_I)
	await _press(KEY_F)
	_check(runtime.snapshot().actors["fixture-target"].callback_count == 2, "export item reusable")
	_check(runtime.snapshot().actors["fixture-target"].receiver_state.durability == first_car.durability, "export player gate prevents repeated scalar effect")
	preview.vehicle.rebuild_tuning.source_delta_factor = 1.0
	for frame in range(240):
		await get_tree().physics_frame
		if runtime.snapshot().actors["fixture-target"].receiver_state.gate_19c <= 0.0:
			break
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	_check(runtime.snapshot().actors["fixture-target"].receiver_state.gate_19c == 0.0, "export source gate recovers with explicit Rebuild time mapping")
	preview._process(0.0)
	var target_label: Label3D = preview.item_fixture.get_node("ExplicitItemTestFixture/TestTargetLabel")
	_check(target_label.text.contains("Skalar:") and target_label.text.contains("offen"), "export target displays scalar and recovered gate")
	await _press(KEY_I)
	await _press(KEY_F)
	_check(runtime.snapshot().actors["fixture-target"].receiver_state.durability < first_car.durability, "export effect reusable after recovery without resetting car")
	await _press(KEY_I)
	await _press(KEY_R)
	_check(runtime.snapshot().actors["fixture-target"].callback_count == 0 and runtime.snapshot().pool.claim_count == 0, "export reset clears item/target")
	_check(runtime.snapshot().actors["fixture-target"].receiver_state.durability == 1.0, "export reset restores initial fixture car scalar")
	preview._process(0.0)
	_check(preview.hud.text.contains("keine Originalwaffe"), "export feedback keeps provenance explicit")
	# Leave a held item so the existing normal return-button path verifies teardown.
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	await _press(KEY_I)
	get_tree().set_meta(&"lr2_item_probe_runtime",runtime)

func _verify_native_item(preview: Node) -> void:
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	await _press(KEY_F3)
	_check(preview.native_item_mode and preview.native_item_source.native_pool_type == 6, "export consumes proved native numeric type6 source")
	if not preview.native_item_mode:
		return
	var runtime: RefCounted = preview.item_runtime
	var profile: Dictionary = runtime.snapshot().actors["local-preview"].receiver_state
	_check(profile.source_damage_initializer == "004409a0" and profile.source_child_registry_count_60 == 3 and profile.part_step == 4.0,"export native receiver consumes source base-Car initialization formula")
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	await _press(KEY_I)
	_check(runtime.snapshot().pool.claim_count == 1 and runtime.snapshot().native.radius_1a0 == 2.0, "export native acquisition owns pool with source initialization")
	_check(runtime.snapshot().native.pool_state_184 == 2 and runtime.snapshot().native.readiness_18c == 5.0, "export acquired native readiness starts at source five")
	await _press(KEY_F)
	_check(runtime.snapshot().native.pool_state_184 == 3 and runtime.snapshot().native.phase_1b0 == 0, "export first fire only makes acquired item ready")
	await _press(KEY_F)
	_check(runtime.snapshot().pool.claim_count == 1 and runtime.snapshot().native.phase_1b0 == 2, "export native arm holds claim until lifecycle ends")
	var radial_audio: Node = preview.native_item_audio_monitor
	_check(is_instance_valid(radial_audio) and radial_audio.snapshot().loaded and is_instance_valid(radial_audio.get_player("local-preview","254")),"native type6 arm consumes original TBCHARGE into an actual player")
	_check(radial_audio.get_player("local-preview","254").stream.loop_mode == AudioStreamWAV.LOOP_FORWARD,"actual TBCHARGE playback consumes proven native looping flag")
	_check
	# Hold through the source old-time release gate before testing TBDROP.
	var radial_hold: InputEventKey = InputEventKey.new()
	radial_hold.keycode = KEY_F
	radial_hold.physical_keycode = KEY_F
	radial_hold.pressed = true
	Input.parse_input_event(radial_hold)
	Input.flush_buffered_events()
	preview.vehicle.rebuild_tuning.source_delta_factor = 15.0
	for frame in range(16):
		await get_tree().physics_frame
		if runtime.snapshot().native.get("time_19c",0.0) >= 1.5:
			break
	var observed_charge_rate: float = PackedFloat32Array([runtime.snapshot().native.time_19c * 0.125 + 0.5])[0]
	var charge_pitch: Dictionary = AudioPitch.project(radial_audio.get_player("local-preview","254").stream.mix_rate,observed_charge_rate,"nearest_even")
	var observed_charge_gain: float = PackedFloat32Array([runtime.snapshot().native.time_19c * 0.25 + 0.5])[0]
	var charge_gain: Dictionary = AudioGain.project(observed_charge_gain,observed_charge_gain,1.0,"pc_factor4_nonspatial")
	_check(is_equal_approx(radial_audio.get_player("local-preview","254").volume_db,charge_gain.volume_db),"source charge-time gain reaches actual player under explicit nonspatial monitor policy")
	_check(is_equal_approx(radial_audio.get_player("local-preview","254").pitch_scale,charge_pitch.pitch_scale),"source charge-time modulation reaches actual player frequency projection")
	radial_hold = InputEventKey.new()
	radial_hold.keycode = KEY_F
	radial_hold.physical_keycode = KEY_F
	Input.parse_input_event(radial_hold)
	Input.flush_buffered_events()
	preview.vehicle.rebuild_tuning.source_delta_factor = 60.0
	var expanded: bool = false
	for frame in range(360):
		await get_tree().physics_frame
		var active: Dictionary = runtime.snapshot().native
		if active.get("phase_1b0",0) == 4 and active.get("radius_1a0",0.0) > 2.0:
			expanded = true
		if runtime.snapshot().pool.claim_count == 0:
			break
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	_check(expanded and runtime.snapshot().pool.claim_count == 0, "export native radius lifecycle expires and frees pool")
	_check(is_instance_valid(radial_audio.get_player("local-preview","250")),"native held-release event resolves original TBDROP player")
	_check(is_instance_valid(radial_audio.get_player("local-preview","24c")),"native phase3 event resolves original TBFIRE player")
	_check(not radial_audio.get_player("local-preview","254").playing,"native phase3 source stop silences TBCHARGE handle")
	_check(runtime.snapshot().actors["fixture-target"].callback_count == 1 and runtime.snapshot().actors["fixture-target"].receiver_state.durability < 15.0, "export native callback affects car once per manager-slot latch")
	await _press(KEY_I)
	preview.vehicle.rebuild_tuning.source_delta_factor = 60.0
	for frame in range(20):
		await get_tree().physics_frame
		if runtime.snapshot().native.pool_state_184 == 3:
			break
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	_check(runtime.snapshot().native.pool_state_184 == 3 and runtime.snapshot().native.phase_1b0 == 0, "export native countdown readies without arming")
	await _press(KEY_F)
	_check(runtime.snapshot().native.phase_1b0 == 2, "export one fire arms naturally ready item")
	await _press(KEY_O)
	_check(runtime.snapshot().pool.claim_count == 0 and runtime.snapshot().native.is_empty(), "export manual native cancellation")
	_check(not radial_audio.get_player("local-preview","254").playing,"host owner cancellation stops released class6 loop without inventing a native stop event")
	_check
	await _press(KEY_I)
	await _press(KEY_R)
	_check(runtime.snapshot().pool.claim_count == 0 and runtime.snapshot().actors["fixture-target"].receiver_state.durability == 15.0, "export native reset restores fixture and ownership")
	preview._process(0.0)
	_check(preview.hud.text.contains("SOURCE-ITEM TYP 6") and preview.hud.text.contains("Medienbindung: unverifiziert"), "export source HUD reports resource limitations")
	# Real body effect through held-key source owner callback, with synthetic timing.
	# Keep the physical impulse isolated while accelerating the source item clock.
	var motion_test_gravity: float = float(preview.vehicle.rebuild_tuning.gravity)
	preview.vehicle.rebuild_tuning.gravity = 0.0
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(false)
	await _press(KEY_I)
	await _press(KEY_F)
	var hit_generation: int = preview.vehicle.input_generation
	var held: InputEventKey = InputEventKey.new()
	held.keycode = KEY_F
	held.physical_keycode = KEY_F
	held.pressed = true
	Input.parse_input_event(held)
	Input.flush_buffered_events()
	preview.vehicle.rebuild_tuning.source_delta_factor = 60.0
	var before_hit_height: float = preview.vehicle.global_position.y
	for frame in range(40):
		await get_tree().physics_frame
		if runtime.snapshot().actors["local-preview"].callback_count > 0:
			break
		before_hit_height = preview.vehicle.global_position.y
	held = InputEventKey.new()
	held.keycode = KEY_F
	held.physical_keycode = KEY_F
	Input.parse_input_event(held)
	Input.flush_buffered_events()
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	var self_event: Dictionary = runtime.snapshot().actors["local-preview"].last_callback
	_check(self_event.get("owner_callback",false) and self_event.get("receiver_result",{}).get("accepted",false),"held native source branch actually dispatches accepted owner callback")
	_check(preview.vehicle.velocity.y > 0.0,"source owner callback changes actual body vertical velocity")
	_check(runtime.snapshot().actors["local-preview"].receiver_state.part_count == 2 and runtime.snapshot().actors["local-preview"].receiver_state.part_flags == [4,1,1],"export owner hit updates logical parts in same native receiver")
	preview._process(0.0)
	_check(preview.hud.text.contains("Logische Testteile") and preview.hud.text.contains("keine Meshabtrennung"),"export HUD identifies logical parts and rendering limit")
	for frame in range(2):
		await get_tree().physics_frame
	_check(preview.vehicle.global_position.y > before_hit_height,"actual body rises through existing movement/collision path")
	var after_hit_velocity: Vector3 = preview.vehicle.velocity
	preview._apply_native_motion_events([self_event],hit_generation)
	_check(preview.vehicle.velocity == after_hit_velocity,"same native event cannot apply motion twice")
	preview.vehicle.rebuild_tuning.gravity = motion_test_gravity
	preview.vehicle.reset_motion(preview.item_fixture_pickup + Vector3(10,0,0),0.0)
	preview.vehicle.set_race_frozen(true)
	var damaged: Dictionary = runtime.snapshot().actors["local-preview"].receiver_state
	await _press(KEY_Q)
	_check(runtime.snapshot().actors["local-preview"].receiver_state == damaged,"repair contact outside explicit diagnostic marker rejected")
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	await _press(KEY_Q)
	var repaired: Dictionary = runtime.snapshot().actors["local-preview"].receiver_state
	_check(repaired.durability > damaged.durability and repaired.part_count == 3 and repaired.part_flags == [2,1,1],"Q contact repairs scalar and restores reverse detached logical part through source path")
	await _press(KEY_Q)
	_check(runtime.snapshot().actors["local-preview"].receiver_state == repaired,"source repair contact gate prevents repeated Q mutation")
	preview.vehicle.rebuild_tuning.source_delta_factor = 1.0
	for frame in range(20):
		await get_tree().physics_frame
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	await _press(KEY_Q)
	_check(runtime.snapshot().actors["local-preview"].receiver_state.durability == 15.0,"source contact gate recovers and next repair clamps at explicit maximum")
	preview.vehicle.rebuild_tuning.source_delta_factor = 60.0
	for frame in range(6):
		await get_tree().physics_frame
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	var completed: Dictionary = runtime.snapshot().actors["local-preview"].receiver_state
	_check(completed.part_flags == [1,1,1] and completed.part_count == 3,"source timer completes pending restoration without changing part counter")
	_check(completed.durability == 15.0,"part restoration completion preserves repaired scalar")
	await _press(KEY_R)
	var reset_velocity: Vector3 = preview.vehicle.velocity
	preview._apply_native_motion_events([self_event],hit_generation)
	_check(preview.vehicle.velocity == reset_velocity,"old generation callback cannot move reset body")
	_check(runtime.snapshot().actors["local-preview"].receiver_state.part_count == 3 and runtime.snapshot().actors["local-preview"].receiver_state.part_flags == [1,1,1],"export reset restores initial logical parts")

	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	await _press(KEY_I)
	get_tree().set_meta(&"lr2_item_probe_runtime",runtime)

func _verify_broadcast_item(preview: Node) -> void:
	var runtime: RefCounted = preview.item_runtime
	var previous_runtime: RefCounted = runtime
	await _press(KEY_F7)
	_check(previous_runtime.snapshot().closed and preview.native_item_mode and preview.native_item_type == 2,"F7 switches source class and cleans previous native ownership")
	runtime = preview.item_runtime
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	runtime.set_actor_position("fixture-target",Vector3(100000,100000,100000))
	await _press(KEY_I)
	_check(runtime.snapshot().pool.claim_count == 1 and runtime.snapshot().native.native_type == 2,"class2 acquisition uses shared pool and proved native identity")
	await _press(KEY_F)
	_check(runtime.snapshot().native.pool_state_184 == 3,"class2 first fire readies acquired item")
	await _press(KEY_F)
	_check(runtime.snapshot().native.phase_188 == 1,"class2 arm starts native setup phase")
	var broadcast_audio: Node = preview.native_item_audio_monitor
	_check(is_instance_valid(broadcast_audio.get_player("local-preview","6b0")),"native type2 arm consumes original SWCHARGE player")
	_check(broadcast_audio.get_player("local-preview","6b0").stream.loop_mode == AudioStreamWAV.LOOP_DISABLED,"actual SWCHARGE retains source one-shot playback")
	_check
	preview.vehicle.rebuild_tuning.source_delta_factor = 15.0
	for frame in range(240):
		await get_tree().physics_frame
		if runtime.snapshot().pool.claim_count == 0:
			break
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	var broadcast: Dictionary = runtime.snapshot()
	_check(broadcast.pool.claim_count == 0 and broadcast.native.is_empty(),"class2 natural expiry releases shared ownership")
	_check(is_instance_valid(broadcast_audio.get_player("local-preview","6b4")),"native type2 charge transition consumes original SWFIRE player")
	_check(is_instance_valid(broadcast_audio.get_player("local-preview","6b8")),"native type2 pulsecount-two update consumes original SWRUMBLE player")
	_check(broadcast.actors["fixture-target"].callback_count == 8 and broadcast.actors["fixture-target"].receiver_state.durability == 7.0,"class2 broadcasts eight source damage-one callbacks without distance gating")
	_check(broadcast.actors["local-preview"].callback_count == 0 and broadcast.actors["local-preview"].receiver_state.durability == 15.0,"class2 broadcast excludes actual owner")
	_check(broadcast.actors["fixture-target"].receiver_state.gate_19c == 0.0,"class2 default damage branch does not increment type6 player gate")
	preview.vehicle.set_race_frozen(false)
	preview.vehicle.velocity = Vector3(4,0,0)
	var other_owner_hit: Dictionary = broadcast.actors["fixture-target"].last_callback.duplicate(true)
	other_owner_hit.target = "local-preview"
	preview._apply_native_motion_events([other_owner_hit],preview.vehicle.input_generation)
	_check(preview.vehicle.velocity == Vector3(4,0,0),"received class2 callback cannot enter type6 physical hit adapter")
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	preview._process(0.0)
	_check(preview.hud.text.contains("SOURCE-ITEM TYP 2") and preview.hud.text.contains("ohne Radius"),"HUD exposes source broadcast contract without radial claim")
	await _press(KEY_I)
	await _press(KEY_F)
	await _press(KEY_F)
	await _press(KEY_O)
	_check(runtime.snapshot().pool.claim_count == 0 and runtime.snapshot().native.is_empty(),"class2 can be reused and explicitly cancelled")
	await _press(KEY_I)
	await _press(KEY_R)
	_check(runtime.snapshot().pool.claim_count == 0 and runtime.snapshot().actors["fixture-target"].receiver_state.durability == 15.0,"reset restores class2 fixture baseline and ownership")
	_check(broadcast_audio.snapshot().playing == 0,"host reset stops remaining type2 diagnostic players")
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	await _press(KEY_I)
	get_tree().set_meta(&"lr2_item_probe_runtime",runtime)

func _verify_multiple_native_owners(preview: Node) -> void:
	var runtime: RefCounted = preview.item_runtime
	await _press(KEY_F3)
	runtime = preview.item_runtime
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	await _press(KEY_I)
	await _press(KEY_F)
	await _press(KEY_F)
	await _press(KEY_F8)
	var parallel: Dictionary = runtime.snapshot()
	_check(parallel.pool.claim_count == 2 and parallel.natives.size() == 2 and parallel.native.native_type == 6 and parallel.natives["fixture-target"].native_type == 2,"distinct owners hold class6 and class2 concurrently in separate source slots")
	await _press(KEY_F8)
	_check(runtime.snapshot().natives["fixture-target"].pool_state_184 == 3 and runtime.snapshot().native.pool_state_184 == 5,"second owner readiness does not alter local armed item")
	await _press(KEY_F8)
	_check(runtime.snapshot().natives["fixture-target"].phase_188 == 1,"second owner arms independently through F8")
	preview.vehicle.rebuild_tuning.source_delta_factor = 15.0
	for frame in range(300):
		await get_tree().physics_frame
		if runtime.snapshot().natives.is_empty():
			break
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	parallel = runtime.snapshot()
	_check(parallel.natives.is_empty() and parallel.native.is_empty() and parallel.pool.claim_count == 0,"both native lifecycles expire and free their individual pool slots")
	_check(parallel.actors["local-preview"].callback_count == 8 and parallel.actors["local-preview"].receiver_state.durability == 7.0,"second owner's eight broadcasts affect actual local receiver while excluding itself")
	_check(parallel.actors["fixture-target"].callback_count == 1,"local radial effect independently reaches second owner once")
	await _press(KEY_I)
	await _press(KEY_F8)
	await _press(KEY_O)
	_check(runtime.snapshot().native.is_empty() and runtime.snapshot().natives.has("fixture-target") and runtime.snapshot().pool.claim_count == 1,"local cancel preserves other owner's native reservation")
	await _press(KEY_R)
	_check(runtime.snapshot().natives.is_empty() and runtime.snapshot().actors["local-preview"].receiver_state.durability == 15.0 and runtime.snapshot().actors["fixture-target"].receiver_state.durability == 15.0,"reset clears both owners and restores both receiver baselines")
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	await _press(KEY_I)
	await _press(KEY_F8)
	get_tree().set_meta(&"lr2_item_probe_runtime",runtime)

func _verify_signed_late_hit(preview: Node) -> void:
	var runtime: RefCounted = preview.item_runtime
	await _press(KEY_R)
	var late_origin: Vector3 = runtime.snapshot().actors["fixture-target"].position
	runtime.pickup_native("fixture-target",6)
	runtime.fire_native("fixture-target")
	runtime.fire_native("fixture-target")
	preview.vehicle.reset_motion(late_origin+Vector3(100000,0,0),0.0)
	preview.vehicle.set_race_frozen(true)
	preview.vehicle.rebuild_tuning.source_delta_factor = 15.0
	var late_ready: bool = false
	var late_radius: float = 0.0
	for frame in range(240):
		await get_tree().physics_frame
		var late_state: Dictionary = runtime.snapshot().natives.get("fixture-target",{})
		if late_state.get("phase_1b0",0) == 4 and float(late_state.radius_1a0)+float(late_state.growth_1a8)>50.0:
			late_ready = true
			late_radius = float(late_state.radius_1a0)+float(late_state.growth_1a8)
			break
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	_check(late_ready,"native radial lifecycle reaches actual signed expiry boundary before late entrant")
	if late_ready:
		var saved_gravity: float = preview.vehicle.rebuild_tuning.gravity
		preview.vehicle.rebuild_tuning.gravity = 0.0
		preview.vehicle.reset_motion(late_origin+Vector3(0,late_radius-0.01,0),0.0)
		preview.vehicle.set_race_frozen(false)
		preview.vehicle.rebuild_tuning.source_delta_factor = 15.0
		for frame in range(8):
			await get_tree().physics_frame
			if runtime.snapshot().actors["local-preview"].callback_count > 0:
				break
		preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
		var late_actor: Dictionary = runtime.snapshot().actors["local-preview"]
		var late_callback: Dictionary = late_actor.last_callback
		_check(late_callback.get("value",0.0)<0.0 and late_callback.get("receiver_result",{}).get("accepted",false) and late_actor.receiver_state.durability>15.0 and runtime.snapshot().pool.claim_count == 0,"actual late radius callback remains signed through receiver and atomic pool release without maximum clamp")
		_check(preview.vehicle.velocity.y<0.0,"signed source callback moves actual airborne body downward with gravity disabled")
		preview.vehicle.rebuild_tuning.gravity = saved_gravity
		_check(runtime.advance_source_tick(0.0).get("valid",false),"above-maximum signed-hit state remains valid for source update")
		preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
		preview.vehicle.set_race_frozen(true)
		await _press(KEY_Q)
		_check(runtime.snapshot().actors["local-preview"].receiver_state.durability == 15.0,"subsequent real diagnostic contact follows original repair cap from above-maximum state")
	await _press(KEY_R)
	_check(runtime.snapshot().natives.is_empty() and runtime.snapshot().actors["local-preview"].receiver_state.durability == 15.0,"reset clears late-hit state and all native owners")
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	await _press(KEY_I)
	await _press(KEY_F8)
	get_tree().set_meta(&"lr2_item_probe_runtime",runtime)

func _verify_owner_motion_item(preview: Node) -> void:
	var runtime: RefCounted = preview.item_runtime
	var before_owner_runtime: RefCounted = runtime
	await _press(KEY_F11)
	runtime = preview.item_runtime
	_check(before_owner_runtime.snapshot().closed and preview.native_item_type == 1 and preview.native_item_source.native_pool_capacity == 2,"F11 switches to proved class1 and releases previous source owners")
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	await _press(KEY_I)
	_check(runtime.snapshot().native.native_type == 1 and runtime.snapshot().pool.claim_count == 1,"class1 acquisition uses its source pool")
	await _press(KEY_F)
	_check(runtime.snapshot().native.pool_state_184 == 3,"class1 first fire readies acquired item")
	var owner_gravity: float = preview.vehicle.rebuild_tuning.gravity
	preview.vehicle.rebuild_tuning.gravity = 0.0
	preview.vehicle.reset_motion(preview.item_fixture_pickup+Vector3(0,5,0),0.0)
	preview.vehicle.set_race_frozen(false)
	var owner_start_height: float = preview.vehicle.global_position.y
	var owner_held: InputEventKey = InputEventKey.new()
	owner_held.keycode = KEY_F
	owner_held.physical_keycode = KEY_F
	owner_held.pressed = true
	Input.parse_input_event(owner_held)
	Input.flush_buffered_events()
	for frame in range(2):
		await get_tree().physics_frame
	var owner_audio: Node = preview.native_item_audio_monitor
	_check(is_instance_valid(owner_audio) and owner_audio.snapshot().loaded,"native arm resolves actual PC-loader AIF cache")
	if is_instance_valid(owner_audio) and owner_audio.snapshot().loaded:
		var charge_player: AudioStreamPlayer = owner_audio.get_player("local-preview","4598")
		var wind_player: AudioStreamPlayer = owner_audio.get_player("local-preview","459c")
		_check(is_instance_valid(charge_player) and charge_player.playing and charge_player.stream.data.size()>0,"source arm starts actual NCHARGE PCM playback")
		_check(is_instance_valid(wind_player) and wind_player.playing and wind_player.stream.data.size()>0,"source arm starts separate CAVEWIND handle")
		_check(wind_player.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and charge_player.stream.loop_mode == AudioStreamWAV.LOOP_DISABLED,"actual type1 wind loops while NCHARGE remains one-shot")
		_check
	preview.vehicle.rebuild_tuning.source_delta_factor = 15.0
	for frame in range(160):
		await get_tree().physics_frame
		if runtime.snapshot().actors["local-preview"].callback_count > 0:
			break
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	owner_held = InputEventKey.new()
	owner_held.keycode = KEY_F
	owner_held.physical_keycode = KEY_F
	Input.parse_input_event(owner_held)
	Input.flush_buffered_events()
	var observed_wind_rate: float = PackedFloat32Array([runtime.snapshot().native.radius_1a4 / 1.2999999523162842 * 1.5 + 0.5])[0]
	var wind_pitch: Dictionary = AudioPitch.project(owner_audio.get_player("local-preview","459c").stream.mix_rate,observed_wind_rate,"nearest_even")
	var observed_wind_gain: float = PackedFloat32Array([(runtime.snapshot().native.radius_1a4 / 1.2999999523162842 + 1.0) * 0.5])[0]
	var wind_gain: Dictionary = AudioGain.project(observed_wind_gain,observed_wind_gain,1.0,"pc_factor4_nonspatial")
	_check(is_equal_approx(owner_audio.get_player("local-preview","459c").volume_db,wind_gain.volume_db),"source radius gain reaches actual wind player under explicit nonspatial monitor policy")
	_check(is_equal_approx(owner_audio.get_player("local-preview","459c").pitch_scale,wind_pitch.pitch_scale),"source radius modulation reaches actual wind player frequency projection")
	var type1_actor: Dictionary = runtime.snapshot().actors["local-preview"]
	var type1_event: Dictionary = type1_actor.last_callback
	_check(type1_event.get("type",0) == 1 and type1_event.get("extra",{}).get("tag",0) == 1 and type1_event.get("receiver_result",{}).get("motion_kind","") == "source_type1","held source class1 dispatches exact owner Tag1 callback to motion receiver")
	_check(type1_actor.receiver_state.durability == 15.0 and not type1_event.get("receiver_result",{}).get("damage_applied",true) and type1_actor.receiver_state.gate_19c>0.0,"class1 adds source player gate while preserving car scalar")
	_check(preview.vehicle.velocity.y>0.0,"class1 owner callback launches actual body through separate source motion adapter")
	for frame in range(2):
		await get_tree().physics_frame
	_check(preview.vehicle.global_position.y>owner_start_height,"class1 actual body rises with test gravity disabled")
	var owner_velocity: Vector3 = preview.vehicle.velocity
	preview._apply_native_motion_events([type1_event],preview.vehicle.input_generation)
	_check(preview.vehicle.velocity == owner_velocity,"class1 replay cannot apply owner motion twice")
	preview.vehicle.rebuild_tuning.source_delta_factor = 60.0
	for frame in range(180):
		await get_tree().physics_frame
		if runtime.snapshot().natives.is_empty():
			break
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	preview.vehicle.rebuild_tuning.gravity = owner_gravity
	_check(runtime.snapshot().pool.claim_count == 0 and runtime.snapshot().natives.is_empty() and runtime.snapshot().actors["local-preview"].callback_count == 1,"class1 fades and naturally releases without repeat owner callback")
	if is_instance_valid(owner_audio) and owner_audio.snapshot().loaded:
		_check(not owner_audio.get_player("local-preview","459c").playing,"source expiry stops actual CAVEWIND playback")
		_check(is_instance_valid(owner_audio.get_player("local-preview","45a0")),"first fade tick consumed NDISSAP event into actual player")
	preview._process(0.0)
	_check(preview.hud.text.contains("SOURCE-ITEM TYP 1") and preview.hud.text.contains("kein Skalar-Schaden"),"HUD exposes actual source class1 motion without damage claim")
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	await _press(KEY_I)
	await _press(KEY_F)
	await _press(KEY_F)
	preview.vehicle.rebuild_tuning.source_delta_factor = 60.0
	for frame in range(20):
		await get_tree().physics_frame
		if runtime.snapshot().native.get("phase_188",0) == 4:
			break
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	_check(is_instance_valid(owner_audio.get_player("local-preview","45a4")),"early release consumes NDROP source event into an actual player")
	await _press(KEY_O)
	_check(not owner_audio.get_player("local-preview","459c").playing,"explicit cancellation stops the current owner wind handle")
	_check(runtime.snapshot().pool.claim_count == 0 and runtime.snapshot().natives.is_empty(),"class1 reuse and explicit cancellation free its own reservation")
	await _press(KEY_I)
	await _press(KEY_R)
	_check(runtime.snapshot().natives.is_empty() and runtime.snapshot().actors["local-preview"].callback_count == 0,"reset clears class1 owner callback and lifecycle")
	_check(owner_audio.snapshot().playing == 0,"reset stops all diagnostic item audio handles")
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	await _press(KEY_I)
	await _press(KEY_F8)
	await _press(KEY_F)
	await _press(KEY_F)
	_check(owner_audio.snapshot().playing>0,"real item playback is active before exported menu teardown")
	get_tree().set_meta(&"lr2_item_probe_audio",owner_audio)
	get_tree().set_meta(&"lr2_item_probe_runtime",runtime)

func _verify_source_models(preview: Node) -> void:
	await _press(KEY_K)
	_check(preview.model_view_active, "export real K input opens original model viewer")
	if not preview.model_view_active:
		return
	_check(preview.model_view.catalog.size() == 54, "export catalog retains ten models and appends 44 supported original environment models")
	await _press(KEY_U)
	_check(preview.model_view.source_mesh_index == 0 and preview.model_view.model.get_source_mesh_catalog().size() > 0, "export U selects existing original source mesh")
	preview._process(0.0)
	_check(preview.hud.text.contains("keine Schadenspartbindung"), "export source mesh inspection does not claim vehicle part binding")
	await _press(KEY_U)
	_check(preview.model_view.source_mesh_index == -1, "export U wraps one-mesh default back to all original meshes")
	var mesh_node: MeshInstance3D = preview.model_view.model.get_child(0)
	var arrays: Array = mesh_node.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var center: Vector3 = (points[indices[0]]+points[indices[1]]+points[indices[2]])/3.0
	var normal: Vector3 = (points[indices[1]]-points[indices[0]]).cross(points[indices[2]]-points[indices[0]]).normalized()
	preview.set_process(false)
	preview.model_view.camera.global_position = preview.model_view.model.to_global(center+normal*5.0)
	preview.model_view.camera.look_at(preview.model_view.model.to_global(center),Vector3.RIGHT if absf(normal.dot(Vector3.UP))>0.9 else Vector3.UP)
	var camera_before: Transform3D = preview.model_view.camera.global_transform
	await _press(KEY_H)
	var picked: Dictionary = preview.model_view.source_triangle_selection
	_check(picked.get("hit",false) and picked.source_indexbuffer_byte_offset >= 0 and picked.vertex_indices.size() == 3,"export H consumes nearest original triangle with source byte identity")
	_check(preview.model_view.camera.global_transform == camera_before,"source triangle selection preserves inspection camera")
	_check(preview.model_view.source_mesh_caption().contains("Indexbuffer-Byteoffset"),"source triangle mapping is exposed in inspection HUD caption")
	preview.set_process(true)
	var extended: int = 0
	var vertices: int = 0
	var triangles: int = 0
	var tunnel: bool = false
	var supported: int = 0
	var supported_vertices: int = 0
	var supported_triangles: int = 0
	for index in range(preview.model_view.catalog.size()):
		await _press(KEY_L)
		var entry: Dictionary = preview.model_view.catalog[preview.model_view.model_index]
		if str(entry.id).begins_with("environment.model-"):
			var report: Dictionary = preview.model_view.report
			supported += 1
			supported_vertices += int(report.vertices)
			supported_triangles += int(report.triangles)
			_check(not report.original_world_placement_verified and not report.original_material_verified, "export supported model retains placement/material limits")
		if str(entry.id).begins_with("environment.extended-"):
			var report: Dictionary = preview.model_view.report
			extended += 1
			vertices += int(report.vertices)
			triangles += int(report.triangles)
			tunnel = tunnel or str(report.source_filename).to_upper() == "TUNNEL1.MD2"
			_check(not report.original_world_placement_verified and not report.original_material_verified, "export environment model preserves unbound placement/material status")
	_check(extended == 7 and vertices == 1839 and triangles == 1392 and tunnel, "export K/L consumes all seven proved original geometry payloads")
	_check(supported == 44 and supported_vertices == 51132 and supported_triangles == 32015, "export K/L consumes all 44 supported source geometry payloads")
	await _press(KEY_K)
	_check(not preview.model_view_active and preview.vehicle.visible and preview.camera.current, "export K returns from model inspection to driving")

func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)

func _finish(tree: SceneTree, context: Dictionary = {}) -> void:
	var ok: bool = failures.is_empty()
	var result: Dictionary = {"checks": checks, "failures": failures.size(), "failure_labels": failures, "context": context, "scope": "exported normal Sandy menu action; Rebuild cache/startup smoke only; no original parity or human driving claim"}
	print(("EXPORTED_TRACK2_MENU_START_OK " if ok else "EXPORTED_TRACK2_MENU_START_FAIL ") + JSON.stringify(result))
	tree.quit(0 if ok else 1)
