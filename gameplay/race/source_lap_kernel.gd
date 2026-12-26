extends RefCounted
# [O]004bcba0 reached by004bc3ad..c5 only for crossed selected marker.
# Lap/completion fragment; timer recorder004c1930 and conditional best-lap bit8
# are deliberately not simulated. Config limit comes from game config+14,
# repeat from mode==5 (00409c61..6f), not the WRL supervisor marker/count.
static func valid_profile(lap_limit: Variant, mode: Variant) -> bool:
 return typeof(lap_limit) == TYPE_INT and lap_limit >= 1 and lap_limit <= 0x7fffffff and typeof(mode) == TYPE_INT and mode >= -2147483648 and mode <= 0x7fffffff

static func initial() -> Dictionary:
 # Participant constructor004bca46 clears2c. Completion0 is caller's host baseline.
 return {"lap_2c":0,"completion_58":0}

static func advance_marker(state: Dictionary, lap_limit: Variant, mode: Variant) -> Dictionary:
 if not valid_profile(lap_limit,mode) or typeof(state.get("lap_2c")) != TYPE_INT or state.lap_2c < 0 or state.lap_2c >= 0x7fffffff or typeof(state.get("completion_58")) != TYPE_INT or state.completion_58 < 0 or state.completion_58 > 0xffffffff:
  return {"valid":false,"error":"source lap profile/state outside bounded integer domain"}
 var next: Dictionary = state.duplicate(true)
 var started: bool = next.lap_2c == 0
 next.lap_2c += 1
 var wrapped: bool = false
 var finished_now: bool = false
 if next.lap_2c > lap_limit:
  if mode == 5:
   next.lap_2c = 1
   wrapped = true
  elif next.completion_58 == 0:
   next.completion_58 = 1
   finished_now = true
 return {"valid":true,"state":next,"started":started,"lap_completed":not started,"wrapped":wrapped,"finished_now":finished_now,"flags_38_or":2 if started else 4,"unresolved_effects":["time_recorder_004c1930","conditional_best_lap_flag8"]}
