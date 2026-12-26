extends RefCounted
# cWorldProperties004a7190 ->004a6020 -> signed gravity force004a668a.
# Source damping(g/331), other forces and full integration parity excluded.
const WorldCache=preload('res://assets/world_cache_root.gd')
const MANIFEST_SHA256='dfb6283ab2a80d7da224840fd7dea88b0dcaaae939d162497f566f73839c5ab7'
const PAYLOAD_SHA256='b9532e061003feb200764dd51a33c5b89aea4b38f06b2826072a4472118c6a66'
const WORLD_SHA='5e70965dbdb61ea968949b5693a73643c934b20e6ee8e98c5f17f7e968102420'
const EXE_SHA='e1a5c21de35f34b44910edde9fa637631d53e071c776027fdc14acdd8410beb8'
static func _error(message: String)->Dictionary:
 return {'ok':false,'error':message}
static func _f32(value: float)->float:
 return PackedFloat32Array([value])[0]
func load_gravity()->Dictionary:
 var resolved: Dictionary=WorldCache.resolve_sandy_gravity_bundle()
 if not resolved.get('ok',false): return _error(str(resolved.get('error','Gravity cache unavailable')))
 if FileAccess.get_sha256(resolved.manifest_path)!=MANIFEST_SHA256: return _error('Gravity manifest hash mismatch')
 var manifest=JSON.parse_string(FileAccess.get_file_as_string(resolved.manifest_path))
 if not manifest is Dictionary or manifest.get('schema_version')!=1 or manifest.get('status')!='SOURCE_SANDY_WORLD_GRAVITY' or manifest.get('source_world_sha256')!=WORLD_SHA or manifest.get('source_executable_sha256')!=EXE_SHA: return _error('Unsupported gravity manifest')
 var file: String=resolved.root+'gravity.json'
 if not FileAccess.file_exists(file) or FileAccess.get_sha256(file)!=PAYLOAD_SHA256: return _error('Gravity payload hash mismatch')
 var data=JSON.parse_string(FileAccess.get_file_as_string(file))
 if not data is Dictionary or data.get('schema_version')!=1 or data.get('source_record_offset')!=101608 or data.get('source_world_sha256')!=WORLD_SHA or data.get('source_executable_sha256')!=EXE_SHA or data.get('source_gravity')!=-19.0 or data.get('source_force_consumer_verified')!=true or data.get('source_damping_included')!=false: return _error('Unsupported gravity source')
 return {'ok':true,'error':'','source_gravity':-19.0,'source_record_offset':101608,'source_payload_sha256':data.source_payload_sha256,'manifest_sha256':MANIFEST_SHA256,'source_force_consumer_verified':true,'source_damping_included':false,'original_units_verified':false,'original_physics_verified':false,'external_cache':resolved.external}
static func momentum_gravity_step(source_velocity_y: float,source_gravity: float,source_delta: float,source_mass: float)->Dictionary:
 if not is_finite(source_velocity_y) or not is_finite(source_gravity) or not is_finite(source_delta) or not is_finite(source_mass) or source_delta<0.0 or source_mass<=0.0: return _error('Invalid gravity component input')
 var mass: float=_f32(source_mass)
 var velocity: float=_f32(source_velocity_y)
 var gravity: float=_f32(source_gravity)
 var delta: float=_f32(source_delta)
 if not is_finite(mass) or not is_finite(velocity) or not is_finite(gravity) or not is_finite(delta) or mass<=0.0: return _error('Unsupported float32 gravity input')
 # Source mass/inverse stores4a612f/613d; momentum projection is an explicit
 # caller input projection. ForceY4a66a0, momentumY4a6865, velocityY4a64f1.
 var inverse_mass: float=_f32(1.0/mass)
 var momentum: float=_f32(velocity*mass)
 var force: float=_f32(gravity*mass)
 var next_momentum: float=_f32(momentum+force*delta)
 var next_velocity: float=_f32(next_momentum*inverse_mass)
 if not is_finite(inverse_mass) or not is_finite(momentum) or not is_finite(force) or not is_finite(next_momentum) or not is_finite(next_velocity): return _error('Gravity component arithmetic overflow')
 return {'ok':true,'error':'','velocity_y':next_velocity,'momentum_y':next_momentum,'force_y':force,'inverse_mass':inverse_mass,'source_damping_included':false,'rounding_policy':'REBUILD_NEAREST_EVEN_F32_STORES_X87_PARITY_UNKNOWN','original_physics_verified':false}
