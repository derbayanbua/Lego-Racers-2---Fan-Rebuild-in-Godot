extends RefCounted
# Source registration004b5510/004b5540 and point predicates004b55c0/004b53a0.
# Query true reaches cCarAIObject004586b0. Only initial-anchor pose projection.
const WorldCache=preload('res://assets/world_cache_root.gd')
const MANIFEST_SHA256='e144bd41b1c311fb23da86fee7940f3ce012e661f32b8e187b316cf5ecb9129b'
const PAYLOAD_SHA256='dbf030296ef09a45995da4b989197c12d278eb93eb6ed3e385c777e8760f6cf5'
const WORLD_SHA='5e70965dbdb61ea968949b5693a73643c934b20e6ee8e98c5f17f7e968102420'
const EXE_SHA='e1a5c21de35f34b44910edde9fa637631d53e071c776027fdc14acdd8410beb8'
const OFFSETS=[129152,129264,129376,378756,382336,437236,477864,477976]
const RECOVERY_PROFILE='INITIAL_CAR_AI_PROJECTION_REBUILD_ANCHOR'
var _hazards: Array=[]
var _recovery_configured: bool=false
var _initial_position: Vector3=Vector3.ZERO
var _initial_rotation: Quaternion=Quaternion.IDENTITY
func _error(message: String)->Dictionary:
 return {'ok':false,'error':message,'accepted':false,'hit':false,'matching_record_offsets':[],'hazards':[]}
func _numbers(value: Variant,count: int)->bool:
 if not value is Array or value.size()!=count: return false
 for item in value:
  if not (item is int or item is float) or not is_finite(float(item)): return false
 return true
func _vec(value: Array)->Vector3:
 return Vector3(float(value[0]),float(value[1]),float(value[2]))
func _f32(value: float)->float:
 return PackedFloat32Array([value])[0]
func load_hazards()->Dictionary:
 var resolved: Dictionary=WorldCache.resolve_track2_hazards_bundle()
 if not resolved.get('ok',false): return _error(str(resolved.get('error','Hazard cache unavailable')))
 if FileAccess.get_sha256(resolved.manifest_path)!=MANIFEST_SHA256: return _error('Hazard manifest hash mismatch')
 var manifest=JSON.parse_string(FileAccess.get_file_as_string(resolved.manifest_path))
 if not manifest is Dictionary or manifest.get('schema_version')!=1 or manifest.get('status')!='SOURCE_TRACK2_HAZARD_INITIAL_RECOVERY' or manifest.get('source_world_sha256')!=WORLD_SHA or manifest.get('source_executable_sha256')!=EXE_SHA: return _error('Unsupported hazard manifest')
 var file: String=resolved.root+'hazards.json'
 if not FileAccess.file_exists(file) or FileAccess.get_sha256(file)!=PAYLOAD_SHA256: return _error('Hazard payload hash mismatch')
 var data=JSON.parse_string(FileAccess.get_file_as_string(file))
 if not data is Dictionary or data.get('source_world_sha256')!=WORLD_SHA or data.get('source_executable_sha256')!=EXE_SHA or data.get('source_activation_verified')!=true or data.get('source_predicate_verified')!=true or data.get('source_event')!='SOURCE_VCALL60_REQUEST' or data.get('source_receiver_identity_verified')!=true or data.get('source_receiver_class')!='cCarAIObject' or data.get('source_receiver_entry')!='004586b0' or not data.get('hazards') is Array or data.hazards.size()!=8: return _error('Unsupported hazard payload')
 var hazards: Array=[]
 for index in range(8):
  var entry=data.hazards[index]
  if not entry is Dictionary or entry.get('record_offset')!=OFFSETS[index] or not _numbers(entry.get('center'),3) or entry.get('source_layer_index')!=0: return _error('Invalid source hazard identity')
  var hazard: Dictionary={'record_offset':int(entry.record_offset),'center':_vec(entry.center),'shape':str(entry.get('shape')),'source_payload_sha256':entry.source_payload_sha256}
  if index==7:
   if hazard.shape!='sphere' or float(entry.get('radius',0))<=0 or float(entry.get('radius_squared',0))<=0: return _error('Invalid source sphere')
   hazard.radius=float(entry.radius)
   hazard.radius_squared=float(entry.radius_squared)
  else:
   if hazard.shape!='box' or not _numbers(entry.get('half_size'),3): return _error('Invalid source box')
   hazard.half_size=_vec(entry.half_size)
   if hazard.half_size.x<=0 or hazard.half_size.y<=0 or hazard.half_size.z<=0: return _error('Invalid source box size')
  hazards.append(hazard)
 # Validation is transactional: a rejected reload does not mutate prior valid data.
 _hazards=hazards
 return {'ok':true,'error':'','hazards':_hazards.duplicate(true),'manifest_sha256':MANIFEST_SHA256,'source_world_sha256':WORLD_SHA,'source_activation_verified':true,'source_predicate_verified':true,'source_event':'SOURCE_VCALL60_REQUEST','source_receiver_identity_verified':true,'source_receiver_class':'cCarAIObject','source_receiver_entry':'004586b0','source_recovery_selection_verified':true,'original_respawn_verified':false,'original_axes_verified':false,'projection_profile':'REBUILD_PREVIEW_IDENTITY_XYZ_POINT','external_cache':resolved.external,'source_recovery_profile':RECOVERY_PROFILE,'dynamic_anchor_tracking':false}
func query_source_point(point: Vector3)->Dictionary:
 if _hazards.is_empty(): return _error('Source hazards not loaded')
 if not point.is_finite(): return _error('Invalid source point')
 var matches: Array[int]=[]
 for hazard in _hazards:
  var center: Vector3=hazard.center
  var dx: float=float(point.x)-float(center.x)
  var dy: float=float(point.y)-float(center.y)
  var dz: float=float(point.z)-float(center.z)
  var hit: bool=false
  if hazard.shape=='sphere':
   hit=dx*dx+dy*dy+dz*dz<float(hazard.radius_squared)
  else:
   # Original box predicate stores Y/Z differences as f32, keeps X in x87.
   var half_size: Vector3=hazard.half_size
   hit=absf(dx)<float(half_size.x) and absf(_f32(dy))<float(half_size.y) and absf(_f32(dz))<float(half_size.z)
  if hit: matches.append(int(hazard.record_offset))
 return {'ok':true,'error':'','hit':not matches.is_empty(),'matching_record_offsets':matches,'source_event':'SOURCE_VCALL60_REQUEST' if not matches.is_empty() else '','source_receiver_identity_verified':true,'source_receiver_class':'cCarAIObject','source_receiver_entry':'004586b0','source_recovery_selection_verified':true,'original_respawn_verified':false,'original_axes_verified':false,'projection_profile':'REBUILD_PREVIEW_IDENTITY_XYZ_POINT'}

func configure_initial_recovery(position: Vector3,rotation: Quaternion)->Dictionary:
 if not position.is_finite() or not rotation.is_finite() or rotation.length_squared()<=0.0: return _error('Invalid initial recovery pose')
 # Source455fa3..6007 snapshots actor position into1fc/2f8 and quaternion208.
 # Actual input pose comes from explicit Rebuild spawn, not original spawn data.
 _initial_position=position
 _initial_rotation=rotation
 _recovery_configured=true
 return {'ok':true,'error':'','profile':RECOVERY_PROFILE,'dynamic_anchor_tracking':false}
func recover_hazard_contact(point: Vector3)->Dictionary:
 var contact: Dictionary=query_source_point(point)
 if not contact.get('ok',false): return contact
 if not _recovery_configured: return _error('Initial recovery pose not configured')
 if not contact.hit: return {'ok':true,'error':'','accepted':false,'profile':RECOVERY_PROFILE}
 # Supported source profile: mode4, controller218=0, controller318=0,
 # actor+50 source base default2^31>=100, hence no distance clamp.
 var target: Vector3=_initial_position
 var from_fallback: bool=bool(query_source_point(target).hit)
 if from_fallback:
  # Initialization stores identical primary and fallback positions. No dynamic
  # checkpoint/ground anchor producer is simulated by this restricted profile.
  target=_initial_position
 var raised_target: Vector3=target
 raised_target.y=_f32(float(target.y)+2.0)
 var raise_rejected: bool=bool(query_source_point(raised_target).hit)
 if not raise_rejected:
  target=raised_target
 else:
  # Original458929 subtracts the increment; preserve its f32 store sequence.
  target.y=_f32(float(raised_target.y)-2.0)
 return {'ok':true,'error':'','accepted':true,'source_position':target,'source_quaternion':_initial_rotation,'from_fallback':from_fallback,'raised':not raise_rejected,'raise_rejected':raise_rejected,'target_still_hazard':bool(query_source_point(target).hit),'matching_record_offsets':contact.matching_record_offsets.duplicate(),'source_receiver_identity_verified':true,'source_receiver_class':'cCarAIObject','source_receiver_entry':'004586b0','source_recovery_selection_verified':true,'original_respawn_verified':false,'original_axes_verified':false,'profile':RECOVERY_PROFILE,'dynamic_anchor_tracking':false,'initial_anchor_origin':'REBUILD_SPAWN'}
