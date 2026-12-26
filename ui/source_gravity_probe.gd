extends RefCounted
var checks: int = 0
var failures: Array[String] = []
func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		push_error(label)
func run(preview: Node) -> Dictionary:
	var body: Variant = preview.vehicle
	_check(preview.source_gravity_report.get("ok",false) and preview.source_gravity_report.get("source_record_offset",0) == 101608,"active Sandy original WorldProperties record loads")
	_check(body.source_gravity_enabled and body.rebuild_tuning.gravity == 19.0,"actual source world activates negative19 gravity component")
	var saved_delta: float = float(body.rebuild_tuning.source_delta_factor)
	var saved_speed: float = float(body.rebuild_tuning.source_speed_factor)
	var saved_gravity: float = float(body.rebuild_tuning.gravity)
	body.rebuild_tuning.source_delta_factor = 2.0
	body.rebuild_tuning.source_speed_factor = 4.0
	body.reset_motion(preview.source_track2_start_transform.origin+Vector3(0,100,0),0.0)
	body.set_race_frozen(false)
	# Controlled delta through productive motion method; not an original driving comparison.
	var step: Dictionary = body._advance_motion(0.25)
	_check(step.get("valid",false) and body.velocity.y == -2.375,"world gravity reaches actual body through explicit source delta/speed mapping")
	body.rebuild_tuning.gravity = 0.0
	body.reset_motion(preview.source_track2_start_transform.origin+Vector3(0,100,0),0.0)
	step = body._advance_motion(0.25)
	_check(step.get("valid",false) and body.velocity.y == 0.0,"explicit fixture gravity0 override remains effective")
	body.clear_source_gravity()
	_check(not body.source_gravity_enabled and body.rebuild_tuning.gravity == 22.0,"leaving source gravity restores previous synthetic tuning")
	body.configure_source_gravity(float(preview.source_gravity_report.source_gravity))
	body.rebuild_tuning.source_delta_factor = saved_delta
	body.rebuild_tuning.source_speed_factor = saved_speed
	body.rebuild_tuning.gravity = saved_gravity
	preview.reset_source_track2_vehicle()
	return {"checks":checks,"failures":failures}
