extends SceneTree
const Map=preload('res://worlds/sandy_track2_map.gd')
var checks: int=0
var failures: int=0
func check(value: bool,label: String)->void:
 checks+=1
 if not value:
  failures+=1
  printerr('FAIL '+label)
func _initialize()->void:
 var map=Map.new()
 check(not map.project_source_point(Vector3.ZERO).get('ok',true),'unloaded rejected')
 var report: Dictionary=map.load_map()
 check(report.get('ok',false),'map cache loads '+str(report.get('error','')))
 if report.get('ok',false):
  check(report.source_marker_records==[203928,203820,203712],'source marker roles')
  check(report.manifest_sha256==Map.MANIFEST_SHA256,'source manifest pin')
  check(report.source_projection_verified and not report.original_hud_layout_verified and not report.original_axes_verified,'source kernel distinct from displayprofile')
  var expected: Array[Vector2]=[Vector2.ZERO,Vector2(0,1),Vector2.ONE]
  for index in range(3):
   var result: Dictionary=map.project_source_point(report.markers[index].source_position)
   check(result.get('ok',false) and result.normalized_position.is_equal_approx(expected[index]),'calibrationcorner '+str(index))
  var p: Vector3=Vector3(272.001678,92.49929,-146.358353)
  var projection: Dictionary=map.project_source_point(p)
  check(projection.ok and projection.normalized_position.x>0.0 and projection.normalized_position.x<1.0,'source start projects inside map')
  p.y+=1000.0
  check(map.project_source_point(p).normalized_position==projection.normalized_position,'XZ ignoresheight')
  var low: Dictionary=map.project_source_point(Vector3(-10000,0,-10000))
  check(low.ok and low.clamped and low.normalized_position==Vector2.ZERO,'negative point clamps')
  var high: Dictionary=map.project_source_point(Vector3(10000,0,10000))
  check(high.ok and high.clamped and high.normalized_position==Vector2.ONE,'positive point clamps')
  check(not map.project_source_point(Vector3(NAN,0,0)).get('ok',true),'invalid rejected')
  check(map.load_map().get('ok',false),'reload stable')
 print('SourceMap '+str(checks-failures)+'/'+str(checks))
 quit(0 if failures==0 else 1)
