extends SceneTree
const World = preload("res://worlds/sandy_preview_world.gd")
var checks := 0
var failed := false
func _initialize() -> void:
 call_deferred("run")
func check(condition: bool, message: String) -> void:
 if not condition:
  failed = true
  push_error(message)
  quit(1)
  return
 checks += 1
func run() -> void:
 var world = World.new()
 var premature: Dictionary = await world.resolve_spawn()
 check(not premature.ok, "Unloaded world must reject spawning")
 root.add_child(world)
 var loaded: Dictionary = world.load_terrain()
 check(loaded.ok, "Fixture load: " + loaded.error)
 if not loaded.ok: return
 check(not world.load_terrain().ok, "Duplicate load must be rejected")
 var active_cameras := 0
 for camera in world.find_children("*", "Camera3D", true, false):
  if camera.current: active_cameras += 1
 check(active_cameras == 0, "Fixture must not steal follow camera")
 var spawn: Dictionary = await world.resolve_spawn({"clearance":1.25})
 check(spawn.ok, "Center spawn: " + spawn.error)
 if not spawn.ok: return
 check(absf(spawn.transform.origin.y - spawn.ground_position.y - 1.25) < 0.001, "Clearance must be measured above ray hit")
 check(spawn.normal.y >= 0.35, "Floor must meet normal threshold")
 check(spawn.bounds.has_point(spawn.ground_position), "Ground hit must be inside mesh bounds")
 for uv in [Vector2(0.1,0.1), Vector2(0.8,0.2), Vector2(0.2,0.8), Vector2(0.8,0.8)]:
  var result: Dictionary = await world.resolve_spawn({"normalized_xz":uv,"min_floor_normal_y":0.1})
  check(result.ok, "Interior ray spawn failed: " + result.error)
 for bad in [{"normalized_xz":Vector2(-0.1,0.5)}, {"clearance":-1.0}, {"edge_margin":1000.0}, {"physics_frames":1}, {"min_floor_normal_y":2.0}, {"clearance":NAN}]:
  var result: Dictionary = await world.resolve_spawn(bad)
  check(not result.ok, "Invalid spawn options must be rejected")
 world.position = Vector3(20.0, 7.0, -11.0)
 var moved: Dictionary = await world.resolve_spawn({"clearance":1.25})
 check(moved.ok, "Translated terrain spawn failed: " + moved.error)
 if not moved.ok: return
 check(moved.ground_position.distance_to(spawn.ground_position + world.position) < 0.02, "Global translation must be reflected by ray result")
 var obstacle := StaticBody3D.new()
 var shape := CollisionShape3D.new()
 var box := BoxShape3D.new()
 box.size = Vector3(4.0, 1.0, 4.0)
 shape.shape = box
 obstacle.add_child(shape)
 root.add_child(obstacle)
 obstacle.position = moved.ground_position + Vector3.UP * 1.0
 var blocked: Dictionary = await world.resolve_spawn()
 check(not blocked.ok and blocked.error.contains("different collider"), "Other collider must not become terrain spawn floor")
 obstacle.free()
 world.free()
 if failed: return
 print("SANDY_SPAWN_TESTS_OK checks=" + str(checks))
 quit(0)
