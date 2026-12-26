extends Node3D
## Diagnostic world over measured source heights; no original spawn/physics claim.
const SCENE_PATH := "res://assets/imported_private/sandy-neighborhood-v1/terrain-preview.tscn"
var _terrain: Node3D
var _mesh: MeshInstance3D
var _body: StaticBody3D

func load_terrain() -> Dictionary:
 if not is_inside_tree(): return _failure("World must be added to SceneTree before loading")
 if is_instance_valid(_terrain): return _failure("Terrain is already loaded")
 var packed = ResourceLoader.load(SCENE_PATH, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE)
 if not packed is PackedScene: return _failure("Missing or invalid private terrain fixture")
 var candidate = packed.instantiate()
 if not candidate is Node3D:
  candidate.free()
  return _failure("Terrain root must be Node3D")
 var meshes = candidate.find_children("*", "MeshInstance3D", true, false)
 var bodies = candidate.find_children("*", "StaticBody3D", true, false)
 var shapes = candidate.find_children("*", "CollisionShape3D", true, false)
 if meshes.size() != 1 or bodies.size() != 1 or shapes.size() != 1:
  candidate.free()
  return _failure("Unexpected terrain fixture structure")
 var mesh_node: MeshInstance3D = meshes[0]
 var body_node: StaticBody3D = bodies[0]
 var shape_node: CollisionShape3D = shapes[0]
 if not mesh_node.mesh is ArrayMesh or mesh_node.mesh.get_surface_count() != 1 or mesh_node.mesh.surface_get_array_len(0) != 1089 or mesh_node.mesh.surface_get_array_index_len(0) != 6144:
  candidate.free()
  return _failure("Unexpected terrain mesh counts")
 if not shape_node.shape is ConcavePolygonShape3D or shape_node.shape.get_faces().size() != 6144 or shape_node.get_parent() != body_node or shape_node.disabled or body_node.collision_layer == 0:
  candidate.free()
  return _failure("Invalid terrain collision fixture")
 for camera in candidate.find_children("*", "Camera3D", true, false): camera.free() # Remove diagnostic camera before entering the world.
 _terrain = candidate
 _mesh = mesh_node
 _body = body_node
 add_child(_terrain)
 var bounds := get_terrain_bounds()
 if not _valid_bounds(bounds):
  _terrain.free()
  _terrain = null
  return _failure("Invalid terrain bounds")
 return {"ok":true, "error":"", "bounds":bounds, "original_spawn_verified":false}

func get_terrain_bounds() -> AABB:
 if not is_instance_valid(_mesh): return AABB()
 return _mesh.global_transform * _mesh.get_aabb()

func resolve_spawn(options: Dictionary = {}) -> Dictionary:
 if not is_inside_tree() or not is_instance_valid(_terrain): return _failure("Terrain is not loaded in SceneTree")
 var normalized = options.get("normalized_xz", Vector2(0.5, 0.5))
 var clearance := _number(options.get("clearance", 1.0))
 var margin := _number(options.get("edge_margin", 2.0))
 var minimum_normal := _number(options.get("min_floor_normal_y", 0.35))
 var frames_value = options.get("physics_frames", 2)
 if not normalized is Vector2 or not normalized.is_finite() or normalized.x < 0.0 or normalized.x > 1.0 or normalized.y < 0.0 or normalized.y > 1.0: return _failure("normalized_xz must be finite and inside [0,1]")
 if not is_finite(clearance) or clearance < 0.0 or not is_finite(margin) or margin <= 0.0 or not is_finite(minimum_normal) or minimum_normal < 0.0 or minimum_normal > 1.0: return _failure("Invalid spawn clearance, margin or floor normal threshold")
 if not frames_value is int or frames_value < 2 or frames_value > 8: return _failure("physics_frames must be an integer from 2 through 8")
 for unused in range(frames_value): await get_tree().physics_frame
 if not is_inside_tree() or not is_instance_valid(_terrain): return _failure("Terrain unavailable after physics synchronization")
 var bounds := get_terrain_bounds()
 if not _valid_bounds(bounds) or margin * 2.0 >= bounds.size.x or margin * 2.0 >= bounds.size.z: return _failure("Spawn margin does not fit terrain bounds")
 var x: float = lerpf(bounds.position.x + margin, bounds.end.x - margin, normalized.x)
 var z: float = lerpf(bounds.position.z + margin, bounds.end.z - margin, normalized.y)
 var padding: float = maxf(clearance + 2.0, 5.0)
 var query := PhysicsRayQueryParameters3D.create(Vector3(x, bounds.end.y + padding, z), Vector3(x, bounds.position.y - padding, z), _body.collision_layer)
 query.collide_with_areas = false
 query.collide_with_bodies = true
 query.hit_back_faces = false
 query.hit_from_inside = false
 var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
 if hit.is_empty(): return _failure("No terrain floor below selected position")
 if hit.get("collider") != _body: return _failure("Spawn ray intercepted by a different collider")
 var point: Vector3 = hit["position"]
 var normal: Vector3 = hit["normal"]
 if not point.is_finite() or not normal.is_finite() or normal.length_squared() < 0.5 or normal.normalized().dot(Vector3.UP) < minimum_normal: return _failure("Floor normal is invalid or too steep")
 if point.x < bounds.position.x + margin - 0.001 or point.x > bounds.end.x - margin + 0.001 or point.z < bounds.position.z + margin - 0.001 or point.z > bounds.end.z - margin + 0.001 or point.y < bounds.position.y - 0.01 or point.y > bounds.end.y + 0.01: return _failure("Floor hit outside terrain bounds")
 return {"ok":true, "error":"", "transform":Transform3D(Basis.IDENTITY, point + Vector3.UP * clearance), "ground_position":point, "normal":normal.normalized(), "bounds":bounds, "clearance":clearance, "profile":"PREVIEW_SPAWN_NOT_ORIGINAL_STARTPOS", "original_spawn_verified":false}

func _valid_bounds(bounds: AABB) -> bool:
 return bounds.position.is_finite() and bounds.size.is_finite() and bounds.size.x > 0.0 and bounds.size.z > 0.0 and bounds.size.y >= 0.0

func _number(value) -> float:
 if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT: return NAN
 return float(value)

func _failure(message: String) -> Dictionary:
 return {"ok":false, "error":message, "original_spawn_verified":false}
