extends SceneTree
const Region=preload('res://worlds/sandy_source_region.gd')
var checks:=0
var failed:=false
func check(value: bool,message: String)->void:
 checks+=1
 if not value:
  failed=true
  push_error(message)
func _initialize()->void: call_deferred('run')
func run()->void:
 var region=Region.new()
 root.add_child(region)
 var result: Dictionary=region.load_track2_region()
 check(result.get('ok',false),str(result.get('error','load')))
 if not result.get('ok',false): quit(1);return
 check(result.vertices==54225 and result.triangles==107520,'full connected region mesh')
 check(result.bounds.position.x==-64 and result.bounds.end.x==416 and result.bounds.position.z==-448 and result.bounds.end.z==0,'global source footprint')
 check(result.bounds_include_world_translation and result.bounds.position.y<.001 and result.bounds.end.y>136,'terrain Y already includes Sandy translation')
 check(result.metadata.width==241 and result.metadata.depth==225,'complete height grid')
 check(result.manifest.point_records.size()==210,'all original packed records preserved')
 check(result.metadata.seams.size()==391,'all shared edges')
 var comparisons:=0
 for seam in result.metadata.seams:
  comparisons+=int(seam.height_comparisons)
  check(seam.height_u16le_sha256==seam.opposite_height_u16le_sha256,'source height edge hash')
 check(comparisons==6647,'all shared edge samples')
 check(result.manifest.track2_coverage.checked_polygon_vertices==36 and result.manifest.track2_coverage.all_source_gate_geometry_inside_xz,'complete horizontal gate footprint')
 check(not result.original_topology_verified and not result.original_material_verified and not result.original_course_runnable,'honest topology/material/course limits')
 var mesh: MeshInstance3D=region.get_child(0)
 var body: StaticBody3D=region.get_child(1)
 check(body.collision_layer==1 and body.collision_mask==1,'default collision layer1 mask1')
 var shape: ConcavePolygonShape3D=body.get_child(0).shape
 check(shape.get_faces().size()==322560,'whole-region collider triangle vertices')
 check(region.transform==Transform3D.IDENTITY and mesh.transform==Transform3D.IDENTITY and body.transform==Transform3D.IDENTITY,'no extra transform')
 var arrays=mesh.mesh.surface_get_arrays(0)
 check(arrays[Mesh.ARRAY_VERTEX].size()==54225 and arrays[Mesh.ARRAY_INDEX].size()==322560,'actual runtime mesh counts')
 for i in range(3): await physics_frame
 var space=region.get_world_3d().direct_space_state
 # Probe the interior of every imported record, not merely the old central crop.
 for x in range(15):
  for z in range(14):
   var px: float=-64+(x+.5)*32
   var pz: float=-448+(z+.5)*32
   var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(px,1000,pz),Vector3(px,-1000,pz)))
   check(not hit.is_empty(),'top hit in each physical source record')
   if not hit.is_empty(): check(hit.collider==body and hit.normal.y>0,'correct collider and top normal')
   check(space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(px,-1000,pz),Vector3(px,1000,pz))).is_empty(),'one-sided collider backface')
 var cp=JSON.parse_string(FileAccess.get_file_as_string('res://assets/imported_private/sandy-checkpoints-v1/checkpoints.json'))
 for group in cp.groups:
  if group.supervisor_record_offset!=67712: continue
  for node in group.nodes:
   var points: Array=[node.source_position,node.crossing_geometry.plane_point]
   points.append_array(node.crossing_geometry.vertices)
   for p in points:
    check(p[0]>=result.bounds.position.x and p[0]<=result.bounds.end.x and p[2]>=result.bounds.position.z and p[2]<=result.bounds.end.z,'original gate point horizontal coverage')
    check(not space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p[0],1000,p[2]),Vector3(p[0],-1000,p[2]))).is_empty(),'terrain collider beneath source gate XZ')
 check(not region.load_track2_region().ok,'duplicate load rejected')
 region.queue_free()
 await process_frame
 if failed: quit(1);return
 print('SANDY_TRACK2_REGION_TESTS_OK checks=%d records=210 vertices=54225 triangles=107520 source_gate_points=54 original_topology=false original_course=false' % checks)
 quit(0)
