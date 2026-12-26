extends SceneTree
const Starts=preload('res://worlds/sandy_track2_starts.gd')
var checks: int=0
var failures: int=0
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failures+=1
  printerr('FAIL '+label)
func _initialize()->void:
 var loader=Starts.new()
 var report: Dictionary=loader.load_start_pose()
 check(report.get('ok',false),'load source start: '+str(report.get('error','')))
 if report.get('ok',false):
  check(report.slot==1 and report.source_record_offset==72032,'explicit defaultslot1 exactrecord')
  check(report.source_position==Vector3(272.0016784667969,92.4992904663086,-146.3583526611328),'exact source position unsnapped')
  check(report.source_quaternion==Quaternion(0,-0.7242470979690552,0,0.6895405650138855),'exact source quaternion unnormalized')
  check(report.manifest_sha256==Starts.MANIFEST_SHA256,'manifest provenance')
  check(report.source_pose_consumer_verified and not report.original_axes_verified and not report.original_grid_assignment_verified,'source pose separate from host policies')
  check(report.excluded_player_type2_y_offset==10.0,'special type2 offset explicitly excluded')
  for slot in range(1,9):
   var selected: Dictionary=loader.load_start_pose(slot)
   check(selected.get('ok',false) and selected.source_record_offset==72032+(slot-1)*120,'exact originalslot '+str(slot))
 check(not loader.load_start_pose(0).get('ok',true),'invalid lowslot rejected')
 check(not loader.load_start_pose(9).get('ok',true),'invalid highslot rejected')
 var restore: Dictionary=loader.load_start_pose(1)
 check(restore.get('ok',false),'invalid calls do not poison later load')
 print('SourceStarts '+str(checks-failures)+'/'+str(checks))
 quit(0 if failures==0 else 1)
