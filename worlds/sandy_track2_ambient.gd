extends RefCounted
# Original named-layer activation00409a3c/00409ac6 ->004e6610 ->0049b476.
# Ambient bytes52..55 ->004bedb0 ->004dfec0 ->device renderstate139.
const WorldCache=preload('res://assets/world_cache_root.gd')
const MANIFEST_SHA256='cd9af9196b0defc681224ed17fd7870ef564c64d6f599ea314cca05f6ba9b0be'
const PAYLOAD_SHA256='2eb33dde07710b6904374e224e6fff8dde2df164a58e51ec71fcaed375406da8'
const WORLD_SHA='5e70965dbdb61ea968949b5693a73643c934b20e6ee8e98c5f17f7e968102420'
const EXE_SHA='e1a5c21de35f34b44910edde9fa637631d53e071c776027fdc14acdd8410beb8'
func _error(message: String)->Dictionary:
 return {'ok':false,'error':message,'original_shading_verified':false}
func load_light()->Dictionary:
 var resolved: Dictionary=WorldCache.resolve_track2_ambient_bundle()
 if not resolved.get('ok',false): return _error(str(resolved.get('error','Ambient cache unavailable')))
 if FileAccess.get_sha256(resolved.manifest_path)!=MANIFEST_SHA256: return _error('Ambient manifest hash mismatch')
 var manifest=JSON.parse_string(FileAccess.get_file_as_string(resolved.manifest_path))
 if not manifest is Dictionary or manifest.get('schema_version')!=1 or manifest.get('status')!='SOURCE_TRACK2_AMBIENT_RGBA' or manifest.get('source_world_sha256')!=WORLD_SHA or manifest.get('source_executable_sha256')!=EXE_SHA: return _error('Unsupported ambient manifest')
 var file: String=resolved.root+'ambient.json'
 if not FileAccess.file_exists(file) or FileAccess.get_sha256(file)!=PAYLOAD_SHA256: return _error('Ambient payload hash mismatch')
 var data=JSON.parse_string(FileAccess.get_file_as_string(file))
 if not data is Dictionary or data.get('schema_version')!=1 or data.get('source_world_sha256')!=WORLD_SHA or data.get('source_executable_sha256')!=EXE_SHA or data.get('source_record_offset')!=142652 or data.get('source_layer_index')!=2 or data.get('source_activation_verified')!=true or data.get('original_shading_verified')!=false: return _error('Unsupported ambient payload')
 var rgba=data.get('source_rgba_bytes')
 var values=data.get('source_rgba_f32')
 if not rgba is Array or rgba.size()!=4 or not values is Array or values.size()!=4: return _error('Invalid ambient components')
 var expected: Array=[220,129,181,0]
 for index in range(4):
  if not (rgba[index] is float or rgba[index] is int) or float(rgba[index])!=float(expected[index]): return _error('Invalid ambient source bytes')
  rgba[index]=int(rgba[index])
 for component in values:
  if not (component is float or component is int) or not is_finite(float(component)) or float(component)<0.0 or float(component)>1.0: return _error('Invalid ambient component')
 # Source alpha0 is retained in metadata. Ambient RGB is not transparent geometry.
 var rgb: Color=Color(float(values[0]),float(values[1]),float(values[2]),1.0)
 return {'ok':true,'error':'','source_record_offset':142652,'source_rgba_bytes':rgba.duplicate(),'source_rgb':rgb,'source_rgba_f32':values.duplicate(),'source_layer_index':2,'source_scopes':data.source_scopes.duplicate(true),'manifest_sha256':MANIFEST_SHA256,'source_world_sha256':WORLD_SHA,'source_payload_sha256':data.source_payload_sha256,'source_activation_verified':true,'original_shading_verified':false,'external_cache':resolved.external}
