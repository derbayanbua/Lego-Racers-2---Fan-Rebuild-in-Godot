extends SceneTree
const Profile=preload('res://assets/source_race_timer_profile.gd')
var checks: int=0
var failures: int=0
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failures+=1
  printerr('FAIL '+label)
func _initialize()->void:
 for row in [[0,0,1],[1,1,1],[2,2,2],[3,3,2],[8,8,5],[9,9,5],[10,9,5],[2147483647,9,5]]:
  var result: Dictionary=Profile.profile_for_lap_limit(row[0])
  check(result.get('ok',false),'accept '+str(row[0]))
  check(result.get('history_capacity')==row[1] and result.get('best_capacity')==row[2],'sourcecaps '+str(row[0]))
 for invalid in [-1,-2147483648,2147483648,1.0,true,'1',null]:
  check(not Profile.profile_for_lap_limit(invalid).get('ok',true),'reject invalid '+str(invalid))
 var one: Dictionary=Profile.profile_for_lap_limit(1)
 check(one.source_capacity_formula_verified and not one.original_lap_default_verified,'sourceformula does not infer lapdefault')
 check(one.source_capacity_entry=='004bc634','actual producer provenance')
 print('SourceTimerProfile '+str(checks-failures)+'/'+str(checks))
 quit(0 if failures==0 else 1)
