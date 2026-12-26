extends RefCounted
# [O] Instance1c/B0700 ->7c;AF924:FILDbaseCC*7c,FSTPf32,FISTP;
# backend+30/F0F50 clamps100..100000 thenIDirectSoundBuffer::SetFrequency.
# Explicit nearest_even is a Rebuild RC policy, NOT a proven original default.
const Rounding = preload("res://gameplay/items/native_radial_item.gd")
static func project(base_rate: int, rate_multiplier: float, rounding_mode: String) -> Dictionary:
 if base_rate <= 0 or base_rate > 0x7fffffff or not is_finite(rate_multiplier):
  return {"valid":false,"error":"positive signed source base rate and finite multiplier required"}
 var source_multiplier: float = clampf(PackedFloat32Array([rate_multiplier])[0],0.0,4.0)
 var product: float = PackedFloat32Array([base_rate * source_multiplier])[0]
 var rounded: Dictionary = Rounding.round_callback(product,rounding_mode)
 if not rounded.valid:
  return {"valid":false,"error":"unsupported source FISTP rounding/domain"}
 var frequency: int = clampi(rounded.value,100,100000)
 return {"valid":true,"frequency_hz":frequency,"pitch_scale":float(frequency)/base_rate,"source_multiplier":source_multiplier,"rounded_frequency":rounded.value,"rounding_mode":rounding_mode,"original_rounding_mode_verified":false}
