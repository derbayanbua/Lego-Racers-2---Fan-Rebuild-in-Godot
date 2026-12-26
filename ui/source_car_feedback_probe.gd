extends RefCounted
var checks: int = 0
var failures: Array[String] = []
func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		push_error(label)
func _press(tree: SceneTree, key: Key) -> void:
	for pressed in [true,false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		for unused in range(3): await tree.physics_frame
func _plays(preview: Node, handle: String) -> int:
	if not is_instance_valid(preview.car_feedback_audio_monitor): return 0
	var count: int = 0
	for receipt: Dictionary in preview.car_feedback_audio_monitor.snapshot().receipts:
		if receipt.get("owner","") == "local-preview" and receipt.get("handle","") == handle and receipt.get("action","") == "play" and receipt.get("monitor_applied",false): count += 1
	return count
func run(preview: Node, tree: SceneTree) -> Dictionary:
	if preview.item_fixture_enabled: preview._clear_item_fixture("exit")
	var saved_automated: bool = preview.automated_input
	var factor: float = float(preview.vehicle.rebuild_tuning.source_delta_factor)
	var gravity: float = float(preview.vehicle.rebuild_tuning.gravity)
	preview.automated_input = false
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	preview.vehicle.rebuild_tuning.gravity = 0.0
	await _press(tree,KEY_F3)
	_check(preview.item_fixture_enabled and preview.native_item_mode,"real F3 opens fixture for actual car feedback")
	if not preview.item_fixture_enabled:
		preview.automated_input = saved_automated
		preview.vehicle.rebuild_tuning.source_delta_factor = factor
		preview.vehicle.rebuild_tuning.gravity = gravity
		return {"checks":checks,"failures":failures}
	var runtime: RefCounted = preview.item_runtime
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	# [D] Explicit near-terminal and detached-part fixtures; actual source transitions follow.
	var initial: Dictionary = {"player_type":1,"gate_19c":0.0,"active_car_id":"car","hit_car_id":"car","durability":0.5,"threshold":0.0,"repair_gate":0.0}
	_check(runtime.configure_actor_receiver("local-preview",initial).accepted,"explicit near-terminal car fixture configures before claims")
	var broken_before: int = _plays(preview,"car+28c")
	for unused in range(3): await _press(tree,KEY_F8)
	preview.vehicle.rebuild_tuning.source_delta_factor = 60.0
	for unused in range(24):
		await tree.physics_frame
		if _plays(preview,"car+28c") > broken_before: break
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	_check(_plays(preview,"car+28c") == broken_before+1,"actual companion broadcast terminal damage plays exactly one chassis feedback event")
	var monitor: Node = preview.car_feedback_audio_monitor
	var broken: AudioStreamPlayer = monitor.get_player("local-preview","car+28c") if is_instance_valid(monitor) else null
	_check(is_instance_valid(broken) and broken.stream is AudioStreamWAV and broken.stream.data.size() > 0,"terminal feedback resolves real original PCM buffer")
	if is_instance_valid(broken):
		_check(broken.stream.loop_mode == AudioStreamWAV.LOOP_DISABLED and broken.pitch_scale == 1.0,"car clip is source one-shot at fixed pitch")
	preview._reset_item_fixture()
	var repair_state: Dictionary = initial.duplicate(true)
	repair_state.merge({"durability":8.0,"threshold":3.0,"repair_maximum":15.0,"pit_timer_2ac":0.0,"part_flags":[4,1,1],"part_count":2,"part_step":4.0,"part_restore_timers":[0.0,0.0,0.0]},true)
	_check(runtime.configure_actor_receiver("local-preview",repair_state).accepted,"explicit detached-part state configures after claims released")
	var restored_before: int = _plays(preview,"car+284")
	await _press(tree,KEY_Q)
	_check(runtime.snapshot().actors["local-preview"].receiver_state.part_flags == [2,1,1] and _plays(preview,"car+284") == restored_before,"real Q starts restoration without premature sound")
	runtime.advance_source_tick(3.0)
	preview._consume_native_item_media()
	_check(_plays(preview,"car+284") == restored_before,"exact zero source timer does not play completion feedback")
	runtime.advance_source_tick(0.125)
	preview._consume_native_item_media()
	_check(_plays(preview,"car+284") == restored_before+1,"committed strict-negative part completion plays original AddBrick")
	var restored: AudioStreamPlayer = monitor.get_player("local-preview","car+284") if is_instance_valid(monitor) else null
	_check(is_instance_valid(restored) and restored.stream is AudioStreamWAV and restored.stream.data.size() > 0,"restoration uses distinct original PCM handle")
	runtime.advance_source_tick(1.0)
	preview._consume_native_item_media()
	_check(_plays(preview,"car+284") == restored_before+1,"completed part cannot replay its sound")
	preview._reset_item_fixture()
	_check(is_instance_valid(monitor) and monitor.snapshot().playing == 0,"host reset stops separate car audio namespace")
	await _press(tree,KEY_F3)
	preview.vehicle.rebuild_tuning.source_delta_factor = factor
	preview.vehicle.rebuild_tuning.gravity = gravity
	preview.automated_input = saved_automated
	preview.reset_source_track2_vehicle()
	return {"checks":checks,"failures":failures}
