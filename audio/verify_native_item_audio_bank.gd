extends SceneTree
const Bank=preload('res://audio/native_item_audio_bank.gd')
func _initialize()->void:
 var bank=Bank.new()
 var loaded: Dictionary=bank.load_bank()
 if not loaded.get('ok',false):
  push_error(str(loaded.get('error')))
  quit(1)
  return
 var checks: int=0
 for path: String in Bank.PATHS:
  var a: Dictionary=bank.get_stream(path)
  var b: Dictionary=bank.get_stream(path)
  assert(a.ok and b.ok and a.pc_rewrite_verified)
  checks+=1
  assert(a.stream!=b.stream and a.stream.data==b.stream.data)
  checks+=1
  assert(a.stream.format==AudioStreamWAV.FORMAT_16_BITS and not a.stream.stereo and a.stream.data.size()==int(a.frames)*2)
  checks+=1
  assert(a.stream.loop_mode==AudioStreamWAV.LOOP_DISABLED and not a.auditory_parity_verified)
  checks+=1
 assert(not bank.get_stream('../unknown.vag').ok)
 checks+=1
 print('NATIVE_ITEM_AUDIO_BANK: %d/%d checks' % [checks,checks])
 quit(0)
