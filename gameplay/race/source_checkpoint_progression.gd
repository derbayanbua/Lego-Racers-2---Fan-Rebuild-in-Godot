class_name SourceCheckpointProgression
extends RefCounted

const RaceTimer = preload("res://gameplay/race/source_race_timer.gd")
var _timer_configured: bool = false
var _record_capacity: int = 0
var _best_capacity: int = 0
# Partial host projections: source owner+58 is a shared stop/completion field.
# Host lap completion0 and reset clock stopped1 are intentionally separate here;
# a stopped countdown is not an already-finished race. Not full owner parity.
var _timer_state: Dictionary = {}
const LapKernel = preload("res://gameplay/race/source_lap_kernel.gd")
var _laps_configured: bool = false
var _lap_limit: int = 0
var _lap_mode: int = 0
var _lap_state: Dictionary = LapKernel.initial()
const Kernel = preload("res://gameplay/race/source_checkpoint_kernel.gd")
const TRACK_NAME := "CP Supervisor Track 2"
const COORDINATE_SCOPE := "CATALOG_PREVIEW_AXES_PHYSICAL_BINDING_UNRESOLVED"

var _configured := false
var _nodes: Array = []
var _node_ids: Dictionary = {}
var _marker_index := 0
var _current_index := 0
var _last_target_index := 0
var _last_source_slot := -1
var _source_progress := 0.0
var _crossings := 0
var _track_name: String = TRACK_NAME

# Island supervisors whose gates are verified to sit on exported original
# terrain (sandy-island-terrain-v1: 44/44 gate centres above ground, all lower
# corners below and upper corners above, same raw system as the catalogue).
# Reachable ONLY through configure_supervisor(; configure(keeps its
# historical Track-2-only contract unchanged.
const ISLAND_SUPERVISORS: Dictionary = {
 "CP Supervisor Track 1": 8,
 "CP Supervisor Track 2": 9,
 "CP Supervisor Track 3": 11,
 "CP Supervisor Track 4": 16,
}

func configure(source_group: Variant) -> Dictionary:
 return _configure_prepared(_prepare_group(source_group), TRACK_NAME)

# Explicit opt-in for the four Sandy Island race supervisors. The node count is
# checked against the decoded catalogue, so an incomplete group still fails.
func configure_supervisor(source_group: Variant) -> Dictionary:
 if not source_group is Dictionary:
  return _reply(false,"source group must be a Dictionary",false,"invalid_source_group")
 var name: String = str(source_group.get("supervisor_name",""))
 if not ISLAND_SUPERVISORS.has(name):
  return _reply(false,"unsupported island supervisor: " + name,false,"invalid_source_group")
 return _configure_prepared(_prepare_group(source_group,name,int(ISLAND_SUPERVISORS[name])),name)

func _configure_prepared(prepared: Dictionary, track_name: String) -> Dictionary:
 if not prepared.valid:
  return _reply(false,prepared.error,false,"invalid_source_group")
 _track_name = track_name
 _nodes = prepared.nodes
 _node_ids = prepared.node_ids
 _marker_index = prepared.marker_index
 _current_index = 0
 _last_target_index = 0
 _last_source_slot = -1
 _source_progress = 0.0
 _crossings = 0
 _lap_state = LapKernel.initial()
 _reset_timer_state()
 _configured = true
 return _reply(true,"",true,"configured")

# Optional source game-config projection. Numeric mode and lap limit are explicit
# caller choices; neither is inferred from WRL checkpoint count or graph topology.
func configure_laps(lap_limit: Variant, mode: Variant) -> Dictionary:
 if not _configured or _crossings != 0 or not LapKernel.valid_profile(lap_limit,mode):
  return _reply(false,"valid lap profile on reset progression required",false,"invalid_lap_configuration")
 _lap_limit = lap_limit
 _lap_mode = mode
 _lap_state = LapKernel.initial()
 _reset_timer_state()
 _laps_configured = true
 return _reply(true,"",true,"laps_configured")

# Optional source timer. Capacities and native delta mapping are host inputs.
func configure_timer(record_capacity: Variant, best_capacity: Variant) -> Dictionary:
 if not _configured or not _laps_configured or _crossings != 0 or not RaceTimer.valid_capacity(record_capacity) or not RaceTimer.valid_capacity(best_capacity):
  return _reply(false,"bounded explicit timer capacities on reset lap progression required",false,"invalid_timer_configuration")
 _record_capacity = record_capacity
 _best_capacity = best_capacity
 _timer_configured = true
 _reset_timer_state()
 return _reply(true,"",true,"timer_configured")

func start_timer() -> Dictionary:
 if not _timer_configured:
  return _reply(false,"source timer not configured",false,"unconfigured_timer")
 var started: Dictionary = RaceTimer.start(_timer_state)
 if not started.valid:
  return _reply(false,started.error,false,"invalid_timer_state")
 _timer_state = started.state
 _lap_state.completion_58 = 0 # Same source owner58 cleared by004bc760.
 return _reply(true,"",true,"timer_started")

func advance_timer(source_delta: float) -> Dictionary:
 if not _timer_configured:
  return _reply(false,"source timer not configured",false,"unconfigured_timer")
 var stepped: Dictionary = RaceTimer.step(_timer_state,source_delta)
 if not stepped.valid:
  return _reply(false,stepped.error,false,"invalid_timer_step")
 _timer_state = stepped.state
 return _reply(true,"",stepped.advanced,"timer_advanced" if stepped.advanced else "timer_stopped")

func _reset_timer_state() -> void:
 if _timer_configured:
  _timer_state = RaceTimer.initial(_record_capacity,_best_capacity)

func _timer_snapshot() -> Dictionary:
 if not _timer_configured:
  return {"configured":false}
 return {"configured":true,"running":_timer_state.stopped_58 == 0,"total_source_units":_timer_state.total_whole_5c+_timer_state.total_fraction_60,"lap_source_units":_timer_state.lap_whole_64+_timer_state.lap_fraction_68,"last_lap_source_units":_timer_state.last_lap_6c,"lap_records":_timer_state.records_7c.duplicate(),"best_laps":_timer_state.best_88.duplicate(),"best_lap_source_units":null if _timer_state.best_88.is_empty() else _timer_state.best_88[0],"record_capacity":_record_capacity,"best_capacity":_best_capacity,"source_units":"unknown","float32_rounding_policy":"rebuild_nearest_even","float80_parity_verified":false}

# The caller must supply a crossing observation from a separately validated
# geometry/runtime layer. This adapter validates it against the original graph;
# it does not claim the unresolved preview transform can produce that event.
func observe_candidate(target_index: Variant, distance: Variant, crossed: Variant) -> Dictionary:
 if not _configured:
  return _reply(false,"checkpoint progression is not configured",false,"unconfigured")
 if not _source_index(target_index) or not _source_number(distance) or distance < 0 or typeof(crossed) != TYPE_BOOL:
  return _reply(false,"invalid source candidate observation",false,"invalid_observation")
 var slot: int = _allowed_slot(int(target_index))
 if slot < -1:
  return _reply(false,"candidate is not the start marker or an outgoing source edge",false,"out_of_graph_candidate")
 var source_step: Dictionary = Kernel.progress(
  _nodes,_current_index,int(target_index),float(distance),crossed,_marker_index
 )
 if not source_step.get("valid",false):
  return _reply(false,str(source_step.get("error","source progress failed")),false,"invalid_source_progress")
 var lap_event: Dictionary = {}
 var staged_timer: Dictionary = _timer_state.duplicate(true)
 var lap_record: Dictionary = {}
 if _laps_configured and crossed and int(target_index) == _marker_index:
  if _timer_configured and _lap_state.lap_2c > 0:
   lap_record = RaceTimer.record_lap(staged_timer)
   if not lap_record.valid:
    return _reply(false,lap_record.error,false,"invalid_source_lap_record")
   staged_timer = lap_record.state
  lap_event = LapKernel.advance_marker(_lap_state,_lap_limit,_lap_mode)
  if not lap_event.valid:
   return _reply(false,lap_event.error,false,"invalid_source_lap_step")
  if _timer_configured:
   lap_event.unresolved_effects = []
   if not lap_record.is_empty():
    lap_event.best_lap = lap_record.is_best
    lap_event.recorded_lap_source_units = lap_record.lap_source_units
    if lap_record.is_best:
     lap_event.flags_38_or |= 8 #004bcbb6..c4 conditional recorder result.
   if lap_event.finished_now:
    staged_timer = RaceTimer.stop(staged_timer).state
 if crossed:
  _current_index = int(target_index)
  _crossings += 1
 if not lap_event.is_empty():
  _lap_state = lap_event.state.duplicate(true)
  if _timer_configured:
   _timer_state = staged_timer
 _last_target_index = int(target_index)
 _last_source_slot = slot
 _source_progress = float(source_step.value)
 var reply: Dictionary = _reply(true,"",crossed,"checkpoint_crossed" if crossed else "candidate_sampled")
 reply.lap_event = lap_event
 return reply

func snapshot() -> Dictionary:
 var current_id: Variant = null
 if _configured and _current_index != 0:
  current_id = _node_ids.get(_current_index)
 var last_id: Variant = null
 if _configured and _last_target_index != 0:
  last_id = _node_ids.get(_last_target_index)
 return {
  "configured":_configured,
  "supervisor_name":_track_name if _configured else "",
  "marker_index":_marker_index,
  "current_index":_current_index,
  "current_node_id":current_id,
  "last_target_index":_last_target_index,
  "last_target_id":last_id,
  "last_source_slot":_last_source_slot,
  "crossing_count":_crossings,
  "source_progress":_source_progress,
  "coordinate_scope":COORDINATE_SCOPE,
  "crossing_observation_required":true,
  "original_course_runnable":false,
  "lap_model_supported":_laps_configured,
  "timer":_timer_snapshot(),
  "laps":{"configured":_laps_configured,"lap_2c":_lap_state.lap_2c,"completion_58":_lap_state.completion_58,"lap_limit":_lap_limit,"mode":_lap_mode,"repeat_mode":_laps_configured and _lap_mode == 5,"finished":_laps_configured and _lap_state.completion_58 != 0,"unresolved_effects":[] if _timer_configured else ["time_recorder_004c1930","conditional_best_lap_flag8"],"completion_initialization":"host_zero_baseline"}
 }

func reset() -> Dictionary:
 if not _configured:
  return _reply(false,"checkpoint progression is not configured",false,"unconfigured")
 _current_index = 0
 _last_target_index = 0
 _last_source_slot = -1
 _source_progress = 0.0
 _crossings = 0
 _lap_state = LapKernel.initial()
 _reset_timer_state()
 return _reply(true,"",true,"reset")

func _allowed_slot(target_index: int) -> int:
 if _current_index == 0:
  return -1 if target_index == _marker_index else -2
 for node in _nodes:
  if int(node.index) != _current_index:
   continue
  for slot_index in range(4):
   if int(node.slots[slot_index].target_index) == target_index:
    return slot_index
 return -2

static func _prepare_group(source_group: Variant, expected_name: String = TRACK_NAME, expected_nodes: int = 9) -> Dictionary:
 if not source_group is Dictionary:
  return _invalid("source group must be a Dictionary")
 if source_group.get("supervisor_name") != expected_name:
  return _invalid("only the source group %s is supported" % expected_name)
 if int(source_group.get("marker_checkpoint_index",0)) != 1:
  return _invalid("unexpected source marker")
 var raw_nodes: Variant = source_group.get("nodes")
 if not raw_nodes is Array or raw_nodes.size() != expected_nodes:
  return _invalid("%s must contain exactly %d source nodes" % [expected_name, expected_nodes])
 var nodes: Array = []
 var node_ids: Dictionary = {}
 for raw in raw_nodes:
  if not raw is Dictionary or not raw.get("id") is String:
   return _invalid("source node identity missing")
  var geometry: Variant = raw.get("crossing_geometry")
  if not geometry is Dictionary:
   return _invalid("source crossing geometry missing")
  # Keep catalog preview coordinates. No world transform or physical collision binding is implied.
  var plane_point: Variant = raw.get("preview_plane_point")
  var plane_normal: Variant = raw.get("preview_plane_normal")
  var vertices: Variant = raw.get("preview_vertices")
  if not _finite_vector(plane_point) or not _finite_vector(plane_normal) or not vertices is Array:
   return _invalid("invalid preview-coordinate crossing geometry")
  var slots: Variant = raw.get("slots")
  if not slots is Array or slots.size() != 4:
   return _invalid("exactly four source graph slots are required")
  var converted_slots: Array = []
  for slot_index in range(4):
   var source_slot: Variant = slots[slot_index]
   if not source_slot is Dictionary or int(source_slot.get("slot",-1)) != slot_index:
    return _invalid("source graph slot ordering is invalid")
   converted_slots.append({
    "target_index":source_slot.get("target_index",0),
    "factor":source_slot.get("factor",0.0)
   })
  var index: int = int(raw.get("index",0))
  if index < 1 or node_ids.has(index):
   return _invalid("source node index is invalid or duplicated")
  node_ids[index] = raw.id
  nodes.append({
   "index":index,
   "progress_anchor":raw.get("progress_anchor",null),
   "crossing_geometry":{
    "plane_point":plane_point.duplicate(),
    "plane_normal":plane_normal.duplicate(),
    "stored_distance_threshold":geometry.get("stored_distance_threshold",null),
    "vertex_count":vertices.size(),
    "vertices":vertices.duplicate(true)
   },
   "slots":converted_slots
  })
 # Kernel validates all geometry and edge references; source slot order is retained.
 if not node_ids.has(1):
  return _invalid("source marker node is missing")
 var validation: Dictionary = Kernel.select_candidate(nodes,0,1,[0.0,0.0,0.0],[0.0,0.0,0.0])
 if not validation.get("valid",false):
  return _invalid(str(validation.get("error","source graph validation failed")))
 return {"valid":true,"error":"","nodes":nodes,"node_ids":node_ids,"marker_index":1}

static func _source_number(value: Variant) -> bool:
 return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))

static func _source_index(value: Variant) -> bool:
 return _source_number(value) and value >= 0 and value <= 9007199254740991.0 and floorf(float(value)) == float(value)

static func _finite_vector(value: Variant) -> bool:
 if not value is Array or value.size() != 3:
  return false
 for component in value:
  if not _source_number(component):
   return false
 return true

static func _invalid(message: String) -> Dictionary:
 return {"valid":false,"error":message}

func _reply(valid: bool, error: String, accepted: bool, reason: String) -> Dictionary:
 return {
  "valid":valid,
  "error":error,
  "accepted":accepted,
  "reason":reason,
  "crossed":accepted and reason == "checkpoint_crossed",
  "current_index":_current_index,
  "source_progress":_source_progress,
  "snapshot":snapshot()
 }
