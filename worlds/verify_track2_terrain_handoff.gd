extends SceneTree
const Level=preload('res://worlds/sandy_track2_level.gd')
var checks:=0
var failed:=false
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failed=true
  push_error(label)
func _initialize()->void: call_deferred('run')
func run()->void:
 var host:=Node3D.new()
 root.add_child(host)
 var level=Level.new()
 host.add_child(level)
 check(not level.get_terrain_handoff().ok,'handoff before load rejected')
 var loaded: Dictionary=level.load_level(false)
 check(loaded.ok,str(loaded.get('error','load')))
 if not loaded.ok: quit(1);return
 var first: Dictionary=level.get_terrain_handoff()
 check(first.ok,'validated handoff')
 if not first.ok: quit(1);return
 check(first.schema_version==1 and first.borrow_only and first.collider_count==1,'explicit single-owner schema')
 check(first.scene_owner==level and first.region.get_parent()==level and first.terrain_body.get_parent()==first.region,'exact existing scene ownership')
 check(first.region_report.vertices==54225 and first.region_report.triangles==107520,'original region report retained')
 check(first.coordinate_space=='level_local_Run40_preview' and first.checkpoint_profile=='PREVIEW_IDENTITY_SOURCE_AXES_PHYSICAL_UNITS_UNRESOLVED','explicit coordinate profiles')
 check(first.source_group.supervisor_record_offset==67712 and first.source_group.nodes.size()==9,'original Track2 group provided')
 check(not first.original_topology_verified and not first.original_material_verified and not first.original_course_runnable,'no original parity upgrade')
 check(host.find_children('*','StaticBody3D',true,false).size()==1,'one collider in consumer subtree')
 check(not level.has_node('SourceCheckpointPolygonDiagnostic'),'preview may retain its own diagnostic gate renderer')
 var id: int=first.terrain_body.get_instance_id()
 var rid: RID=first.terrain_body.get_rid()
 var children: int=level.get_child_count()
 for i in range(4):
  var repeated: Dictionary=level.get_terrain_handoff()
  check(repeated.ok and repeated.region==first.region and repeated.terrain_body.get_instance_id()==id and repeated.terrain_body.get_rid()==rid,'repeated borrow preserves exact node/RID')
  check(level.get_child_count()==children and host.find_children('*','StaticBody3D',true,false).size()==1,'repeated handoff creates no competing collider')
 first.source_group.nodes[0].slots[0].target_index=999
 first.region_report.metadata.width=1
 var again: Dictionary=level.get_terrain_handoff()
 check(again.source_group.nodes[0].slots[0].target_index==2 and again.region_report.metadata.width==241,'borrowed metadata deep copies protect canonical source')
 for i in range(3): await physics_frame
 var space=host.get_world_3d().direct_space_state
 for index in [1,5,9]:
  var gate: Dictionary=level.get_gate_placement(index)
  var p: Vector3=gate.source_plane_point
  var sample: Dictionary=again.region.surface_at_preview_xz(Vector2(p.x,p.z))
  var delegated: Dictionary=level.surface_at_preview_xz(Vector2(p.x,p.z))
  var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x,1000,p.z),Vector3(p.x,-1000,p.z),1))
  check(sample.ok and delegated.ok and sample.local_position==delegated.local_position,'consumer queries same unchanged terrain')
  check(not hit.is_empty() and hit.collider==again.terrain_body,'borrowed body is actual native collider')
  if not hit.is_empty(): check(absf(sample.height-hit.position.y)<.002,'no duplicate mapping/height shift during handoff')
 first.region.position.x=1
 check(not level.get_terrain_handoff().ok,'unexpected source transform rejected')
 first.region.position.x=0
 var extra:=StaticBody3D.new()
 level.add_child(extra)
 check(not level.get_terrain_handoff().ok,'competing collider in level rejected')
 level.remove_child(extra)
 extra.free()
 first.region.reparent(host)
 check(not level.get_terrain_handoff().ok,'external terrain reparent detected')
 first.region.reparent(level)
 check(level.get_terrain_handoff().ok,'restored exact ownership accepted')
 check(not level.load_level(false).ok and host.find_children('*','StaticBody3D',true,false).size()==1,'duplicate load cannot create competing collider')
 level.queue_free()
 check(not level.get_terrain_handoff().ok,'queued owner cannot grant new borrow')
 await process_frame
 check(not is_instance_valid(first.region) and not is_instance_valid(first.terrain_body),'owner destruction releases borrowed region and collider')
 check(host.find_children('*','StaticBody3D',true,false).is_empty(),'consumer subtree has no stale collider')
 host.queue_free()
 await process_frame
 if failed: quit(1);return
 print('TRACK2_TERRAIN_HANDOFF_OK checks=%d collider_owners=1 duplicate_colliders=0 original_geometry_modified=false' % checks)
 print(JSON.stringify({'suite':'track2_terrain_handoff','checks':checks,'failures':0,'collider_owners':1,'duplicate_colliders':0,'original_geometry_modified':false}))
 quit(0)
