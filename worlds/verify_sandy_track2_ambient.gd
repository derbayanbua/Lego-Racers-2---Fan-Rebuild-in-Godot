extends SceneTree
const Ambient=preload('res://worlds/sandy_track2_ambient.gd')
var checks: int=0
var failures: int=0
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failures+=1
  printerr('FAIL '+label)
func _initialize()->void:
 var loader=Ambient.new()
 var report: Dictionary=loader.load_light()
 check(report.get('ok',false),'original Track2 ambient cache loads: '+str(report.get('error','')))
 if report.get('ok',false):
  check(report.source_record_offset==142652,'selected exact original ambient object')
  check(int(report.source_rgba_bytes[0])==220 and int(report.source_rgba_bytes[1])==129 and int(report.source_rgba_bytes[2])==181 and int(report.source_rgba_bytes[3])==0,'source RGBA bytes retained')
  check(report.source_rgb.is_equal_approx(Color(0.8627451658248901,0.5058823823928833,0.7098039388656616,1.0)),'source f32 RGB preserved without alpha disable')
  check(report.source_activation_verified and not report.original_shading_verified,'activation verified, shading parity not claimed')
  check(report.manifest_sha256==Ambient.MANIFEST_SHA256,'runtime exposes source manifest pin')
  var again: Dictionary=loader.load_light()
  check(again.get('ok',false) and again.source_rgb==report.source_rgb,'reload deterministic')
 var old: String=OS.get_environment('LEGO_RACERS2_WORLD_CACHE')
 OS.set_environment('LEGO_RACERS2_WORLD_CACHE','relative-invalid-cache')
 var missing: Dictionary=loader.load_light()
 check(not missing.get('ok',true),'invalid optional external cache rejected cleanly')
 OS.set_environment('LEGO_RACERS2_WORLD_CACHE',old)
 check(loader.load_light().get('ok',false),'restore loads original cache')
 print('Sandy Track2 source ambient %d/%d PASS'%[checks-failures,checks])
 quit(0 if failures==0 else 1)
