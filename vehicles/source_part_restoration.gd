extends RefCounted
# [O]0043f430: bit2 child timer1b8 subtracts supplied source update argument;
# strict negative result clearsbit2/setsbit1 without changing child counter.
# Evidence own notes. No seconds/visual claim.
static func validate(flags: Variant, timers: Variant) -> bool:
 if not flags is Array or not timers is Array or flags.size() != timers.size():
  return false
 for index: int in range(flags.size()):
  if typeof(flags[index]) != TYPE_INT or flags[index] < 0 or flags[index] > 0xffffffff:
   return false
  if (typeof(timers[index]) != TYPE_FLOAT and typeof(timers[index]) != TYPE_INT) or not is_finite(float(timers[index])):
   return false
 return true

static func source_step(flags: Variant, timers: Variant, source_delta: float) -> Dictionary:
 if not validate(flags,timers) or not is_finite(source_delta) or source_delta < 0.0:
  return {"valid":false,"error":"explicit flags/timers and finite source delta required"}
 var next_flags: Array = flags.duplicate()
 var next_timers: Array = timers.duplicate()
 var events: Array = []
 for index: int in range(flags.size()):
  if (int(flags[index]) & 2) == 0:
   continue
  var remaining: float = float(timers[index]) - source_delta
  var stored: float = PackedFloat32Array([remaining])[0]
  if not is_finite(stored):
   return {"valid":false,"error":"source restoration timer overflow"}
  next_timers[index] = stored
  if remaining < 0.0: # FST retains x87 result for strict<0 comparison.
   next_flags[index] = (int(flags[index]) & 0xfffffffd) | 1
   events.append({"kind":"part_restore_completed","part_index":index,"source":"0043f430","callback":"004447d0/car+284/vcall34"})
 return {"valid":true,"part_flags":next_flags,"part_restore_timers":next_timers,"part_completion_events":events,"time_basis":"source_update_argument_units_unknown","counter_changed":false,"visual_completion_verified":false}
