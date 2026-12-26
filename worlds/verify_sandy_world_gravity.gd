extends SceneTree
const Gravity=preload('res://worlds/sandy_world_gravity.gd')
var checks: int=0
var failures: int=0
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failures+=1
  printerr('FAIL '+label)
func _initialize()->void:
 var loader=Gravity.new()
 var report: Dictionary=loader.load_gravity()
 check(report.get('ok',false),'load source gravity '+str(report.get('error','')))
 if report.get('ok',false):
  check(report.source_record_offset==101608 and report.source_gravity==-19.0,'actual world properties gravity')
  check(report.manifest_sha256==Gravity.MANIFEST_SHA256,'source manifest provenance')
  check(report.source_force_consumer_verified and not report.source_damping_included and not report.original_units_verified,'component excludes damping/unitparity')
 var step: Dictionary=Gravity.momentum_gravity_step(0,-19,1,1)
 check(step.ok and step.velocity_y==-19.0 and step.momentum_y==-19.0,'exact unitmass sourcecomponent')
 check(Gravity.momentum_gravity_step(0,-19,1,3).force_y==-57.0,'explicit mass multipliesforce')
 check(Gravity.momentum_gravity_step(5,0,1,2).velocity_y==5.0,'diagnostic zero gravity supported')
 check(Gravity.momentum_gravity_step(0,-19,0,2).velocity_y==0.0,'zero timestep supported')
 check(not Gravity.momentum_gravity_step(0,-19,1,0).get('ok',true),'zero mass rejected')
 check(not Gravity.momentum_gravity_step(0,-19,1,-1).get('ok',true),'negative mass rejected')
 check(not Gravity.momentum_gravity_step(0,-19,-1,1).get('ok',true),'negative delta rejected')
 check(not Gravity.momentum_gravity_step(NAN,-19,1,1).get('ok',true),'nonfinite rejected')
 check(not Gravity.momentum_gravity_step(0,-19,1,1e-50).get('ok',true),'mass underflow rejected')
 check(not Gravity.momentum_gravity_step(1e300,-19,1,1).get('ok',true),'float32 overflow rejected')
 check(step.rounding_policy=='REBUILD_NEAREST_EVEN_F32_STORES_X87_PARITY_UNKNOWN','rounding explicit')
 print('SourceGravity '+str(checks-failures)+'/'+str(checks))
 quit(0 if failures==0 else 1)
