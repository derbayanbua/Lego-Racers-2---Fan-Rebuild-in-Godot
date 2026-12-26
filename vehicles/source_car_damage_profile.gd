extends RefCounted
# [O] Base Car initializer004409a0, vehicle-parameters.c897..913.
# Evidence own notes. This is the damage-profile
# initialization formula, not a source vehicle/model or physics-profile identity.
# The supplied full child registry determines +60; remaining attached count+70
# is a DIFFERENT explicit input. Detached children remain in that registry.
const Damage = preload("res://vehicles/damage_repair_kernel.gd")
const Restoration = preload("res://vehicles/source_part_restoration.gd")
const LOWER_THRESHOLD: float = 3.0 #literal40400000 ->Car2b8
const UPPER_CAPACITY: float = 12.0 #literal41400000/00530928 ->Car2b4
const MAXIMUM: float = 15.0 #literal41700000 ->Car2b0 and2bc

static func build(flags: Array, remaining_count: int, restore_timers: Array = []) -> Dictionary:
 var denominator: int = maxi(flags.size(),1)
 var part_step: float = PackedFloat32Array([UPPER_CAPACITY / float(denominator)])[0]
 if not Damage.validate_part_profile(flags,remaining_count,part_step):
  return {"valid":false,"error":"explicit full child registry and remaining counter required"}
 var timers: Array = restore_timers.duplicate()
 if timers.is_empty() and not flags.is_empty():
  for flag: int in flags:
   if (flag & 2) != 0:
    return {"valid":false,"error":"pending child requires explicit source restoration timer"}
  timers.resize(flags.size())
  timers.fill(0.0)
 if not Restoration.validate(flags,timers):
  return {"valid":false,"error":"restoration timers must match full child registry"}
 return {"valid":true,"profile":{"durability":MAXIMUM,"threshold":LOWER_THRESHOLD,"repair_maximum":MAXIMUM,"repair_gate":0.0,"pit_timer_2ac":0.0,"repair_input_2a4":0.0,"part_flags":flags.duplicate(),"part_count":remaining_count,"part_step":part_step,"part_restore_timers":timers,"source_child_registry_count_60":flags.size(),"source_upper_capacity_2b4":UPPER_CAPACITY,"source_damage_initializer":"004409a0"},"scope":"source_base_car_damage_initializer_with_explicit_registry","original_vehicle_identity_verified":false}
