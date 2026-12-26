extends SceneTree
const Resolver=preload('res://assets/world_cache_root.gd')
const Region=preload('res://worlds/sandy_source_region.gd')
const Checkpoints=preload('res://worlds/sandy_checkpoint_catalog.gd')
var checks: int=0
var failed: bool=false
var original_env: String=''
var had_env: bool=false
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failed=true
  push_error(label)
func _initialize()->void: call_deferred('run')
func run()->void:
 had_env=OS.has_environment(Resolver.ENVIRONMENT)
 original_env=OS.get_environment(Resolver.ENVIRONMENT)
 var cache: String=ProjectSettings.globalize_path('res://assets/imported_private')
 for external in [false,true]:
  if external: OS.set_environment(Resolver.ENVIRONMENT,cache)
  else: OS.unset_environment(Resolver.ENVIRONMENT)
  var resolved: Dictionary=Resolver.resolve_bundle('sandy-track2-region-v1')
  check(resolved.ok and resolved.external==external,'selected expected cache root')
  if not resolved.ok: continue
  var cp: Dictionary=Checkpoints.load_catalog()
  check(cp.ok,str(cp.get('error','checkpoint load')))
  if cp.ok:
   check(cp.external_cache==external,'checkpoint root mode')
   check(cp.catalog_sha256=='2686c268b8acd8ccd54ad019a4d25832e6ea453061d9715ee1cc0a5fcd435d41','documented checkpoint byte hash')
   check(FileAccess.get_file_as_bytes(cp.catalog_path).size()==206966,'documented checkpoint byte length')
   check(cp.catalog.checkpoint_count==44 and cp.catalog.groups.size()==4,'all source checkpoint groups')
   var track2: Array=cp.catalog.groups.filter(func(group): return group.supervisor_record_offset==67712)
   check(track2.size()==1 and track2[0].nodes.size()==9,'exact Track2 nine-source-node group')
  var region=Region.new()
  root.add_child(region)
  var terrain: Dictionary=region.load_track2_region()
  check(terrain.ok,str(terrain.get('error','terrain load')))
  if terrain.ok:
   check(terrain.external_cache==external and terrain.bundle_root==resolved.root,'terrain root mode')
   check(terrain.manifest_sha256==FileAccess.get_sha256(resolved.manifest_path),'actual manifest provenance')
   check(terrain.vertices==54225 and terrain.triangles==107520,'documented terrain mesh counts')
   check(terrain.metadata.width==241 and terrain.metadata.depth==225,'unaltered source grid dimensions')
   check(terrain.manifest.files.size()==214 and terrain.manifest.point_records.size()==210,'all private source artifacts checked')
   check(FileAccess.get_sha256(resolved.root+'mesh-data.json')=='7a32e36c71ad78486ae566d3577019e8302f3935bcf911d36a88d19ee6cd915c','documented mesh output hash')
   check(FileAccess.get_sha256(resolved.root+'terrain-heights.u16le')=='67bd988ee1eca98544dc9be772e4eed1db89d974050f900b9cbf5c1c1ff2d83a','documented unchanged height hash')
   # Raw footprint z -448..0; the scene has Godot axes (z' = -z, shared/lh_to_godot.gd), so z 0..448.
   check(terrain.bounds.position.x==-64 and terrain.bounds.end.x==416 and terrain.bounds.position.z==0 and terrain.bounds.end.z==448,'unchanged preview footprint')
   check(region.get_child_count()==2 and region.get_child(1) is StaticBody3D and region.get_child(1).get_child_count()==1,'single existing terrain collider')
   check(not terrain.original_topology_verified and not terrain.original_material_verified and not terrain.original_course_runnable,'no original parity claims')
  region.free()
 for bad in ['assets/imported_private','res://assets/imported_private','user://cache',cache+'/../imported_private','//not-contacted.invalid/cache',cache+'/run95-nonexistent-root',ProjectSettings.globalize_path('res://worlds')]:
  OS.set_environment(Resolver.ENVIRONMENT,bad)
  check(not Resolver.resolve_bundle('sandy-track2-region-v1').ok,'bad root rejected')
  check(not Checkpoints.load_catalog().ok,'checkpoint load fails closed without embedded fallback')
  var region=Region.new()
  check(not region.load_track2_region().ok and region.get_child_count()==0,'terrain fails closed without scene mutation')
  region.free()
 check(not Resolver.resolve_bundle('../sandy-track2-region-v1').ok,'unsupported bundle ID rejected')
 if had_env: OS.set_environment(Resolver.ENVIRONMENT,original_env)
 else: OS.unset_environment(Resolver.ENVIRONMENT)
 if failed: quit(1);return
 print('WORLD_CACHE_ROOT_OK '+JSON.stringify({'checks':checks,'default_and_external':true,'terrain_vertices':54225,'terrain_triangles':107520,'terrain_artifacts':214,'checkpoint_nodes':44,'track2_nodes':9,'source_copied':false,'original_parity':false}))
 quit(0)
