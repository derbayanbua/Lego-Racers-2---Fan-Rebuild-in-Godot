extends RefCounted
# [O] Type6 handler00448089..00448104; helper004a64c0 THIS=Car+58.
# Raw evidence own notes. Linear scalar/vector fragment;
# angular momentum/rotation and full x87 parity are not reconstructed.
const HORIZONTAL_FACTOR: float = 0.5 #0052f408
const MAX_SOURCE_SPEED: float = 331.0 #0053537c squared by004a5fb0 into005790dc

static func project(source_velocity: Vector3, scaled_amount: float, source_mass: float) -> Dictionary:
 if not source_velocity.is_finite() or not is_finite(scaled_amount) or not is_finite(source_mass) or source_mass <= 0.0:
  return {"valid":false,"error":"finite source velocity/signed amount and explicit positive mass required"}
 var mass: float = _f32(source_mass)
 if not is_finite(mass) or mass <= 0.0:
  return {"valid":false,"error":"source mass outside float32 domain"}
 var inverse_mass: float = _f32(1.0 / mass) #004a6135..3d
 var desired: Vector3 = Vector3(_f32(source_velocity.x * HORIZONTAL_FACTOR),_f32(source_velocity.y + scaled_amount + scaled_amount),_f32(source_velocity.z * HORIZONTAL_FACTOR))
 return _finish(desired,mass,inverse_mass)

# [O] Player00447e50 case1 payloadtag1: half ALL velocity components, then Y+20.
static func project_type1(source_velocity: Vector3, source_mass: float) -> Dictionary:
 if not source_velocity.is_finite() or not is_finite(source_mass) or source_mass <= 0.0:
  return {"valid":false,"error":"finite source velocity and positive explicit mass required"}
 var mass: float = _f32(source_mass)
 if not is_finite(mass) or mass <= 0.0:
  return {"valid":false,"error":"source mass outside float32 domain"}
 var desired: Vector3 = Vector3(_f32(source_velocity.x * 0.5),_f32(source_velocity.y * 0.5 + 20.0),_f32(source_velocity.z * 0.5))
 return _finish(desired,mass,_f32(1.0 / mass))

# [O]00447e83 non1 payload: oldvelocity + payloadstrength * XYZdirection.
static func project_type1_directional(source_velocity: Vector3, strength: float, direction: Vector3, source_mass: float) -> Dictionary:
 if not source_velocity.is_finite() or not is_finite(strength) or not direction.is_finite() or not is_finite(source_mass) or source_mass <= 0.0:
  return {"valid":false,"error":"explicit finite directional source motion and positive mass required"}
 var mass: float = _f32(source_mass)
 strength = _f32(strength)
 if not is_finite(mass) or mass <= 0.0 or not is_finite(strength):
  return {"valid":false,"error":"directional source float32 overflow"}
 #00447ee9/ef3 store the scaled direction before subsequent velocity addition.
 var scaled: Vector3 = Vector3(_f32(direction.x*strength),_f32(direction.y*strength),_f32(direction.z*strength))
 var desired: Vector3 = Vector3(_f32(source_velocity.x+scaled.x),_f32(source_velocity.y+scaled.y),_f32(source_velocity.z+scaled.z))
 return _finish(desired,mass,_f32(1.0/mass))

static func _finish(desired: Vector3, mass: float, inverse_mass: float) -> Dictionary:
 var momentum: Vector3 = desired * mass
 var result: Vector3 = momentum * inverse_mass
 if not desired.is_finite() or not momentum.is_finite() or not result.is_finite():
  return {"valid":false,"error":"source hit vector overflow"}
 var norm_squared: float = float(result.x) * result.x + float(result.y) * result.y + float(result.z) * result.z
 var capped: bool = norm_squared > MAX_SOURCE_SPEED * MAX_SOURCE_SPEED
 if capped:
  var factor: float = sqrt(MAX_SOURCE_SPEED * MAX_SOURCE_SPEED / norm_squared)
  momentum *= factor
  result *= factor
 return {"valid":true,"source_velocity":result,"source_momentum":momentum,"source_mass":mass,"inverse_mass":inverse_mass,"capped":capped,"source_units":"unknown","float32_parity_verified":false,"unresolved_effects":["angular_momentum_transform","original_unit_mapping","full_rigid_body_integration"]}

static func _f32(value: float) -> float:
 return PackedFloat32Array([value])[0]
