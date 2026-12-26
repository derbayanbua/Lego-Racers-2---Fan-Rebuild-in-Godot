# Self-contained procedural race track for the REBUILD splitscreen mode.
#
# This track is INVENTED for the rebuild. It is not derived from, measured
# against, or claimed to resemble any original LEGO Racers 2 course, layout,
# dimension, surface or checkpoint graph. It exists so the splitscreen mode
# can ship in a standalone export WITHOUT any private or original-derived
# asset: everything here is generated from the constants below at runtime.
#
# That independence is deliberate. assets/imported_private/** is excluded
# from exports by project rule, so a splitscreen that depended on the
# synthetic preview terrain could not run outside the editor.
extends Node3D

const SEGMENTS: int = 160
const RADIUS_X: float = 86.0
const RADIUS_Z: float = 62.0
# Gentle radial and vertical waviness so the loop is not a plain ellipse.
# Keep RADIAL_WAVE small: the outer barrier is offset by ROAD_HALF_WIDTH +
# APRON_WIDTH, and if that offset exceeds the local curve radius the offset
# polyline folds over itself, producing stray geometry and stray collision.
const RADIAL_WAVE: float = 0.10
const RADIAL_WAVE_PERIOD: float = 3.0
const HEIGHT_WAVE: float = 2.6
const HEIGHT_WAVE_PERIOD: float = 2.0
const ROAD_HALF_WIDTH: float = 7.5
const WALL_HEIGHT: float = 1.7
const APRON_WIDTH: float = 4.0
const CHECKPOINT_COUNT: int = 8
const CHECKPOINT_RADIUS: float = 9.0
const CHECKPOINT_POST_HEIGHT: float = 4.0
# The grid must sit clear of gate one's trigger sphere, otherwise the cars
# begin inside it and their first crossing is never registered as an entry.
const START_LINE_SETBACK: float = 18.0

var centerline: PackedVector3Array = PackedVector3Array()
var tangents: PackedVector3Array = PackedVector3Array()
var normals: PackedVector3Array = PackedVector3Array()
var checkpoints: Array[Dictionary] = []
var start_transform: Transform3D = Transform3D.IDENTITY
var built: bool = false


func _point(index: int) -> Vector3:
	var angle: float = TAU * float(index % SEGMENTS) / float(SEGMENTS)
	var wave: float = 1.0 + RADIAL_WAVE * sin(angle * RADIAL_WAVE_PERIOD)
	return Vector3(
		cos(angle) * RADIUS_X * wave,
		HEIGHT_WAVE * sin(angle * HEIGHT_WAVE_PERIOD),
		sin(angle) * RADIUS_Z * wave)


func build() -> Dictionary:
	if built:
		return {"ok": true, "error": ""}
	for index: int in range(SEGMENTS):
		centerline.append(_point(index))
	for index: int in range(SEGMENTS):
		var ahead: Vector3 = centerline[(index + 1) % SEGMENTS]
		var behind: Vector3 = centerline[(index - 1 + SEGMENTS) % SEGMENTS]
		var tangent: Vector3 = (ahead - behind)
		if tangent.length() < 0.0001:
			return {"ok": false, "error": "degenerate centreline tangent at %d" % index}
		tangent = tangent.normalized()
		tangents.append(tangent)
		# Lateral axis stays horizontal so the road never rolls over.
		var lateral: Vector3 = Vector3(-tangent.z, 0.0, tangent.x)
		if lateral.length() < 0.0001:
			return {"ok": false, "error": "degenerate lateral axis at %d" % index}
		normals.append(lateral.normalized())
	var offsets: Dictionary = _validate_offsets()
	if not offsets.get("ok", false):
		return offsets
	var surface: Dictionary = _build_surface()
	if not surface.get("ok", false):
		return surface
	_build_checkpoints()
	_build_lighting()
	var tangent0: Vector3 = tangents[0]
	# Start behind gate one, facing along the loop.
	start_transform = Transform3D(Basis.looking_at(tangent0, Vector3.UP), centerline[0] - tangent0 * START_LINE_SETBACK + Vector3.UP * 1.0)
	built = true
	return {"ok": true, "error": "", "segments": SEGMENTS, "checkpoints": checkpoints.size(),
		"min_offset_advance": offsets.min_advance, "synthetic": true, "original_derived": false}


# An offset polyline folds over itself where the offset distance exceeds the
# local curve radius. The fold shows up as an outer edge step that runs
# AGAINST the centreline tangent, and it produces both stray triangles and
# stray collision inside the track. Reject it instead of shipping it.
func _validate_offsets() -> Dictionary:
	var reach: float = ROAD_HALF_WIDTH + APRON_WIDTH
	var min_advance: float = INF
	for index: int in range(SEGMENTS):
		var next: int = (index + 1) % SEGMENTS
		for side: float in [1.0, -1.0]:
			var here: Vector3 = centerline[index] + normals[index] * reach * side
			var ahead: Vector3 = centerline[next] + normals[next] * reach * side
			var advance: float = (ahead - here).dot(tangents[index])
			min_advance = minf(min_advance, advance)
	if min_advance <= 0.0:
		return {"ok": false, "error": "track offset folds over itself (min advance %.4f); reduce RADIAL_WAVE or APRON_WIDTH" % min_advance}
	return {"ok": true, "error": "", "min_advance": min_advance}


func _build_surface() -> Dictionary:
	var road := PackedVector3Array()
	var road_uv := PackedVector2Array()
	var apron := PackedVector3Array()
	var walls := PackedVector3Array()
	var collision := PackedVector3Array()
	for index: int in range(SEGMENTS):
		var next: int = (index + 1) % SEGMENTS
		var a: Vector3 = centerline[index]
		var b: Vector3 = centerline[next]
		var na: Vector3 = normals[index]
		var nb: Vector3 = normals[next]
		var al: Vector3 = a + na * ROAD_HALF_WIDTH
		var ar: Vector3 = a - na * ROAD_HALF_WIDTH
		var bl: Vector3 = b + nb * ROAD_HALF_WIDTH
		var br: Vector3 = b - nb * ROAD_HALF_WIDTH
		_quad(road, ar, al, bl, br)
		var v0: float = float(index) / float(SEGMENTS) * float(SEGMENTS) * 0.5
		var v1: float = float(index + 1) / float(SEGMENTS) * float(SEGMENTS) * 0.5
		road_uv.append_array(PackedVector2Array([
			Vector2(0.0, v0), Vector2(1.0, v0), Vector2(1.0, v1),
			Vector2(0.0, v0), Vector2(1.0, v1), Vector2(0.0, v1)]))
		_quad(collision, ar, al, bl, br)
		# Flat apron outside the road so a car that clips the wall base
		# still has ground under it instead of falling out of the world.
		var al2: Vector3 = a + na * (ROAD_HALF_WIDTH + APRON_WIDTH)
		var ar2: Vector3 = a - na * (ROAD_HALF_WIDTH + APRON_WIDTH)
		var bl2: Vector3 = b + nb * (ROAD_HALF_WIDTH + APRON_WIDTH)
		var br2: Vector3 = b - nb * (ROAD_HALF_WIDTH + APRON_WIDTH)
		_quad(apron, al, al2, bl2, bl)
		_quad(apron, ar2, ar, br, br2)
		_quad(collision, al, al2, bl2, bl)
		_quad(collision, ar2, ar, br, br2)
		# Barriers on the outer apron edge keep players on the circuit.
		var up: Vector3 = Vector3.UP * WALL_HEIGHT
		_quad(walls, al2, al2 + up, bl2 + up, bl2)
		_quad(walls, bl2, bl2 + up, al2 + up, al2)
		_quad(walls, ar2, ar2 + up, br2 + up, br2)
		_quad(walls, br2, br2 + up, ar2 + up, ar2)
		_quad(collision, al2, al2 + up, bl2 + up, bl2)
		_quad(collision, ar2, ar2 + up, br2 + up, br2)
	if road.is_empty() or collision.is_empty():
		return {"ok": false, "error": "track surface generated no geometry"}
	_add_ground()
	_add_mesh(road, road_uv, Color(0.26, 0.28, 0.33), "RoadSurface")
	_add_mesh(apron, PackedVector2Array(), Color(0.33, 0.52, 0.30), "Apron")
	_add_mesh(walls, PackedVector2Array(), Color(0.72, 0.33, 0.30), "Barriers")
	var body := StaticBody3D.new()
	body.name = "TrackCollision"
	body.collision_layer = 1
	body.collision_mask = 1
	add_child(body)
	var shape := CollisionShape3D.new()
	var concave := ConcavePolygonShape3D.new()
	# Two-sided on purpose. One-sided faces are culled by winding, and a car
	# that ends up under the road or outside a barrier would fall out of the
	# world instead of being pushed back onto the circuit.
	concave.backface_collision = true
	concave.set_faces(collision)
	shape.shape = concave
	body.add_child(shape)
	return {"ok": true, "error": ""}


# Visual only, and well below the circuit: it gives the horizon something to
# meet so the track does not appear to float in a void. No collider, so it can
# never interfere with driving.
func _add_ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(900.0, 900.0)
	var instance := MeshInstance3D.new()
	instance.name = "GroundBackdrop"
	instance.mesh = plane
	instance.position = Vector3(0.0, -6.0, 0.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.22, 0.36, 0.22)
	instance.material_override = material
	add_child(instance)


func _quad(into: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	into.append(a)
	into.append(b)
	into.append(c)
	into.append(a)
	into.append(c)
	into.append(d)


func _add_mesh(vertices: PackedVector3Array, uvs: PackedVector2Array, colour: Color, node_name: String) -> void:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	if not uvs.is_empty() and uvs.size() == vertices.size():
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	instance.material_override = material
	add_child(instance)


func _build_checkpoints() -> void:
	var stride: int = SEGMENTS / CHECKPOINT_COUNT
	for gate: int in range(CHECKPOINT_COUNT):
		var index: int = gate * stride
		var position: Vector3 = centerline[index]
		checkpoints.append({
			"id": "splitscreen_gate_%d" % gate,
			"synthetic": true,
			"original_derived": false,
			"index": index,
			"position": position + Vector3.UP * 1.25,
			"ground_position": position,
			"plane_normal": tangents[index],
			"lateral": normals[index],
			"width": ROAD_HALF_WIDTH * 2.0,
			"height": CHECKPOINT_POST_HEIGHT,
			"radius": CHECKPOINT_RADIUS,
		})


func _build_lighting() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "TrackSun"
	sun.light_energy = 1.1
	sun.rotation_degrees = Vector3(-52.0, -34.0, 0.0)
	add_child(sun)


# Lateral start slots on the grid, centred on the road, behind gate zero.
func spawn_transform_for(slot: int, slot_count: int, spacing: float) -> Transform3D:
	var lateral: Vector3 = normals[0]
	# Side by side on one row: every player gets the same run to gate one.
	var offset: float = (float(slot) - float(slot_count - 1) * 0.5) * spacing
	return Transform3D(start_transform.basis, start_transform.origin + lateral * offset)
