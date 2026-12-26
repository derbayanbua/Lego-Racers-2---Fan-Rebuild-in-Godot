extends SceneTree
const Region=preload('res://worlds/sandy_source_region.gd')
var count:=0
var failed:=false
func check(value: bool,label: String)->void:
 count+=1
 if not value:
  failed=true
  push_error(label)
func _initialize()->void: call_deferred('run')
func run()->void:
 var report=JSON.parse_string(FileAccess.get_file_as_string('res://work/run61-asset-edge78.json'))
 var region=Region.new()
 root.add_child(region)
 var loaded: Dictionary=region.load_track2_region()
 check(loaded.get('ok',false),'source region load')
 if not loaded.get('ok',false): quit(1);return
 var probe_body:=CharacterBody3D.new()
 var angle:=probe_body.floor_max_angle
 probe_body.free()
 check(.74>cos(angle),'diagnostic slope margin stricter than current engine floor limit')
 for i in range(3): await physics_frame
 var space=region.get_world_3d().direct_space_state
 var samples:=0
 var min_native_normal_y:=1.0
 for p in report.collision_probe_points:
  var from:=Vector3(p.x,1000,p.z)
  var to:=Vector3(p.x,-1000,p.z)
  var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(from,to,1))
  check(not hit.is_empty(),'native corridor terrain hit')
  if not hit.is_empty():
   check(absf(hit.position.y-float(p.height))<.002,'native collider matches provisional source height')
   var gx: float=(float(p.x)+64.0)/2.0
   var gz: float=(float(p.z)+448.0)/2.0
   var on_triangle_diagonal: bool=absf((gx-floorf(gx))+(gz-floorf(gz))-1.0)<.0001
   # At a shared edge the height agrees but either adjacent face normal is valid.
   var on_grid_edge: bool=on_triangle_diagonal or absf(gx-roundf(gx))<.0001 or absf(gz-roundf(gz))<.0001
   min_native_normal_y=minf(min_native_normal_y,hit.normal.y)
   check((on_grid_edge or absf(hit.normal.y-float(p.normal_y))<.002) and hit.normal.y>=.74,'native slope comparison '+JSON.stringify({'x':p.x,'z':p.z,'expected_y':p.normal_y,'actual_y':hit.normal.y,'grid_edge':on_grid_edge}))
  check(space.intersect_ray(PhysicsRayQueryParameters3D.create(to,from,1)).is_empty(),'backface excluded')
  samples+=1
 region.queue_free()
 await process_frame
 if failed: quit(1);return
 print('TRACK2_DETOUR78_COLLISION_OK checks=%d samples=%d floor_max_angle=%s min_native_normal_y=%s candidate=7-8-diagnostic-detour physical_drive_performed=false' % [count,samples,str(angle),str(min_native_normal_y)])
 quit(0)
