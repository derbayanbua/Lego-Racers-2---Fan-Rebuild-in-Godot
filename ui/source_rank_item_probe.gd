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
	var saved_automated: bool = preview.automated_input
	preview.automated_input = false
	if preview.item_fixture_enabled: preview._clear_item_fixture("exit")
	preview.start_source_track2_objective(0.0)
	var saved_factor: float = float(preview.vehicle.rebuild_tuning.source_delta_factor)
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	await _press(tree,KEY_F3)
	_check(preview.item_fixture_enabled and preview.native_item_mode,"actual input opens native fixture for ranked race pickup")
	if not preview.item_fixture_enabled:
		preview.automated_input = saved_automated
		preview.vehicle.rebuild_tuning.source_delta_factor = saved_factor
		return {"checks":checks,"failures":failures}
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	preview.vehicle.set_race_frozen(true)
	var shift := InputEventKey.new()
	shift.keycode = KEY_SHIFT
	shift.physical_keycode = KEY_SHIFT
	shift.pressed = true
	Input.parse_input_event(shift)
	Input.flush_buffered_events()
	await _press(tree,KEY_I)
	shift = InputEventKey.new()
	shift.keycode = KEY_SHIFT
	shift.physical_keycode = KEY_SHIFT
	Input.parse_input_event(shift)
	Input.flush_buffered_events()
	var state: Dictionary = preview.item_runtime.snapshot()
	_check(state.rng.draw_count == 1,"source ranked Shift-I consumes exactly one isolated draw")
	_check(state.instances.is_empty() and state.pool.claim_count == 0,"unsupported ranked source selection has no fallback item")
	_check(preview.item_feedback.contains("Typ 4") and preview.item_feedback.contains("unsupported_native_class"),"actual rank1 weights select source class4 and report its unimplemented runtime")
	_check(preview.item_feedback.contains("Rang 1/1"),"productive pickup consumes only registered local participant, excluding fixture target")
	await _press(tree,KEY_F3)
	preview.vehicle.rebuild_tuning.source_delta_factor = saved_factor
	preview.automated_input = saved_automated
	preview.reset_source_track2_vehicle()
	return {"checks":checks,"failures":failures}
