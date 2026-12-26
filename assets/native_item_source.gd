extends RefCounted
# [O] Constructor/vtable/loader binding: own notes.
# Resource strings read from the pinned original PE at the listed VAs.
# Availability does not prove event timing, decoded media or render/audio parity.
static func describe(source_root: String = 'res://work/extracted',native_type: int = 6) -> Dictionary:
 if native_type not in [1,2,6]:
  return {'native_pool_type':0,'error':'Unsupported native item source type','resources_available':false,'media_binding_verified':false}
 # [O]00490290 constructs four class6 and two class2 instances, separately.
 var binding: Dictionary={'native_pool_type': 6, 'native_pool_capacity':4, 'pool_initializer':'00490290', 'constructor': '0048e4f0', 'vtable': '00533ed8', 'loader': '0048e570', 'update': '0048f1d0', 'dispatch': '0048f710'}
 var paths: Array[String] = [
  'Game Data/sounds/weapons/tbfire.vag',
  'Game Data/sounds/weapons/tbdrop.vag',
  'Game Data/sounds/weapons/loops/tbcharge.vag',
  'game data/common/weapons/common/textures/bubble.tga'
 ]
 if native_type==2:
  # [O] Constructor00489ae0 writes type2 at00489b2c; vtable+10 loads
  # these exact native resource strings. No public weapon name is inferred.
  binding={'native_pool_type':2,'native_pool_capacity':2,'pool_initializer':'00490290','constructor':'00489ae0','vtable':'00533b08','loader':'00489b60','update':'0048a2f0','dispatch':'0048a730'}
  paths=[
   'Game Data/sounds/weapons/swcharge.vag',
   'Game Data/sounds/weapons/swfire.vag',
   'Game Data/sounds/weapons/swrumble.vag',
   'game data/arctic/textures/snowflakes/snowflake2.tga'
  ]
 elif native_type==1:
  # [O]00486c12 constructor vtable;00486c1f numeric identity; owner
  # callback instruction00487ac4 emits type1 with payload tag1 (not a name).
  binding={'native_pool_type':1,'native_pool_capacity':2,'pool_initializer':'00490290','constructor':'00486b90','vtable':'00533898','loader':'00486c60','update':'004878b0','dispatch':'00487ac4'}
  paths=[
   'Game Data/sounds/weapons/ncharge.vag',
   'Game Data/sounds/common/looped/cavewind.vag',
   'Game Data/sounds/weapons/ndissap.vag',
   'Game Data/sounds/weapons/ndrop.vag'
  ]
 var missing: Array[String] = []
 for native_path: String in paths:
  if not FileAccess.file_exists(source_root.path_join(native_path)):
   missing.append(native_path)
 binding.merge({'source_executable_sha256': 'e1a5c21de35f34b44910edde9fa637631d53e071c776027fdc14acdd8410beb8', 'resources_available': missing.is_empty(), 'media_binding_verified': false, 'missing_native_loader_paths': missing, 'native_loader_paths': paths, 'availability_scope': 'Exact native loader filenames only; no AIF/MIP substitution or content/parity verification'})
 return binding
