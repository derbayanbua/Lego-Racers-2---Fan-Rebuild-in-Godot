extends SceneTree
const Model=preload('res://worlds/source_model_fixture.gd')
var checks: int=0
var failures: int=0
func check(condition: bool,label: String)->void:
 checks+=1
 if not condition:
  failures+=1
  push_error(label)
func _initialize()->void:
 call_deferred('_run')
func _run()->void:
 var model=Model.new()
 root.add_child(model)
 var loaded: Dictionary=model.load_model('source.cp_medium_col')
 check(loaded.get('ok',false),'Original checkpoint source geometry loads')
 if not loaded.get('ok',false):
  model.queue_free()
  quit(1)
  return
 var node: MeshInstance3D=model.get_child(0)
 var arrays: Array=node.mesh.surface_get_arrays(0)
 var points: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
 var indices: PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
 var a: Vector3=points[indices[0]]
 var b: Vector3=points[indices[1]]
 var c: Vector3=points[indices[2]]
 var centroid: Vector3=(a+b+c)/3.0
 var normal: Vector3=(b-a).cross(c-a).normalized()
 var origin: Vector3=centroid+normal*10
 var hit: Dictionary=model.select_source_triangle_by_ray(origin,-normal)
 check(hit.get('hit',false) and hit.source_triangle_index==0,'Ray selects actual original triangle')
 check(hit.vertex_indices==PackedInt32Array([indices[0],indices[1],indices[2]]),'Original source index order returned')
 check(hit.source_indexbuffer_byte_offset==model.get_source_mesh_catalog()[0].source_spans.index_buffer.offset,'Hit offset addresses original u16 index buffer')
 check(hit.hit_position.is_equal_approx(centroid) and is_equal_approx(hit.distance,10.0),'Fixture-local hit position and nearest distance')
 check(hit.source_mesh.source_geometry_index==0 and not hit.damage_part_binding_verified,'Hit retains source identity without part claim')
 node.hide()
 var hidden: Dictionary=model.select_source_triangle_by_ray(origin,-normal)
 check(hidden.ok and not hidden.hit and hidden.reason=='no_visible_source_triangle' and not node.visible,'Hidden source geometry cannot be selected')
 model.select_source_mesh(-1)
 var previous_transform: Transform3D=node.transform
 for direction: Vector3 in [Vector3.ZERO,Vector3(NAN,0,0)]:
  check(not model.select_source_triangle_by_ray(origin,direction).ok and node.visible and node.transform==previous_transform,'Invalid ray is transactional')
 var miss: Dictionary=model.select_source_triangle_by_ray(loaded.bounds.end+Vector3.ONE*1000,Vector3.UP)
 check(miss.ok and not miss.hit and node.visible,'Miss leaves existing selection unchanged')
 # Synthetic sheets test nearest-hit order only; not imported original data.
 var sheets=Model.new()
 root.add_child(sheets)
 var built: Array[Dictionary]=[]
 for z in [-2.0,0.0]:
  var vertices: Array=[[-1.0,-1.0,z],[1.0,-1.0,z],[0.0,1.0,z]]
  var data: Dictionary={'source_geometry_index':0,'source_group_index':0,'source_mesh_index':built.size(),'source_spans':{'index_buffer':{'offset':100+built.size()*6,'bytes':6}},'primitive_code':0,'source_indices_preserved':true,'vertices':vertices,'indices':[0,1,2],'vertex_count':3,'index_count':3,'triangle_count':1,'bounds':{'min':[-1,-1,z],'max':[1,1,z]}}
  built.append(sheets._build_mesh(data))
 sheets._commit_meshes(built,AABB(Vector3(-1,-1,-2),Vector3(2,2,2)),'synthetic-test-only')
 sheets._loaded=true
 var nearest: Dictionary=sheets.select_source_triangle_by_ray(Vector3(0,0,5),Vector3(0,0,-2))
 check(nearest.hit and nearest.selected_mesh_index==1 and is_equal_approx(nearest.distance,5),'Closest visible triangle wins independent of mesh iteration order')
 check(nearest.source_indexbuffer_byte_offset==106 and nearest.source_triangle_index==0,'Closest selection retains its own source span identity')
 check(not sheets.get_child(0).visible and sheets.get_child(1).visible,'Hit selects existing nearest mesh without creating nodes')
 check(sheets.get_child_count()==2,'Ray picking creates no marker or collider nodes')
 sheets.queue_free()
 model.queue_free()
 await process_frame
 print('SOURCE_TRIANGLE_SELECTION: %d/%d checks, %d failures' % [checks-failures,checks,failures])
 quit(0 if failures==0 else 1)
