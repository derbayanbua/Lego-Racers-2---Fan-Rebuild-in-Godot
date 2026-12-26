extends SceneTree
const Fixture = preload('res://worlds/item_effect_fixture.gd')
var _checks: int = 0
var _failures: int = 0

func _initialize() -> void:
 call_deferred('_run')

func _check(condition: bool, message: String) -> void:
 _checks += 1
 if not condition:
  _failures += 1
  push_error(message)

func _run() -> void:
 var fixture = Fixture.new()
 root.add_child(fixture)
 _check(not fixture.update_receiver_feedback({'durability': 1.0, 'gate_19c': 0.0}).ok, 'Unconfigured fixture rejects feedback')
 _check(fixture.target_position() == Vector3.ZERO, 'Empty fixture has no target')
 var origin: Vector3 = Vector3(100, 12, -20)
 var report: Dictionary = fixture.configure_fixture(origin)
 _check(report.ok and report.test_fixture and not report.original_object_verified, 'Explicit fixture provenance')
 _check(fixture.get_child_count() == 1, 'Exactly one fixture root')
 _check(fixture.target_position() == origin + Fixture.TARGET_OFFSET, 'Target follows parent-local origin')
 _check(report.pickup_position == origin + Fixture.PICKUP_OFFSET, 'Pickup follows parent-local origin')
 var owned: Node3D = fixture.get_child(0)
 _check(owned.get_child_count() == 5, 'Two meshes and three labels')
 _check(owned.find_children('*', 'CollisionObject3D', true, false).is_empty(), 'Fixture creates no collider or area')
 _check(owned.get_node('TestFixtureLabel').text.contains('TESTFIXTURE'), 'Fixture visibly identified')
 _check(not fixture.configure_fixture(Vector3(INF, 0, 0)).ok, 'Nonfinite origin rejected')
 _check(fixture.get_child(0) == owned, 'Invalid configuration preserves existing fixture')
 for i in range(3):
  var next_origin: Vector3 = origin + Vector3(i, 0, 0)
  _check(fixture.configure_fixture(next_origin).ok and fixture.get_child_count() == 1, 'Reload does not duplicate geometry')
  _check(fixture.target_position() == next_origin + Fixture.TARGET_OFFSET, 'Reload updates target position')
 fixture.clear_fixture()
 fixture.clear_fixture()
 _check(fixture.get_child_count() == 0 and fixture.target_position() == Vector3.ZERO, 'Repeated clear is safe and removes fixture')
 _check(fixture.configure_fixture(Vector3.ZERO).ok, 'Configure works after clear')
 var target_ground: Vector3 = origin + Vector3(0, 20, -8)
 var pickup_ground: Vector3 = origin + Vector3(2, -10, -3)
 var grounded: Dictionary = fixture.configure_grounded_fixture(origin, target_ground, pickup_ground)
 _check(grounded.ok and grounded.grounded_fixture, 'Grounded fixture setup accepted')
 _check(grounded.target_position.is_equal_approx(target_ground + Vector3.UP), 'Target bottom rests on supplied ground')
 _check(grounded.pickup_position.is_equal_approx(pickup_ground + Vector3.UP * 0.55), 'Pickup bottom clears supplied ground by .1')
 _check(fixture.target_position() == grounded.target_position, 'Target API agrees with grounded report')
 var grounded_root: Node3D = fixture.get_child(0)
 var target_node: Node3D = grounded_root.get_node('TestTarget')
 var pickup_node: Node3D = grounded_root.get_node('TestPickupMarker')
 _check((grounded_root.position + target_node.position).is_equal_approx(grounded.target_position), 'Target mesh agrees with runtime position')
 _check((grounded_root.position + pickup_node.position).is_equal_approx(grounded.pickup_position), 'Pickup mesh agrees with runtime position')
 _check(grounded_root.get_node('TestTargetLabel').position.y > target_node.position.y + 1, 'Target label follows elevated target')
 for bad in [Vector3(INF, 0, 0), target_ground + Vector3(1, 0, 0)]:
  _check(not fixture.configure_grounded_fixture(origin, bad, pickup_ground).ok, 'Invalid ground sample rejected')
  _check(fixture.get_child_count() == 1 and fixture.get_child(0) == grounded_root and fixture.target_position() == grounded.target_position, 'Rejected sample preserves old geometry and target')
 _check(not fixture.configure_grounded_fixture(origin, target_ground, Vector3(0, NAN, 0)).ok, 'Invalid pickup ground rejected')
 _check(fixture.get_child(0) == grounded_root, 'Invalid pickup preserves fixture')
 _check(fixture.configure_grounded_fixture(origin, target_ground, pickup_ground).ok and fixture.get_child_count() == 1, 'Grounded reload does not duplicate geometry')
 _check(fixture.configure_fixture(origin).ok and fixture.target_position() == origin + Fixture.TARGET_OFFSET, 'Legacy configuration restores original offsets')
 var display_state: Dictionary = {'durability': 0.75, 'gate_19c': 2.0}
 var before_state: Dictionary = display_state.duplicate(true)
 var feedback: Dictionary = fixture.update_receiver_feedback(display_state)
 _check(feedback.ok and feedback.gate_active and not feedback.original_feedback_verified, 'Receiver feedback explicitly diagnostic')
 _check(display_state == before_state, 'Feedback does not mutate receiver state')
 var display_root: Node3D = fixture.get_child(0)
 var display_label: Label3D = display_root.get_node('TestTargetLabel')
 var display_target: MeshInstance3D = display_root.get_node('TestTarget')
 _check(display_label.text.contains('0.750000') and display_label.text.contains('2.000 (aktiv)') and display_label.text.contains('REBUILD-DIAGNOSE'), 'Label shows scalar and active gate')
 _check(display_target.material_override.albedo_color.is_equal_approx(Color(1, 0.8, 0.15)), 'Active gate gets diagnostic gold')
 var previous_text: String = display_label.text
 for invalid: Dictionary in [{}, {'durability': -1.0, 'gate_19c': 0.0}, {'durability': NAN, 'gate_19c': 0.0}, {'durability': 1.0, 'gate_19c': 'bad'}]:
  _check(not fixture.update_receiver_feedback(invalid).ok and display_label.text == previous_text, 'Invalid feedback preserves visible state')
 _check(fixture.update_receiver_feedback({'durability': 1.0, 'gate_19c': 0.0}).ok and display_label.text.contains('offen'), 'Reset state restores open gate label')
 _check(display_target.material_override.albedo_color.is_equal_approx(Color(1, 0.25, 0.15)), 'Open gate restores diagnostic red')
 _check(fixture.configure_fixture(origin).ok and fixture.get_child(0).get_node('TestTargetLabel').text == 'TESTZIEL', 'Reload clears previous receiver display')
 fixture.clear_fixture()
 _check(fixture.target_position() == Vector3.ZERO and fixture.get_child_count() == 0, 'Grounded/legacy clear removes geometry and target')
 _check(not fixture.update_receiver_feedback({'durability': 1.0, 'gate_19c': 0.0}).ok, 'Cleared fixture rejects feedback without mutation')
 fixture.queue_free()
 await process_frame
 print('ITEM_EFFECT_FIXTURE: %d/%d checks, %d failures' % [_checks - _failures, _checks, _failures])
 quit(0 if _failures == 0 else 1)
