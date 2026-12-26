extends RefCounted
# Original cDirectionalLight004ff9c0 ->0042a2e0 ->004bef60 ->SetLight/LightEnable.
# Projection uses existing Rebuild identity XYZ; no original axis/shading parity.
const WorldCache=preload('res://assets/world_cache_root.gd')
const MANIFEST_SHA256='c811be5a667ebbf4f47d45ed11db5c49561bde6cea6142c409f1b6679624ff4f'
const PAYLOAD_SHA256='03b8591e5d16a4f9406decb370781ad966e96f80b389339beacd6eba4d1ab8e2'
const WORLD_SHA='5e70965dbdb61ea968949b5693a73643c934b20e6ee8e98c5f17f7e968102420'
const EXE_SHA='e1a5c21de35f34b44910edde9fa637631d53e071c776027fdc14acdd8410beb8'
func _error(message: String)->Dictionary:
 return {'ok':false,'error':message,'lights':[],'original_axes_verified':false,'original_shading_verified':false}
func _numbers(value: Variant,count: int)->bool:
 if not value is Array or value.size()!=count: return false
 for item in value:
  if not (item is float or item is int) or not is_finite(float(item)): return false
 return true
func _vec(value: Array)->Vector3:
 return Vector3(float(value[0]),float(value[1]),float(value[2]))
func load_lights()->Dictionary:
 var resolved: Dictionary=WorldCache.resolve_track2_directional_bundle()
 if not resolved.get('ok',false): return _error(str(resolved.get('error','Directional cache unavailable')))
 if FileAccess.get_sha256(resolved.manifest_path)!=MANIFEST_SHA256: return _error('Directional manifest hash mismatch')
 var manifest=JSON.parse_string(FileAccess.get_file_as_string(resolved.manifest_path))
 if not manifest is Dictionary or manifest.get('schema_version')!=1 or manifest.get('status')!='SOURCE_TRACK2_DIRECTIONAL_LIGHTS' or manifest.get('source_world_sha256')!=WORLD_SHA or manifest.get('source_executable_sha256')!=EXE_SHA: return _error('Unsupported directional manifest')
 var file: String=resolved.root+'directional.json'
 if not FileAccess.file_exists(file) or FileAccess.get_sha256(file)!=PAYLOAD_SHA256: return _error('Directional payload hash mismatch')
 var data=JSON.parse_string(FileAccess.get_file_as_string(file))
 if not data is Dictionary or data.get('schema_version')!=1 or data.get('source_world_sha256')!=WORLD_SHA or data.get('source_executable_sha256')!=EXE_SHA or data.get('source_activation_verified')!=true or data.get('original_axes_verified')!=false or data.get('original_shading_verified')!=false or not data.get('lights') is Array or data.lights.size()!=2: return _error('Unsupported directional payload')
 var lights: Array=[]
 var offsets: Array=[140024,140172]
 for index in range(2):
  var entry=data.lights[index]
  if not entry is Dictionary or entry.get('record_offset')!=offsets[index] or entry.get('source_layer_index')!=2 or not entry.get('enabled') is bool: return _error('Invalid source light identity')
  if not _numbers(entry.get('source_direction'),3) or not _numbers(entry.get('source_direction_stored'),3) or not _numbers(entry.get('source_diffuse_rgba_f32'),4) or not _numbers(entry.get('source_ambient_rgba_f32'),4) or not _numbers(entry.get('source_specular_rgba_f32'),4): return _error('Invalid source light components')
  var direction: Vector3=_vec(entry.source_direction)
  if direction.length_squared()<0.999 or direction.length_squared()>1.001: return _error('Invalid normalized source ray direction')
  var diffuse: Array=entry.source_diffuse_rgba_f32
  # Source alpha0 belongs to light metadata; it does not disable diffuse RGB.
  lights.append({'record_offset':int(entry.record_offset),'source_payload_sha256':entry.source_payload_sha256,'source_direction':direction,'source_direction_stored':_vec(entry.source_direction_stored),'source_diffuse':Color(float(diffuse[0]),float(diffuse[1]),float(diffuse[2]),1.0),'source_diffuse_rgba_f32':diffuse.duplicate(),'source_ambient_rgba_f32':entry.source_ambient_rgba_f32.duplicate(),'source_specular_rgba_f32':entry.source_specular_rgba_f32.duplicate(),'enabled':entry.enabled})
 return {'ok':true,'error':'','lights':lights,'manifest_sha256':MANIFEST_SHA256,'source_world_sha256':WORLD_SHA,'source_activation_verified':true,'original_axes_verified':false,'original_shading_verified':false,'projection_profile':'REBUILD_PREVIEW_IDENTITY_XYZ_DIRECTION','external_cache':resolved.external}
