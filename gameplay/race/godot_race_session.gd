class_name GodotRaceSession
extends RefCounted

# Explicit Rebuild race coordinator, not the original RaceManager state machine.
# Countdown and elapsed values are caller-defined seconds. ordered_ids is a chosen
# route; never derive it by sorting the original branching checkpoint graph.
# Caller supplies geometric ENTER/EXIT observations. No crossing geometry, racer
# ranking, winner selection, rewards, save changes or vehicle motion occur here.
var _configured: bool = false
var _config: Dictionary = {}
var _phase: String = "unconfigured"
var _remaining: float = 0.0
var _elapsed: float = 0.0
var _lap_elapsed: float = 0.0
var _completed_laps: int = 0
var _next_index: int = 0
var _occupied: Dictionary = {}
var _lap_times: Array = []
var _result: Dictionary = {}
var _generation: int = 0
var _event_sequence: int = 0

func configure(config: Variant) -> Dictionary:
 var error: String = _validate_config(config)
 if not error.is_empty():
  return _reply(false,error,[],false,"invalid_configuration")
 # Failed configurations leave an existing race intact; success explicitly restarts.
 _config = {"countdown_seconds":float(config.countdown_seconds),"laps":config.laps,"ordered_ids":config.ordered_ids.duplicate(true)}
 _configured = true
 var events: Array = _restart("race_configured")
 return _reply(true,"",events,true,"configured")

func tick(delta: Variant) -> Dictionary:
 if not _finite_number(delta) or delta < 0:
  return _reply(false,"delta must be finite and nonnegative",[],false,"invalid_delta")
 if not _configured:
  return _reply(false,"race is not configured",[],false,"unconfigured")
 if _phase == "finished":
  return _reply(true,"",[],false,"finished")
 var race_delta: float = float(delta)
 if _phase == "countdown":
  race_delta = maxf(0.0,float(delta) - _remaining)
 if not is_finite(_elapsed + race_delta) or not is_finite(_lap_elapsed + race_delta):
  return _reply(false,"elapsed time overflow",[],false,"invalid_delta")
 var events: Array = []
 if _phase == "countdown":
  if float(delta) < _remaining:
   _remaining -= float(delta)
   return _reply(true,"",events,true,"countdown_advanced")
  _remaining = 0.0
  _phase = "racing"
  events.append(_event("race_started",{}))
 _elapsed += race_delta
 _lap_elapsed += race_delta
 return _reply(true,"",events,true,"advanced")

func observe_checkpoint(id: Variant, inside: Variant = true) -> Dictionary:
 if not _configured:
  return _reply(false,"race is not configured",[],false,"unconfigured")
 if typeof(id) != TYPE_STRING or not _config.ordered_ids.has(id):
  return _reply(false,"unknown checkpoint ID",[],false,"unknown_checkpoint")
 if typeof(inside) != TYPE_BOOL:
  return _reply(false,"inside must be bool",[],false,"invalid_observation")
 if not inside:
  _occupied.erase(id)
  return _reply(true,"",[],false,"checkpoint_exit")
 if _occupied.has(id):
  return _reply(true,"",[],false,"duplicate_inside")
 _occupied[id] = true
 # Occupancy is tracked even before start or for wrong order, so a body already
 # inside a gate cannot gain credit without leaving and entering again.
 if _phase != "racing":
  return _reply(true,"",[],false,"not_racing")
 if id != _config.ordered_ids[_next_index]:
  return _reply(true,"",[],false,"out_of_order")
 var events: Array = [_event("checkpoint_accepted",{"checkpoint_id":id,"checkpoint_index":_next_index,"lap":_completed_laps + 1,"elapsed_seconds":_elapsed})]
 _next_index += 1
 if _next_index == _config.ordered_ids.size():
  _completed_laps += 1
  _lap_times.append(_lap_elapsed)
  events.append(_event("lap_completed",{"lap":_completed_laps,"lap_seconds":_lap_elapsed,"elapsed_seconds":_elapsed}))
  _lap_elapsed = 0.0
  _next_index = 0
  if _completed_laps == _config.laps:
   _phase = "finished"
   var best: float = float(_lap_times[0])
   for lap_time in _lap_times:
    best = minf(best,float(lap_time))
   _result = {"generation":_generation,"completed_laps":_completed_laps,"elapsed_seconds":_elapsed,"lap_times_seconds":_lap_times.duplicate(),"best_lap_seconds":best,"ordered_ids":_config.ordered_ids.duplicate(),"rule_scope":"EXPLICIT_REBUILD_ORDERED_ROUTE","original_runtime_verified":false}
   events.append(_event("race_finished",{"result":_result.duplicate(true)}))
 return _reply(true,"",events,true,"checkpoint_accepted")

func reset() -> Dictionary:
 if not _configured:
  return _reply(false,"race is not configured",[],false,"unconfigured")
 return _reply(true,"",_restart("race_reset"),true,"reset")

func snapshot() -> Dictionary:
 var ids: Array = [] if not _configured else _config.ordered_ids.duplicate()
 var next_id: Variant = null
 if _configured and _phase != "finished":
  next_id = ids[_next_index]
 return {"configured":_configured,"generation":_generation,"phase":_phase,"countdown_remaining_seconds":_remaining,"countdown_remaining":_remaining,"elapsed_seconds":_elapsed,"lap_elapsed_seconds":_lap_elapsed,"completed_laps":_completed_laps,"configured_laps":0 if not _configured else _config.laps,"next_checkpoint_index":_next_index,"next_checkpoint_id":next_id,"ordered_ids":ids,"occupied_ids":_occupied.keys().duplicate(),"lap_times_seconds":_lap_times.duplicate(),"result_available":not _result.is_empty(),"config":_config.duplicate(true),"time_basis":"EXPLICIT_REBUILD_SECONDS","original_graph_linearized":false}

func result() -> Dictionary:
 return {"elapsed_seconds":null if _result.is_empty() else _result.elapsed_seconds,"laps":null if _result.is_empty() else _completed_laps,"valid":_configured,"available":not _result.is_empty(),"result":null if _result.is_empty() else _result.duplicate(true),"error":"" if _configured else "race is not configured"}

func _restart(event_kind: String) -> Array:
 _generation += 1
 _remaining = _config.countdown_seconds
 _phase = "countdown" if _remaining > 0.0 else "racing"
 _elapsed = 0.0
 _lap_elapsed = 0.0
 _completed_laps = 0
 _next_index = 0
 _occupied.clear()
 _lap_times.clear()
 _result.clear()
 var events: Array = [_event(event_kind,{})]
 events.append(_event("countdown_started",{"countdown_seconds":_remaining}) if _phase == "countdown" else _event("race_started",{}))
 return events

func _event(kind: String, data: Dictionary) -> Dictionary:
 _event_sequence += 1
 return {"sequence":_event_sequence,"generation":_generation,"kind":kind,"data":data.duplicate(true)}

func _reply(valid: bool, error: String, events: Array, accepted: bool, reason: String) -> Dictionary:
 return {"valid":valid,"error":error,"accepted":accepted,"reason":reason,"events":events.duplicate(true),"snapshot":snapshot()}

static func _finite_number(value: Variant) -> bool:
 return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))

static func _validate_config(config: Variant) -> String:
 if not config is Dictionary:
  return "config must be a Dictionary"
 if not config.has("countdown_seconds") or not config.has("laps") or not config.has("ordered_ids"):
  return "config requires countdown_seconds, laps and ordered_ids"
 if not _finite_number(config.countdown_seconds) or config.countdown_seconds < 0:
  return "countdown_seconds must be finite and nonnegative"
 if typeof(config.laps) != TYPE_INT or config.laps < 1:
  return "laps must be a positive integer"
 if not config.ordered_ids is Array or config.ordered_ids.is_empty():
  return "ordered_ids must be a nonempty Array"
 var seen: Dictionary = {}
 for id in config.ordered_ids:
  if typeof(id) != TYPE_STRING or id.strip_edges().is_empty():
   return "checkpoint IDs must be nonempty Strings"
  if seen.has(id):
   return "checkpoint IDs must be unique"
  seen[id] = true
 return ""
