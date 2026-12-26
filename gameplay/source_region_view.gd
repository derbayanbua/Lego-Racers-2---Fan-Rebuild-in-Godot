# Source-data inspection only. Does not replace the experimental driving world.
extends Node3D
const Region = preload("res://worlds/sandy_source_region.gd")
const Catalog = preload("res://worlds/sandy_checkpoint_catalog.gd")
var camera: Camera3D
var region
var bounds: AABB
var report: Dictionary = {}
var checkpoint_count: int = 0
var _angle: float = 0.7
var _distance: float = 300.0

func load_view() -> Dictionary:
 if not report.is_empty():
  return report
 region = Region.new()
 add_child(region)
 var loaded: Dictionary = region.load_region()
 if not loaded.get("ok",false):
  return loaded
 bounds = loaded.bounds
 for body in region.find_children("*","StaticBody3D",true,false):
  body.collision_layer = 4
  body.collision_mask = 0
 var source: Dictionary = Catalog.load_catalog()
 if not source.get("ok",false):
  return source
 var wire := ImmediateMesh.new()
 var material := StandardMaterial3D.new()
 material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
 material.albedo_color = Color(1.0,0.22,0.12)
 wire.surface_begin(Mesh.PRIMITIVE_LINES,material)
 for group: Dictionary in source.catalog.groups:
  for node: Dictionary in group.nodes:
   var point: Array = node.crossing_geometry.plane_point
   if float(point[0]) < bounds.position.x or float(point[0]) > bounds.end.x or float(point[2]) < bounds.position.z or float(point[2]) > bounds.end.z:
    continue
   checkpoint_count += 1
   var vertices: Array = node.crossing_geometry.vertices
   for index in range(vertices.size()):
    var a: Array = vertices[index]
    var b: Array = vertices[(index+1) % vertices.size()]
    wire.surface_add_vertex(Vector3(a[0],a[1],a[2]))
    wire.surface_add_vertex(Vector3(b[0],b[1],b[2]))
 wire.surface_end()
 var mesh := MeshInstance3D.new()
 mesh.mesh = wire
 add_child(mesh)
 var light := DirectionalLight3D.new()
 light.rotation_degrees = Vector3(-50.0,-30.0,0.0)
 add_child(light)
 camera = Camera3D.new()
 camera.far = 4096.0
 camera.fov = 70.0
 add_child(camera)
 _distance = maxf(bounds.size.length(),150.0)
 _update_camera()
 report = {"ok":true,"error":"","bounds":bounds,"vertices":loaded.vertices,"triangles":loaded.triangles,"checkpoint_sources_in_xz":checkpoint_count,"source_profile":"IDENTITY_AXES_PHYSICAL_UNITS_UNRESOLVED","original_world_verified":false}
 return report

func update_view(delta: float) -> void:
 if Input.is_physical_key_pressed(KEY_LEFT): _angle -= delta
 if Input.is_physical_key_pressed(KEY_RIGHT): _angle += delta
 if Input.is_physical_key_pressed(KEY_UP): _distance = maxf(60.0,_distance - delta * 100.0)
 if Input.is_physical_key_pressed(KEY_DOWN): _distance = minf(1200.0,_distance + delta * 100.0)
 _update_camera()

func _update_camera() -> void:
 var center: Vector3 = bounds.get_center()
 camera.global_position = center + Vector3(sin(_angle) * _distance,_distance * 0.65,cos(_angle) * _distance)
 camera.look_at(center)
