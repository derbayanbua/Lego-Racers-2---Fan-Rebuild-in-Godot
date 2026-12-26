extends RefCounted
var checks: int = 0
var failures: Array[String] = []
func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		push_error(label)
func _key(tree: SceneTree, key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	for unused in range(3): await tree.physics_frame
func _press(tree: SceneTree, key: Key) -> void:
	await _key(tree,key,true)
	await _key(tree,key,false)
func run(preview: Node, tree: SceneTree) -> Dictionary:
	if preview.item_fixture_enabled: preview._clear_item_fixture("exit")
	var automated: bool = preview.automated_input
	var factor: float = float(preview.vehicle.rebuild_tuning.source_delta_factor)
	preview.automated_input = false
	preview.vehicle.rebuild_tuning.source_delta_factor = 0.0
	await _press(tree,KEY_F3)
	_check(preview.item_fixture_enabled and preview.native_item_mode,"real F3 initializes source packet profile")
	if not preview.item_fixture_enabled:
		preview.automated_input = automated
		preview.vehicle.rebuild_tuning.source_delta_factor = factor
		return {"checks":checks,"failures":failures}
	var runtime: RefCounted = preview.item_runtime
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	await _press(tree,KEY_I)
	# Distinguishes the actual source edge consumer from the old host latch.
	preview._fire_down = true
	await _key(tree,KEY_F,true)
	_check(runtime.snapshot().actors["local-preview"].source_processed_primary == 8,"real F raw800 reaches actual processed bank bit8")
	_check(runtime.snapshot().native.pool_state_184 == 3,"source packet rising edge dispatches fire despite stale host latch")
	for unused in range(6): await tree.physics_frame
	_check(runtime.snapshot().native.pool_state_184 == 3,"holding F cannot issue another manager command")
	await _key(tree,KEY_F,false)
	_check(runtime.snapshot().actors["local-preview"].source_processed_primary == 0,"release clears processed held bank")
	await _press(tree,KEY_F)
	_check(runtime.snapshot().native.phase_1b0 == 2,"release and new source edge arm the actual native effect")
	await _press(tree,KEY_R)
	preview.vehicle.reset_motion(preview.item_fixture_pickup,0.0)
	await _key(tree,KEY_F,true)
	await _press(tree,KEY_I)
	_check(runtime.snapshot().native.pool_state_184 == 2,"late pickup while F already held does not invent a new pressed edge")
	await _key(tree,KEY_F,false)
	await _press(tree,KEY_F)
	_check(runtime.snapshot().native.pool_state_184 == 3,"fresh edge after late pickup issues exactly one ready command")
	await _press(tree,KEY_F3)
	preview.vehicle.rebuild_tuning.source_delta_factor = factor
	preview.automated_input = automated
	preview.reset_source_track2_vehicle()
	return {"checks":checks,"failures":failures}
