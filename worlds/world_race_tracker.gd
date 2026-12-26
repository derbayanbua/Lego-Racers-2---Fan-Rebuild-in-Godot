# Per-driver race state on a track of a further world. Same source kernel,
# progression and lap logic as gameplay/race/original_race_tracker.gd; only
# the group check differs: source_checkpoint_progression.configure_supervisor(
# accepts the four Sandy supervisors by name and gate count, and
# _prepare_group(insists on marker 1. Here the group comes from
# worlds/world_checkpoints.gd and the marker is the supervisor's own
# start_checkpoint field (not 1 on e.g. Arctic Track 3/4, Mars Track 1,
# Car Craze Track 1/3), which is passed to the progression unchanged.
extends "res://gameplay/race/original_race_tracker.gd"


func reset() -> Dictionary:
	_progression = Progression.new()
	var name: String = str(group.get("supervisor_name", ""))
	var marker: int = int(group.get("marker_checkpoint_index", 0))
	# _prepare_group validates against marker 1; the real marker is restored
	# right after (every index 1..N exists, so node 1 is always present).
	var probe: Dictionary = group.duplicate()
	probe["marker_checkpoint_index"] = 1
	var prepared: Dictionary = Progression._prepare_group(probe, name, (group.get("nodes", []) as Array).size())
	if prepared.get("valid", false):
		var check: Dictionary = Kernel.select_candidate(prepared.nodes, 0, marker, [0.0, 0.0, 0.0], [0.0, 0.0, 0.0])
		if not check.get("valid", false):
			prepared = {"valid": false, "error": str(check.get("error", "marker rejected"))}
		else:
			prepared["marker_index"] = marker
	var result: Dictionary = _progression._configure_prepared(prepared, name)
	if result.get("valid", false):
		result = _progression.configure_laps(lap_limit, LAP_MODE)
	if not result.get("valid", false):
		_phase = "unconfigured"
		return {"valid": false, "error": str(result.get("error", "original progression rejected the group"))}
	_kernel_nodes = _progression._nodes
	_generation += 1
	_remaining = countdown_seconds
	_phase = "countdown" if _remaining > 0.0 else "racing"
	_elapsed = 0.0
	_live_progress = 0.0
	_lap_times = []
	_lap_started_at = 0.0
	_last_lap = 0
	return {"valid": true, "error": "", "generation": _generation}
