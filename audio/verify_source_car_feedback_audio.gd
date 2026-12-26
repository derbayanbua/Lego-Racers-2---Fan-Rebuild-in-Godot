extends SceneTree
const Bank=preload('res://audio/source_car_feedback_audio_bank.gd')
const Monitor=preload('res://audio/source_car_feedback_audio_monitor.gd')
var checks: int=0
var failures: int=0
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failures+=1
  printerr('FAIL '+label)
func _initialize()->void:
 call_deferred('_run')
func event(handle: String,path: String)->Dictionary:
 return {'action':'play','owner':'carA','handle':handle,'path':path,'first_gain':0.8999999761581421,'second_gain':0.8999999761581421,'rate_multiplier':1.0,'flags':0x180,'loop_verified':true,'loop':false}
func _run()->void:
 var bank=Bank.new()
 check(not bank.get_stream('unknown').get('ok',true),'unloaded lookup rejected')
 var loaded: Dictionary=bank.load_bank()
 check(loaded.get('ok',false),'load bank '+str(loaded.get('error','')))
 if loaded.get('ok',false):
  check(loaded.clips==2 and loaded.manifest_sha256==Bank.MANIFEST_SHA256,'exact2clipprovenance')
  for path in ['Game Data/sounds/front end/newbrick.vag','Game Data/sounds/front end/delete.vag']:
   var clip: Dictionary=bank.get_stream(path)
   check(clip.get('ok',false),'original clip '+path)
   if clip.get('ok',false):
    check(clip.stream.mix_rate==22050 and not clip.stream.stereo and clip.stream.format==AudioStreamWAV.FORMAT_16_BITS,'PCM dimensions')
    check(clip.stream.loop_mode==AudioStreamWAV.LOOP_DISABLED,'oneshot PCM')
    var other: Dictionary=bank.get_stream(path)
    check(other.stream!=clip.stream,'independent stream')
 var monitor=Monitor.new()
 root.add_child(monitor)
 check(monitor.load_result.is_empty(),'monitor lazy optionalcache')
 var cleanup: Dictionary=monitor.consume([{'action':'stop_owner','owner':'carA','host_teardown':true}])
 check(cleanup.owner_teardowns==1 and monitor.load_result.is_empty(),'teardown beforeplayno-op')
 var first: Dictionary=event('car+284','Game Data\\sounds\\front end\\newbrick.vag')
 var played: Dictionary=monitor.consume([first])
 check(played.played==1,'actual Car284 playback')
 var player: AudioStreamPlayer=monitor.get_player('carA','car+284')
 check(is_instance_valid(player) and player.playing,'actual audio player started')
 if is_instance_valid(player):
  check(player.stream.loop_mode==AudioStreamWAV.LOOP_DISABLED,'no inventedloop')
  check(player.pitch_scale==1.0 and player.volume_db<0.0,'provenpitch and explicitgainprojection')
 var invalid: Dictionary=first.duplicate()
 invalid.handle='car+28c'
 check(monitor.consume([invalid]).rejected==1,'wronghandlepath rejected')
 var second: Dictionary=event('car+28c','Game Data/sounds/front end/delete.vag')
 check(monitor.consume([second]).played==1,'actual Car28c playback')
 check(monitor.get_player('carA','car+28c')!=player,'separate Carhandles')
 check(monitor.consume([{'action':'stop_owner','owner':'carA','host_teardown':true}]).owner_teardowns==1,'owner cleanup consumed')
 check(not player.playing and not monitor.get_player('carA','car+28c').playing,'all Carowner playback stopped')
 invalid=first.duplicate()
 invalid.first_gain=[]
 check(monitor.consume([invalid]).rejected==1,'invalid gain rejects withoutcrash')
 check(not monitor.snapshot().spatial_gain_pitch_parity_verified,'no hearingparity claim')
 monitor.free()
 # AudioServer retires stopped playback references asynchronously, as in the weapon verifier.
 await create_timer(0.5).timeout
 print('CarFeedbackAudio '+str(checks-failures)+'/'+str(checks))
 quit(0 if failures==0 else 1)
