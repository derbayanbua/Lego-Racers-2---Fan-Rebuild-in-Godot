extends RefCounted
# Synthetic plane crossings through the productive preview, not a driving/parity claim.
var checks: int = 0
var failures: Array[String] = []
func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		push_error(label)
func run(preview: Node) -> Dictionary:
	var saved_factor: float = float(preview.vehicle.rebuild_tuning.source_delta_factor)
	preview.vehicle.rebuild_tuning.source_delta_factor = 1.0
	preview.start_source_track2_objective(0.5)
	preview._advance_source_track2_objective(0.25)
	_check(not preview.source_track2_view.progression.snapshot().timer.running,"countdown leaves actual source timer stopped")
	preview._advance_source_track2_objective(0.75)
	_check(preview.source_track2_view.progression.snapshot().timer.total_source_units == 0.5,"countdown overshoot advances only racing time under explicit host mapping")
	var started: Dictionary = preview.start_source_track2_objective(0.0)
	_check(started.get("valid",false), "explicit single-loop objective starts")
	var progression: RefCounted = preview.source_track2_view.progression
	_check(progression.snapshot().timer.record_capacity == 1 and progression.snapshot().timer.best_capacity == 1,"productive source registration derives bounded timer capacities from explicit lap limit")
	_check(progression.snapshot().laps.lap_2c == 0 and not progression.snapshot().laps.finished, "source lap and host completion baseline reset")
	for target in [1,2,3,4,5,6,7,8,9,1]:
		preview._advance_source_track2_objective(0.125)
		var selected: Dictionary = {}
		for node: Dictionary in preview.source_track2_view.group.nodes:
			if int(node.index) == target: selected = node
		var point: Array = selected.crossing_geometry.plane_point
		var normal: Array = selected.crossing_geometry.plane_normal
		var center := Vector3(point[0],point[1],point[2])
		var direction := Vector3(normal[0],normal[1],normal[2])
		preview._source_track2_previous_position = center-direction*2.0
		var observation: Dictionary = preview._observe_source_track2_motion(center+direction*2.0)
		_check(observation.get("crossed",false) and observation.get("target_index",0) == target, "actual source plane/graph crossing %d" % target)
		if progression.snapshot().crossing_count < 10:
			_check(not progression.snapshot().laps.finished and preview.source_track2_objective.snapshot().phase == "racing", "intermediate crossing cannot finish")
	var state: Dictionary = progression.snapshot()
	_check(state.laps.lap_2c == 2 and state.laps.completion_58 == 1 and state.laps.finished, "strict source lap-limit comparison sets completion")
	_check(preview.source_track2_objective.snapshot().phase == "finished" and preview.source_track2_objective.result().available, "source completion releases actual objective result")
	_check(preview.vehicle.is_race_frozen(), "productive finish freezes the vehicle")
	_check(not state.timer.running and state.timer.last_lap_source_units == 1.25 and state.timer.best_lap_source_units == 1.25,"productive marker records source lap/best and stops timer at finish")
	preview._advance_source_track2_objective(2.0)
	_check(progression.snapshot().timer.total_source_units == 1.25,"finished objective cannot restart source clock")
	preview._process(0.0)
	_check(str(preview.hud.text).contains("Quellzeit"),"productive HUD displays explicit diagnostic source time")
	preview.reset_source_track2_vehicle()
	_check(progression.snapshot().laps.lap_2c == 0 and not progression.snapshot().laps.finished, "productive retry resets source lap completion")
	_check(progression.snapshot().timer.total_source_units == 0.0 and progression.snapshot().timer.lap_records.is_empty(),"retry clears source time and lap records")
	preview.vehicle.rebuild_tuning.source_delta_factor = saved_factor
	return {"checks":checks,"failures":failures}
