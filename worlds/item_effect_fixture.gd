extends Node3D
# [D] Explicit rebuild test geometry; these are not original objects or placements.
# The shared gameplay item runtime owns pickup/effect rules. No physics bodies here.
const TARGET_OFFSET: Vector3 = Vector3(0, 1, -8)
const PICKUP_OFFSET: Vector3 = Vector3(2, 1, -3)
var _fixture_root: Node3D
var _fixture_origin: Vector3 = Vector3.ZERO
var _target_center: Vector3 = Vector3.ZERO
var _configured: bool = false

func configure_fixture(origin: Vector3) -> Dictionary:
 if not origin.is_finite():
  return {'ok': false, 'error': 'Nonfinite fixture origin'}
 return _configure_centers(origin, origin + TARGET_OFFSET, origin + PICKUP_OFFSET, false)

func configure_grounded_fixture(origin: Vector3, target_ground: Vector3, pickup_ground: Vector3) -> Dictionary:
 # The caller samples its existing terrain in fixture-local coordinates.
 # [D] Box half-height 1; sphere radius .45 plus .1 clearance. No original placement claim.
 if not origin.is_finite() or not target_ground.is_finite() or not pickup_ground.is_finite():
  return {'ok': false, 'error': 'Nonfinite fixture ground position'}
 var target_xz: Vector2 = Vector2(origin.x + TARGET_OFFSET.x, origin.z + TARGET_OFFSET.z)
 var pickup_xz: Vector2 = Vector2(origin.x + PICKUP_OFFSET.x, origin.z + PICKUP_OFFSET.z)
 if not target_xz.is_equal_approx(Vector2(target_ground.x, target_ground.z)) or not pickup_xz.is_equal_approx(Vector2(pickup_ground.x, pickup_ground.z)):
  return {'ok': false, 'error': 'Fixture ground sample XZ differs from requested offset'}
 return _configure_centers(origin, target_ground + Vector3.UP, pickup_ground + Vector3.UP * 0.55, true)

func _configure_centers(origin: Vector3, target_center: Vector3, pickup_center: Vector3, grounded: bool) -> Dictionary:
 if not target_center.is_finite() or not pickup_center.is_finite():
  return {'ok': false, 'error': 'Nonfinite fixture center'}
 clear_fixture()
 _fixture_origin = origin
 _target_center = target_center
 _fixture_root = Node3D.new()
 _fixture_root.name = 'ExplicitItemTestFixture'
 _fixture_root.set_meta('original_object_verified', false)
 _fixture_root.position = origin
 add_child(_fixture_root)
 var target: MeshInstance3D = MeshInstance3D.new()
 target.name = 'TestTarget'
 var target_mesh: BoxMesh = BoxMesh.new()
 target_mesh.size = Vector3(1.5, 2, 1.5)
 target.mesh = target_mesh
 target.position = target_center - origin
 target.material_override = _material(Color(1, 0.25, 0.15))
 _fixture_root.add_child(target)
 var pickup: MeshInstance3D = MeshInstance3D.new()
 pickup.name = 'TestPickupMarker'
 var pickup_mesh: SphereMesh = SphereMesh.new()
 pickup_mesh.radius = 0.45
 pickup_mesh.height = 0.9
 pickup.mesh = pickup_mesh
 pickup.position = pickup_center - origin
 pickup.material_override = _material(Color(0.15, 0.85, 1))
 _fixture_root.add_child(pickup)
 _label('TestFixtureLabel', 'ITEM TESTFIXTURE\nRebuild-Diagnosegeometrie', Vector3(0, maxf(target_center.y, pickup_center.y) - origin.y + 3, -5) if grounded else Vector3(0, 4, -5))
 _label('TestTargetLabel', 'TESTZIEL', target.position + Vector3(0, 1.6, 0))
 _label('TestPickupLabel', 'TEST-PICKUP', pickup.position + Vector3(0, 1, 0))
 _configured = true
 return {'ok': true, 'error': '', 'target_position': target_position(), 'pickup_position': pickup_center, 'coordinate_space': 'fixture_parent_local', 'original_object_verified': false, 'test_fixture': true, 'grounded_fixture': grounded}

func target_position() -> Vector3:
 # Same parent-local coordinates as configure_fixture; valid after successful setup.
 return _target_center if _configured else Vector3.ZERO

func update_receiver_feedback(state: Dictionary) -> Dictionary:
 # [D] Pure diagnostic display of the existing receiver projection. Colors and
 # labels are rebuild presentation choices, not original hit feedback/assets.
 if not _configured or not is_instance_valid(_fixture_root):
  return {'ok': false, 'error': 'Fixture not configured'}
 for key: String in ['durability', 'gate_19c']:
  if not state.has(key) or (typeof(state[key]) != TYPE_FLOAT and typeof(state[key]) != TYPE_INT) or not is_finite(float(state[key])):
   return {'ok': false, 'error': 'Invalid receiver display state'}
 if float(state.durability) < 0:
  return {'ok': false, 'error': 'Invalid receiver scalar'}
 var target: MeshInstance3D = _fixture_root.get_node('TestTarget')
 var label: Label3D = _fixture_root.get_node('TestTargetLabel')
 var gate_active: bool = float(state.gate_19c) > 0.0
 label.text = 'TESTZIEL / REBUILD-DIAGNOSE\nSkalar: %.6f\nReceiver-Gate: %.3f (%s)' % [float(state.durability), float(state.gate_19c), 'aktiv' if gate_active else 'offen']
 var material: StandardMaterial3D = target.material_override
 material.albedo_color = Color(1, 0.8, 0.15) if gate_active else Color(1, 0.25, 0.15)
 return {'ok': true, 'error': '', 'durability': float(state.durability), 'gate_19c': float(state.gate_19c), 'gate_active': gate_active, 'test_fixture': true, 'original_feedback_verified': false}

func clear_fixture() -> void:
 _configured = false
 _fixture_origin = Vector3.ZERO
 _target_center = Vector3.ZERO
 if is_instance_valid(_fixture_root):
  if _fixture_root.get_parent() == self:
   remove_child(_fixture_root)
  _fixture_root.queue_free()
 _fixture_root = null

func _material(color: Color) -> StandardMaterial3D:
 var material: StandardMaterial3D = StandardMaterial3D.new()
 material.albedo_color = color
 material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
 return material

func _label(label_name: String, text: String, at: Vector3) -> void:
 var label: Label3D = Label3D.new()
 label.name = label_name
 label.text = text
 label.position = at
 label.font_size = 40
 label.pixel_size = 0.008
 label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
 label.no_depth_test = true
 _fixture_root.add_child(label)
