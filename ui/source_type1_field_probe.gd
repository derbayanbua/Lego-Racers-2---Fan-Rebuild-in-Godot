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
func run(preview: Node, tree: SceneTree) -> Dictionary:
	if preview.item_fixture_enabled: preview._clear_item_fixture("exit")
	var automated: bool = preview.automated_input
	var factor: float = float(preview.vehicle.rebuild_tuning.source_delta_factor)
	var gravity: float = float(preview.vehicle.rebuild_tuning.gravity)
	preview.automated_input = false
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	preview.vehicle.rebuild_tuning.gravity = 0.0
	await _press(tree,KEY_F11)
	_check(preview.item_fixture_enabled and preview.native_item_type == 1,"real F11 opens native1 source fixture")
	if not preview.item_fixture_enabled:
		preview.automated_input = automated
		preview.vehicle.rebuild_tuning.source_delta_factor = factor
		preview.vehicle.rebuild_tuning.gravity = gravity
		return {"checks":checks,"failures":failures}
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(false)
	var shift := InputEventKey.new()
	shift.keycode = KEY_SHIFT
	shift.physical_keycode = KEY_SHIFT
	shift.pressed = true
	Input.parse_input_event(shift)
	Input.flush_buffered_events()
	for unused in range(3): await _press(tree,KEY_F8)
	shift = InputEventKey.new()
	shift.keycode = KEY_SHIFT
	shift.physical_keycode = KEY_SHIFT
	Input.parse_input_event(shift)
	Input.flush_buffered_events()
	var runtime: RefCounted = preview.item_runtime
	_check(runtime.snapshot().natives.get("fixture-target",{}).get("native_type",0) == 1,"real Shift-F8 companion acquires native1 without inventing AI")
	var before: Dictionary = runtime.snapshot().actors["local-preview"].receiver_state
	preview.vehicle.rebuild_tuning.source_delta_factor = 1.0
	for unused in range(3): await tree.physics_frame
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	var actor: Dictionary = runtime.snapshot().actors["local-preview"]
	var event: Dictionary = actor.last_callback
	_check(actor.callback_count > 0 and event.get("extra",{}).get("tag",-1) == 0,"source physics hook reaches actual local receiver with directional tag0")
	_check(event.get("receiver_result",{}).get("motion_kind","") == "source_type1_directional","receiver dispatches distinct source directional motion")
	_check(actor.receiver_state.durability == before.durability and actor.receiver_state.gate_19c == before.gate_19c,"source directional callback adds neither damage nor type1 owner gate")
	_check(Vector2(preview.vehicle.velocity.x,preview.vehicle.velocity.z).length() > 0.01,"source tangential field changes actual Godot body horizontal velocity")
	var velocity: Vector3 = preview.vehicle.velocity
	preview._apply_native_motion_events([event],preview.vehicle.input_generation)
	_check(preview.vehicle.velocity == velocity,"committed callback sequence prevents physical replay")
	await _press(tree,KEY_F11)
	preview.vehicle.rebuild_tuning.source_delta_factor = factor
	preview.vehicle.rebuild_tuning.gravity = gravity
	preview.automated_input = automated
	preview.reset_source_track2_vehicle()
	return {"checks":checks,"failures":failures}
