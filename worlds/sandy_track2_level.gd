extends Node3D
# Source geometry remains unchanged. Ground anchors are separate rebuild placement data.
const Region=preload('res://worlds/sandy_source_region.gd')
const Catalog=preload('res://worlds/sandy_checkpoint_catalog.gd')
const SUPERVISOR_RECORD_OFFSET=67712
var _region: Node3D
var _gates: Dictionary={}
var _loaded:=false
var _terrain_report: Dictionary={}
var _source_group: Dictionary={}
var _checkpoint_profile: String=""
func _v(value: Array)->Vector3: return Vector3(value[0],value[1],value[2])
func load_level(show_source_geometry: bool=true)->Dictionary:
 if _loaded: return {'ok':false,'error':'Level already loaded'}
 var loaded: Dictionary=Catalog.load_catalog()
 if not loaded.ok: return loaded
 var group: Dictionary={}
 for candidate in loaded.catalog.groups:
  if candidate.supervisor_record_offset==SUPERVISOR_RECORD_OFFSET: group=candidate
 if group.is_empty() or group.nodes.size()!=9: return {'ok':false,'error':'Unsupported Track2 source group'}
 var region=Region.new()
 var terrain: Dictionary=region.load_track2_region()
 if not terrain.ok:
  region.free()
  return terrain
 var placements: Dictionary={}
 for node in group.nodes:
  var point:=_v(node.crossing_geometry.plane_point)
  var sample: Dictionary=region.surface_at_preview_xz(Vector2(point.x,point.z))
  if not sample.ok:
   region.free()
   return {'ok':false,'error':'Source gate outside terrain coverage'}
  var polygon:=PackedVector3Array()
  var clearances:=PackedFloat32Array()
  for raw in node.crossing_geometry.vertices:
   var vertex:=_v(raw)
   var ground: Dictionary=region.surface_at_preview_xz(Vector2(vertex.x,vertex.z))
   if not ground.ok:
    region.free()
    return {'ok':false,'error':'Source polygon outside terrain coverage'}
   polygon.append(vertex)
   clearances.append(vertex.y-float(ground.height))
  if polygon.size()!=4:
   region.free()
   return {'ok':false,'error':'Unsupported source gate polygon'}
  placements[int(node.index)]={'ok':true,'error':'','index':int(node.index),'source_id':node.id,'source_record_offset':node.record_offset,'source_payload_sha256':node.payload_sha256,'source_position':_v(node.source_position),'source_plane_point':point,'source_plane_normal':_v(node.crossing_geometry.plane_normal),'source_polygon':polygon,'source_slots':node.slots.duplicate(true),'progress_anchor':node.progress_anchor,'surface_sample':sample,'plane_clearance':point.y-float(sample.height),'polygon_clearances':clearances,'ground_anchor_is_original_object_position':false,'coordinate_space':'level_local_Run40_preview','source_geometry_modified':false}
 _terrain_report=terrain.duplicate(true)
 _source_group=group.duplicate(true)
 _checkpoint_profile=str(loaded.catalog.preview_mapping.id)
 _gates=placements
 _region=region
 _region.name='SourceTerrain'
 add_child(_region)
 if show_source_geometry:
  var lines:=ImmediateMesh.new()
  lines.surface_begin(Mesh.PRIMITIVE_LINES)
  for gate in _gates.values():
   for i in range(4):
    lines.surface_add_vertex(gate.source_polygon[i])
    lines.surface_add_vertex(gate.source_polygon[(i+1)%4])
  lines.surface_end()
  var visual:=MeshInstance3D.new()
  visual.name='SourceCheckpointPolygonDiagnostic'
  visual.mesh=lines
  var material:=StandardMaterial3D.new()
  material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
  material.albedo_color=Color(1,.65,.15)
  visual.material_override=material
  visual.set_meta('original_rendering_verified',false)
  add_child(visual)
 _loaded=true
 return {'ok':true,'error':'','bounds':terrain.bounds,'gate_count':_gates.size(),'source_world_sha256':loaded.catalog.source_sha256,'checkpoint_catalog_sha256':loaded.catalog_sha256,'terrain_manifest_sha256':terrain.manifest_sha256,'supervisor_record_offset':SUPERVISOR_RECORD_OFFSET,'marker_index':group.marker_checkpoint_index,'placement_contract':'Source gate world geometry copied directly; terrain already has Run40 mapping. Ground samples are rebuild anchors, not relocated source gates.','original_topology_verified':false,'original_material_verified':false,'original_course_runnable':false,'source_geometry_visualized':show_source_geometry}
func get_gate_placement(index: int)->Dictionary:
 if not _loaded: return {'ok':false,'error':'Level not loaded'}
 if not _gates.has(index): return {'ok':false,'error':'Unknown source gate index'}
 return _gates[index].duplicate(true)
func get_gate_catalog()->Dictionary:
 return _gates.duplicate(true)
func surface_at_preview_xz(point: Vector2)->Dictionary:
 if not _loaded: return {'ok':false,'error':'Level not loaded'}
 return _region.surface_at_preview_xz(point)

# Borrow these live nodes; only this level owns/reparents/frees the terrain.
# Consumers instantiate this Level instead of independently loading another Region.
func get_terrain_handoff()->Dictionary:
 if not _loaded: return {'ok':false,'error':'Level not loaded'}
 if is_queued_for_deletion() or not is_instance_valid(_region) or _region.is_queued_for_deletion(): return {'ok':false,'error':'Terrain owner is being released'}
 if _region.get_parent()!=self: return {'ok':false,'error':'Terrain ownership changed'}
 if transform!=Transform3D.IDENTITY or _region.transform!=Transform3D.IDENTITY: return {'ok':false,'error':'Unsupported additional level/terrain transform'}
 var bodies: Array=find_children('*','StaticBody3D',true,false)
 if bodies.size()!=1 or bodies[0].is_queued_for_deletion(): return {'ok':false,'error':'Level must own exactly one live terrain collider'}
 var body: StaticBody3D=bodies[0]
 if body.get_parent()!=_region or body.transform!=Transform3D.IDENTITY: return {'ok':false,'error':'Terrain collider ownership/transform changed'}
 return {'ok':true,'error':'','schema_version':1,'scene_owner':self,'region':_region,'terrain_body':body,'bounds':_terrain_report.bounds,'region_report':_terrain_report.duplicate(true),'source_group':_source_group.duplicate(true),'checkpoint_profile':_checkpoint_profile,'collider_count':1,'borrow_only':true,'coordinate_space':'level_local_Run40_preview','original_topology_verified':false,'original_material_verified':false,'original_course_runnable':false}
