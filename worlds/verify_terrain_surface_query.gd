extends SceneTree
const Surface=preload('res://worlds/terrain_surface_query.gd')
const Region=preload('res://worlds/sandy_source_region.gd')
var checks:=0
var failed:=false
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failed=true
  push_error(label)
func _initialize()->void: call_deferred('run')
func run()->void:
 var query=Surface.new()
 check(not query.surface_at_preview_xz(Vector2.ZERO).ok,'unconfigured query rejected')
 var vertices:=PackedVector3Array([Vector3(0,0,0),Vector3(2,2,0),Vector3(0,4,2),Vector3(2,10,2)])
 check(not query.configure(vertices,3,2).ok,'count mismatch rejected')
 var invalid:=vertices.duplicate()
 invalid[1].x=3
 check(not query.configure(invalid,2,2).ok,'nonregular grid rejected')
 invalid=vertices.duplicate()
 invalid[1].y=NAN
 check(not query.configure(invalid,2,2).ok,'nonfinite source rejected')
 check(query.configure(vertices,2,2).ok,'valid surface after failed configurations')
 check(not query.configure(vertices,2,2).ok,'reconfiguration rejected')
 vertices[0].y=100
 var first: Dictionary=query.surface_at_preview_xz(Vector2(.5,.5))
 check(first.ok and is_equal_approx(first.height,1.5) and first.triangle==0,'ABC plane interpolation and defensive copy')
 check(first.triangle_indices==PackedInt32Array([0,1,2]),'ABC original preview index order')
 check(first.local_normal.is_equal_approx(Vector3(-1,1,-2).normalized()),'ABC upward face normal')
 check(is_equal_approx(first.triangle_weights.x+first.triangle_weights.y+first.triangle_weights.z,1.0),'ABC barycentric sum')
 var second: Dictionary=query.surface_at_preview_xz(Vector2(1.5,1.5))
 check(second.ok and is_equal_approx(second.height,6.5) and second.triangle==1,'BDC plane interpolation')
 check(second.triangle_indices==PackedInt32Array([1,3,2]),'BDC original preview index order')
 check(second.local_normal.is_equal_approx(Vector3(-3,1,-4).normalized()),'BDC upward face normal')
 var diagonal: Dictionary=query.surface_at_preview_xz(Vector2(1,1))
 check(diagonal.ok and diagonal.on_shared_edge and is_equal_approx(diagonal.height,3.0),'shared diagonal continuous height with explicit edge flag')
 for p in [Vector2.ZERO,Vector2(2,0),Vector2(0,2),Vector2(2,2)]:
  var edge: Dictionary=query.surface_at_preview_xz(p)
  check(edge.ok and edge.on_shared_edge and edge.grid_cell==Vector2i.ZERO,'inclusive outer boundaries choose valid last cell')
 check(query.surface_at_preview_xz(Vector2(2,2)).height==10,'max corner preserves stored source height')
 for p in [Vector2(-.001,1),Vector2(2.001,1),Vector2(1,-.001),Vector2(1,2.001),Vector2(NAN,1),Vector2(1,INF)]: check(not query.surface_at_preview_xz(p).ok,'outside/nonfinite query rejected')
 var region=Region.new()
 root.add_child(region)
 check(not region.surface_at_preview_xz(Vector2.ZERO).ok,'unloaded region rejected')
 var loaded: Dictionary=region.load_track2_region()
 check(loaded.ok,str(loaded.get('error','region load')))
 if not loaded.ok: quit(1);return
 var mesh: MeshInstance3D=region.get_child(0)
 var raw: PackedVector3Array=mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
 for i in [0,240,53984,54224]:
  var p:=raw[i]
  var at_corner: Dictionary=region.surface_at_preview_xz(Vector2(p.x,p.z))
  check(at_corner.ok and at_corner.local_position.is_equal_approx(p),'source boundary vertex exact including already applied translation')
 for i in range(3): await physics_frame
 var space=region.get_world_3d().direct_space_state
 var rays:=0
 for x in range(15):
  for z in range(14):
   var point:=Vector2(-64+(x+.5)*32+.37,448-(z+.5)*32-.61) # Godot axes: z = -raw z
   var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(point.x,1000,point.y),Vector3(point.x,-1000,point.y),1))
   var sampled: Dictionary=region.surface_at_preview_xz(point)
   check(sampled.ok and not hit.is_empty(),'every source record query and native ray hit')
   if sampled.ok and not hit.is_empty():
    check(absf(sampled.height-hit.position.y)<.002,'query equals actual source collider height')
    check(sampled.local_normal.dot(hit.normal)>.9999,'query equals actual interior triangle normal')
    check(not sampled.original_topology_verified and sampled.coordinate_space=='region_local_preview','explicit preview topology and coordinate contract')
   rays+=1
 var catalog=JSON.parse_string(FileAccess.get_file_as_string('res://assets/imported_private/sandy-checkpoints-v1/checkpoints.json'))
 var gates:=0
 for group in catalog.groups:
  if group.supervisor_record_offset!=67712: continue
  for node in group.nodes:
   var p: Array=node.crossing_geometry.plane_point
   var point:=Vector2(p[0],-p[2])
   var sampled: Dictionary=region.surface_at_preview_xz(point)
   var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(point.x,1000,point.y),Vector3(point.x,-1000,point.y),1))
   check(sampled.ok and not hit.is_empty(),'source gate XZ supported by query and collider')
   if sampled.ok and not hit.is_empty(): check(absf(sampled.height-hit.position.y)<.002,'source gate ground height matches collider without extra translation')
   gates+=1
 region.queue_free()
 await process_frame
 if failed: quit(1);return
 print('TERRAIN_SURFACE_QUERY_OK checks=%d source_records=%d source_gates=%d topology=provisional physics_drive=false' % [checks,rays,gates])
 quit(0)
