extends Node
## Explicitly enabled, one-shot source probes; no original game-state audio mapping.
const BASE := "res://assets/imported_private/preview-audio-v1/"
var _streams: Dictionary = {}
var _player: AudioStreamPlayer
var _enabled := false
var _default_db := -12.0
var _last_id := ""
var _catalog: Dictionary = {}
var _cursor := 0
func load_bank() -> Dictionary:
 if not is_inside_tree(): return _error("Audio bank must be inside SceneTree")
 if not _streams.is_empty(): return {"ok":true,"error":"","ids":get_preview_ids()}
 var manifest_path := BASE + "manifest.json"
 if not FileAccess.file_exists(manifest_path):
  return _error("Optional private preview audio manifest is missing; preview audio data may be excluded from the export")
 var manifest = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
 if not manifest is Dictionary or manifest.get("schema_version") != 1 or manifest.get("status") != "LOCAL_ORIGINAL_AUDIO_PREVIEW_ONLY" or not manifest.get("clips") is Array or manifest.clips.size() != 4: return _error("Unsupported audio preview manifest")
 var loaded := {}
 var descriptions := {}
 for clip in manifest.clips:
  if not clip is Dictionary or not clip.get("id") is String or not clip.get("file") is String or not clip.get("output") is Dictionary or clip.get("state_binding") != "UNASSIGNED_PREVIEW_ONLY": return _error("Invalid audio clip entry")
  var id: String = clip.id
  var filename: String = clip.file
  if not id.begins_with("preview.source.") or loaded.has(id) or filename.contains("/") or filename.contains("\\") or filename.contains("..") or filename.contains(":") or not filename.ends_with(".wav"): return _error("Unsafe or duplicate preview clip")
  var file := BASE + filename
  var bytes := FileAccess.get_file_as_bytes(file)
  if bytes.size() != int(clip.output.get("bytes",0)) or FileAccess.get_sha256(file) != clip.output.get("sha256"): return _error("WAV source hash differs")
  if bytes.size() < 44 or bytes.slice(0,4).get_string_from_ascii() != "RIFF" or bytes.decode_u32(4) != bytes.size()-8 or bytes.slice(8,16).get_string_from_ascii() != "WAVEfmt " or bytes.decode_u32(16) != 16 or bytes.decode_u16(20) != 1 or bytes.decode_u16(22) != 1 or bytes.decode_u16(34) != 16 or bytes.slice(36,40).get_string_from_ascii() != "data" or bytes.decode_u32(40) != bytes.size()-44: return _error("Unsupported WAV encoding")
  var rate := int(bytes.decode_u32(24))
  var pcm := bytes.slice(44)
  if rate < 1 or rate > 192000 or bytes.decode_u16(32) != 2 or bytes.decode_u32(28) != rate*2 or pcm.size()%2 != 0 or pcm.size()/2 != int(clip.get("frames",0)) or rate != int(clip.get("sample_rate",0)): return _error("WAV frame/rate mismatch")
  var stream := AudioStreamWAV.new()
  stream.format = AudioStreamWAV.FORMAT_16_BITS
  stream.mix_rate = rate
  stream.stereo = false
  stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
  stream.data = pcm
  if not clip.get("source_aiff") is Dictionary or not clip.source_aiff.get("path") is String: return _error("Missing source audio filename")
  var source_filename: String = clip.source_aiff.path.get_file()
  if source_filename.is_empty(): return _error("Empty source audio filename")
  descriptions[id] = {"id":id,"label":"Originalklangprobe: " + source_filename,"source_filename":source_filename,"duration":stream.get_length(),"duration_seconds":stream.get_length(),"state_binding":"UNASSIGNED_PREVIEW_ONLY"}
  loaded[id] = stream
 _streams = loaded
 _catalog = descriptions
 _player = AudioStreamPlayer.new()
 _player.name = "OptInOriginalAudioProbe"
 _player.max_polyphony = 1
 _player.volume_db = _default_db
 add_child(_player)
 return {"ok":true,"error":"","ids":get_preview_ids(),"label":"Audio-Vorschau"}
func get_preview_ids() -> PackedStringArray:
 var ids := PackedStringArray()
 for id in _streams: ids.append(id)
 ids.sort()
 return ids
func get_preview_catalog() -> Array[Dictionary]:
 var result: Array[Dictionary] = []
 for id in get_preview_ids(): result.append(_catalog[id].duplicate(true))
 return result
func play_next_preview(volume_db: Variant = null) -> Dictionary:
 var ids := get_preview_ids()
 if ids.is_empty(): return _error("Audio preview bank is empty")
 var result := play_preview(ids[_cursor],volume_db)
 if result.get("ok",false):
  _cursor = (_cursor + 1) % ids.size()
  result["cursor"] = _cursor
 return result
func get_preview_stream(id: String) -> AudioStreamWAV:
 return _streams.get(id)
func set_preview_enabled(value: bool) -> void:
 _enabled = value and not _streams.is_empty()
 if not _enabled: stop_preview()
func set_preview_volume_db(db: float) -> Dictionary:
 if not _valid_db(db): return _error("Preview volume must be finite from -60 to 0 dB")
 _default_db = db
 if is_instance_valid(_player): _player.volume_db = db
 return {"ok":true,"error":"","default_volume_db":_default_db}
func play_preview(id: String, volume_db: Variant = null) -> Dictionary:
 if not _enabled: return _error("Audio-Vorschau is disabled; explicit opt-in required")
 if not is_instance_valid(_player) or not is_inside_tree() or not _streams.has(id): return _error("Audio preview clip unavailable")
 var db := _default_db
 if volume_db != null:
  if typeof(volume_db) != TYPE_FLOAT and typeof(volume_db) != TYPE_INT: return _error("Invalid preview volume type")
  db = float(volume_db)
 if not _valid_db(db): return _error("Preview volume must be finite from -60 to 0 dB")
 _player.stop()
 _player.stream = _streams[id]
 _player.volume_db = db
 _player.play()
 _last_id = id
 return {"ok":true,"error":"","id":id,"volume_db":db,"label":_catalog[id].label,"source_filename":_catalog[id].source_filename,"duration":_catalog[id].duration,"category_label":"Audio-Vorschau","state_binding":"UNASSIGNED_PREVIEW_ONLY"}
func stop_preview() -> void:
 if is_instance_valid(_player): _player.stop()
func get_preview_state() -> Dictionary:
 return {"enabled":_enabled,"loaded":not _streams.is_empty(),"playing":is_instance_valid(_player) and _player.playing,"default_volume_db":_default_db,"active_volume_db":_player.volume_db if is_instance_valid(_player) else _default_db,"clip_id":_last_id,"last_id":_last_id,"cursor":_cursor,"last":_catalog.get(_last_id,{}).duplicate(true)}
func _valid_db(db: float) -> bool: return is_finite(db) and db >= -60.0 and db <= 0.0
func _error(message: String) -> Dictionary: return {"ok":false,"error":message}
