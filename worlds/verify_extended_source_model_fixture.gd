extends SceneTree
const Model=preload('res://worlds/source_model_fixture.gd')
var checks: int=0
var failures: int=0
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failures+=1
  push_error(label)
func _initialize()->void:
 call_deferred('_run')
func check_mesh_selection(item,report: Dictionary)->void:
 var meshes: Array=item.get_source_mesh_catalog()
 check(meshes.size()==int(report.meshes),'Every visible mesh has source metadata')
 var original_count: int=item.get_child_count()
 for i in range(meshes.size()):
  var entry: Dictionary=meshes[i]
  check(entry.mesh_index==i and entry.source_geometry_index>=0 and entry.source_group_index>=0 and entry.source_mesh_index>=0 and not entry.damage_part_binding_verified,'Source geometry/group/mesh identity preserved')
  var selected: Dictionary=item.select_source_mesh(i)
  check(selected.ok and selected.bounds==entry.bounds and selected.source_mesh.source_spans==entry.source_spans,'Selection returns original mesh bounds and spans')
  var visible_count: int=0
  for node in item.get_children():
   if node.visible: visible_count+=1
  check(visible_count==1 and item.get_child_count()==original_count,'Selection changes visibility only')
  check(not item.select_source_mesh(meshes.size()).ok and item.get_child(i).visible,'Invalid selection preserves previous visible mesh')
 var all: Dictionary=item.select_source_mesh(-1)
 check(all.ok and all.bounds==report.bounds,'All selection restores full model bounds')
 for node in item.get_children(): check(node.visible and node.transform==Transform3D.IDENTITY,'Restored mesh retains original transform')
 if not meshes.is_empty():
  meshes[0].source_spans.clear()
  check(not item.get_source_mesh_catalog()[0].source_spans.is_empty(),'Metadata getter returns defensive copy')
func _run()->void:
 var fixture=Model.new()
 root.add_child(fixture)
 var catalog: Array=fixture.get_model_catalog()
 check(catalog.size()==54,'Legacy ten plus forty-four supported source models')
 var total_vertices: int=0
 var total_triangles: int=0
 for i in range(7):
  var id: String='environment.extended-%03d' % i
  check(catalog.size()>i+3 and catalog[i+3].id==id,'Extended entries appended in source order')
  var item=Model.new()
  root.add_child(item)
  var report: Dictionary=item.load_model(id)
  check(report.get('ok',false),'Extended model loads: '+id)
  if report.get('ok',false):
   check_mesh_selection(item,report)
   check(not report.original_material_verified and not report.world_placement_verified and not report.group_transforms_applied,'Source geometry does not claim rendering/placement')
   check(item.get_child_count()==report.meshes,'Every decoded mesh is visible')
   check(item.find_children('*','CollisionObject3D',true,false).is_empty(),'Model preview adds no colliders')
   check(not item.load_model(id).get('ok',false),'Repeated load rejected without duplicate meshes')
   total_vertices+=int(report.vertices)
   total_triangles+=int(report.triangles)
   if i==4: check(str(report.source_filename).to_upper()=='TUNNEL1.MD2','Source filename retained')
  item.queue_free()
 check(total_vertices==1839 and total_triangles==1392,'Complete seven-model geometry totals')
 var environment_vertices: int=0
 var environment_triangles: int=0
 for entry in catalog.slice(10):
  check(str(entry.id).begins_with('environment.model-'),'Supported environment models follow prior ten')
  var item=Model.new()
  root.add_child(item)
  var loaded: Dictionary=item.load_model(entry.id)
  check(loaded.get('ok',false),'Supported original geometry loads: '+str(entry.id))
  if loaded.get('ok',false):
   check_mesh_selection(item,loaded)
   check(not loaded.original_material_verified and not loaded.world_placement_verified and not loaded.group_transforms_applied,'Environment preview is unplaced geometry')
   check(item.get_child_count()==loaded.meshes and item.find_children('*','CollisionObject3D',true,false).is_empty(),'Supported source meshes render without colliders')
   environment_vertices+=int(loaded.vertices)
   environment_triangles+=int(loaded.triangles)
  item.queue_free()
 check(environment_vertices==51132 and environment_triangles==32015,'All forty-four supported original geometry totals')
 var rejected=Model.new()
 root.add_child(rejected)
 check(not rejected.load_model('environment.extended-999').get('ok',false) and rejected.get_child_count()==0,'Unknown model does not add geometry')
 check(not rejected.load_model('environment.model-028').get('ok',false) and rejected.get_child_count()==0,'Unsupported profile is not guessed or partially rendered')
 rejected.queue_free()
 fixture.queue_free()
 await process_frame
 print('EXTENDED_SOURCE_MODEL_FIXTURE: %d/%d checks, %d failures' % [checks-failures,checks,failures])
 quit(0 if failures==0 else 1)
