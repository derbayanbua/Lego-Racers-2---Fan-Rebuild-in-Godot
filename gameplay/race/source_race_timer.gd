extends RefCounted
# [O]004c1830 update;004c1930 lap recorder;004bc700 reset/004bc760 start.
# Capacities and source-time mapping are explicit caller inputs. No seconds,
# original menu defaults, x87 control-word or complete float80 parity claim.
const MAX_CAPACITY: int = 1024 # Host execution/allocation bound, not original limit.
const MAX_CARRIES: int = 10000

static func valid_capacity(value: Variant) -> bool:
 return typeof(value) == TYPE_INT and value >= 0 and value <= MAX_CAPACITY

static func initial(record_capacity: int, best_capacity: int) -> Dictionary:
 return {"stopped_58":1,"total_whole_5c":0.0,"total_fraction_60":0.0,"lap_whole_64":0.0,"lap_fraction_68":0.0,"last_lap_6c":0.0,"record_capacity_74":record_capacity,"records_7c":[],"best_capacity_80":best_capacity,"best_88":[]}

static func validate(state: Dictionary) -> bool:
 if not valid_capacity(state.get("record_capacity_74")) or not valid_capacity(state.get("best_capacity_80")):
  return false
 if typeof(state.get("stopped_58")) != TYPE_INT or state.stopped_58 < 0 or state.stopped_58 > 0xffffffff:
  return false
 for key: String in ["total_whole_5c","total_fraction_60","lap_whole_64","lap_fraction_68","last_lap_6c"]:
  if not _number(state.get(key)) or state[key] < 0.0:
   return false
 for key: String in ["records_7c","best_88"]:
  if not state.get(key) is Array:
   return false
  for value: Variant in state[key]:
   if not _number(value) or value < 0.0:
    return false
 if state.records_7c.size() > state.record_capacity_74 or state.best_88.size() > state.best_capacity_80:
  return false
 for index in range(1,state.best_88.size()):
  if state.best_88[index] < state.best_88[index-1]:
   return false
 return true

static func start(state: Dictionary) -> Dictionary:
 if not validate(state):
  return _error("invalid source timer state")
 var next: Dictionary = state.duplicate(true)
 next.stopped_58 = 0 #004bc781; idempotent, no accumulator reset.
 return {"valid":true,"state":next}

static func stop(state: Dictionary) -> Dictionary:
 if not validate(state):
  return _error("invalid source timer state")
 var next: Dictionary = state.duplicate(true)
 next.stopped_58 = 1
 return {"valid":true,"state":next}

static func step(state: Dictionary, delta: float) -> Dictionary:
 if not validate(state) or not is_finite(delta) or delta < 0.0:
  return _error("finite nonnegative source timer argument required")
 if state.stopped_58 != 0:
  return {"valid":true,"advanced":false,"state":state.duplicate(true)}
 # Source update argument is binary32 at its native call boundary.
 delta = _f32(delta)
 if not is_finite(delta):
  return _error("source timer argument float32 overflow")
 var total: Dictionary = _pair(state.total_whole_5c,state.total_fraction_60,delta)
 var lap: Dictionary = _pair(state.lap_whole_64,state.lap_fraction_68,delta)
 if not total.valid:
  return total
 if not lap.valid:
  return lap
 var next: Dictionary = state.duplicate(true)
 next.total_whole_5c = total.whole
 next.total_fraction_60 = total.fraction
 next.lap_whole_64 = lap.whole
 next.lap_fraction_68 = lap.fraction
 return {"valid":true,"advanced":true,"state":next}

static func record_lap(state: Dictionary) -> Dictionary:
 if not validate(state):
  return _error("invalid source timer state")
 var next: Dictionary = state.duplicate(true)
 var current: float = next.lap_whole_64 + next.lap_fraction_68
 var stored: float = _f32(current)
 if not is_finite(stored):
  return _error("source lap store overflow")
 var best: Array = next.best_88
 #004c1942..56 computes strict best flag even with best_capacity==0.
 var is_best: bool = best.is_empty() or current < best[0]
 if next.records_7c.size() < next.record_capacity_74:
  next.records_7c.append(stored)
 if next.best_capacity_80 > 0 and (best.size() < next.best_capacity_80 or current < best[best.size()-1]):
  if best.size() < next.best_capacity_80:
   best.append(0.0)
  var index: int = best.size()-1
  while index > 0 and current < best[index-1]:
   best[index] = best[index-1]
   index -= 1
  best[index] = stored
 next.last_lap_6c = stored
 next.lap_whole_64 = 0.0
 next.lap_fraction_68 = 0.0
 return {"valid":true,"state":next,"is_best":is_best,"lap_source_units":stored}

static func _pair(whole: float, fraction: float, delta: float) -> Dictionary:
 var retained: float = fraction + delta
 fraction = _f32(retained) #004c1843/187f FST before strict retained comparison.
 var carries: int = 0
 while retained > 1.0:
  if carries >= MAX_CARRIES:
   return _error("source timer exceeds bounded carry projection")
  retained = fraction - 1.0 # Reload stored fraction before subtraction.
  fraction = _f32(retained)
  whole = _f32(whole + 1.0)
  carries += 1
 if not is_finite(whole) or not is_finite(fraction):
  return _error("source timer float32 overflow")
 return {"valid":true,"whole":whole,"fraction":fraction}

static func _number(value: Variant) -> bool:
 return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))
static func _f32(value: float) -> float:
 return PackedFloat32Array([value])[0]
static func _error(message: String) -> Dictionary:
 return {"valid":false,"error":message}
