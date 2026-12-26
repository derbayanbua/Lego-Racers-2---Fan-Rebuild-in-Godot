class_name SourceCheckpointKernel
extends RefCounted
# Algebraic port of exports 004bbb70 / 004bc1c0 / 004bc7a0, not a new race mode.
# Raw helper arguments confirm self-dot(current - stored plane point).
# Double Array arithmetic; no x87/float32 bit parity, geometric epsilon, axis mapping,
# graph linearization, participant mutation, lap count or original-runtime claim.
const INITIAL_FACTOR := 0.00009999999747378752 # EXE0052fb5c f32
const NEAREST_LIMIT_SQUARED := 999999995904.0 # EXE00536224 f32
const DISTANCE_SENTINEL := 999999995904.0 # literal f32 bits5368d4a5 at004bc2a3/004bc2ea

static func crossing(geometry: Variant, previous: Variant, current: Variant) -> Dictionary:
 var error: String = _geometry_error(geometry)
 if not error.is_empty(): return _error(error)
 if not _vector(previous) or not _vector(current): return _error("positions must be finite three-number Arrays")
 var normal: Array = geometry.plane_normal
 var plane: Array = geometry.plane_point
 var distance_squared: float = _dot(_sub(current,plane),_sub(current,plane))
 var radius_squared: float = float(geometry.stored_distance_threshold) * float(geometry.stored_distance_threshold)
 if not is_finite(distance_squared) or not is_finite(radius_squared): return _error("distance arithmetic overflow")
 if radius_squared < distance_squared:
  return _cross_result(false,distance_squared,null,"outside_distance")
 var before: float = _dot(_sub(plane,previous),normal)
 var after: float = _dot(_sub(plane,current),normal)
 if not is_finite(before) or not is_finite(after): return _error("plane arithmetic overflow")
 var point: Array = previous.duplicate()
 if before == 0.0:
  if after == 0.0: point = _scale(_add(previous,current),0.5)
 elif after == 0.0:
  point = current.duplicate()
 else:
  if (before <= 0.0 and after <= 0.0) or (before >= 0.0 and after >= 0.0):
   return _cross_result(false,distance_squared,null,"same_plane_side")
  var denominator: float = _dot(_sub(current,previous),normal)
  if not is_finite(denominator) or denominator == 0.0: return _error("intersection arithmetic overflow")
  point = _add(previous,_scale(_sub(current,previous),before / denominator))
 if not _vector(point): return _error("intersection arithmetic overflow")
 var vertices: Array = geometry.vertices
 var last: Array = vertices[vertices.size()-1]
 for vertex in vertices:
  # Stored vertex order is significant: (previousVertex-P) cross (currentVertex-P), source004bbb70 scalar expansion.
  var half_space: float = _dot(_cross(_sub(last,point),_sub(vertex,point)),normal)
  if not is_finite(half_space): return _error("polygon arithmetic overflow")
  if half_space < 0.0:
   return _cross_result(false,distance_squared,point,"outside_polygon")
  last = vertex
 return _cross_result(true,distance_squared,point,"crossed")

static func select_candidate(nodes: Variant, current_index: Variant, marker_index: Variant, previous: Variant, current: Variant, nearest_limit_squared: Variant = NEAREST_LIMIT_SQUARED) -> Dictionary:
 var parsed: Dictionary = _node_map(nodes)
 if not parsed.valid: return parsed
 if not _index(current_index) or not _index(marker_index) or marker_index < 1 or not parsed.nodes.has(int(marker_index)):
  return _error("invalid current or marker index")
 if current_index != 0 and not parsed.nodes.has(int(current_index)): return _error("unresolved current index")
 if not _vector(previous) or not _vector(current) or not _number(nearest_limit_squared) or nearest_limit_squared < 0:
  return _error("invalid positions or nearest limit")
 var candidates: Array = []
 if current_index == 0:
  candidates.append({"target_index":int(marker_index),"slot":-1})
 else:
  for slot in range(4):
   candidates.append({"target_index":int(parsed.nodes[int(current_index)].slots[slot].target_index),"slot":slot})
 var selected: int = 0
 var selected_slot: int = -1
 var best_squared: float = DISTANCE_SENTINEL
 var checks: int = 0
 for candidate in candidates:
  if candidate.target_index == 0: continue
  checks += 1
  var node: Dictionary = parsed.nodes[candidate.target_index]
  var tested: Dictionary = crossing(node.crossing_geometry,previous,current)
  if not tested.valid: return tested
  if tested.crossed:
   return {"valid":true,"error":"","crossed":true,"target_index":candidate.target_index,"slot":candidate.slot,"distance_squared":0.0,"distance":0.0,"checks":checks,"intersection":tested.intersection}
  var candidate_squared: float = tested.distance_squared
  if float(nearest_limit_squared) <= candidate_squared: candidate_squared = DISTANCE_SENTINEL
  if candidate_squared < best_squared:
   selected = candidate.target_index
   selected_slot = candidate.slot
   best_squared = candidate_squared
 return {"valid":true,"error":"","crossed":false,"target_index":selected,"slot":selected_slot,"distance_squared":best_squared,"distance":sqrt(best_squared),"checks":checks,"intersection":null}

static func progress(nodes: Variant, previous_index: Variant, target_index: Variant, distance: Variant, crossed: Variant, marker_index: Variant, initial_factor: Variant = INITIAL_FACTOR) -> Dictionary:
 if not _index(previous_index) or not _index(target_index) or not _index(marker_index) or typeof(crossed) != TYPE_BOOL or not _number(distance) or distance < 0 or not _number(initial_factor) or initial_factor < 0:
  return _error("invalid progress inputs")
 if previous_index == 0:
  var initial: float = 1.0 - float(distance) * float(initial_factor)
  if not is_finite(initial): return _error("progress arithmetic overflow")
  return {"valid":true,"error":"","value":maxf(0.0,initial),"slot":-1}
 var parsed: Dictionary = _node_map(nodes)
 if not parsed.valid: return parsed
 if not parsed.nodes.has(int(previous_index)) or not parsed.nodes.has(int(target_index)):
  return _error("unresolved progress node")
 var source: Dictionary = parsed.nodes[int(previous_index)]
 var target: Dictionary = parsed.nodes[int(target_index)]
 var anchor: float = float(target.progress_anchor)
 if crossed: return {"valid":true,"error":"","value":anchor,"slot":-1}
 if target_index == marker_index: anchor = 1.0
 var selected_slot: int = -1
 for slot in range(4):
  if int(source.slots[slot].target_index) == int(target_index):
   selected_slot = slot
   break
 # Original could read past four factors here. Safe boundary is explicit failure.
 if selected_slot < 0: return _error("target not found in four source slots; original out-of-bounds path not emulated")
 var blend: float = maxf(0.0,1.0 - float(source.slots[selected_slot].factor) * float(distance))
 var value: float = (anchor - float(source.progress_anchor)) * blend + float(source.progress_anchor)
 if not is_finite(blend) or not is_finite(value): return _error("progress arithmetic overflow")
 return {"valid":true,"error":"","value":value,"slot":selected_slot}

static func _node_map(nodes: Variant) -> Dictionary:
 if not nodes is Array: return _error("nodes must be an Array")
 var lookup: Dictionary = {}
 for node in nodes:
  if not node is Dictionary or not node.has("index") or not _index(node.index) or node.index < 1 or lookup.has(int(node.index)):
   return _error("invalid or duplicate node index")
  if not node.has("progress_anchor") or not _number(node.progress_anchor) or not node.has("crossing_geometry"):
   return _error("missing node fields")
  var error: String = _geometry_error(node.crossing_geometry)
  if not error.is_empty(): return _error(error)
  if not node.get("slots") is Array or node.slots.size() != 4: return _error("exactly four ordered slots required")
  for slot in node.slots:
   if not slot is Dictionary or not slot.has("target_index") or not _index(slot.target_index) or not slot.has("factor") or not _number(slot.factor):
    return _error("invalid slot target or factor")
  lookup[int(node.index)] = node
 for node in nodes:
  for slot in node.slots:
   if slot.target_index != 0 and not lookup.has(int(slot.target_index)): return _error("unresolved slot target")
 return {"valid":true,"error":"","nodes":lookup}

static func _geometry_error(geometry: Variant) -> String:
 if not geometry is Dictionary: return "geometry must be a Dictionary"
 if not _vector(geometry.get("plane_normal")) or not _vector(geometry.get("plane_point")): return "invalid plane arrays"
 var norm: float = _dot(geometry.plane_normal,geometry.plane_normal)
 if not is_finite(norm) or norm == 0.0: return "nonzero finite plane normal required"
 if not _number(geometry.get("stored_distance_threshold")) or geometry.stored_distance_threshold < 0: return "finite nonnegative distance threshold required"
 var vertices: Variant = geometry.get("vertices")
 if not vertices is Array or vertices.size() < 3 or vertices.size() > 10: return "three to ten stored vertices required"
 if geometry.has("vertex_count") and (not _index(geometry.vertex_count) or int(geometry.vertex_count) != vertices.size()): return "vertex count mismatch"
 for vertex in vertices:
  if not _vector(vertex): return "invalid polygon vertex"
 return ""

static func _vector(value: Variant) -> bool:
 return value is Array and value.size() == 3 and _number(value[0]) and _number(value[1]) and _number(value[2])
static func _number(value: Variant) -> bool:
 return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))
static func _index(value: Variant) -> bool:
 return _number(value) and value >= 0 and value <= 9007199254740991.0 and floorf(float(value)) == float(value)
static func _dot(a: Array, b: Array) -> float:
 return float(a[0])*float(b[0]) + float(a[1])*float(b[1]) + float(a[2])*float(b[2])
static func _sub(a: Array, b: Array) -> Array:
 return [float(a[0])-float(b[0]),float(a[1])-float(b[1]),float(a[2])-float(b[2])]
static func _add(a: Array, b: Array) -> Array:
 return [float(a[0])+float(b[0]),float(a[1])+float(b[1]),float(a[2])+float(b[2])]
static func _scale(a: Array, scale: float) -> Array:
 return [float(a[0])*scale,float(a[1])*scale,float(a[2])*scale]
static func _cross(a: Array, b: Array) -> Array:
 return [float(a[1])*float(b[2])-float(a[2])*float(b[1]),float(a[2])*float(b[0])-float(a[0])*float(b[2]),float(a[0])*float(b[1])-float(a[1])*float(b[0])]
static func _error(message: String) -> Dictionary:
 return {"valid":false,"error":message}
static func _cross_result(crossed: bool, squared: float, point: Variant, reason: String) -> Dictionary:
 return {"valid":true,"error":"","crossed":crossed,"distance_squared":squared,"intersection":point,"reason":reason}
