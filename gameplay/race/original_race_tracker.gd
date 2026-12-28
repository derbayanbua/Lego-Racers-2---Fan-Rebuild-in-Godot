# Per-driver race state on an ORIGINAL Sandy Island track.
#
# Wraps the source-reconstructed checkpoint logic that already drives the
# Track 2 preview: gate crossings are detected by source_checkpoint_kernel
# against the original gate polygons and accepted by
# source_checkpoint_progression, which also runs the original lap fragment.
# Ranking uses the original in-lap progress value (gate progress anchors
# interpolated with factor = 1/segment length, see
# own notes), evaluated every frame through the
# pure kernel function so the order updates smoothly between gates.
#
# snapshot(deliberately returns the same shape as godot_race_session so the
# shared race scene can treat both tracks alike.
#
# Rebuild decisions, explicitly NOT original:
#  - the countdown length (P1-036 is UNKNOWN);
#  - the lap limit: the original reads it from session +0x14, filled from a
#    runtime table that is empty in the binary
#    (own notes). The caller passes it in.
extends RefCounted

const Progression = preload("res://gameplay/race/source_checkpoint_progression.gd")
const Kernel = preload("res://gameplay/race/source_checkpoint_kernel.gd")
# Lap mode used by the integrated Track 2 drive. Mode 5 would wrap laps.
const LAP_MODE: int = 4

var group: Dictionary = {}
var lap_limit: int = 1
var countdown_seconds: float = 3.0

var _progression
# Kernel-format nodes exactly as the progression prepared them, so live
# ranking and gate detection evaluate the same geometry as lap acceptance.
var _kernel_nodes: Array = []
var _phase: String = "unconfigured"
var _remaining: float = 0.0
var _elapsed: float = 0.0
var _live_progress: float = 0.0
var _lap_times: Array = []
var _lap_started_at: float = 0.0
var _last_lap: int = 0
var _generation: int = 0
var next_gate: int = 0 # node the driver is heading for
var _told_index: int = -1 # last gate, told by the host of a network race


func configure(p_group: Dictionary, p_lap_limit: int, p_countdown: float) -> Dictionary:
	if p_group.is_empty() or not p_group.get("nodes") is Array:
		return {"valid": false, "error": "original checkpoint group required"}
	if p_lap_limit < 1:
		return {"valid": false, "error": "lap limit must be at least 1"}
	group = p_group
	lap_limit = p_lap_limit
	countdown_seconds = maxf(p_countdown, 0.0)
	return reset()


func reset() -> Dictionary:
	_progression = Progression.new()
	# configure_supervisor: the explicit island path for Tracks 1-4, whose gate
	# alignment on exported original terrain is verified.
	var result: Dictionary = _progression.configure_supervisor(group)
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


func tick(delta: float) -> Dictionary:
	if _phase == "countdown":
		_remaining -= delta
		if _remaining <= 0.0:
			_remaining = 0.0
			_phase = "racing"
	elif _phase == "racing":
		_elapsed += delta
	return {"valid": true, "phase": _phase}


# Present for interface parity with godot_race_session; original tracks are
# observed through observe_motion(, not through trigger areas.
func observe_checkpoint(_id: Variant, _inside: Variant = true) -> Dictionary:
	return {"valid": true, "accepted": false, "reason": "original_tracks_use_observe_motion"}


# Feed one physics step of vehicle motion. Returns whether a gate was crossed.
func observe_motion(previous: Vector3, current: Vector3) -> Dictionary:
	if _phase != "racing" or _progression == null:
		return {"valid": true, "crossed": false}
	var state: Dictionary = _progression.snapshot()
	var current_index: int = int(state.get("current_index", 0))
	var marker: int = int(state.get("marker_index", 0))
	var selected: Dictionary = Kernel.select_candidate(_kernel_nodes, current_index, marker,
		[previous.x, previous.y, previous.z], [current.x, current.y, current.z])
	if not selected.get("valid", false):
		return {"valid": false, "crossed": false, "error": str(selected.get("error", ""))}
	var target: int = int(selected.get("target_index", 0))
	var distance: float = float(selected.get("distance", 0.0))
	next_gate = target
	if not selected.get("crossed", false):
		# Live ranking only: pure kernel evaluation, race state untouched.
		if target > 0:
			var live: Dictionary = Kernel.progress(_kernel_nodes, current_index, target, distance, false, marker)
			if live.get("valid", false):
				_live_progress = float(live.value)
		return {"valid": true, "crossed": false, "target_index": target}
	var accepted: Dictionary = _progression.observe_candidate(target, distance, true)
	var after: Dictionary = _progression.snapshot()
	# Ranking uses the crossed gate's own progress anchor (0 at the start
	# marker, rising along the lap). The progression's source_progress would
	# be wrong for this purpose on the very first crossing: with no previous
	# gate the kernel takes its pre-start branch, 1 - distance * 0.0001, i.e.
	# almost 1.0, and the order would then fall back at the next gate. The
	# race state itself is untouched; this only shapes the ranking key.
	_live_progress = _anchor_of(target)
	var lap: int = int(after.laps.lap_2c)
	if lap > _last_lap:
		if _last_lap >= 1:
			_lap_times.append(_elapsed - _lap_started_at)
		_lap_started_at = _elapsed
		_last_lap = lap
	if after.laps.finished:
		_phase = "finished"
	return {"valid": true, "crossed": bool(accepted.get("accepted", false)), "target_index": target,
		"lap": lap, "finished": _phase == "finished"}


# {position, normal, radius} of the next gate, {} before the first step.
func gate_ahead() -> Dictionary:
	for node: Dictionary in _kernel_nodes:
		if int(node.index) == next_gate:
			var shape: Dictionary = node.crossing_geometry
			return {"position": Vector3(shape.plane_point[0], shape.plane_point[1], shape.plane_point[2]),
				"normal": Vector3(shape.plane_normal[0], shape.plane_normal[1], shape.plane_normal[2]), "radius": float(shape.stored_distance_threshold)}
	return {}


func _anchor_of(index: int) -> float:
	for node: Dictionary in _kernel_nodes:
		if int(node.index) == index and node.get("progress_anchor") != null:
			return float(node.progress_anchor)
	return _live_progress


# Lap number currently being driven (0 before the start line, then 1..limit).
func current_lap() -> int:
	return _last_lap


# Original ranking key: laps started plus in-lap source progress.
func ranking_value() -> float:
	return float(_last_lap) + clampf(_live_progress, 0.0, 1.0)


# State for the other computers of a network race.
func to_row() -> Array:
	return [_phase, _remaining, _elapsed, _live_progress, _last_lap, next_gate, _lap_times, int(_progression.snapshot().get("current_index", 0))]


func from_row(row: Array) -> void:
	_phase = row[0]
	_remaining = row[1]
	_elapsed = row[2]
	_live_progress = row[3]
	_last_lap = row[4]
	next_gate = row[5]
	_lap_times = row[6]
	_told_index = row[7]


func snapshot() -> Dictionary:
	var state: Dictionary = _progression.snapshot() if _progression != null else {}
	return {
		"configured": _phase != "unconfigured",
		"generation": _generation,
		"phase": _phase,
		"countdown_remaining_seconds": _remaining,
		"countdown_remaining": _remaining,
		"elapsed_seconds": _elapsed,
		"completed_laps": clampi(_last_lap - 1, 0, lap_limit) if _phase != "finished" else lap_limit,
		"configured_laps": lap_limit,
		"current_lap": _last_lap,
		"next_checkpoint_index": _told_index if _told_index >= 0 else int(state.get("current_index", 0)),
		"next_checkpoint_id": null,
		"occupied_ids": [],
		"lap_times_seconds": _lap_times.duplicate(),
		"ranking_value": ranking_value(),
		"source_progress": _live_progress,
		"crossing_count": int(state.get("crossing_count", 0)),
		"supervisor_name": str(group.get("supervisor_name", "")),
		"lap_limit_origin": "REBUILD_DECISION_ORIGINAL_TABLE_UNRESOLVED",
		"countdown_origin": "REBUILD_DECISION_P1_036_UNKNOWN",
	}
