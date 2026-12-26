extends SceneTree
const Resolver=preload('res://assets/world_cache_root.gd')
func _initialize()->void:
 var bundles: Array=[]
 for id in Resolver.BUNDLE_IDS:
  var resolved: Dictionary=Resolver.resolve_bundle(id)
  if not resolved.ok:
   push_error(str(resolved.error))
   quit(1)
   return
  var manifest=JSON.parse_string(FileAccess.get_file_as_string(resolved.manifest_path))
  if not manifest is Dictionary or not manifest.get('files') is Array:
   push_error('Invalid cache manifest')
   quit(1)
   return
  var hashes: Array=[]
  for entry in manifest.files:
   if not entry is Dictionary or not entry.get('name') is String or entry.name.contains('/') or entry.name.contains('\\') or entry.name.contains('..'):
    push_error('Unsafe cache entry')
    quit(1)
    return
   var file: String=resolved.root+entry.name
   if not FileAccess.file_exists(file) or FileAccess.get_file_as_bytes(file).size()!=entry.get('bytes') or FileAccess.get_sha256(file)!=entry.get('sha256'):
    push_error('Cache artifact hash/size mismatch')
    quit(1)
    return
   hashes.append({'file':entry.name,'sha256':entry.sha256,'bytes':entry.bytes})
  bundles.append({'id':id,'root':resolved.root,'manifest_path':resolved.manifest_path,'manifest_sha256':FileAccess.get_sha256(resolved.manifest_path),'external':resolved.external,'artifacts':hashes})
 print('WORLD_CACHE_BUNDLE_PATHS_OK '+JSON.stringify({'bundles':bundles,'geometry_loaded':false,'scene_nodes_created':0,'original_parity':false}))
 quit(0)
