# Neutral source geometry inspection, without original world placement or material binding.
extends Node3D
const Model = preload("res://worlds/source_model_fixture.gd")
var camera: Camera3D
var model
var bounds: AABB
var report: Dictionary = {}
var catalog: Array = []
var model_index: int = 0
var source_mesh_index: int = -1
var source_mesh_selection: Dictionary = {}
var source_triangle_selection: Dictionary = {}
var _angle: float = 0.7
var _distance: float = 30.0
func load_view() -> Dictionary:
 if not report.is_empty(): return report
 model = Model.new()
 add_child(model)
 catalog = model.get_model_catalog()
 var result: Dictionary = model.load_model()
 if not result.get("ok",false): return result
 bounds = result.bounds
 camera = Camera3D.new()
 camera.far = 4096.0
 camera.fov = 60.0
 add_child(camera)
 _distance = maxf(bounds.size.length() * 1.6,4.0)
 _update_camera()
 report = result.duplicate(true)
 report["original_renderer_verified"] = false
 report["original_world_placement_verified"] = false
 return report
func update_view(delta: float) -> void:
 if Input.is_physical_key_pressed(KEY_LEFT): _angle -= delta
 if Input.is_physical_key_pressed(KEY_RIGHT): _angle += delta
 if Input.is_physical_key_pressed(KEY_UP): _distance = maxf(1.0,_distance-delta*maxf(bounds.size.length(),1.0))
 if Input.is_physical_key_pressed(KEY_DOWN): _distance = minf(4000.0,_distance+delta*maxf(bounds.size.length(),1.0))
 _update_camera()
func _update_camera() -> void:
 var center: Vector3 = bounds.get_center()
 camera.global_position = center + Vector3(sin(_angle)*_distance,_distance*0.25,cos(_angle)*_distance)
 camera.look_at(center)

func cycle_model() -> Dictionary:
 if catalog.is_empty(): return {"ok":false,"error":"Model catalog empty"}
 var next_index: int = (model_index + 1) % catalog.size()
 var candidate = Model.new()
 add_child(candidate)
 var loaded: Dictionary = candidate.load_model(catalog[next_index].id)
 if not loaded.get("ok",false):
  candidate.queue_free()
  return loaded
 var previous = model
 model = candidate
 model_index = next_index
 source_mesh_index = -1
 source_mesh_selection = {}
 source_triangle_selection = {}
 previous.hide()
 previous.queue_free()
 bounds = loaded.bounds
 report = loaded.duplicate(true)
 report["original_renderer_verified"] = false
 report["original_world_placement_verified"] = false
 _distance = maxf(bounds.size.length() * 1.6,4.0)
 _update_camera()
 return {"ok":true,"report":report,"index":model_index}

# Diagnostic source-mesh inspection, never a vehicle damage-part assignment.
func cycle_source_mesh() -> Dictionary:
 var meshes: Array = model.get_source_mesh_catalog()
 if meshes.is_empty():
  return {"ok":false,"error":"No source meshes available"}
 var selected_index: int = source_mesh_index + 1
 if selected_index >= meshes.size():
  selected_index = -1
 var selected: Dictionary = model.select_source_mesh(selected_index)
 if not selected.get("ok",false):
  return selected
 source_triangle_selection = {}
 source_mesh_index = selected_index
 source_mesh_selection = selected.duplicate(true)
 bounds = selected.bounds
 _distance = maxf(bounds.size.length() * 1.6,4.0)
 _update_camera()
 return selected

func _source_mesh_caption() -> String:
 if source_mesh_index < 0:
  return "Alle Quellmeshes | U: Quellmesh einzeln prüfen (keine Schadenspartbindung)"
 var meshes: Array = model.get_source_mesh_catalog()
 if source_mesh_index >= meshes.size():
  return "Quellmesh unbekannt"
 var mesh: Dictionary = meshes[source_mesh_index]
 return "Quellmesh %d/%d | GEO %s / Gruppe %s / Mesh %s\n%d Punkte / %d Dreiecke | keine Schadenspartbindung" % [source_mesh_index+1,meshes.size(),str(mesh.get("source_geometry_index","?")),str(mesh.get("source_group_index","?")),str(mesh.get("source_mesh_index","?")),int(mesh.vertex_count),int(mesh.triangle_count)]
func pick_source_triangle() -> Dictionary:
 var origin: Vector3 = model.to_local(camera.global_position)
 var direction: Vector3 = model.global_basis.inverse() * -camera.global_basis.z
 var picked: Dictionary = model.select_source_triangle_by_ray(origin,direction)
 if picked.get("ok",false) and picked.get("hit",false):
  source_mesh_index = int(picked.selected_mesh_index)
  source_mesh_selection = picked.duplicate(true)
  source_triangle_selection = picked.duplicate(true)
 return picked

func source_mesh_caption() -> String:
 var caption: String = _source_mesh_caption() + "\nH: Quelldreieck unter Kameramitte wählen"
 if not source_triangle_selection.is_empty():
  caption += "\nQuelldreieck %d | Indexbuffer-Byteoffset %d | Originalindizes %s" % [int(source_triangle_selection.source_triangle_index),int(source_triangle_selection.source_indexbuffer_byte_offset),str(source_triangle_selection.vertex_indices)]
 return caption