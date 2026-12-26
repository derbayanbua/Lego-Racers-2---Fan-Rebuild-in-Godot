extends RefCounted
# Explicit local cache opt-in; never scans the original installation or copies assets.
const ENVIRONMENT='LEGO_RACERS2_WORLD_CACHE'
const BUNDLE_IDS=['sandy-track2-region-v1','sandy-checkpoints-v1']
static func resolve_bundle(bundle_id: String)->Dictionary:
 if bundle_id not in BUNDLE_IDS: return {'ok':false,'error':'Unsupported world cache bundle'}
 return _resolve_bundle(bundle_id)
static func resolve_model_preview_bundle(bundle_id: String)->Dictionary:
 if bundle_id not in ['source-model-v2','sandy-environment-extended-v1','sandy-environment-models-v1']: return {'ok':false,'error':'Unsupported model preview cache bundle'}
 return _resolve_bundle(bundle_id)
static func resolve_sandy_gravity_bundle()->Dictionary:
 return _resolve_bundle('sandy-world-gravity-v1')
static func resolve_track2_map_bundle()->Dictionary:
 return _resolve_bundle('sandy-track2-map-v1')
static func resolve_track2_starts_bundle()->Dictionary:
 return _resolve_bundle('sandy-track2-starts-v1')
static func resolve_track2_hazards_bundle()->Dictionary:
 return _resolve_bundle('sandy-track2-hazards-v2')
static func resolve_track2_directional_bundle()->Dictionary:
 return _resolve_bundle('sandy-track2-directional-v1')
static func resolve_track2_ambient_bundle()->Dictionary:
 return _resolve_bundle('sandy-track2-ambient-v1')
static func resolve_car_feedback_audio_bundle()->Dictionary:
 return _resolve_bundle('car-feedback-audio-v1')
static func resolve_native_item_audio_bundle()->Dictionary:
 return _resolve_bundle('native-item-audio-v2')
# Whole Sandy Island terrain and the decoded SANDY.WRL objects. Deliberately
# NOT in BUNDLE_IDS: the exported Track 2 world-cache diagnostic requires every
# BUNDLE_IDS entry in the external cache and must not start demanding these.
static func resolve_island_terrain_bundle()->Dictionary:
 return _resolve_bundle('sandy-island-terrain-v1')
static func resolve_world_objects_bundle()->Dictionary:
 return _resolve_bundle('sandy-world-objects-v1')
static func _resolve_bundle(bundle_id: String)->Dictionary:
 var root: String='res://assets/imported_private/'
 var override: String=OS.get_environment(ENVIRONMENT)
 var external: bool=not override.is_empty()
 if external:
  if override!=override.strip_edges() or override.contains('://'): return {'ok':false,'error':'World cache root must be an absolute local directory'}
  var normalized: String=override.replace('\\','/')
  if not normalized.is_absolute_path() or normalized.begins_with('//'): return {'ok':false,'error':'World cache root must be an absolute local directory'}
  for segment in normalized.split('/',false):
   if segment in ['.','..']: return {'ok':false,'error':'World cache traversal is not allowed'}
  if not DirAccess.dir_exists_absolute(normalized): return {'ok':false,'error':'World cache root not found'}
  root=normalized.trim_suffix('/')+'/'
 elif not OS.has_feature('editor') and not FileAccess.file_exists(root+bundle_id+'/manifest.json'):
  # Exported build: the private data lives next to the exe, in orig_cache/ or
  # where START.bat (tools/extract) puts it, so a plain double-click works.
  for folder in ['/orig_cache/','/assets/imported_private/']:
   var beside: String=OS.get_executable_path().get_base_dir().replace('\\','/')+folder
   if DirAccess.dir_exists_absolute(beside):
    root=beside
    external=true
    break
 var bundle_root: String=root+bundle_id+'/'
 var manifest: String=bundle_root+'manifest.json'
 if not FileAccess.file_exists(manifest): return {'ok':false,'error':'World cache bundle manifest not found','external':external}
 return {'ok':true,'error':'','root':bundle_root,'manifest_path':manifest,'external':external}
# Other worlds (Arctic, Mars, Dino, Car Craze). Bundles of the asset export,
# nested one level: world-terrains-v1/<terrain id>, world-objects-v1/<world>,
# cars-v1. Same opt-in/orig_cache rules as every other bundle; not in BUNDLE_IDS.
const WORLD_TERRAIN_IDS=['arctic-robs-love-child','mars-okses-lovechild','dino-adventurers','carcraze-track01','carcraze-track02','carcraze-track03','carcraze-track04','carcraze-track05']
const WORLD_OBJECT_IDS=['arctic','mars','dino','carcraze']
static func resolve_world_terrain_bundle(terrain_id: String)->Dictionary:
 if terrain_id not in WORLD_TERRAIN_IDS: return {'ok':false,'error':'Unsupported world terrain bundle'}
 return _resolve_bundle('world-terrains-v1/'+terrain_id)
static func resolve_world_objects_bundle_for(world_id: String)->Dictionary:
 if world_id not in WORLD_OBJECT_IDS: return {'ok':false,'error':'Unsupported world objects bundle'}
 return _resolve_bundle('world-objects-v1/'+world_id)
static func resolve_world_cars_bundle()->Dictionary:
 return _resolve_bundle('cars-v1')
