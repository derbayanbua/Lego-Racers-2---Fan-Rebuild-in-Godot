extends Node3D
## Synthetic collision-slope-screened test course, never an original Sandy lap.
const MINIMUM_NORMAL_Y := 0.74
var _built := false
func build_course(world: Node3D) -> Dictionary:
 if _built: return _failure("Course is already built")
 if not is_inside_tree() or not is_instance_valid(world) or not world.is_inside_tree() or not world.has_method("resolve_spawn") or not world.has_method("get_terrain_bounds"): return _failure("Loaded terrain world is required")
 var bounds: AABB = world.get_terrain_bounds()
 if not bounds.position.is_finite() or not bounds.size.is_finite() or absf(bounds.size.x - 64.0) > 0.01 or absf(bounds.size.z - 64.0) > 0.01: return _failure("Slope-screened course requires the unscaled 64 by 64 preview footprint")
 var bodies = world.find_children("*", "StaticBody3D", true, false)
 if bodies.size() != 1: return _failure("Expected one terrain collision body")
 var terrain_body: StaticBody3D = bodies[0]
 var local_xz: Array[Vector2] = [Vector2(18.25,38.25),Vector2(34.25,38.25),Vector2(34.25,54.25),Vector2(18.25,54.25)]
 var points: Array[Vector3] = []
 var floor_normals: Array[Vector3] = []
 for xz in local_xz:
  var uv := Vector2((xz.x - 4.0) / 56.0,(xz.y - 4.0) / 56.0)
  var candidate: Dictionary = await world.resolve_spawn({"normalized_xz":uv,"clearance":1.25,"edge_margin":4.0,"min_floor_normal_y":MINIMUM_NORMAL_Y})
  if not candidate.get("ok",false): return _failure("Unsupported course gate floor: " + candidate.get("error","unknown"))
  points.append(candidate.ground_position + Vector3.UP * 1.25)
  floor_normals.append(candidate.normal)
 var checkpoints: Array[Dictionary] = []
 for i in range(4):
  var incoming: Vector3 = points[i] - points[(i + 3) % 4]
  incoming.y = 0.0
  if incoming.length() < 8.0: return _failure("Synthetic gates are too close")
  checkpoints.append({"id":"synthetic_sandy_preview_gate_" + str(i),"position":points[i],"ground_position":points[i] - Vector3.UP * 1.25,"plane_normal":incoming.normalized(),"width":4.0,"height":4.0,"radius":2.0,"floor_normal":floor_normals[i],"synthetic":true})
 var spawn: Dictionary = await world.resolve_spawn({"normalized_xz":Vector2(14.25 / 56.0,39.25 / 56.0),"clearance":1.25,"edge_margin":4.0,"min_floor_normal_y":MINIMUM_NORMAL_Y})
 if not spawn.get("ok",false): return _failure("Unsupported course approach floor")
 var spawn_origin: Vector3 = spawn.transform.origin
 var first_normal: Vector3 = checkpoints[0].plane_normal
 if (spawn_origin - points[0]).dot(first_normal) > -4.1: return _failure("Approach spawn overlaps first gate clearance")
 var neutral: Dictionary = await world.resolve_spawn({"normalized_xz":Vector2(0.5,0.5),"clearance":1.25,"edge_margin":4.0,"min_floor_normal_y":MINIMUM_NORMAL_Y})
 if not neutral.get("ok",false): return _failure("Unsupported neutral safe floor")
 var neutral_position: Vector3 = neutral.transform.origin
 for gate in checkpoints:
  var delta: Vector3 = neutral_position - gate.position
  if Vector2(delta.x,delta.z).length() <= gate.radius + 1.05 + 1.0: return _failure("Neutral safe position overlaps a gate")
 var segments: Array[Dictionary] = []
 for i in range(4):
  var sample: Dictionary = _sample_segment(world,terrain_body,bounds,points[i],points[(i + 1) % 4],65)
  if not sample.ok: return sample
  sample["from_gate"] = i
  sample["to_gate"] = (i + 1) % 4
  segments.append(sample)
 var approach: Dictionary = _sample_segment(world,terrain_body,bounds,spawn_origin,points[0],21)
 if not approach.ok: return approach
 _built = true
 return {"ok":true,"error":"","id":"synthetic_sandy_preview_course_v1","synthetic":true,"closed_loop":true,"route_points":points,"checkpoints":checkpoints,"spawn_transform":Transform3D(Basis.looking_at(first_normal,Vector3.UP),spawn_origin),"spawn_before_checkpoint_index":0,"minimum_approach_distance":4.1,"neutral_safe_position":neutral_position,"neutral_safe_transform":neutral.transform,"coordinate_space":"Godot preview global coordinates, original units unresolved","terrain_bounds":bounds,"surface_validation":{"threshold":MINIMUM_NORMAL_Y,"segments":segments,"approach":approach,"scope":"Deterministic collision-normal samples, not a driven-lap validation"},"limitations":["Not an original Sandy race","Route, gate geometry and offsets are preview choices","Slope samples do not prove autonomous or manual round completion"]}
func _sample_segment(world: Node3D, body: StaticBody3D, bounds: AABB, start: Vector3, finish: Vector3, samples: int) -> Dictionary:
 var minimum := 1.0
 for i in range(samples):
  var p := start.lerp(finish,float(i) / float(samples - 1))
  var ray := PhysicsRayQueryParameters3D.create(Vector3(p.x,bounds.end.y + 5.0,p.z),Vector3(p.x,bounds.position.y - 5.0,p.z),body.collision_layer)
  ray.hit_back_faces = false
  ray.collide_with_areas = false
  var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(ray)
  if hit.is_empty() or hit.get("collider") != body: return _failure("Route sample misses terrain or hits a different collider")
  var normal: Vector3 = hit.normal
  if not normal.is_finite() or normal.y < MINIMUM_NORMAL_Y: return _failure("Route sample exceeds preview floor slope threshold")
  minimum = minf(minimum,normal.y)
 return {"ok":true,"error":"","samples":samples,"minimum_floor_normal_y":minimum}
func _failure(message: String) -> Dictionary:
 return {"ok":false,"error":message,"synthetic":true}
