extends SceneTree
const World = preload("res://worlds/sandy_preview_world.gd")
const Course = preload("res://worlds/preview_course.gd")
const Catalog = preload("res://worlds/sandy_checkpoint_catalog.gd")
var checks := 0
var failed := false
func _initialize() -> void: call_deferred("run")
func check(value: bool, message: String) -> void:
 if not value:
  failed = true
  push_error(message)
  quit(1)
  return
 checks += 1
func run() -> void:
 var original: Dictionary = Catalog.load_catalog()
 check(original.ok,"Original catalog: " + original.error)
 if not original.ok: return
 check(original.catalog.checkpoint_count == 44 and original.catalog.groups.size() == 4,"Original checkpoint count")
 var covered := 0
 for group in original.catalog.groups:
  covered += int(group.coverage.center_count_inside_xz)
  check(group.checkpoint_sequence == null,"Original graph must not become sorted route")
 check(covered == 0 and not original.original_course_runnable,"No original checkpoint centers inside current footprint")
 var world = World.new()
 root.add_child(world)
 var loaded: Dictionary = world.load_terrain()
 check(loaded.ok,"Terrain fixture load")
 if not loaded.ok: return
 var course = Course.new()
 root.add_child(course)
 var definition: Dictionary = await course.build_course(world)
 check(definition.ok,"Synthetic course: " + definition.error)
 if not definition.ok: return
 check(definition.synthetic and definition.closed_loop,"Synthetic identity must remain explicit")
 check(definition.route_points.size() == 4 and definition.checkpoints.size() == 4,"Four usable routepoints and gates")
 for gate in definition.checkpoints:
  check(gate.synthetic and gate.id.begins_with("synthetic_"),"No original IDs reused")
  check(gate.position.is_finite() and gate.plane_normal.length() > 0.99 and absf(gate.plane_normal.y) < 0.001,"Finite horizontal gate plane")
  check(gate.floor_normal.y >= 0.74 and gate.radius == 2.0,"Ray-backed preview gate")
 var delta: Vector3 = definition.spawn_transform.origin - definition.route_points[0]
 check(delta.dot(definition.checkpoints[0].plane_normal) <= -4.1,"Approach spawn precedes gate zero")
 var flat_delta := Vector2(delta.x,delta.z)
 check(flat_delta.length() >= 4.1 and flat_delta.length() > 2.0 + 1.05 + 1.0,"Spawn must clear gate sphere plus vehicle half-length and margin")
 check(definition.surface_validation.threshold >= 0.74 and definition.surface_validation.segments.size() == 4,"All four route segments must be slope-screened")
 for segment in definition.surface_validation.segments:
  check(segment.samples == 65 and segment.minimum_floor_normal_y >= 0.74,"Dense native slope samples must meet threshold")
 check(definition.surface_validation.approach.samples == 21 and definition.surface_validation.approach.minimum_floor_normal_y >= 0.74,"Approach floor must also meet slope threshold")
 var safe: Vector3 = definition.neutral_safe_position
 check(Vector2(safe.x,safe.z).distance_to(Vector2(32,32)) < 0.01,"Neutral safe location remains terrain center")
 for gate in definition.checkpoints:
  check(Vector2(safe.x-gate.position.x,safe.z-gate.position.z).length() > gate.radius + 2.05,"Neutral safe position stays outside gate volumes")
 var ray_count := 0
 var bodies = world.find_children("*","StaticBody3D",true,false)
 for leg in range(5):
  var begin: Vector3 = definition.route_points[leg] if leg < 4 else definition.spawn_transform.origin
  var end: Vector3 = definition.route_points[(leg+1)%4] if leg < 4 else definition.route_points[0]
  for j in range(21):
   var p := begin.lerp(end,float(j)/20.0)
   var query := PhysicsRayQueryParameters3D.create(Vector3(p.x,definition.terrain_bounds.end.y+5,p.z),Vector3(p.x,definition.terrain_bounds.position.y-5,p.z),1)
   query.hit_back_faces = false
   query.collide_with_areas = false
   var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(query)
   check(not hit.is_empty() and hit.get("collider") == bodies[0],"Independent segment sample must hit terrain")
   if hit.is_empty(): return
   check(hit.normal.y >= 0.74,"Independent segment sample must pass floor slope")
   ray_count += 1
 check(ray_count == 105,"All route and approach segments independently sampled")
 var duplicate: Dictionary = await course.build_course(world)
 check(not duplicate.ok,"Duplicate course build rejected")
 var tiny = Course.new()
 root.add_child(tiny)
 world.scale = Vector3(0.01,1.0,0.01)
 var invalid: Dictionary = await tiny.build_course(world)
 check(not invalid.ok,"Too-small world rejected before creating course")
 world.free()
 course.free()
 tiny.free()
 if failed: return
 print("SANDY_COURSE_TESTS_OK checks=" + str(checks))
 quit(0)
