extends SceneTree
const Catalog=preload('res://assets/extended_environment_model_catalog.gd')
const BASE='res://assets/imported_private/sandy-environment-extended-v1/'
const TEST='user://run93-assets-tests/'
var checks: int=0
var failed: bool=false
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failed=true
  push_error(label)
func write(file: String,bytes: PackedByteArray)->void:
 var f:=FileAccess.open(file,FileAccess.WRITE)
 if f==null:
  check(false,'fixture write failed')
  return
 f.store_buffer(bytes)
 f.close()
func _initialize()->void: call_deferred('run')
func run()->void:
 var mode: String='valid'
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with('--case='): mode=arg.trim_prefix('--case=')
 var baseline=JSON.parse_string(FileAccess.get_file_as_string(BASE+'manifest.json'))
 var c=Catalog.new()
 var source: String=baseline.models[0].source.path
 if mode=='valid':
  check(not c.load_model(source).ok,'unloaded rejected')
  check(c.load_catalog().ok,'pinned manifest loaded')
  check(not c.load_catalog().ok,'duplicate load rejected')
  var entries: Array=c.enumerate_sources()
  check(entries.size()==7,'all seven entries exposed')
  check(not c.load_model('BIG_ROCKFALL1.MD2').ok,'basename rejected')
  check(not c.load_model('../'+source).ok,'traversal rejected')
  check(not c.load_model('GAME DATA/OTHER/BIG_ROCKFALL1.MD2').ok,'full path required')
  check(not c.load_model(source,'0'.repeat(64)).ok,'caller source hash rejected')
  var total_meshes: int=0
  var total_vertices: int=0
  var total_triangles: int=0
  for entry in entries:
   var result: Dictionary=c.load_model(entry.source.path,entry.source.sha256)
   check(result.ok,str(result.get('error','model load')))
   if not result.ok: continue
   check(not result.placement_verified and not result.owner_transforms_applied and not result.group_transforms_applied and not result.materials_bound and not result.collision_created,'data only')
   for mesh in result.mesh_data.meshes:
    total_meshes+=1
    total_vertices+=mesh.positions.size()
    total_triangles+=mesh.indices.size()/3
   result.mesh_data.meshes.clear()
   check(c.load_model(entry.source.path.to_lower().replace('\\','/')).ok,'case/slash and defensive copy')
  check(total_meshes==31 and total_vertices==1839 and total_triangles==1392,'exact full source totals')
  entries[0].source.path='changed'
  check(c.enumerate_sources()[0].source.path==source,'catalog defensive copy')
 else:
  check(mode in ['manifest','source','mesh','span','binary','profile','ambiguous','unsafe'],'known mutation case')
  var manifest: Dictionary=baseline.duplicate(true)
  var directory: String=TEST+mode+'/'
  DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
  for f in manifest.models[0].files: write(directory+f.name,FileAccess.get_file_as_bytes(BASE+f.name))
  if mode=='source': manifest.models[0].source.sha256='0'.repeat(64)
  if mode=='span': manifest.models[0].binary_spans[0].positions.sha256='0'.repeat(64)
  if mode=='ambiguous': manifest.models[1].source=manifest.models[0].source.duplicate(true)
  if mode=='unsafe': manifest.models[0].files[0].name='../escape.md2'
  if mode in ['mesh','profile']:
   var file: Dictionary=manifest.models[0].files[1]
   var data=JSON.parse_string(FileAccess.get_file_as_string(directory+file.name))
   if mode=='mesh': data.meshes[0].positions[0][0]+=1.0
   else: data.meshes[0].stride=32
   var bytes:=JSON.stringify(data).to_utf8_buffer()
   write(directory+file.name,bytes)
   file.bytes=bytes.size()
   file.sha256=FileAccess.get_sha256(directory+file.name)
  if mode=='binary':
   var file: Dictionary=manifest.models[0].files[2]
   var bytes:=FileAccess.get_file_as_bytes(directory+file.name)
   bytes[0]=bytes[0]^1
   write(directory+file.name,bytes)
   file.sha256=FileAccess.get_sha256(directory+file.name)
  var manifest_path: String=directory+'manifest.json'
  write(manifest_path,JSON.stringify(manifest).to_utf8_buffer())
  var expected: String=FileAccess.get_sha256(manifest_path)
  if mode=='manifest': expected='0'.repeat(64)
  var loaded: Dictionary=c.load_catalog(manifest_path,expected)
  if mode in ['manifest','ambiguous','unsafe']: check(not loaded.ok,'invalid manifest rejected')
  else:
   check(loaded.ok,'isolated mutation envelope loaded')
   check(not c.load_model(source).ok,'mutated source/mesh/span/profile rejected')
 check(root.get_child_count()==0,'catalog creates no Nodes')
 if failed: quit(1);return
 print('EXTENDED_ENVIRONMENT_CATALOG_OK '+JSON.stringify({'case':mode,'checks':checks,'sources':7,'meshes':31,'vertices':1839,'triangles':1392,'nodes_created':0,'placement':false}))
 quit(0)
