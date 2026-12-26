extends SceneTree
const SourceLights=preload('res://worlds/sandy_track2_directional.gd')
var checks: int=0
var failures: int=0
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failures+=1
  printerr('FAIL '+label)
func _initialize()->void:
 var loader=SourceLights.new()
 var report: Dictionary=loader.load_lights()
 check(report.get('ok',false),'source lights load: '+str(report.get('error','')))
 if report.get('ok',false):
  check(report.lights.size()==2,'two active source directional objects')
  check(report.manifest_sha256==SourceLights.MANIFEST_SHA256,'source manifest pin exposed')
  check(report.source_activation_verified and not report.original_axes_verified and not report.original_shading_verified,'source selection separated from Rebuild projection')
  for index in range(2):
   var entry: Dictionary=report.lights[index]
   check(entry.record_offset==[140024,140172][index],'exact source record')
   check(entry.enabled,'source enable bit gate')
   check(absf(entry.source_direction.length()-1.0)<0.000001,'source ray normalized')
   check(entry.source_diffuse.a==1.0 and entry.source_diffuse_rgba_f32[3]==0.0,'source alpha retained without disabling RGB')
   var basis: Basis=Basis.looking_at(entry.source_direction,Vector3.UP)
   check((-basis.z).is_equal_approx(entry.source_direction),'explicit identityXYZ projection aims Godot negativeZ along source ray')
  check(loader.load_lights().get('ok',false),'reload')
 var old: String=OS.get_environment('LEGO_RACERS2_WORLD_CACHE')
 OS.set_environment('LEGO_RACERS2_WORLD_CACHE','relative-invalid-cache')
 var missing: Dictionary=loader.load_lights()
 check(not missing.get('ok',true) and missing.get('lights',[]).is_empty(),'missing optional cache cleanly returns no lights')
 OS.set_environment('LEGO_RACERS2_WORLD_CACHE',old)
 check(loader.load_lights().get('ok',false),'restored cache')
 print('Sandy Track2 directional %d/%d PASS'%[checks-failures,checks])
 quit(0 if failures==0 else 1)
