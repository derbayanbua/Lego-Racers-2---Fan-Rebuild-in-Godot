extends RefCounted
# Original mode4 naming448d12..2e -> lookup448dac -> pose448de9/df9.
# Slot choice and source-to-preview axes remain explicit Rebuild policies.
const WorldCache=preload('res://assets/world_cache_root.gd')
const MANIFEST_SHA256='3dbfbdc7c0d25fc19505a086fb2c7da2687d0fe412f12071bd278852cc866e7c'
const PAYLOAD_SHA256='2b9fa040129ab02f04fdcf5553e04c5079ea4534a3793dc173de3f881f2d4559'
const WORLD_SHA='5e70965dbdb61ea968949b5693a73643c934b20e6ee8e98c5f17f7e968102420'
const EXE_SHA='e1a5c21de35f34b44910edde9fa637631d53e071c776027fdc14acdd8410beb8'
func _error(message: String)->Dictionary:
 return {'ok':false,'error':message}
func _numbers(value: Variant,count: int)->bool:
 if not value is Array or value.size()!=count: return false
 for item in value:
  if not (item is int or item is float) or not is_finite(float(item)): return false
 return true
func load_start_pose(slot: int=1)->Dictionary:
 if slot<1 or slot>8: return _error('Start slot must be1..8')
 var resolved: Dictionary=WorldCache.resolve_track2_starts_bundle()
 if not resolved.get('ok',false): return _error(str(resolved.get('error','Start cache unavailable')))
 if FileAccess.get_sha256(resolved.manifest_path)!=MANIFEST_SHA256: return _error('Start manifest hash mismatch')
 var manifest=JSON.parse_string(FileAccess.get_file_as_string(resolved.manifest_path))
 if not manifest is Dictionary or manifest.get('schema_version')!=1 or manifest.get('status')!='SOURCE_TRACK2_START_POSES' or manifest.get('source_world_sha256')!=WORLD_SHA or manifest.get('source_executable_sha256')!=EXE_SHA: return _error('Unsupported start manifest')
 var file: String=resolved.root+'starts.json'
 if not FileAccess.file_exists(file) or FileAccess.get_sha256(file)!=PAYLOAD_SHA256: return _error('Start payload hash mismatch')
 var data=JSON.parse_string(FileAccess.get_file_as_string(file))
 if not data is Dictionary or data.get('source_world_sha256')!=WORLD_SHA or data.get('source_executable_sha256')!=EXE_SHA or data.get('source_pose_consumer_verified')!=true or not data.get('starts') is Array or data.starts.size()!=8: return _error('Unsupported start payload')
 for index in range(8):
  var entry=data.starts[index]
  if not entry is Dictionary or entry.get('slot')!=index+1 or entry.get('record_offset')!=72032+index*120 or entry.get('name')!='Track 2 Pos '+str(index+1) or entry.get('source_layer_index')!=2 or not _numbers(entry.get('source_position'),3) or not _numbers(entry.get('source_quaternion'),4): return _error('Invalid source start identity or pose')
  var q: Array=entry.source_quaternion
  if float(q[0])*float(q[0])+float(q[1])*float(q[1])+float(q[2])*float(q[2])+float(q[3])*float(q[3])<=0.0: return _error('Invalid source quaternion')
 var selected: Dictionary=data.starts[slot-1]
 var p: Array=selected.source_position
 var q: Array=selected.source_quaternion
 return {'ok':true,'error':'','slot':slot,'source_position':Vector3(float(p[0]),float(p[1]),float(p[2])),'source_quaternion':Quaternion(float(q[0]),float(q[1]),float(q[2]),float(q[3])),'source_record_offset':int(selected.record_offset),'source_payload_sha256':selected.source_payload_sha256,'manifest_sha256':MANIFEST_SHA256,'source_world_sha256':WORLD_SHA,'source_pose_consumer_verified':true,'original_axes_verified':false,'original_grid_assignment_verified':false,'grid_policy':'REBUILD_EXPLICIT_SLOT','projection_profile':'REBUILD_IDENTITY_XYZ_QUATERNION','excluded_player_type2_y_offset':10.0,'external_cache':resolved.external}
