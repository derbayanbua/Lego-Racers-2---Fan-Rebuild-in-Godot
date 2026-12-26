class_name SourceWorldMapping
extends RefCounted
#004ca630 arithmetic; scale is effective after004cc300 TDF vertical multiplier.
#No Godot-axis/unit claim. Nonidentity object rotation explicitly unresolved.
static func _vec(v: Variant) -> bool:
 if not v is Array or v.size()!=3: return false
 for x in v:
  if (not x is float and not x is int) or not is_finite(float(x)): return false
 return true
static func _fail(message: String) -> Dictionary:
 return {"valid":false,"error":message}
static func _result(v: Array) -> Dictionary:
 if not _vec(v): return _fail("nonfinite output")
 return {"valid":true,"point":v,"error":""}
static func _profile(p: Variant) -> bool:
 if not p is Dictionary or not p.get("grid") is Array or p.grid.size()!=2 or not _vec(p.get("scale")): return false
 for n in p.grid:
  if (not n is int and not n is float) or not is_finite(float(n)) or n<=0 or n>2147483647 or floor(float(n))!=float(n): return false
 for n in p.scale:
  if n==0: return false
 return true
static func sample_to_local(sample: Variant, p: Variant) -> Dictionary:
 if not _vec(sample) or not _profile(p): return _fail("invalid sample/profile")
 return _result([(sample[0]-floor(float(p.grid[0])/2.0))*p.scale[0],sample[1]*p.scale[1],(sample[2]-floor(float(p.grid[1])/2.0))*p.scale[2]])
static func local_to_sample(point: Variant, p: Variant) -> Dictionary:
 if not _vec(point) or not _profile(p): return _fail("invalid point/profile")
 return _result([float(point[0])/p.scale[0]+floor(float(p.grid[0])/2.0),float(point[1])/p.scale[1],float(point[2])/p.scale[2]+floor(float(p.grid[1])/2.0)])
static func _identity(q: Variant) -> bool:
 if not q is Array or q.size()!=4: return false
 for n in q:
  if (not n is int and not n is float) or not is_finite(float(n)): return false
 return q[0]==0 and q[1]==0 and q[2]==0 and absf(float(q[3]))==1.0
static func local_to_world(point: Variant, translation: Variant, quaternion: Variant) -> Dictionary:
 if not _vec(point) or not _vec(translation): return _fail("finite Array3 required")
 if not _identity(quaternion): return _fail("UNRESOLVED_NONIDENTITY_WORLD_ROTATION")
 return preview_to_world(point,translation)
static func world_to_local(point: Variant, translation: Variant, quaternion: Variant) -> Dictionary:
 if not _vec(point) or not _vec(translation): return _fail("finite Array3 required")
 if not _identity(quaternion): return _fail("UNRESOLVED_NONIDENTITY_WORLD_ROTATION")
 return world_to_preview(point,translation)
static func world_to_preview(point: Variant, origin: Variant) -> Dictionary:
 if not _vec(point) or not _vec(origin): return _fail("finite Array3 required")
 return _result([point[0]-origin[0],point[1]-origin[1],point[2]-origin[2]])
static func preview_to_world(point: Variant, origin: Variant) -> Dictionary:
 if not _vec(point) or not _vec(origin): return _fail("finite Array3 required")
 return _result([point[0]+origin[0],point[1]+origin[1],point[2]+origin[2]])
