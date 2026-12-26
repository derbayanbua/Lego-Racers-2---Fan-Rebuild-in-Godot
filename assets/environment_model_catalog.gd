extends RefCounted
const MANIFEST_PATH='res://assets/imported_private/sandy-environment-models-v1/manifest.json'
const MANIFEST_SHA256='968729bfdce15732117501bdad37b0518e3f31f30967fbf532d8564a6d467b52'
const WorldCache=preload('res://assets/world_cache_root.gd')
var _base: String=''
var _entries: Dictionary={}
var _ready:=false
func _error(message: String)->Dictionary: return {'ok':false,'error':message}
func _hash(value)->bool: return value is String and value.length()==64 and value==value.to_lower() and value.is_valid_hex_number(false)
func _number(value,limit: int)->bool: return (value is int or value is float) and is_finite(float(value)) and value==floor(float(value)) and value>=0 and value<=limit
func _key(value)->String:
 if not value is String or value.is_empty() or value.contains(':'): return ''
 var parts: PackedStringArray=value.replace('\\','/').split('/')
 for part in parts:
  if part.is_empty() or part in ['.','..']: return ''
 return '/'.join(parts).to_upper()
func load_catalog(manifest_path: String=MANIFEST_PATH,expected_manifest_sha256: String=MANIFEST_SHA256)->Dictionary:
 if _ready: return _error('Catalog already loaded')
 var production: bool=manifest_path==MANIFEST_PATH
 var resolved: Dictionary=WorldCache.resolve_model_preview_bundle('sandy-environment-models-v1')
 if production:
  if not resolved.get('ok',false): return _error(str(resolved.error))
  manifest_path=resolved.manifest_path
 elif resolved.get('ok',false) and manifest_path==resolved.manifest_path:
  production=true
 if not production and not manifest_path.begins_with('res://work/run88-assets-tests/'): return _error('Unsupported catalog location')
 if manifest_path.contains('..') or not _hash(expected_manifest_sha256): return _error('Invalid manifest identity')
 if production and expected_manifest_sha256!=MANIFEST_SHA256: return _error('Unsupported production manifest identity')
 if not FileAccess.file_exists(manifest_path): return _error('Missing catalog manifest')
 if FileAccess.get_sha256(manifest_path)!=expected_manifest_sha256: return _error('Manifest hash mismatch')
 var manifest=JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
 if not manifest is Dictionary or manifest.get('schema_version')!=1 or manifest.get('status')!='ISOLATED_SANDY_ENVIRONMENT_SOURCE_GEOMETRY_SUBSET': return _error('Invalid environment manifest')
 if not manifest.get('models') is Array or not manifest.get('unsupported_models') is Array or manifest.models.size()!=44 or manifest.unsupported_models.size()!=7: return _error('Incomplete model capability sets')
 if manifest.get('world_placement_verified',true) or manifest.get('materials_imported',true) or manifest.get('group_transforms_applied',true): return _error('Unsupported environment binding claim')
 var entries: Dictionary={}
 var ids: Dictionary={}
 for supported in [true,false]:
  var models: Array=manifest.models if supported else manifest.unsupported_models
  for entry in models:
   if not entry is Dictionary or not entry.get('source') is Dictionary or not entry.get('id') is String: return _error('Invalid model entry')
   var source: Dictionary=entry.source
   var key: String=_key(source.get('path'))
   if key.is_empty() or not _hash(source.get('sha256')) or not _number(source.get('bytes'),33554432) or source.bytes==0: return _error('Invalid source identity')
   if entries.has(key) or ids.has(entry.id): return _error('Ambiguous source path or model ID')
   if not entry.get('capability') is Dictionary or entry.capability.get('supported')!=supported: return _error('Invalid capability status')
   if supported:
    if not entry.get('files') is Array or entry.files.size()!=3 or not entry.get('binary_spans') is Array: return _error('Incomplete model artifacts')
    var names: Dictionary={}
    for file in entry.files:
     if not file is Dictionary or file.get('name') not in [entry.id+'.original.md2',entry.id+'.meshes.json',entry.id+'.position-index.bin']: return _error('Unexpected artifact path')
     if file.name.get_file()!=file.name or file.name.contains('..') or file.name.contains('\\') or file.name.contains(':') or names.has(file.name): return _error('Unsafe or duplicate artifact')
     if not _hash(file.get('sha256')) or not _number(file.get('bytes'),33554432) or file.bytes==0: return _error('Invalid artifact identity')
     names[file.name]=true
   entries[key]={'supported':supported,'entry':entry.duplicate(true)}
   ids[entry.id]=true
 _entries=entries
 _base=manifest_path.get_base_dir()+'/'
 _ready=true
 return {'ok':true,'error':'','supported_sources':44,'rejected_sources':7,'manifest_sha256':expected_manifest_sha256,'placement_verified':false}
func enumerate_sources()->Array:
 var result: Array=[]
 for key in _entries:
  var item: Dictionary=_entries[key]
  result.append({'source':item.entry.source.duplicate(true),'supported':item.supported,'id':item.entry.id})
 return result
func load_model(exact_source_path: String,expected_source_sha256: String='')->Dictionary:
 if not _ready: return _error('Catalog not loaded')
 var key: String=_key(exact_source_path)
 if key.is_empty() or not _entries.has(key): return _error('Exact source path not found')
 var item: Dictionary=_entries[key]
 var entry: Dictionary=item.entry
 if not expected_source_sha256.is_empty() and expected_source_sha256!=entry.source.sha256: return _error('Expected source hash mismatch')
 if not item.supported: return {'ok':false,'error':str(entry.capability.get('reason','Unsupported profile')),'status':'UNSUPPORTED_PROFILE','source':entry.source.duplicate(true)}
 var buffers: Dictionary={}
 for file in entry.files:
  if not FileAccess.file_exists(_base+file.name): return _error('Missing model artifact')
  var bytes:=FileAccess.get_file_as_bytes(_base+file.name)
  if bytes.size()!=int(file.bytes) or FileAccess.get_sha256(_base+file.name)!=file.sha256: return _error('Model artifact hash mismatch')
  buffers[file.name]=bytes
 var original: PackedByteArray=buffers[entry.id+'.original.md2']
 if original.size()!=int(entry.source.bytes) or FileAccess.get_sha256(_base+entry.id+'.original.md2')!=entry.source.sha256: return _error('Original source hash mismatch')
 var data=JSON.parse_string(buffers[entry.id+'.meshes.json'].get_string_from_utf8())
 if not data is Dictionary or data.get('schema_version')!=2 or data.get('source_sha256')!=entry.source.sha256 or not data.get('meshes') is Array: return _error('Mesh/source linkage mismatch')
 if not _number(entry.capability.get('meshes'),256) or data.meshes.size()!=int(entry.capability.meshes) or data.meshes.size()!=entry.binary_spans.size(): return _error('Mesh partition mismatch')
 var binary: PackedByteArray=buffers[entry.id+'.position-index.bin']
 var cursor:=0
 for i in range(data.meshes.size()):
  var mesh=data.meshes[i]
  var span=entry.binary_spans[i]
  if not mesh is Dictionary or not span is Dictionary or not span.get('positions') is Dictionary or not span.get('indices') is Dictionary: return _error('Invalid geometry spans')
  if not mesh.get('vertices') is Array or not mesh.get('indices') is Array or not _number(mesh.get('vertex_count'),262144) or not _number(mesh.get('index_count'),1572864): return _error('Invalid geometry counts')
  var vc:=int(mesh.vertex_count)
  var ic:=int(mesh.index_count)
  if vc<3 or ic<3 or ic%3 or mesh.vertices.size()!=vc or mesh.indices.size()!=ic or mesh.get('primitive_code')!=0 or mesh.get('source_indices_preserved')!=true: return _error('Unsupported geometry profile')
  if span.positions.get('offset')!=cursor or span.positions.get('bytes')!=vc*12 or span.indices.get('offset')!=cursor+vc*12 or span.indices.get('bytes')!=ic*2: return _error('Invalid dense geometry layout')
  if cursor+vc*12+ic*2>binary.size(): return _error('Geometry span outside artifact')
  var context:=HashingContext.new()
  context.start(HashingContext.HASH_SHA256)
  context.update(binary.slice(cursor,cursor+vc*12))
  if context.finish().hex_encode()!=span.positions.get('sha256'): return _error('Position span hash mismatch')
  context.start(HashingContext.HASH_SHA256)
  context.update(binary.slice(cursor+vc*12,cursor+vc*12+ic*2))
  if context.finish().hex_encode()!=span.indices.get('sha256'): return _error('Index span hash mismatch')
  for v in range(vc):
   if not mesh.vertices[v] is Array or mesh.vertices[v].size()!=3: return _error('Invalid position vector')
   for axis in range(3):
    var value=mesh.vertices[v][axis]
    if not (value is float or value is int) or not is_finite(float(value)) or PackedFloat32Array([float(value)])[0]!=binary.decode_float(cursor+v*12+axis*4): return _error('Position bytes differ from mesh data')
  for n in range(ic):
   if not _number(mesh.indices[n],vc-1) or int(mesh.indices[n])!=binary.decode_u16(cursor+vc*12+n*2): return _error('Index bytes differ from mesh data')
  cursor+=vc*12+ic*2
 if cursor!=binary.size(): return _error('Trailing geometry bytes')
 return {'ok':true,'error':'','source':entry.source.duplicate(true),'mesh_data':data.duplicate(true),'position_index_bytes':binary.duplicate(),'binary_spans':entry.binary_spans.duplicate(true),'placement_verified':false,'materials_bound':false,'group_transforms_applied':false}
