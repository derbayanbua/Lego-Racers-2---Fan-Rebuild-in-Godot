extends RefCounted
# [O] B0670 clamps Slot18 arguments ->80/84; only84 drives these PC branches.
# Explicit nonspatial profile:4F113F factor4. Third backend also needs B4. Native
# flags80 select spatial processing; this projection is NOT spatial parity.
# 503340 transfer;51A038 explicitly sets truncation RC before integer conversion.
const LOW: float = 0.10000000149011612
const HIGH: float = 0.949999988079071
static func project(first_gain: float, second_gain: float, master_gain: float, backend_profile: String) -> Dictionary:
 if not is_finite(first_gain) or not is_finite(second_gain) or not is_finite(master_gain) or master_gain < 0.0 or master_gain > 1.0:
  return {"valid":false,"error":"finite slot arguments and explicit master gain0..1 required"}
 var factor: float
 if backend_profile == "pc_factor4_nonspatial":
  factor = 4.0
 else:
  return {"valid":false,"error":"explicit proven nonspatial PC backend profile required"}
 var first: float = clampf(_f32(first_gain),0.0,1.0)
 var second: float = clampf(_f32(second_gain),0.0,1.0)
 var product: float = _f32(_f32(master_gain) * second)
 var transfer: float = 0.0 if product <= LOW else (1.0 if product >= HIGH else log(product * 10.0) / log(10.0))
 # GDScript int(float) truncates toward zero like explicit source51A038.
 var attenuation: int = int((transfer * factor - factor) * 1000.0)
 return {"valid":true,"first_gain":first,"second_gain":second,"master_gain":_f32(master_gain),"transfer":transfer,"ds_volume":attenuation,"volume_db":float(attenuation)/100.0,"backend_profile":backend_profile,"full_spatial_parity":false,"float80_parity_verified":false,"rounding":"source_toward_zero"}
static func _f32(value: float) -> float:
 return PackedFloat32Array([value])[0]
