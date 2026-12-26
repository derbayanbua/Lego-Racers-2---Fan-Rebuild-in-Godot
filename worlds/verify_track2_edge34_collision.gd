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
 var report=JSON.parse_string(FileAccess.get_file_as_string('res://work/run57-asset-edge34.json'))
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
 for p in report.collision_probe_points:
  var from:=Vector3(p.x,1000,p.z)
  var to:=Vector3(p.x,-1000,p.z)
  var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(from,to,1))
  check(not hit.is_empty(),'native corridor terrain hit')
  if not hit.is_empty():
   check(absf(hit.position.y-float(p.height))<.002,'native collider matches provisional source height')
   check(absf(hit.normal.y-float(p.normal_y))<.002 and hit.normal.y>=.74,'native collider supports sampled slope')
  check(space.intersect_ray(PhysicsRayQueryParameters3D.create(to,from,1)).is_empty(),'backface excluded')
  samples+=1
 for segment in report.segments:
  check(absf(float(segment.footprint_height_range[1])-float(segment.footprint_height_range[0]))<.0001,'uniform source plateau height over corridor')
  var direction:=Vector3(float(segment.to[0])-float(segment.from[0]),0,float(segment.to[2])-float(segment.from[2]))
  var shape:=BoxShape3D.new()
  shape.size=Vector3(1.4,.8,2.1)
  var query:=PhysicsShapeQueryParameters3D.new()
  query.shape=shape
  query.collision_mask=1
  query.margin=.001
  query.transform=Transform3D(Basis.looking_at(direction.normalized(),Vector3.UP),Vector3(segment.from[0],float(segment.footprint_height_range[0])+.45,segment.from[2]))
  check(space.intersect_shape(query,1).is_empty(),'preview vehicle box starts clear of terrain with explicit .05gap')
  query.motion=direction
  var fractions=space.cast_motion(query)
  check(fractions.size()==2 and fractions[0]>=.9999 and fractions[1]>=.9999,'full 1.4x.8x2.1 box sweep has no static terrain obstacle')
 region.queue_free()
 await process_frame
 if failed: quit(1);return
 print('TRACK2_EDGE34_COLLISION_OK checks=%d samples=%d floor_max_angle=%s candidate=3-4 physical_drive_performed=false' % [count,samples,str(angle)])
 quit(0)
