extends RefCounted
# Source42d270 calibration ->42d5f0 XZprojection/clamp. Unit HUD rectangle[D].
const WorldCache=preload('res://assets/world_cache_root.gd')
const MANIFEST_SHA256='403bf91caffc94d4924604c86811079c3c2794dbd709e82705d2baa4cbd31419'
const PAYLOAD_SHA256='3a84bd152227116dc18e5d9ee48d98ff34e689efadf7ce39e4feb8b4818d0945'
const WORLD_SHA='5e70965dbdb61ea968949b5693a73643c934b20e6ee8e98c5f17f7e968102420'
const EXE_SHA='e1a5c21de35f34b44910edde9fa637631d53e071c776027fdc14acdd8410beb8'
var _data: Dictionary={}
func _error(message: String)->Dictionary:
 return {'ok':false,'error':message}
func _numbers(value: Variant,count: int)->bool:
 if not value is Array or value.size()!=count: return false
 for item in value:
  if not (item is int or item is float) or not is_finite(float(item)): return false
 return true
func _f32(value: float)->float:
 return PackedFloat32Array([value])[0]
func load_map()->Dictionary:
 var resolved: Dictionary=WorldCache.resolve_track2_map_bundle()
 if not resolved.get('ok',false): return _error(str(resolved.get('error','Map cache unavailable')))
 if FileAccess.get_sha256(resolved.manifest_path)!=MANIFEST_SHA256: return _error('Map manifest hash mismatch')
 var manifest=JSON.parse_string(FileAccess.get_file_as_string(resolved.manifest_path))
 if not manifest is Dictionary or manifest.get('schema_version')!=1 or manifest.get('status')!='SOURCE_TRACK2_MAP_PROJECTION' or manifest.get('source_world_sha256')!=WORLD_SHA or manifest.get('source_executable_sha256')!=EXE_SHA: return _error('Unsupported map manifest')
 var file: String=resolved.root+'map.json'
 if not FileAccess.file_exists(file) or FileAccess.get_sha256(file)!=PAYLOAD_SHA256: return _error('Map payload hash mismatch')
 var data=JSON.parse_string(FileAccess.get_file_as_string(file))
 if not data is Dictionary or data.get('schema_version')!=1 or data.get('source_track')!=2 or data.get('source_world_sha256')!=WORLD_SHA or data.get('source_executable_sha256')!=EXE_SHA or data.get('source_projection_verified')!=true or not _numbers(data.get('origin'),2) or not _numbers(data.get('source_extent'),2) or not _numbers([data.get('coefficient_c'),data.get('coefficient_s')],2) or not data.get('markers') is Array or data.markers.size()!=3: return _error('Unsupported map calibration')
 if float(data.source_extent[0])<=0 or float(data.source_extent[1])<=0: return _error('Degenerate map extent')
 var markers: Array=[]
 for index in range(3):
  var marker=data.markers[index]
  if not marker is Dictionary or marker.get('role')!=index+1 or marker.get('record_offset')!=[203928,203820,203712][index] or not _numbers(marker.get('source_position'),3): return _error('Invalid map source marker')
  markers.append({'role':index+1,'record_offset':int(marker.record_offset),'source_position':Vector3(float(marker.source_position[0]),float(marker.source_position[1]),float(marker.source_position[2]))})
 _data=data
 return {'ok':true,'error':'','markers':markers,'source_marker_records':[203928,203820,203712],'map_extent':Vector2(float(data.source_extent[0]),float(data.source_extent[1])),'manifest_sha256':MANIFEST_SHA256,'source_projection_verified':true,'original_hud_layout_verified':false,'original_axes_verified':false,'projection_profile':'SOURCE_MAP_XZ_UNIT_RECTANGLE_REBUILD_LAYOUT','external_cache':resolved.external}
func project_source_point(point: Vector3)->Dictionary:
 if _data.is_empty(): return _error('Source map not loaded')
 if not point.is_finite(): return _error('Invalid source map point')
 var dx: float=float(point.x)-float(_data.origin[0])
 var dz: float=float(point.z)-float(_data.origin[1])
 var c: float=float(_data.coefficient_c)
 var s: float=float(_data.coefficient_s)
 var x: float=_f32(_f32(dx*c+dz*s)*_f32(1.0/float(_data.source_extent[0])))
 var y: float=_f32(_f32(dx*s-dz*c)*_f32(1.0/float(_data.source_extent[1])))
 if not is_finite(x) or not is_finite(y): return _error('Map projection overflow')
 var raw: Vector2=Vector2(x,y)
 var bounded: Vector2=Vector2(clampf(x,0.0,1.0),clampf(y,0.0,1.0))
 return {'ok':true,'error':'','normalized_position':bounded,'unclamped_position':raw,'clamped':raw!=bounded,'source_projection_verified':true,'original_axes_verified':false,'original_hud_layout_verified':false,'projection_profile':'SOURCE_MAP_XZ_UNIT_RECTANGLE_REBUILD_LAYOUT'}
