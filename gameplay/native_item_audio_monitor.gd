extends Node
# Diagnostic non-spatial playback of source lifecycle events and original PCM.
# [D] Explicit non-spatial backend/master projection; original spatial mix is absent.
# Source pitch frequency is projected with an explicit nearest-even RC policy.
const Bank = preload("res://audio/native_item_audio_bank.gd")
const Pitch = preload("res://gameplay/items/source_audio_pitch.gd")
const Gain = preload("res://gameplay/items/source_audio_gain.gd")
var gain_backend_profile: String = "pc_factor4_nonspatial" # [D] Not original backend selection.
var service_gain: float = 1.0 # [D] Monitor master, not the original service slider.
var bank: RefCounted = Bank.new()
var load_result: Dictionary = {}
var receipts: Array[Dictionary] = []
var _players: Dictionary = {}
var _binding_serial: int = 0

func consume(events: Array) -> Dictionary:
 var played: int = 0
 var stopped: int = 0
 for event: Dictionary in events:
  var owner: String = str(event.get("owner",""))
  var handle: String = str(event.get("handle",""))
  var action: String = str(event.get("action",""))
  if owner.is_empty() or handle.is_empty():
   continue
  var pool_index: int = int(event.get("pool_index",-1))
  var key: String = ("pool:%d:" % pool_index if pool_index >= 0 else "owner:" + owner + ":") + handle
  if _players.has(key):
   _bind_player(_players[key],event)
  if action == "stop":
   if _players.has(key):
    _players[key].stop()
   stopped += 1
   _record(event, true)
  elif action == "play":
   if load_result.is_empty():
    load_result = bank.load_bank()
   if not load_result.get("ok",false):
    _record(event, false)
    continue
   var clip: Dictionary = bank.get_stream(str(event.get("path","")))
   if not clip.get("ok",false):
    _record(event, false)
    continue
   var player: AudioStreamPlayer = _players.get(key)
   if not is_instance_valid(player):
    player = AudioStreamPlayer.new()
    player.name = "NativeItemMonitor" + str(_players.size())
    add_child(player)
    _players[key] = player
   _bind_player(player,event)
   player.stop()
   var stream: AudioStreamWAV = clip.stream.duplicate()
   # Default is a one-shot monitor; looping needs a proven source flag consumer.
   if event.get("loop_verified",false) and event.get("loop",false):
    stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
    stream.loop_begin = 0
    stream.loop_end = stream.data.size() / (4 if stream.stereo else 2)
   player.stream = stream
   if not _apply_pitch(player,event) or not _apply_gain(player,event):
    _record(event, false)
    continue
   player.play()
   played += 1
   _record(event, true)
  elif action == "set_pitch":
   var player: AudioStreamPlayer = _players.get(key)
   _record(event,is_instance_valid(player) and _apply_pitch(player,event))
  elif action == "set_gain":
   var player: AudioStreamPlayer = _players.get(key)
   _record(event,is_instance_valid(player) and _apply_gain(player,event))
  else:
   # Unsupported parameter slots are preserved without guessing gain units.
   _record(event, false)
 return {"played":played,"stopped":stopped,"loaded":load_result.get("ok",false)}

func _apply_pitch(player: AudioStreamPlayer, event: Dictionary) -> bool:
 if not player.stream is AudioStreamWAV:
  return false
 # [D] Explicit nearest-even RC policy; original process x87 RC remains unknown.
 # [O] Base rate matches the original PC parser for every cached native clip.
 var projection: Dictionary = Pitch.project(player.stream.mix_rate,float(event.get("rate_multiplier",1.0)),"nearest_even")
 if not projection.get("valid",false):
  return false
 player.pitch_scale = projection.pitch_scale
 return true

func _apply_gain(player: AudioStreamPlayer, event: Dictionary) -> bool:
 var projection: Dictionary = Gain.project(float(event.get("first_gain",1.0)),float(event.get("second_gain",1.0)),service_gain,gain_backend_profile)
 if not projection.get("valid",false):
  return false
 player.volume_db = projection.volume_db
 return true

func _record(event: Dictionary, applied: bool) -> void:
 var receipt: Dictionary = event.duplicate(true)
 receipt["monitor_applied"] = applied
 receipts.append(receipt)
 if receipts.size() > 128:
  receipts.pop_front()

func _bind_player(player: AudioStreamPlayer, event: Dictionary) -> void:
 _binding_serial += 1
 player.set_meta(&"native_item_binding_serial",_binding_serial)
 player.set_meta(&"native_item_owner",str(event.owner))
 player.set_meta(&"native_item_handle",str(event.handle))
 player.set_meta(&"native_item_token",int(event.get("instance_token",-1)))

func get_player(owner: String, handle: String, instance_token: int = -1) -> AudioStreamPlayer:
 var selected: AudioStreamPlayer = null
 var newest: int = -2
 for player: AudioStreamPlayer in _players.values():
  var token: int = int(player.get_meta(&"native_item_token",-1))
  var serial: int = int(player.get_meta(&"native_item_binding_serial",-1))
  if player.get_meta(&"native_item_owner","") == owner and player.get_meta(&"native_item_handle","") == handle and (instance_token < 0 or token == instance_token) and serial >= newest:
   selected = player
   newest = serial
 return selected

func stop_all() -> void:
 for player: AudioStreamPlayer in _players.values():
  player.stop()

func stop_owner(owner: String) -> void:
 # [D] Fixture-owner teardown, distinct from native play/stop callbacks.
 for player: AudioStreamPlayer in _players.values():
  if player.get_meta(&"native_item_owner","") == owner:
   player.stop()

func stop_instance(owner: String, instance_token: int) -> void:
 for player: AudioStreamPlayer in _players.values():
  if player.get_meta(&"native_item_owner","") == owner and player.get_meta(&"native_item_token",-1) == instance_token:
   player.stop()

func snapshot() -> Dictionary:
 var playing: int = 0
 for player: AudioStreamPlayer in _players.values():
  if player.playing:
   playing += 1
 return {"loaded":load_result.get("ok",false),"playing":playing,"receipts":receipts.duplicate(true),"spatial_gain_pitch_parity_verified":false}

func _exit_tree() -> void:
 stop_all()
