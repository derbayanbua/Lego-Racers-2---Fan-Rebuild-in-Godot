extends RefCounted
# Data only. No Nodes, placement, group transforms, materials or collision resources.
const MANIFEST_PATH='res://assets/imported_private/sandy-environment-extended-v1/manifest.json'
const MANIFEST_SHA256='f2a95fd710c267091d64b8d2cd1e0f437196ff275908c8062c6179c3f802b99e'
const WorldCache=preload('res://assets/world_cache_root.gd')
var _entries: Dictionary={}
var _base: String=''
var _ready: bool=false
func _error(text: String)->Dictionary: return {'ok':false,'error':text}
func _hash(v)->bool: return v is String and v.length()==64 and v==v.to_lower() and v.is_valid_hex_number(false)
func _num(v,limit: int)->bool: return (v is int or v is float) and is_finite(float(v)) and v==floor(float(v)) and v>=0 and v<=limit
func _sha(b: PackedByteArray)->String:
 var h:=HashingContext.new()
 h.start(HashingContext.HASH_SHA256)
 h.update(b)
 return h.finish().hex_encode()
func _key(v)->String:
 if not v is String or v.is_empty() or v.contains(':'): return ''
 var parts: PackedStringArray=v.replace('\\','/').split('/')
 for p in parts:
  if p.is_empty() or p in ['.','..']: return ''
 return '/'.join(parts).to_upper()
func _unbound(d: Dictionary)->bool:
 return d.get('world_placement_verified',true)==false and d.get('group_transforms_applied',true)==false and d.get('materials_bound',true)==false
func load_catalog(file: String=MANIFEST_PATH,expected_sha: String=MANIFEST_SHA256)->Dictionary:
 if _ready: return _error('Catalog already loaded')
 var production: bool=file==MANIFEST_PATH
 var resolved: Dictionary=WorldCache.resolve_model_preview_bundle('sandy-environment-extended-v1')
 if production:
  if not resolved.get('ok',false): return _error(str(resolved.error))
  file=resolved.manifest_path
 elif resolved.get('ok',false) and file==resolved.manifest_path:
  production=true
 if not production and not file.begins_with('user://run93-assets-tests/'): return _error('Unsupported manifest location')
 if file.contains('..') or not _hash(expected_sha): return _error('Invalid manifest identity')
 if production and expected_sha!=MANIFEST_SHA256: return _error('Production manifest hash is pinned')
 if not FileAccess.file_exists(file): return _error('Missing manifest')
 var bytes:=FileAccess.get_file_as_bytes(file)
 if _sha(bytes)!=expected_sha: return _error('Manifest hash mismatch')
 var m=JSON.parse_string(bytes.get_string_from_utf8())
 if not m is Dictionary or m.get('schema_version')!=1 or m.get('status')!='SOURCE_POSITION_INDEX_SUPPLEMENT_NO_PLACEMENT' or not _unbound(m): return _error('Unsupported manifest envelope')
 if m.get('parent_manifest_sha256')!='968729bfdce15732117501bdad37b0518e3f31f30967fbf532d8564a6d467b52' or m.get('layout_evidence_sha256')!='b4fedc76b32f7b6071c7bf7c0f2ee122686c07dfe17f2ace345b12bf24ca9a23': return _error('Unsupported provenance')
 if not m.get('models') is Array or m.models.size()!=7 or not m.get('counts') is Dictionary or m.counts.get('sources')!=7 or m.counts.get('meshes')!=31 or m.counts.get('vertices')!=1839 or m.counts.get('triangles')!=1392: return _error('Incomplete supplement')
 var entries: Dictionary={}
 var ids: Dictionary={}
 for e in m.models:
  if not e is Dictionary or not e.get('source') is Dictionary or not _unbound(e): return _error('Invalid model entry')
  var key: String=_key(e.source.get('path'))
  var id=e.get('id')
  if key.is_empty() or not id is String or id not in ['extended-000','extended-001','extended-002','extended-003','extended-004','extended-005','extended-006'] or entries.has(key) or ids.has(id): return _error('Missing or ambiguous source identity')
  if not _hash(e.source.get('sha256')) or not _num(e.source.get('bytes'),33554432) or e.source.bytes==0: return _error('Invalid source hash/size')
  if not _num(e.get('meshes'),256) or e.meshes==0 or not e.get('binary_spans') is Array or e.binary_spans.size()!=int(e.meshes) or not e.get('files') is Array or e.files.size()!=3: return _error('Invalid mesh artifacts')
  var names: Dictionary={}
  for f in e.files:
   if not f is Dictionary or f.get('name') not in [id+'.original.md2',id+'.meshes.json',id+'.position-index.bin'] or names.has(f.name) or not _hash(f.get('sha256')) or not _num(f.get('bytes'),33554432) or f.bytes==0: return _error('Unsafe/invalid artifact')
   names[f.name]=true
  entries[key]=e.duplicate(true)
  ids[id]=true
 _entries=entries
 _base=file.get_base_dir()+'/'
 _ready=true
 return {'ok':true,'sources':7,'manifest_sha256':expected_sha,'placement_verified':false}
func enumerate_sources()->Array:
 var result: Array=[]
 for key in _entries: result.append({'id':_entries[key].id,'source':_entries[key].source.duplicate(true)})
 return result
func _span(s,limit: int)->bool:
 return s is Dictionary and _num(s.get('offset'),limit) and _num(s.get('bytes'),limit) and s.offset+s.bytes<=limit
func load_model(exact_path: String,expected_source_sha: String='')->Dictionary:
 if not _ready: return _error('Catalog not loaded')
 var key: String=_key(exact_path)
 if key.is_empty() or not _entries.has(key): return _error('Exact source path not found')
 var e: Dictionary=_entries[key]
 if not expected_source_sha.is_empty() and expected_source_sha!=e.source.sha256: return _error('Expected source hash mismatch')
 var buffers: Dictionary={}
 for f in e.files:
  if not FileAccess.file_exists(_base+f.name): return _error('Missing artifact')
  var b:=FileAccess.get_file_as_bytes(_base+f.name)
  if b.size()!=int(f.bytes) or _sha(b)!=f.sha256: return _error('Artifact hash/size mismatch')
  buffers[f.name]=b
 var original: PackedByteArray=buffers[e.id+'.original.md2']
 if original.size()!=int(e.source.bytes) or _sha(original)!=e.source.sha256: return _error('Original source hash mismatch')
 var d=JSON.parse_string(buffers[e.id+'.meshes.json'].get_string_from_utf8())
 if not d is Dictionary or d.get('schema_version')!=1 or not d.get('source') is Dictionary or d.source!=e.source or not d.get('meshes') is Array or d.meshes.size()!=int(e.meshes) or not _unbound(d) or d.get('source_index_order_preserved')!=true or d.get('attributes_extracted')!='POSITION_ONLY': return _error('Mesh source/profile mismatch')
 var binary: PackedByteArray=buffers[e.id+'.position-index.bin']
 var cursor: int=0
 var minimum: Array=[INF,INF,INF]
 var maximum: Array=[-INF,-INF,-INF]
 var total_vertices: int=0
 var total_indices: int=0
 for i in range(d.meshes.size()):
  var mesh=d.meshes[i]
  var s=e.binary_spans[i]
  if not mesh is Dictionary or not s is Dictionary or not mesh.get('positions') is Array or not mesh.get('indices') is Array or not mesh.get('source_spans') is Dictionary or mesh.source_spans!=s.get('source_spans') or mesh.get('primitive_code')!=0 or mesh.get('position_offset')!=0: return _error('Invalid mesh/span profile')
  var vc: int=mesh.positions.size()
  var ic: int=mesh.indices.size()
  if vc<3 or vc>65535 or ic<3 or ic%3 or ic>1572864: return _error('Invalid geometry counts')
  var profile=mesh.get('profile')
  var stride: int=40 if profile=='FLAGS11_STRIDE40_COUNT2' else 36 if profile=='FLAGS15_STRIDE36_COUNT1' else 0
  if stride==0 or mesh.get('stride')!=stride: return _error('Unsupported vertex layout')
  var src: Dictionary=mesh.source_spans
  for field in ['vertex_descriptor','vertex_buffer','index_buffer','mesh_descriptor']:
   if not _span(src.get(field),original.size()): return _error('Source span outside original')
  if src.vertex_descriptor.bytes!=40 or src.mesh_descriptor.bytes!=60 or src.vertex_buffer.bytes!=vc*stride or src.index_buffer.bytes!=ic*2: return _error('Invalid source span sizes')
  var at: int=int(src.vertex_descriptor.offset)
  var flags: int=11 if stride==40 else 15
  if original.decode_u32(at)!=0 or original.decode_u32(at+4)!=12 or original.decode_u32(at+8)!=(2147483648 if stride==40 else 24) or original.decode_u32(at+12)!=(24 if stride==40 else 28) or original.decode_u32(at+16)!=stride or original.decode_u32(at+20)!=(2 if stride==40 else 1) or original.decode_u16(at+24)!=flags or original.decode_u16(at+26)!=vc: return _error('Original descriptor differs from profile')
  if src.index_buffer.offset<12 or original.decode_u32(int(src.index_buffer.offset)-8)!=0 or original.decode_u32(int(src.index_buffer.offset)-4)!=ic: return _error('Original index descriptor mismatch')
  if original.decode_u16(int(src.mesh_descriptor.offset))!=ic/3 or original.decode_u16(int(src.mesh_descriptor.offset)+2)!=vc: return _error('Original primitive/count mismatch')
  if not _span(s.get('positions'),binary.size()) or not _span(s.get('indices'),binary.size()) or s.positions.offset!=cursor or s.positions.bytes!=vc*12 or s.indices.offset!=cursor+vc*12 or s.indices.bytes!=ic*2: return _error('Invalid dense spans')
  var pos:=binary.slice(cursor,cursor+vc*12)
  var idx:=binary.slice(cursor+vc*12,cursor+vc*12+ic*2)
  if _sha(pos)!=s.positions.get('sha256') or _sha(idx)!=s.indices.get('sha256') or _sha(pos)!=mesh.get('position_sha256') or _sha(idx)!=mesh.get('index_sha256'): return _error('Geometry span hash mismatch')
  for v in range(vc):
   if not mesh.positions[v] is Array or mesh.positions[v].size()!=3: return _error('Invalid position vector')
   if pos.slice(v*12,v*12+12)!=original.slice(int(src.vertex_buffer.offset)+v*stride,int(src.vertex_buffer.offset)+v*stride+12): return _error('Position bytes differ from original')
   for axis in range(3):
    var raw_value: float=pos.decode_float(v*12+axis*4)
    minimum[axis]=minf(minimum[axis],raw_value)
    maximum[axis]=maxf(maximum[axis],raw_value)
    var value=mesh.positions[v][axis]
    if not (value is int or value is float) or not is_finite(float(value)) or PackedFloat32Array([float(value)])[0]!=pos.decode_float(v*12+axis*4): return _error('Mesh position differs from binary')
  if idx!=original.slice(int(src.index_buffer.offset),int(src.index_buffer.offset)+ic*2): return _error('Index bytes differ from original')
  for n in range(ic):
   if not _num(mesh.indices[n],vc-1) or int(mesh.indices[n])!=idx.decode_u16(n*2): return _error('Mesh index differs from binary')
  total_vertices+=vc
  total_indices+=ic
  cursor+=vc*12+ic*2
 if total_vertices!=e.get('vertices') or total_indices/3!=e.get('triangles'): return _error('Model totals mismatch')
 for bounds in [d.get('bounds'),e.get('bounds')]:
  if not bounds is Dictionary: return _error('Missing source bounds')
  for side in ['min','max']:
   if not bounds.get(side) is Array or bounds[side].size()!=3: return _error('Invalid source bounds')
   for axis in range(3):
    var value=bounds[side][axis]
    var expected: float=minimum[axis] if side=='min' else maximum[axis]
    if not (value is float or value is int) or not is_finite(float(value)) or PackedFloat32Array([float(value)])[0]!=expected: return _error('Source bounds mismatch')
 if cursor!=binary.size(): return _error('Trailing dense bytes')
 return {'ok':true,'source':e.source.duplicate(true),'mesh_data':d.duplicate(true),'position_index_bytes':binary.duplicate(),'binary_spans':e.binary_spans.duplicate(true),'placement_verified':false,'owner_transforms_applied':false,'group_transforms_applied':false,'materials_bound':false,'collision_created':false}
