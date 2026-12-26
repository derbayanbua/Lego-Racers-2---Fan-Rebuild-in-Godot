extends SceneTree
const Diagnostic=preload('res://worlds/station_diagnostic.gd')
var checks:=0
var failed:=false
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failed=true
  push_error(label)
func _initialize()->void: call_deferred('run')
func run()->void:
 var diagnostic=Diagnostic.new()
 root.add_child(diagnostic)
 var loaded: Dictionary=diagnostic.load_diagnostic()
 check(loaded.ok,str(loaded.get('error','load')))
 if not loaded.ok: quit(1);return
 check(loaded.meshes==30 and loaded.vertices==4091 and loaded.triangles==2228,'complete supported source geometry')
 check(loaded.diagnostic_only and not loaded.world_placement_verified and not loaded.original_material_verified and not loaded.runtime_world_attached,'explicit isolated raw-transform diagnostic only')
 var model: Node3D=diagnostic.get_child(0)
 var raw:=FileAccess.get_file_as_bytes(Diagnostic.BASE+'raw-transform-f32le.bin')
 var payload:=FileAccess.get_file_as_bytes(Diagnostic.BASE+'world-record-payload.bin')
 check(raw==payload.slice(52,80),'exact source XYZ/quaternion raw bytes')
 var xyz:=Vector3(raw.decode_float(0),raw.decode_float(4),raw.decode_float(8))
 var q:=Quaternion(raw.decode_float(12),raw.decode_float(16),raw.decode_float(20),raw.decode_float(24))
 check(model.position==xyz and model.basis.is_equal_approx(Basis(q)),'raw source components applied directly without ground snap or normalization policy')
 check(diagnostic.transform==Transform3D.IDENTITY,'no second preview mapping')
 var source=JSON.parse_string(FileAccess.get_file_as_string(Diagnostic.BASE+'station-meshes.json'))
 check(model.get_child_count()==source.meshes.size(),'all source meshes rendered')
 for i in range(model.get_child_count()):
  var instance: MeshInstance3D=model.get_child(i)
  var arrays=instance.mesh.surface_get_arrays(0)
  var positions: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
  var indices: PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
  check(instance.transform==Transform3D.IDENTITY,'source mesh coordinates unchanged')
  check(instance.material_override.shading_mode==BaseMaterial3D.SHADING_MODE_UNSHADED and instance.material_override.cull_mode==BaseMaterial3D.CULL_DISABLED,'neutral diagnostic material')
  for j in range(positions.size()):
   var p: Array=source.meshes[i].vertices[j]
   check(positions[j]==Vector3(p[0],p[1],p[2]),'native exact source positions')
  for j in range(indices.size()): check(indices[j]==source.meshes[i].indices[j],'native exact local source indices')
 check(diagnostic.find_children('*','CollisionObject3D',true,false).is_empty(),'isolated diagnostic adds no gameplay/terrain collider')
 var count:=diagnostic.get_child_count()
 check(not diagnostic.load_diagnostic().ok and diagnostic.get_child_count()==count,'duplicate import rejected without scene side effects')
 diagnostic.queue_free()
 await process_frame
 if failed: quit(1);return
 print('STATION_DIAGNOSTIC_OK checks=%d meshes=30 vertices=4091 triangles=2228 world_placement=false raw_record=4056' % checks)
 quit(0)
