extends RefCounted
# Original PC sound loader004b08d8->004b09b0 rewrites native filenames to AIF.
# PCM is sample-verified. Source event timing is supplied by gameplay, not this bank.
const WorldCache=preload('res://assets/world_cache_root.gd')
const MANIFEST_SHA256='a4d5ddf45dd3a60b03fd58d55db5c5cb3dc9a16f592706c15476db05901fc12f'
const SOURCE_HASH='e1a5c21de35f34b44910edde9fa637631d53e071c776027fdc14acdd8410beb8'
const PATHS=['GAME DATA/SOUNDS/WEAPONS/NCHARGE.VAG','GAME DATA/SOUNDS/COMMON/LOOPED/CAVEWIND.VAG','GAME DATA/SOUNDS/WEAPONS/NDISSAP.VAG','GAME DATA/SOUNDS/WEAPONS/NDROP.VAG','GAME DATA/SOUNDS/WEAPONS/SWCHARGE.VAG','GAME DATA/SOUNDS/WEAPONS/SWFIRE.VAG','GAME DATA/SOUNDS/WEAPONS/SWRUMBLE.VAG','GAME DATA/SOUNDS/WEAPONS/TBFIRE.VAG','GAME DATA/SOUNDS/WEAPONS/TBDROP.VAG','GAME DATA/SOUNDS/WEAPONS/LOOPS/TBCHARGE.VAG']
var _clips: Dictionary={}
func _error(message: String)->Dictionary: return {'ok':false,'error':message}
func load_bank()->Dictionary:
 if not _clips.is_empty(): return {'ok':true,'error':'','clips':_clips.size(),'manifest_sha256':MANIFEST_SHA256}
 var resolved: Dictionary=WorldCache.resolve_native_item_audio_bundle()
 if not resolved.get('ok',false): return _error(str(resolved.error))
 if FileAccess.get_sha256(resolved.manifest_path)!=MANIFEST_SHA256: return _error('Native audio manifest hash mismatch')
 var manifest=JSON.parse_string(FileAccess.get_file_as_string(resolved.manifest_path))
 if not manifest is Dictionary or manifest.get('schema_version')!=1 or manifest.get('status')!='SOURCE_PC_SOUND_AIF_REWRITE_PCM16' or manifest.get('source_executable_sha256')!=SOURCE_HASH or manifest.get('rewrite_function')!='004b09b0' or manifest.get('parent_manifest_sha256')!='d8f8f964590600cb77da203b879595d2049100fe959a54a49f5faf9a4c35d60c' or not manifest.get('clips') is Array or manifest.clips.size()!=PATHS.size(): return _error('Unsupported native audio manifest')
 var clips: Dictionary={}
 for entry in manifest.clips:
  if not entry is Dictionary or not entry.get('native_path') is String or not entry.get('file') is String: return _error('Invalid native audio entry')
  var key: String=entry.native_path.replace('\\','/').to_upper()
  var filename: String=entry.file
  if key not in PATHS or clips.has(key) or filename.get_file()!=filename or filename.contains('..') or filename.contains(':') or filename.contains('\\'): return _error('Unsafe or duplicate native audio entry')
  var file: String=resolved.root+filename
  var wav: PackedByteArray=FileAccess.get_file_as_bytes(file)
  if wav.size()!=int(entry.get('bytes',-1)) or FileAccess.get_sha256(file)!=entry.get('sha256'): return _error('Native audio payload hash mismatch')
  if wav.size()<44 or wav.slice(0,4).get_string_from_ascii()!='RIFF' or wav.decode_u32(4)!=wav.size()-8 or wav.slice(8,16).get_string_from_ascii()!='WAVEfmt ' or wav.decode_u32(16)!=16 or wav.decode_u16(20)!=1 or wav.decode_u16(22)!=1 or wav.decode_u16(34)!=16 or wav.slice(36,40).get_string_from_ascii()!='data' or wav.decode_u32(40)!=wav.size()-44: return _error('Unsupported native PCM WAV')
  var rate: int=int(wav.decode_u32(24))
  if rate<1 or rate>192000 or rate!=entry.get('sample_rate') or wav.decode_u16(32)!=2 or wav.decode_u32(28)!=rate*2 or (wav.size()-44)%2!=0 or (wav.size()-44)/2!=entry.get('frames'): return _error('Native PCM dimensions mismatch')
  clips[key]={'entry':entry.duplicate(true),'pcm':wav.slice(44),'rate':rate}
 _clips=clips
 return {'ok':true,'error':'','clips':_clips.size(),'manifest_sha256':MANIFEST_SHA256,'external_cache':resolved.external,'pc_rewrite_verified':true,'auditory_parity_verified':false}
func get_stream(native_path: String)->Dictionary:
 var key: String=native_path.replace('\\','/').to_upper()
 if not _clips.has(key): return _error('Native audio path unavailable')
 var clip: Dictionary=_clips[key]
 # Each owner/handle receives a fresh stream; no shared loop/playback mutations.
 var stream: AudioStreamWAV=AudioStreamWAV.new()
 stream.format=AudioStreamWAV.FORMAT_16_BITS
 stream.mix_rate=clip.rate
 stream.stereo=false
 stream.loop_mode=AudioStreamWAV.LOOP_DISABLED
 stream.data=clip.pcm.duplicate()
 return {'ok':true,'error':'','stream':stream,'native_path':native_path,'source_path':clip.entry.source_path,'source_sha256':clip.entry.source_sha256,'frames':clip.entry.frames,'pc_rewrite_verified':true,'loop_metadata_verified':false,'auditory_parity_verified':false}
