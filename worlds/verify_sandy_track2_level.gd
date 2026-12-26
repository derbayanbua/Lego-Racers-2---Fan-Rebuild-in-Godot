extends SceneTree
const Level=preload('res://worlds/sandy_track2_level.gd')
const Catalog=preload('res://worlds/sandy_checkpoint_catalog.gd')
var checks:=0
var failed:=false
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failed=true
  push_error(label)
func _initialize()->void: call_deferred('run')
func _vec(a: Array)->Vector3: return Vector3(a[0],a[1],a[2])
func run()->void:
 var level=Level.new()
 root.add_child(level)
 check(not level.get_gate_placement(1).ok and not level.surface_at_preview_xz(Vector2.ZERO).ok,'unloaded access rejected')
 var loaded: Dictionary=level.load_level()
 check(loaded.ok,str(loaded.get('error','load')))
 if not loaded.ok: quit(1);return
 check(loaded.gate_count==9 and loaded.marker_index==1 and loaded.supervisor_record_offset==67712,'exact source supervisor identity')
 check(loaded.source_world_sha256==Catalog.SOURCE_HASH,'source world hash propagated')
 check(loaded.checkpoint_catalog_sha256==FileAccess.get_sha256(Catalog.CATALOG_PATH),'checkpoint hash provenance')
 check(not loaded.original_topology_verified and not loaded.original_material_verified and not loaded.original_course_runnable,'unverified parity not promoted')
 check(level.transform==Transform3D.IDENTITY and level.get_node('SourceTerrain').transform==Transform3D.IDENTITY,'no extra source transform')
 check(level.get_node('SourceTerrain/SourceRegionCollision').collision_layer==1,'existing terrain collider layer preserved')
 var visual: MeshInstance3D=level.get_node('SourceCheckpointPolygonDiagnostic')
 var vertices: PackedVector3Array=visual.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
 check(vertices.size()==72 and visual.transform==Transform3D.IDENTITY,'nine source quads drawn as72 line endpoints without placement transform')
 var source: Dictionary=Catalog.load_catalog()
 var group: Dictionary={}
 for candidate in source.catalog.groups:
  if candidate.supervisor_record_offset==67712: group=candidate
 var audit: Array=[]
 var below:=0
 var above:=0
 var min_clearance:=INF
 var max_clearance:=-INF
 for i in range(3): await physics_frame
 var space=level.get_world_3d().direct_space_state
 for node in group.nodes:
  var gate: Dictionary=level.get_gate_placement(int(node.index))
  check(gate.ok and gate.source_id==node.id and gate.source_record_offset==node.record_offset and gate.source_payload_sha256==node.payload_sha256,'source gate identity and payload hash')
  check(gate.source_position==_vec(node.source_position),'stored object position preserved')
  check(gate.source_plane_point==_vec(node.crossing_geometry.plane_point),'source plane copied without terrain translation/quaternion')
  check(gate.source_plane_normal==_vec(node.crossing_geometry.plane_normal),'source plane normal unchanged')
  check(gate.source_slots==node.slots and gate.progress_anchor==node.progress_anchor,'four original graph slots/factors and anchor preserved')
  check(not gate.ground_anchor_is_original_object_position and not gate.source_geometry_modified,'ground anchor explicitly separate from source object placement')
  for j in range(4):
   check(gate.source_polygon[j]==_vec(node.crossing_geometry.vertices[j]),'exact original world polygon vertex')
   var p: Vector3=gate.source_polygon[j]
   var ground: Dictionary=level.surface_at_preview_xz(Vector2(p.x,p.z))
   check(ground.ok and absf(gate.polygon_clearances[j]-(p.y-ground.height))<.0001,'polygon to terrain clearance measured without relocating source vertex')
   if gate.polygon_clearances[j]<0: below+=1
   else: above+=1
  var point: Vector3=gate.source_plane_point
  var ray=space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(point.x,1000,point.z),Vector3(point.x,-1000,point.z),1))
  check(not ray.is_empty(),'terrain collider beneath every source gate plane')
  if not ray.is_empty(): check(absf(gate.surface_sample.height-ray.position.y)<.002,'placement ground anchor agrees with native collider')
  check(absf(gate.plane_clearance-(point.y-gate.surface_sample.height))<.00001 and gate.plane_clearance>0,'source plane positive clearance stored separately')
  min_clearance=minf(min_clearance,gate.plane_clearance)
  max_clearance=maxf(max_clearance,gate.plane_clearance)
  audit.append({'index':gate.index,'source_id':gate.source_id,'source_plane_point':[point.x,point.y,point.z],'rebuild_ground_point':[gate.surface_sample.local_position.x,gate.surface_sample.local_position.y,gate.surface_sample.local_position.z],'clearance':gate.plane_clearance,'ground_normal_y':gate.surface_sample.local_normal.y})
  gate.source_polygon[0]=Vector3.ZERO
  gate.source_slots[0].target_index=999
  var reread: Dictionary=level.get_gate_placement(int(node.index))
  check(reread.source_polygon[0]==_vec(node.crossing_geometry.vertices[0]) and reread.source_slots==node.slots,'returned placement cannot mutate internal source geometry/graph')
 var catalog: Dictionary=level.get_gate_catalog()
 catalog.clear()
 check(level.get_gate_catalog().size()==9,'catalog defensive copy')
 check(below==18 and above==18,'source polygons intentionally span below/above terrain; no blind grounding')
 check(not level.get_gate_placement(0).ok and not level.get_gate_placement(10).ok,'unknown source indices rejected')
 check(not level.surface_at_preview_xz(Vector2(-10000,0)).ok,'outside terrain rejected')
 var children:=level.get_child_count()
 check(not level.load_level().ok and level.get_child_count()==children,'duplicate load has no scene side effects')
 var output=FileAccess.open('res://work/run76-assets-placement-audit.json',FileAccess.WRITE)
 check(output!=null,'write focused evidence')
 if output!=null:
  output.store_string(JSON.stringify({'status':'SOURCE_GATE_GEOMETRY_AND_REBUILD_GROUND_ANCHORS','source_world_sha256':loaded.source_world_sha256,'catalog_sha256':loaded.checkpoint_catalog_sha256,'terrain_manifest_sha256':loaded.terrain_manifest_sha256,'coordinate_space':'level_local_Run40_preview_already_applied','below_polygon_vertices':below,'above_polygon_vertices':above,'min_plane_clearance':min_clearance,'max_plane_clearance':max_clearance,'gates':audit,'original_course_runnable':false},'  '))
  output.close()
 level.queue_free()
 await process_frame
 var quiet=Level.new()
 root.add_child(quiet)
 var quiet_result: Dictionary=quiet.load_level(false)
 check(quiet_result.ok and quiet.get_gate_catalog().size()==9 and quiet.get_child_count()==1 and not quiet.has_node('SourceCheckpointPolygonDiagnostic'),'same source placements available without diagnostic render geometry')
 quiet.queue_free()
 await process_frame
 if failed: quit(1);return
 print('SANDY_TRACK2_LEVEL_OK checks=%d source_gates=9 original_graph_slots=36 source_polygon_vertices=36 below_terrain=%d above_terrain=%d min_plane_clearance=%s max_plane_clearance=%s original_course=false' % [checks,below,above,str(min_clearance),str(max_clearance)])
 quit(0)
