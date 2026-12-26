extends SceneTree
const Region = preload('res://worlds/sandy_source_region.gd')
var checks := 0
var failed := false
func check(value: bool, message: String) -> void:
 checks+=1
 if not value:
  failed=true
  push_error(message)
func _initialize() -> void: call_deferred('run')
func run() -> void:
 var region=Region.new()
 root.add_child(region)
 var result: Dictionary=region.load_region()
 check(result.get('ok',false),str(result.get('error','load')))
 if not result.get('ok',false): quit(1); return
 check(result.vertices==16641,'vertex count')
 check(result.triangles==32768,'triangle count')
 check(result.bounds.position.x==-128 and result.bounds.end.x==128 and result.bounds.position.z==-128 and result.bounds.end.z==128,'global source-centred xz bounds')
 check(int(result.metadata.global_source_sample_origin[0])==192 and int(result.metadata.global_source_sample_origin[1])==192,'global sample origin')
 check(result.metadata.source_transform.region_origin_subtracted==false,'no region recentering')
 check(result.metadata.seams.size()==112,'shared edge count')
 var comparisons:=0
 for seam in result.metadata.seams:
  comparisons+=int(seam.height_comparisons)
  check(seam.height_u16le_sha256==seam.opposite_height_u16le_sha256,'height seam hash')
 check(comparisons==1904,'edge sample comparisons')
 check(not region.load_region().ok,'duplicate load rejected')
 for i in range(3): await physics_frame
 var space=region.get_world_3d().direct_space_state
 for x in [-120.0,0.0,120.0]:
  for z in [-120.0,0.0,120.0]:
   var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x,1000,z),Vector3(x,-1000,z)))
   check(not hit.is_empty(),'top ray hit')
   if not hit.is_empty(): check(hit.normal.y>0 and hit.position.y>=result.bounds.position.y-.001 and hit.position.y<=result.bounds.end.y+.001,'top normal and bounds')
   var reverse=space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x,-1000,z),Vector3(x,1000,z)))
   check(reverse.is_empty(),'one sided bottom ray')
 region.queue_free()
 await process_frame
 if failed: quit(1); return
 print('SOURCE_REGION_TESTS_OK checks=%d vertices=16641 triangles=32768 original_topology=false' % checks)
 quit(0)
