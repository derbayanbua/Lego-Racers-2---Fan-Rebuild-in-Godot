extends Node3D
const BASE = 'res://assets/imported_private/sandy-region-v1/'
const TRACK2_BASE = 'res://assets/imported_private/sandy-track2-region-v1/'
const ISLAND_BASE = 'res://assets/imported_private/sandy-island-terrain-v1/'
const WorldCache=preload('res://assets/world_cache_root.gd')
const SurfaceQuery=preload('res://worlds/terrain_surface_query.gd')
const WorldTerrain=preload('res://worlds/world_terrain.gd')
const LH=preload('res://shared/lh_to_godot.gd')
var _surface_query=SurfaceQuery.new()
var _loaded := false
var holes := PackedByteArray()
# Coordinates are region-local preview XZ; source translation is already in the vertices.
# The query takes and returns Godot axes; internally the validated raw grid is
# sampled (raw z = -Godot z, shared/lh_to_godot.gd).
func surface_at_preview_xz(point: Vector2)->Dictionary:
 if not _loaded: return _fail('Region not loaded')
 var sample: Dictionary=_surface_query.surface_at_preview_xz(Vector2(point.x,-point.y))
 if sample.get('ok',false):
  sample.local_position=LH.pos(sample.local_position)
  sample.local_normal=LH.pos(sample.local_normal)
 return sample
func load_track2_region() -> Dictionary:
 return load_region(TRACK2_BASE)
func _fail(message: String) -> Dictionary:
 return {'ok': false, 'error': message}
# The bundle's own mesh is 30 MB of text and takes seconds to read, but all of it
# follows from the heights: points on the grid, normals = sum of the triangles
# (x,z),(x+1,z),(x,z+1) and (x+1,z),(x+1,z+1),(x,z+1) around them.
func _grid(heights: PackedByteArray,width: int,depth: int,scale: Array,translation: Array,origin: Array) -> Array:
 var vertices := PackedVector3Array()
 var normals := PackedVector3Array()
 vertices.resize(width*depth)
 normals.resize(width*depth)
 var step := Vector3(scale[0],scale[1],scale[2])
 var zero := Vector3((float(origin[0])-256.0)*step.x+float(translation[0]),float(translation[1]),(float(origin[1])-256.0)*step.z+float(translation[2]))
 for z in range(depth):
  preload("res://ui/loading_screen.gd").tick()
  for x in range(width): vertices[z*width+x]=zero+Vector3(x,heights.decode_u16((z*width+x)*2),z)*step
 for z in range(depth-1):
  preload("res://ui/loading_screen.gd").tick()
  for x in range(width-1):
   var a:=z*width+x
   var h00:=vertices[a].y
   var h10:=vertices[a+1].y
   var h01:=vertices[a+width].y
   var h11:=vertices[a+width+1].y
   var one:=Vector3((h00-h10)*step.z,step.x*step.z,(h00-h01)*step.x)
   var two:=Vector3((h01-h11)*step.z,step.x*step.z,(h10-h11)*step.x)
   normals[a]+=one
   normals[a+1]+=one+two
   normals[a+width]+=one+two
   normals[a+width+1]+=two
 for i in range(normals.size()): normals[i]=normals[i].normalized()
 return [vertices,normals]


func load_region(bundle: String=BASE) -> Dictionary:
 if bundle not in [BASE,TRACK2_BASE,ISLAND_BASE,'res://assets/imported_private/sandy-region-v2/']: return _fail('Unsupported region bundle')
 if _loaded: return _fail('Region already loaded')
 var external_cache: bool=false
 # The whole-island bundle has the same layout as the Track 2 region, with its
 # own status and coverage file. Both are accepted for that bundle only.
 var island: bool=bundle==ISLAND_BASE
 if bundle==TRACK2_BASE or island:
  var resolved: Dictionary=WorldCache.resolve_island_terrain_bundle() if island else WorldCache.resolve_bundle('sandy-track2-region-v1')
  if not resolved.ok: return _fail(resolved.error)
  bundle=resolved.root
  external_cache=resolved.external
 var expected_status: String='ORIGINAL_STORED_HEIGHTS_PROVISIONAL_ISLAND_MESH' if island else 'ORIGINAL_STORED_HEIGHTS_PROVISIONAL_REGION_MESH'
 var coverage_file: String='island-coverage.json' if island else 'track2-coverage.json'
 var manifest_sha256: String=FileAccess.get_sha256(bundle+'manifest.json')
 var manifest = JSON.parse_string(FileAccess.get_file_as_string(bundle + 'manifest.json'))
 if not manifest is Dictionary or manifest.get('status') != expected_status: return _fail('Invalid region manifest')
 if manifest.get('original_topology_verified', true) or manifest.get('original_material_verified', true): return _fail('Unsupported original parity claim')
 var expected_files := ['mesh-data.json','terrain-heights.u16le','terrain-region.json']
 var checked: Array[String] = []
 for item in manifest.get('files', []):
  preload("res://ui/loading_screen.gd").tick()
  if not item is Dictionary: return _fail('Invalid file entry')
  var filename := str(item.get('name',''))
  var packed_name: bool=filename.begins_with('terrain-record-') and filename.ends_with('-points8.bin') and filename.trim_prefix('terrain-record-').trim_suffix('-points8.bin').is_valid_int()
  if (filename not in expected_files and filename!=coverage_file and not packed_name) or filename in checked: return _fail('Unexpected file')
  if island and filename=='mesh-data.json': # not read, see _grid(
   checked.append(filename)
   continue
  if FileAccess.get_file_as_bytes(bundle + filename).size() != int(item.get('bytes',-1)) or FileAccess.get_sha256(bundle+filename) != item.get('sha256',''): return _fail('File hash/size mismatch')
  checked.append(filename)
 for required in expected_files:
  if required not in checked: return _fail('Incomplete file list')
 var metadata = JSON.parse_string(FileAccess.get_file_as_string(bundle + 'terrain-region.json'))
 var data = {'winding':'godot_clockwise_top_surface'} if island else JSON.parse_string(FileAccess.get_file_as_string(bundle + 'mesh-data.json'))
 if not metadata is Dictionary or not data is Dictionary: return _fail('Invalid region JSON')
 var width := int(metadata.get('width',0))
 var depth := int(metadata.get('depth',0))
 if width < 33 or width > 513 or depth < 33 or depth > 513 or (width-1)%16 or (depth-1)%16: return _fail('Invalid region dimensions')
 if data.get('winding') != 'godot_clockwise_top_surface': return _fail('Unsupported winding')
 var raw_vertices = data.get('vertices',[])
 var raw_normals = data.get('normals',[])
 var raw_indices = data.get('indices',[])
 if not island and (raw_vertices.size() != width*depth or raw_normals.size() != width*depth or raw_indices.size() != (width-1)*(depth-1)*6): return _fail('Invalid mesh counts')
 var heights:=FileAccess.get_file_as_bytes(bundle+'terrain-heights.u16le')
 if heights.size()!=width*depth*2: return _fail('Height dimensions mismatch')
 var mapping=metadata.get('source_transform',{})
 if mapping.get('region_origin_subtracted',true) or mapping.get('quaternion',[])!=[0.0,0.0,0.0,1.0]: return _fail('Unsupported source transform')
 var scale=mapping.get('scale',[])
 var translation=mapping.get('translation',[])
 var origin=metadata.get('global_source_sample_origin',[])
 if scale.size()!=3 or translation.size()!=3 or origin.size()!=2: return _fail('Missing source mapping')
 var vertices := PackedVector3Array()
 var normals := PackedVector3Array()
 var indices := PackedInt32Array()
 for i in range(raw_vertices.size()):
  if i%2048==0: preload("res://ui/loading_screen.gd").tick()
  for raw in [raw_vertices[i],raw_normals[i]]:
   if not raw is Array or raw.size()!=3: return _fail('Invalid vector')
   for v in raw:
    if not (v is float or v is int) or not is_finite(float(v)): return _fail('Nonfinite vector')
  var actual:=Vector3(raw_vertices[i][0],raw_vertices[i][1],raw_vertices[i][2])
  var expected:=Vector3((float(origin[0])+i%width-256.0)*float(scale[0])+float(translation[0]),heights.decode_u16(i*2)*float(scale[1])+float(translation[1]),(float(origin[1])+int(i/width)-256.0)*float(scale[2])+float(translation[2]))
  if not actual.is_equal_approx(expected): return _fail('Mesh differs from stored height/source mapping')
  vertices.append(actual)
  var normal := Vector3(raw_normals[i][0],raw_normals[i][1],raw_normals[i][2])
  if absf(normal.length()-1.0)>.001 or normal.y<=0: return _fail('Invalid top normal')
  normals.append(normal)
 for value in raw_indices:
  if not (value is float or value is int) or float(value)!=floor(float(value)) or value<0 or value>=vertices.size(): return _fail('Invalid index')
  indices.append(int(value))
 if island:
  var grid: Array=_grid(heights,width,depth,scale,translation,origin)
  vertices=grid[0]
  normals=grid[1]
 for z in range(0 if island else depth-1):
  for x in range(width-1):
   var a:=z*width+x
   var wanted: Array[int]=[a,a+1,a+width,a+1,a+width+1,a+width]
   var at: int=(z*(width-1)+x)*6
   for j in range(6):
    if indices[at+j]!=wanted[j]: return _fail('Provisional grid index layout mismatch')
 # The island is driven on: original cells instead of the bundle's provisional
 # ones - diagonal (x,z)-(x+1,z+1), no ground in hole cells (tunnel mouths).
 if island:
  var read: Dictionary=WorldTerrain.read_holes(bundle)
  if not read.ok: return _fail(read.error)
  holes=read.holes
  indices.clear()
  for z in range(depth-1):
   preload("res://ui/loading_screen.gd").tick()
   for x in range(width-1):
    var a:=z*width+x
    if read.holes[a]==0: indices.append_array(PackedInt32Array([a,a+width+1,a+width,a,a+1,a+width+1]))
 var bounds := AABB(vertices[0],Vector3.ZERO)
 for v in vertices: bounds=bounds.expand(v)
 var declared = manifest.get('preview_aabb',{})
 if not declared.has('min') or not declared.has('max'): return _fail('Missing bounds')
 var lo = declared.min
 var hi = declared.max
 if not bounds.position.is_equal_approx(Vector3(lo[0],lo[1],lo[2])) or not bounds.end.is_equal_approx(Vector3(hi[0],hi[1],hi[2])): return _fail('Bounds mismatch')
 # The query knows only the provisional diagonal and no holes: not for the island.
 if not island:
  var surface_ready: Dictionary=_surface_query.configure(vertices,width,depth)
  if not surface_ready.ok: return _fail(surface_ready.error)
 # Everything above is validated in raw (left-handed) bundle space. The scene
 # gets Godot axes once: z -> -z for vertices and normals, triangle order
 # reversed (shared/lh_to_godot.gd).
 vertices=LH.points(vertices)
 normals=LH.points(normals)
 indices=LH.reverse_triangles(indices)
 bounds=AABB(Vector3(bounds.position.x,bounds.position.y,-bounds.end.z),bounds.size)
 var arrays := []
 arrays.resize(Mesh.ARRAY_MAX)
 arrays[Mesh.ARRAY_VERTEX]=vertices
 arrays[Mesh.ARRAY_NORMAL]=normals
 arrays[Mesh.ARRAY_INDEX]=indices
 var mesh := ArrayMesh.new()
 mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
 var instance := MeshInstance3D.new()
 instance.name='OriginalStoredHeightPreview'
 instance.mesh=mesh
 var material := StandardMaterial3D.new()
 material.albedo_color=Color(.55,.49,.30)
 material.roughness=1.0
 instance.material_override=material
 var body := StaticBody3D.new()
 body.name='SourceRegionCollision'
 var collision := CollisionShape3D.new()
 var shape := ConcavePolygonShape3D.new()
 var faces := PackedVector3Array()
 faces.resize(indices.size())
 for i in range(indices.size()):
  if i%4096==0: preload("res://ui/loading_screen.gd").tick()
  faces[i]=vertices[indices[i]]
 shape.set_faces(faces)
 collision.shape=shape
 body.add_child(collision)
 add_child(instance)
 add_child(body)
 _loaded=true
 return {'ok':true,'error':'','bundle_root':bundle,'external_cache':external_cache,'manifest_sha256':manifest_sha256,'bounds':bounds,'vertices':vertices.size(),'triangles':indices.size()/3,'metadata':metadata,'manifest':manifest,'bounds_include_world_translation':true,'collision_layer':body.collision_layer,'original_topology_verified':false,'original_material_verified':false,'original_course_runnable':false}
