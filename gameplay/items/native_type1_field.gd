extends RefCounted
# [O]Native1 object vtable533898+24=487e20 physics hook, active184>=5.
# Motion fragment only; Player110 increment/cap and its wheel-force consumer
# remain outside the body projection. Host schedules one hook per Godot tick[D].
const RADIUS: float = 30.0 #533830
const INVERSE_RADIUS: float = 0.03333333507180214 #486b40 f32(1/30)->5753f8
const STRENGTH_FACTOR: float = 0.800000011920929 #52f3f8
static func project(owner: String, center: Vector3, candidates: Array) -> Dictionary:
 if not center.is_finite():
  return {"valid":false,"error":"finite source field center required"}
 var events: Array = []
 var ids: Dictionary = {}
 for candidate: Variant in candidates:
  if not candidate is Dictionary or typeof(candidate.get("id")) != TYPE_STRING or ids.has(candidate.id) or not candidate.get("position") is Vector3 or not candidate.position.is_finite():
   return {"valid":false,"error":"explicit unique source candidate positions required"}
  ids[candidate.id] = true
  if candidate.id == owner:
   continue
  var delta: Vector3 = candidate.position-center # Source stores f32XYZ differences.
  var norm_squared: float = float(delta.x)*delta.x+float(delta.y)*delta.y+float(delta.z)*delta.z
  if norm_squared > RADIUS*RADIUS:
   continue
  var radial: float = _f32((RADIUS-sqrt(norm_squared))*INVERSE_RADIUS) #487f3c
  var strength: float = _f32(radial*STRENGTH_FACTOR) #487f8e
  var tangent: Vector3 = Vector3(delta.z,0.0,-delta.x)
  var horizontal_norm: float = sqrt(float(tangent.x)*tangent.x+float(tangent.z)*tangent.z)
  if horizontal_norm != 0.0:
   tangent = Vector3(_f32(tangent.x/horizontal_norm),0.0,_f32(tangent.z/horizontal_norm))
  events.append({"target":candidate.id,"type":1,"value":0.0,"extra":{"tag":0,"source_value":strength,"direction":tangent},"owner_callback":false,"source_physics_hook":"00487e20","unresolved_effects":["source_player110_status_and_wheel_effect"]})
 return {"valid":true,"events":events}
static func _f32(value: float) -> float:
 return PackedFloat32Array([value])[0]
