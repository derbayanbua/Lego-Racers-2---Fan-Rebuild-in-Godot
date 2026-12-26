extends SceneTree
const Hazards=preload('res://worlds/sandy_track2_hazards.gd')
var checks: int=0
var failures: int=0
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failures+=1
  printerr('FAIL '+label)
func _initialize()->void:
 var loader=Hazards.new()
 check(not loader.query_source_point(Vector3.ZERO).get('ok',true),'query before load rejected')
 var report: Dictionary=loader.load_hazards()
 check(report.get('ok',false),'source hazards load: '+str(report.get('error','')))
 if report.get('ok',false):
  check(report.hazards.size()==8,'seven boxes plus sphere')
  check(report.manifest_sha256==Hazards.MANIFEST_SHA256,'source manifest pin')
  for entry in report.hazards:
   var contact: Dictionary=loader.query_source_point(entry.center)
   check(contact.get('hit',false) and int(entry.record_offset) in contact.matching_record_offsets,'source center produces exact original contact')
  var first: Dictionary=report.hazards[0]
  check(not loader.query_source_point(first.center+Vector3(0,5,0)).hit,'box face excluded')
  var sphere: Dictionary=report.hazards[7]
  check(not loader.query_source_point(sphere.center+Vector3(10,0,0)).hit,'sphere radius excluded')
  check(not loader.query_source_point(Vector3(0,100000,0)).hit,'outside source volumes')
  var hit: Dictionary=loader.query_source_point(first.center)
  check(hit.source_event=='SOURCE_VCALL60_REQUEST' and hit.source_receiver_identity_verified and not hit.original_respawn_verified,'identified source dispatch without full respawn parity')
  check(not loader.query_source_point(Vector3(NAN,0,0)).get('ok',true),'nonfinite point rejected')
  var old: String=OS.get_environment('LEGO_RACERS2_WORLD_CACHE')
  OS.set_environment('LEGO_RACERS2_WORLD_CACHE','relative-invalid-cache')
  check(not loader.load_hazards().get('ok',true),'optional missing cache rejected')
  check(loader.query_source_point(first.center).hit,'rejected reload preserves prior validated query')
  OS.set_environment('LEGO_RACERS2_WORLD_CACHE',old)
  check(loader.load_hazards().get('ok',false),'valid reload')
 print('Sandy Track2 hazards %d/%d PASS'%[checks-failures,checks])
 quit(0 if failures==0 else 1)
