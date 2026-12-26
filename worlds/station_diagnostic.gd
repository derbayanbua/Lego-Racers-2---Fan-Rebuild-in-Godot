extends Node3D
const BASE='res://assets/imported_private/station-diagnostic-v1/'
const Fixture=preload('res://worlds/source_model_fixture.gd')
var _loaded:=false
func load_diagnostic()->Dictionary:
 if _loaded: return {'ok':false,'error':'Diagnostic already loaded'}
 var manifest=JSON.parse_string(FileAccess.get_file_as_string(BASE+'manifest.json'))
 if not manifest is Dictionary or manifest.get('status')!='ISOLATED_FSTATION_RAW_TRANSFORM_DIAGNOSTIC' or manifest.get('world_placement_verified',true): return {'ok':false,'error':'Invalid station diagnostic manifest'}
 var names: Array=[]
 for item in manifest.get('files',[]):
  if not item is Dictionary or item.get('name') not in ['station-meshes.json','station-original.md2','world-record-payload.bin','raw-transform-f32le.bin'] or item.name in names: return {'ok':false,'error':'Unexpected diagnostic file'}
  if FileAccess.get_file_as_bytes(BASE+item.name).size()!=int(item.bytes) or FileAccess.get_sha256(BASE+item.name)!=item.sha256: return {'ok':false,'error':'Diagnostic integrity mismatch'}
  names.append(item.name)
 if names.size()!=4: return {'ok':false,'error':'Incomplete station diagnostic'}
 var raw:=FileAccess.get_file_as_bytes(BASE+'raw-transform-f32le.bin')
 if raw.size()!=28: return {'ok':false,'error':'Invalid transform payload'}
 var values: Array=[]
 for i in range(7):
  var value:=raw.decode_float(i*4)
  if not is_finite(value): return {'ok':false,'error':'Nonfinite raw transform'}
  values.append(value)
 var q:=Quaternion(values[3],values[4],values[5],values[6])
 if absf(q.length_squared()-1)>.00001: return {'ok':false,'error':'Unsupported raw quaternion'}
 var data=JSON.parse_string(FileAccess.get_file_as_string(BASE+'station-meshes.json'))
 if not data is Dictionary or data.get('source_sha256')!=manifest.source_model.sha256 or data.get('mesh_count')!=manifest.meshes: return {'ok':false,'error':'Invalid model source linkage'}
 var builder=Fixture.new()
 var built: Array=[]
 var vertices:=0
 var triangles:=0
 for source in data.meshes:
  var mesh: Dictionary=builder._build_mesh(source)
  if not mesh.ok:
   for old in built: old.instance.free()
   builder.free()
   return mesh
  built.append(mesh)
  vertices+=int(mesh.vertices)
  triangles+=int(mesh.triangles)
 builder.free()
 if vertices!=int(manifest.vertices) or triangles!=int(manifest.triangles):
  for old in built: old.instance.free()
  return {'ok':false,'error':'Station totals mismatch'}
 var model:=Node3D.new()
 model.name='RawRecord4056DiagnosticTransform'
 model.transform=Transform3D(Basis(q),Vector3(values[0],values[1],values[2]))
 for item in built: model.add_child(item.instance)
 add_child(model)
 _loaded=true
 var lo: Array=data.bounds.min
 var hi: Array=data.bounds.max
 var bounds:=AABB(Vector3(lo[0],lo[1],lo[2]),Vector3(hi[0]-lo[0],hi[1]-lo[1],hi[2]-lo[2]))
 return {'ok':true,'error':'','meshes':built.size(),'vertices':vertices,'triangles':triangles,'local_bounds':bounds,'diagnostic_bounds':model.transform*bounds,'raw_transform_values':values,'source_record_offset':4056,'metadata':manifest,'world_placement_verified':false,'original_material_verified':false,'runtime_world_attached':false,'diagnostic_only':true}
