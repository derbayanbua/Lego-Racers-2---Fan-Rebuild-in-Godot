extends Node3D
const BASE='res://assets/imported_private/source-model-v2/'
const ExtendedCatalog=preload('res://assets/extended_environment_model_catalog.gd')
const EnvironmentCatalog=preload('res://assets/environment_model_catalog.gd')
const WorldCache=preload('res://assets/world_cache_root.gd')
var _loaded:=false
var _source_meshes: Array[Dictionary]=[]
var _mesh_nodes: Array[MeshInstance3D]=[]
var _all_bounds: AABB=AABB()
func _error(message: String)->Dictionary: return {'ok':false,'error':message}
func _manifest()->Dictionary:
 var resolved: Dictionary=WorldCache.resolve_model_preview_bundle('source-model-v2')
 if not resolved.get('ok',false): return {}
 var value=JSON.parse_string(FileAccess.get_file_as_string(resolved.manifest_path))
 if not value is Dictionary or value.get('schema_version')!=2 or value.get('status')!='ORIGINAL_MDL_MULTI_MESH_POSITION_INDEX_FIXTURE': return {}
 if not value.get('models') is Array or value.models.is_empty() or value.models.size()>32: return {}
 return value
func get_model_catalog()->Array[Dictionary]:
 var catalog: Array[Dictionary]=[]
 for item in _manifest().get('models',[]):
  if item is Dictionary: catalog.append({'id':str(item.get('id','')),'source_filename':str(item.get('source_filename','')),'source_kind':str(item.get('source_kind','')),'meshes':int(item.get('meshes',0)),'vertices':int(item.get('vertices',0)),'triangles':int(item.get('triangles',0))})
 # Append optional hash-verified local geometry; retain all previous indices.
 var extended=ExtendedCatalog.new()
 if extended.load_catalog().get('ok',false):
  for entry in extended.enumerate_sources():
   catalog.append({'id':'environment.'+entry.id,'source_filename':str(entry.source.path).replace('\\','/').get_file(),'source_kind':'MD2 local geometry only; no world placement/materials','meshes':0,'vertices':0,'triangles':0})
 var environment=EnvironmentCatalog.new()
 if environment.load_catalog().get('ok',false):
  for entry in environment.enumerate_sources():
   if entry.supported:
    catalog.append({'id':'environment.'+entry.id,'source_filename':str(entry.source.path).replace('\\','/').get_file(),'source_kind':'MD2 local geometry only; no world placement/materials','meshes':0,'vertices':0,'triangles':0})
 return catalog
func _bounds_match(bounds: AABB,declared: Variant)->bool:
 if not declared is Dictionary or not declared.get('min') is Array or not declared.get('max') is Array or declared.min.size()!=3 or declared.max.size()!=3: return false
 for v in declared.min+declared.max:
  if not (v is int or v is float) or not is_finite(float(v)): return false
 return bounds.position.is_equal_approx(Vector3(declared.min[0],declared.min[1],declared.min[2])) and bounds.end.is_equal_approx(Vector3(declared.max[0],declared.max[1],declared.max[2]))
func _build_mesh(mesh_data: Dictionary)->Dictionary:
 for field: String in ['source_geometry_index','source_group_index','source_mesh_index']:
  var value=mesh_data.get(field)
  if not (value is int or value is float) or not is_finite(float(value)) or value<0 or value!=floor(float(value)): return _error('Invalid source mesh identity')
 if not mesh_data.get('source_spans') is Dictionary: return _error('Missing source mesh spans')
 if mesh_data.get('primitive_code',-1)!=0 or not mesh_data.get('source_indices_preserved',false): return _error('Unsupported primitive contract')
 var raw_vertices=mesh_data.get('vertices',[])
 var raw_indices=mesh_data.get('indices',[])
 if not raw_vertices is Array or not raw_indices is Array or raw_vertices.size()<3 or raw_vertices.size()>262144 or raw_indices.size()<3 or raw_indices.size()>1572864 or raw_indices.size()%3: return _error('Invalid mesh counts')
 if raw_vertices.size()!=int(mesh_data.get('vertex_count',-1)) or raw_indices.size()!=int(mesh_data.get('index_count',-1)) or raw_indices.size()!=int(mesh_data.get('triangle_count',-1))*3: return _error('Mesh descriptor counts mismatch')
 var vertices:=PackedVector3Array()
 var indices:=PackedInt32Array()
 for p in raw_vertices:
  if not p is Array or p.size()!=3: return _error('Invalid position')
  for v in p:
   if not (v is float or v is int) or not is_finite(float(v)): return _error('Nonfinite position')
  vertices.append(Vector3(p[0],p[1],p[2]))
 for i in raw_indices:
  if not (i is float or i is int) or float(i)!=floor(float(i)) or i<0 or i>=vertices.size(): return _error('Index outside local mesh vertices')
  indices.append(int(i))
 for i in range(0,indices.size(),3):
  var a:=vertices[indices[i]]
  var b:=vertices[indices[i+1]]
  var c:=vertices[indices[i+2]]
  if (b-a).cross(c-a).length_squared()==0: return _error('Degenerate triangle')
 var bounds:=AABB(vertices[0],Vector3.ZERO)
 for p in vertices: bounds=bounds.expand(p)
 if not _bounds_match(bounds,mesh_data.get('bounds',{})): return _error('Mesh bounds mismatch')
 var arrays:=[]
 arrays.resize(Mesh.ARRAY_MAX)
 arrays[Mesh.ARRAY_VERTEX]=vertices
 arrays[Mesh.ARRAY_INDEX]=indices
 var mesh:=ArrayMesh.new()
 mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
 var material:=StandardMaterial3D.new()
 material.albedo_color=Color(.68,.72,.78)
 material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
 material.cull_mode=BaseMaterial3D.CULL_DISABLED
 var instance:=MeshInstance3D.new()
 instance.name='OriginalSourceMesh'+str(mesh_data.get('mesh_index',0))
 instance.mesh=mesh
 instance.material_override=material
 return {'ok':true,'bounds':bounds,'vertices':vertices.size(),'triangles':indices.size()/3,'instance':instance,'source_mesh':{'source_geometry_index':int(mesh_data.source_geometry_index),'source_group_index':int(mesh_data.source_group_index),'source_mesh_index':int(mesh_data.source_mesh_index),'source_spans':mesh_data.source_spans.duplicate(true)}}

func _commit_meshes(built: Array[Dictionary],bounds: AABB,source_hash: String)->void:
 _all_bounds=bounds
 for result in built:
  var entry: Dictionary=result.source_mesh.duplicate(true)
  entry.merge({'mesh_index':_source_meshes.size(),'vertex_count':result.vertices,'triangle_count':result.triangles,'bounds':result.bounds,'source_sha256':source_hash,'damage_part_binding_verified':false})
  _source_meshes.append(entry)
  _mesh_nodes.append(result.instance)
  add_child(result.instance)

func get_source_mesh_catalog()->Array[Dictionary]:
 return _source_meshes.duplicate(true)

func select_source_mesh(index: int=-1)->Dictionary:
 if not _loaded: return _error('Model not loaded')
 if index < -1 or index >= _mesh_nodes.size(): return _error('Unknown source mesh index')
 for node in _mesh_nodes:
  if not is_instance_valid(node) or node.get_parent()!=self: return _error('Source mesh ownership changed')
 for i in range(_mesh_nodes.size()): _mesh_nodes[i].visible=index==-1 or i==index
 var bounds: AABB=_all_bounds if index==-1 else _source_meshes[index].bounds
 return {'ok':true,'error':'','selected_mesh_index':index,'bounds':bounds,'mesh_count':_mesh_nodes.size(),'source_mesh':{} if index==-1 else _source_meshes[index].duplicate(true),'damage_part_binding_verified':false,'group_transforms_applied':false,'world_placement_verified':false}

func select_source_triangle_by_ray(origin: Vector3,direction: Vector3)->Dictionary:
 # Intersect the actual displayed source triangles, without physics/colliders.
 # Arguments and hit_position are fixture-local. Hidden source meshes are skipped.
 if not _loaded: return _error('Model not loaded')
 if not origin.is_finite() or not direction.is_finite() or not is_finite(direction.length_squared()) or direction.length_squared()==0:
  return _error('Invalid source selection ray')
 for node in _mesh_nodes:
  if not is_instance_valid(node) or node.is_queued_for_deletion() or node.get_parent()!=self or node.transform!=Transform3D.IDENTITY: return _error('Source mesh ownership/transform changed')
 var ray: Vector3=direction.normalized()
 var closest_distance: float=INF
 var closest: Dictionary={}
 for mesh_index in range(_mesh_nodes.size()):
  var node: MeshInstance3D=_mesh_nodes[mesh_index]
  if not node.visible: continue
  var arrays: Array=node.mesh.surface_get_arrays(0)
  var positions: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
  var indices: PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
  for at in range(0,indices.size(),3):
   var point=Geometry3D.ray_intersects_triangle(origin,ray,positions[indices[at]],positions[indices[at+1]],positions[indices[at+2]])
   if point==null: continue
   var hit: Vector3=point
   var distance: float=(hit-origin).dot(ray)
   if distance<0 or distance>=closest_distance: continue
   closest_distance=distance
   closest={'mesh_index':mesh_index,'source_triangle_index':int(at/3),'source_indexbuffer_byte_offset':int(_source_meshes[mesh_index].source_spans.index_buffer.offset)+at*2,'vertex_indices':PackedInt32Array([indices[at],indices[at+1],indices[at+2]]),'hit_position':hit,'distance':distance}
 if closest.is_empty(): return {'ok':true,'error':'','hit':false,'reason':'no_visible_source_triangle','coordinate_space':'fixture_local'}
 var selected: Dictionary=select_source_mesh(int(closest.mesh_index))
 if not selected.get('ok',false): return selected
 selected.merge(closest)
 selected.hit=true
 selected.coordinate_space='fixture_local'
 return selected
func load_model(id: String='source.cp_medium')->Dictionary:
 if _loaded: return _error('Model already loaded')
 if id.begins_with('environment.extended-') or id.begins_with('environment.model-'):
  return _load_extended(id)
 var manifest:=_manifest()
 if manifest.is_empty(): return _error('Invalid model manifest')
 var selected: Dictionary={}
 for item in manifest.models:
  if item is Dictionary and item.get('id')==id:
   if not selected.is_empty(): return _error('Ambiguous model ID')
   selected=item
 if selected.is_empty(): return _error('Unknown model ID')
 if selected.get('original_runtime_parity',true) or selected.get('original_material_verified',true) or selected.get('world_placement_verified',true): return _error('Unsupported parity claim')
 var file=selected.get('file',{})
 if not file is Dictionary: return _error('Invalid file')
 var filename:=str(file.get('name',''))
 if filename.is_empty() or filename.get_file()!=filename or filename.contains(':') or filename.contains('..') or filename.contains('\\'): return _error('Invalid file path')
 var resolved: Dictionary=WorldCache.resolve_model_preview_bundle('source-model-v2')
 if not resolved.get('ok',false): return _error(str(resolved.error))
 var model_path: String=resolved.root+filename
 var bytes:=FileAccess.get_file_as_bytes(model_path)
 if bytes.size()!=int(file.get('bytes',-1)) or bytes.size()>33554432 or FileAccess.get_sha256(model_path)!=file.get('sha256',''): return _error('File integrity mismatch')
 var data=JSON.parse_string(bytes.get_string_from_utf8())
 if not data is Dictionary or data.get('schema_version')!=2 or data.get('source_sha256','')!=selected.get('source',{}).get('sha256',''): return _error('Invalid source linkage/schema')
 var sources=data.get('meshes',[])
 if not sources is Array or sources.is_empty() or sources.size()>256 or sources.size()!=int(selected.get('meshes',-1)): return _error('Invalid source mesh count')
 var built: Array[Dictionary]=[]
 var vertices:=0
 var triangles:=0
 var bounds:=AABB()
 for source in sources:
  if not source is Dictionary:
   for previous in built: previous.instance.free()
   return _error('Invalid mesh entry')
  var result:=_build_mesh(source)
  if not result.get('ok',false):
   for previous in built: previous.instance.free()
   return result
  bounds=result.bounds if built.is_empty() else bounds.merge(result.bounds)
  built.append(result)
  vertices+=int(result.vertices)
  triangles+=int(result.triangles)
 var totals_valid:=vertices<=524288 and triangles*3<=3145728 and vertices==int(selected.get('vertices',-1)) and triangles==int(selected.get('triangles',-1)) and _bounds_match(bounds,selected.get('bounds',{}))
 if not totals_valid:
  for previous in built: previous.instance.free()
  return _error('Combined counts or bounds mismatch')
 _commit_meshes(built,bounds,str(selected.source.sha256))
 _loaded=true
 return {'ok':true,'error':'','bounds':bounds,'meshes':built.size(),'vertices':vertices,'triangles':triangles,'source_filename':str(selected.source_filename),'source_kind':str(selected.source_kind),'metadata':selected.duplicate(true),'original_runtime_parity':false,'original_material_verified':false,'world_placement_verified':false,'original_winding_preserved':true}

func _load_extended(id: String)->Dictionary:
 var extended=ExtendedCatalog.new() if id.begins_with('environment.extended-') else EnvironmentCatalog.new()
 var ready: Dictionary=extended.load_catalog()
 if not ready.get('ok',false): return ready
 var selected: Dictionary={}
 for entry in extended.enumerate_sources():
  if 'environment.'+str(entry.id)==id and entry.get('supported',true): selected=entry
 if selected.is_empty(): return _error('Unknown extended source model ID')
 var source: Dictionary=extended.load_model(selected.source.path,selected.source.sha256)
 if not source.get('ok',false): return source
 var built: Array[Dictionary]=[]
 var total_vertices: int=0
 var total_triangles: int=0
 var bounds: AABB=AABB()
 for raw in source.mesh_data.meshes:
  # Adapter only: original local position/index arrays are kept unchanged.
  var positions: Array=raw.get('positions',raw.get('vertices',[]))
  var mesh_bounds: AABB=AABB(Vector3(positions[0][0],positions[0][1],positions[0][2]),Vector3.ZERO)
  for p in positions: mesh_bounds=mesh_bounds.expand(Vector3(p[0],p[1],p[2]))
  var data: Dictionary={'primitive_code':raw.primitive_code,'source_indices_preserved':true,'vertices':positions,'indices':raw.indices,'vertex_count':positions.size(),'index_count':raw.indices.size(),'triangle_count':raw.indices.size()/3,'mesh_index':built.size(),'bounds':{'min':[mesh_bounds.position.x,mesh_bounds.position.y,mesh_bounds.position.z],'max':[mesh_bounds.end.x,mesh_bounds.end.y,mesh_bounds.end.z]}}
  for field: String in ['source_geometry_index','source_group_index','source_mesh_index','source_spans']: data[field]=raw[field]
  var result: Dictionary=_build_mesh(data)
  if not result.get('ok',false):
   for previous in built: previous.instance.free()
   return result
  bounds=result.bounds if built.is_empty() else bounds.merge(result.bounds)
  total_vertices+=int(result.vertices)
  total_triangles+=int(result.triangles)
  built.append(result)
 if not _bounds_match(bounds,source.mesh_data.bounds):
  for previous in built: previous.instance.free()
  return _error('Extended combined bounds mismatch')
 _commit_meshes(built,bounds,str(selected.source.sha256))
 _loaded=true
 return {'ok':true,'error':'','bounds':bounds,'meshes':built.size(),'vertices':total_vertices,'triangles':total_triangles,'source_filename':str(selected.source.path).replace('\\','/').get_file(),'source_kind':'MD2 local geometry only; no world placement/materials','metadata':{'source':selected.source.duplicate(true)},'original_runtime_parity':false,'original_material_verified':false,'world_placement_verified':false,'group_transforms_applied':false,'original_winding_preserved':true}
