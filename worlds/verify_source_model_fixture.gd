extends SceneTree
const Fixture=preload('res://worlds/source_model_fixture.gd')
var checks:=0
var failed:=false
func check(value: bool,message: String)->void:
 checks+=1
 if not value:
  failed=true
  push_error(message)
func _initialize()->void: call_deferred('run')
func run()->void:
 var manifest=JSON.parse_string(FileAccess.get_file_as_string(Fixture.BASE+'manifest.json'))
 var unknown=Fixture.new()
 root.add_child(unknown)
 check(not unknown.load_model('missing').get('ok',true),'unknown ID rejected')
 check(unknown.get_child_count()==0,'failed load does not mutate world')
 var catalog: Array[Dictionary]=unknown.get_model_catalog()
 check(catalog.size()==54,'three legacy plus 51 supported appended original model catalog entries')
 check(catalog[2].id=='source.space_buggy' and catalog[2].meshes==11,'vehicle catalog partition')
 unknown.queue_free()
 var total_vertices:=0
 var total_triangles:=0
 var total_meshes:=0
 for record in manifest.models:
  var fixture=Fixture.new()
  root.add_child(fixture)
  var loaded: Dictionary=fixture.load_model(str(record.id))
  check(loaded.get('ok',false),str(loaded.get('error','load')))
  if not loaded.get('ok',false): fixture.queue_free();continue
  check(not loaded.original_runtime_parity and not loaded.original_material_verified and not loaded.world_placement_verified,'explicit diagnostic parity limits')
  check(loaded.vertices==int(record.vertices) and loaded.triangles==int(record.triangles) and loaded.meshes==int(record.meshes),'manifest counts')
  check(loaded.source_filename==record.source_filename,'source filename')
  check(fixture.get_child_count()==loaded.meshes,'one node per original mesh, no invented objects')
  check(fixture.transform==Transform3D.IDENTITY,'no hidden model transform')
  var model_data=JSON.parse_string(FileAccess.get_file_as_string(Fixture.BASE+str(record.file.name)))
  check(model_data.preview_mapping.group_transforms_applied==false,'group transform semantics remain unapplied')
  var original_path: String='res://work/extracted/'+str(record.source.path)
  var original:=FileAccess.get_file_as_bytes(original_path)
  check(FileAccess.get_sha256(original_path)==record.source.sha256,'original source hash linkage')
  var union:=AABB()
  var vertices_in_model:=0
  var triangles_in_model:=0
  for mesh_index in range(model_data.meshes.size()):
   var source=model_data.meshes[mesh_index]
   var instance: MeshInstance3D=fixture.get_child(mesh_index)
   check(instance.transform==Transform3D.IDENTITY,'no hidden mesh/group transform')
   check(instance.mesh is ArrayMesh and instance.mesh.get_surface_count()==1,'one actual ArrayMesh surface per original mesh')
   check(instance.mesh.surface_get_primitive_type(0)==Mesh.PRIMITIVE_TRIANGLES,'triangle-list primitive')
   var arrays=instance.mesh.surface_get_arrays(0)
   var vertices: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
   var indices: PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
   check(vertices.size()==int(source.vertex_count) and indices.size()==int(source.index_count),'actual ArrayMesh counts')
   check(arrays[Mesh.ARRAY_TEX_UV]==null and arrays[Mesh.ARRAY_NORMAL]==null,'unproven UV/normal attributes omitted')
   var vb:=int(source.source_spans.vertex_buffer.offset)
   var ib:=int(source.source_spans.index_buffer.offset)
   var source_bounds:=AABB(vertices[0],Vector3.ZERO)
   for i in range(vertices.size()):
    check(vertices[i]==Vector3(original.decode_float(vb+i*32),original.decode_float(vb+i*32+4),original.decode_float(vb+i*32+8)),'exact original position')
    source_bounds=source_bounds.expand(vertices[i])
   for i in range(indices.size()):
    check(indices[i]==original.decode_u16(ib+i*2),'exact original local index, no rebase/reorder')
    check(indices[i]>=0 and indices[i]<vertices.size(),'local source index range')
   var material: StandardMaterial3D=instance.material_override
   check(material.shading_mode==BaseMaterial3D.SHADING_MODE_UNSHADED and material.cull_mode==BaseMaterial3D.CULL_DISABLED,'explicit diagnostic render profile')
   check(material.albedo_texture==null,'no invented texture/material binding')
   var native_bounds: AABB=instance.mesh.get_aabb()
   check(native_bounds.position.is_equal_approx(source_bounds.position),'actual bounds position')
   for axis in range(3):
    if source_bounds.size[axis]==0:
     check(native_bounds.size[axis]>=0 and native_bounds.size[axis]<=0.000011,'only planar culling epsilon')
    else: check(is_equal_approx(native_bounds.size[axis],source_bounds.size[axis]),'nonzero bounds dimension')
   for position in vertices:
    check(position.x>=native_bounds.position.x-.000001 and position.y>=native_bounds.position.y-.000001 and position.z>=native_bounds.position.z-.000001 and position.x<=native_bounds.end.x+.000001 and position.y<=native_bounds.end.y+.000001 and position.z<=native_bounds.end.z+.000001,'native bounds contain original point')
   union=source_bounds if mesh_index==0 else union.merge(source_bounds)
   vertices_in_model+=vertices.size()
   triangles_in_model+=indices.size()/3
   total_meshes+=1
  check(union.position.is_equal_approx(loaded.bounds.position) and union.size.is_equal_approx(loaded.bounds.size),'union of unchanged source meshes')
  check(vertices_in_model==loaded.vertices and triangles_in_model==loaded.triangles,'summed mesh counts')
  check(not fixture.load_model().get('ok',true),'duplicate load rejected')
  total_vertices+=vertices_in_model
  total_triangles+=triangles_in_model
  fixture.queue_free()
 check(total_vertices==714 and total_triangles==462 and total_meshes==13,'total catalog counts')
 await process_frame
 if failed: quit(1);return
 print('SOURCE_MODEL_FIXTURE_TESTS_OK checks=%d models=3 meshes=13 vertices=714 triangles=462 original_renderer_parity=false' % checks)
 quit(0)
