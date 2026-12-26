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
 check(not loader.recover_hazard_contact(Vector3.ZERO).get('ok',true),'unloaded recovery rejected')
 var report: Dictionary=loader.load_hazards()
 check(report.get('ok',false),'v2 hazards load: '+str(report.get('error','')))
 if report.get('ok',false):
  var point: Vector3=report.hazards[0].center
  check(report.source_receiver_identity_verified and report.source_receiver_class=='cCarAIObject' and report.source_receiver_entry=='004586b0','actual source receiver identity')
  check(not report.original_respawn_verified and not report.dynamic_anchor_tracking,'restricted profile metadata')
  check(not loader.recover_hazard_contact(point).get('ok',true),'missing explicit initial pose rejected')
  check(loader.configure_initial_recovery(Vector3(0,200,0),Quaternion.IDENTITY).get('ok',false),'explicit Rebuild initial anchor')
  var result: Dictionary=loader.recover_hazard_contact(point)
  check(result.get('ok',false) and result.get('accepted',false),'source hazard accepts recovery')
  check(result.source_position==Vector3(0,202,0),'source2unit lift')
  check(result.source_quaternion==Quaternion.IDENTITY,'initial quaternion preserved')
  check(result.raised and not result.from_fallback and not result.target_still_hazard,'safe primary branch')
  check(result.profile==Hazards.RECOVERY_PROFILE and not result.dynamic_anchor_tracking,'initial-only profile exposed')
  check(not loader.configure_initial_recovery(Vector3(NAN,0,0),Quaternion.IDENTITY).get('ok',true),'invalid pose rejected')
  check(loader.recover_hazard_contact(point).source_position==Vector3(0,202,0),'invalid configure preserves prior anchor')
  check(not loader.recover_hazard_contact(Vector3(0,100000,0)).get('accepted',true),'no contact no recovery')
  var below: Vector3=point-Vector3(0,6,0)
  check(loader.configure_initial_recovery(below,Quaternion.IDENTITY).get('ok',false),'configure outside below source box')
  var raised_hit: Dictionary=loader.recover_hazard_contact(point)
  check(raised_hit.raise_rejected and not raised_hit.raised,'raised target inside hazard cancels source lift')
  check(raised_hit.source_position==below and not raised_hit.target_still_hazard,'cancel lift keeps safe original candidate')
  check(loader.configure_initial_recovery(point,Quaternion.IDENTITY).get('ok',false),'source initialization permits explicit unsafe anchor')
  var unsafe: Dictionary=loader.recover_hazard_contact(point)
  check(unsafe.from_fallback and unsafe.target_still_hazard and not unsafe.raised,'unsafe initial fallback faithfully reported without invented safe-spawn search')
  check(loader.load_hazards().get('ok',false),'reload source data')
  check(loader.recover_hazard_contact(point).from_fallback,'reload retains configured initial controller snapshot')
 print('Sandy Track2 initial hazard recovery %d/%d PASS'%[checks-failures,checks])
 quit(0 if failures==0 else 1)
