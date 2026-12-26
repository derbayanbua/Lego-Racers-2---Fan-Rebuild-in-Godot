extends SceneTree
const Bank = preload("res://audio/preview_audio_bank.gd")
var checks := 0
var failed := false
func _initialize() -> void: call_deferred("run")
func check(value: bool, message: String) -> void:
 if not value:
  failed = true
  push_error(message)
  quit(1)
  return
 checks += 1
func run() -> void:
 var bank = Bank.new()
 root.add_child(bank)
 var loaded: Dictionary = bank.load_bank()
 check(loaded.ok,"Audio bank load: " + loaded.error)
 if not loaded.ok: return
 var ids: PackedStringArray = bank.get_preview_ids()
 check(ids.size() == 4,"Four source probes")
 check(not bank.get_preview_state().enabled and not bank.get_preview_state().playing,"Default is silent opt-out")
 check(not bank.play_preview(ids[0]).ok,"Disabled playback must be blocked")
 var manifest = JSON.parse_string(FileAccess.get_file_as_string(Bank.BASE + "manifest.json"))
 var resources: Array[Dictionary] = []
 for id in ids:
  var stream: AudioStreamWAV = bank.get_preview_stream(id)
  var clip: Dictionary = {}
  for entry in manifest.clips:
   if entry.id == id: clip = entry
  check(stream is AudioStreamWAV and stream.format == AudioStreamWAV.FORMAT_16_BITS and not stream.stereo,"Actual mono PCM16 AudioStreamWAV")
  check(stream.mix_rate == int(clip.sample_rate) and stream.data.size() == int(clip.pcm_bytes),"Rate and PCM size match manifest")
  check(absf(stream.get_length()-float(clip.duration_seconds)) < 0.0001 and stream.loop_mode == AudioStreamWAV.LOOP_DISABLED,"Duration and one-shot mode")
  if OS.get_cmdline_user_args().has("--build-resources"):
   var filename: String = id.replace(".","_") + ".res"
   var destination: String = Bank.BASE + filename
   check(ResourceSaver.save(stream,destination) == OK,"Audio resource save")
   var restored = ResourceLoader.load(destination,"AudioStreamWAV",ResourceLoader.CACHE_MODE_IGNORE)
   check(restored is AudioStreamWAV and restored.data == stream.data and restored.mix_rate == stream.mix_rate and restored.format == stream.format,"Saved AudioStreamWAV resource roundtrip")
   resources.append({"id":id,"file":filename,"sha256":FileAccess.get_sha256(destination),"wav_sha256":clip.output.sha256,"pcm_bytes":stream.data.size(),"format":"AudioStreamWAV PCM16 mono"})
 if OS.get_cmdline_user_args().has("--build-resources"):
  var f := FileAccess.open(Bank.BASE + "godot-resources.json",FileAccess.WRITE)
  check(f != null,"Audio resource manifest file")
  if f: f.store_string(JSON.stringify({"schema_version":1,"resources":resources,"hardware_playback_tested":false},"  ")+"\n")
 bank.set_preview_enabled(true)
 check(bank.set_preview_volume_db(-18.0).ok,"Persistent preview default")
 check(not bank.set_preview_volume_db(1.0).ok and not bank.set_preview_volume_db(NAN).ok,"Invalid global volume rejected")
 var explicit: Dictionary = bank.play_preview(ids[0],-8.0)
 check(explicit.ok and bank.get_preview_state().active_volume_db == -8.0 and bank.get_preview_state().default_volume_db == -18.0,"Per-call volume does not overwrite default")
 await process_frame
 check(bank.get_preview_state().playing,"Dummy audio player enters playing state")
 check(bank.play_preview(ids[1]).ok and bank.get_preview_state().active_volume_db == -18.0,"Omitted volume uses persistent bank default")
 check(not bank.play_preview("preview.source.missing").ok and not bank.play_preview(ids[0],NAN).ok and not bank.play_preview(ids[0],"loud").ok,"Invalid clip or volume rejected")
 bank.stop_preview()
 check(not bank.get_preview_state().playing,"Stop cancels playback")
 bank.play_preview(ids[0])
 bank.set_preview_enabled(false)
 check(not bank.get_preview_state().playing and not bank.play_preview(ids[0]).ok,"Disabling stops current and future playback")
 var catalog: Array[Dictionary] = bank.get_preview_catalog()
 check(catalog.size() == 4,"Catalog exposes all imported probes")
 for i in range(4):
  check(catalog[i].id == ids[i],"Catalog is sorted by stable source ID")
  check(catalog[i].source_filename.ends_with(".AIF") and catalog[i].label.contains(catalog[i].source_filename) and catalog[i].duration > 0,"Catalog has source filename and real duration")
 catalog[0].label = "caller edit"
 check(bank.get_preview_catalog()[0].label != "caller edit","Catalog returns detached descriptions")
 var initial_cursor: int = bank.get_preview_state().cursor
 check(initial_cursor == 0,"Direct play calls do not consume round-robin cursor")
 check(not bank.play_next_preview().ok and bank.get_preview_state().cursor == initial_cursor,"Muted next does not consume cursor")
 bank.set_preview_enabled(true)
 check(not bank.play_next_preview(NAN).ok and not bank.play_next_preview("loud").ok and bank.get_preview_state().cursor == initial_cursor,"Invalid next volume does not consume cursor")
 for i in range(4):
  var next: Dictionary = bank.play_next_preview()
  check(next.ok and next.id == ids[i] and next.label.contains(next.source_filename),"Round-robin exposes next named source probe")
  check(bank.get_preview_state().cursor == (i+1)%4 and bank.get_preview_state().last_id == ids[i],"Cursor and last source remain observable")
 var wrapped: Dictionary = bank.play_next_preview(-7.0)
 check(wrapped.ok and wrapped.id == ids[0] and wrapped.volume_db == -7.0 and bank.get_preview_state().default_volume_db == -18.0,"Round-robin wraps and per-call gain leaves default intact")
 var before_muted: int = bank.get_preview_state().cursor
 bank.set_preview_enabled(false)
 check(not bank.play_next_preview().ok and bank.get_preview_state().cursor == before_muted,"Muting preserves next selection and stops player")
 bank.free()
 await create_timer(0.15).timeout # Allow AudioServer to retire stopped playback handles.
 if failed: return
 print("PREVIEW_AUDIO_TESTS_OK checks="+str(checks)+" hardware_playback_tested=false")
 quit(0)
