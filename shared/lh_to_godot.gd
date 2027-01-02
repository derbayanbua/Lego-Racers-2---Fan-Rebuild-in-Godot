# Axis conversion raw original data -> Godot, applied exactly once in game code.
#
# Evidence (analysis e18a6d9, world-terrains-v1/index.json
# axes_units.handedness_for_rendering): the original projection FUN_004de2e0
# is D3DXMatrixPerspectiveLH with CULLMODE CCW, i.e. the original world is
# LEFT-handed with +Y up. Godot is right-handed. All bundles stay raw; every
# load site converts with these helpers:
#  - positions, normals, directions: (x, y, z) -> (x, y, -z)  (S = diag(1,1,-1))
#  - quaternions: (x, y, z, w) -> (-x, -y, z, w)
#  - rotation/basis matrices: M' = S * M * S
#  - triangle winding reversed (a mirror turns CCW into CW)
#  - checkpoint polygons: vertex order reversed (the kernel's half-space test
#    uses cross products, whose sign flips under a mirror)
#  - UVs unchanged.
# S is its own inverse, so the same functions map Godot back to raw.
extends RefCounted

const S := Basis(Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1))
const MARK := "_godot_axes"
const ModelMaterial = preload("res://shared/model_material.gd")


static func pos(v: Vector3) -> Vector3:
	return Vector3(v.x, v.y, -v.z)


static func vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), -float(a[2]))


static func arr(a: Array) -> Array:
	return [float(a[0]), float(a[1]), -float(a[2])]


static func quat(q: Quaternion) -> Quaternion:
	return Quaternion(-q.x, -q.y, q.z, q.w)


static func quat_arr(a: Array) -> Array:
	return [-float(a[0]), -float(a[1]), float(a[2]), float(a[3])]


static func basis(b: Basis) -> Basis:
	return S * b * S


static func xform(t: Transform3D) -> Transform3D:
	return Transform3D(basis(t.basis), pos(t.origin))


# Row-major 3x3 (element r,c at r*3+c): S*M*S negates (0,2),(1,2),(2,0),(2,1).
static func matrix9(m: Array) -> Array:
	var out: Array = []
	for i: int in range(9):
		var r: int = i / 3
		var c: int = i % 3
		out.append(-float(m[i]) if (r == 2) != (c == 2) else float(m[i]))
	return out


# Checkpoint polygon: converted vertices in reversed order.
static func polygon(vertices: Array) -> Array:
	var out: Array = []
	for i: int in range(vertices.size() - 1, -1, -1):
		out.append(arr(vertices[i]))
	return out


static func reverse_triangles(indices: PackedInt32Array) -> PackedInt32Array:
	var out := indices.duplicate()
	for i: int in range(0, out.size() - 2, 3):
		out[i + 1] = indices[i + 2]
		out[i + 2] = indices[i + 1]
	return out


static func points(values: PackedVector3Array) -> PackedVector3Array:
	var out := values.duplicate()
	for i: int in range(out.size()):
		out[i] = Vector3(out[i].x, out[i].y, -out[i].z)
	return out


# --- JSON data --------------------------------------------------------------

static func _is_vec(v: Variant, n: int) -> bool:
	if not v is Array or v.size() != n:
		return false
	for x: Variant in v:
		if typeof(x) != TYPE_INT and typeof(x) != TYPE_FLOAT:
			return false
	return true


# World objects data (objects.json): every position/forward/up/direction
# vector, quaternion and 3x3 matrix, recursively. Returns the same dictionary,
# marked so it is never converted twice.
static func objects_data(data: Dictionary) -> Dictionary:
	if data.get(MARK, false):
		return data
	_convert_value(data)
	data[MARK] = true
	return data


const VECTOR_KEYS := ["position", "forward", "up", "direction", "normal", "centre", "center"]


static func _convert_value(value: Variant) -> void:
	if value is Dictionary:
		for key: Variant in value.keys():
			var item: Variant = value[key]
			if VECTOR_KEYS.has(key) and _is_vec(item, 3):
				value[key] = arr(item)
			elif key == "quaternion" and _is_vec(item, 4):
				value[key] = quat_arr(item)
			elif key == "matrix" and _is_vec(item, 9):
				value[key] = matrix9(item)
			else:
				_convert_value(item)
	elif value is Array:
		for item: Variant in value:
			if item is Dictionary or item is Array:
				_convert_value(item)


static func load_objects(path: String) -> Variant:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Dictionary:
		objects_data(data)
	return data


# Checkpoint group (sandy-checkpoints-v1 group or decoded WRL group).
static func checkpoint_group(group: Dictionary) -> Dictionary:
	if group.get(MARK, false):
		return group
	for node: Dictionary in group.get("nodes", []):
		for key: String in ["preview_position", "preview_plane_point", "preview_plane_normal"]:
			if _is_vec(node.get(key), 3):
				node[key] = arr(node[key])
		if node.get("preview_vertices") is Array:
			node["preview_vertices"] = polygon(node.preview_vertices)
		var g: Variant = node.get("crossing_geometry")
		if g is Dictionary:
			for key: String in ["plane_point", "plane_normal"]:
				if _is_vec(g.get(key), 3):
					g[key] = arr(g[key])
			if g.get("vertices") is Array:
				g["vertices"] = polygon(g.vertices)
	group[MARK] = true
	return group


# --- meshes and glTF scenes -------------------------------------------------

static func mesh(source: Mesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	if source is ArrayMesh:
		var am := source as ArrayMesh
		out.blend_shape_mode = am.blend_shape_mode
		for b: int in range(am.get_blend_shape_count()):
			out.add_blend_shape(am.get_blend_shape_name(b))
	for s: int in range(source.get_surface_count()):
		var arrays: Array = source.surface_get_arrays(s)
		var primitive: int = Mesh.PRIMITIVE_TRIANGLES
		var flags: int = 0
		var blends: Array = []
		var surface_name: String = ""
		if source is ArrayMesh:
			var am := source as ArrayMesh
			primitive = am.surface_get_primitive_type(s)
			if am.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS:
				flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
			blends = am.surface_get_blend_shape_arrays(s)
			surface_name = am.surface_get_name(s)
		_convert_arrays(arrays, primitive)
		for b: Array in blends:
			_convert_arrays(b, -1)
		out.add_surface_from_arrays(primitive, arrays, blends, {}, flags)
		out.surface_set_material(s, source.surface_get_material(s))
		if not surface_name.is_empty():
			out.surface_set_name(s, surface_name)
	out.resource_name = source.resource_name
	return out


static func _convert_arrays(arrays: Array, primitive: int) -> void:
	if arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
		arrays[Mesh.ARRAY_VERTEX] = points(arrays[Mesh.ARRAY_VERTEX])
	if arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array:
		arrays[Mesh.ARRAY_NORMAL] = points(arrays[Mesh.ARRAY_NORMAL])
	# Texture V: the original loader FUN_004f54a0 ignores the TGA origin bit, so
	# V=0 is the BOTTOM image row of our upright PNGs -> v' = 1 - v (export
	# session, 17.11.2026). PNGs themselves stay upright (2D UI is correct).
	if arrays[Mesh.ARRAY_TEX_UV] is PackedVector2Array:
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV].duplicate()
		for i: int in range(uv.size()):
			uv[i].y = 1.0 - uv[i].y
		arrays[Mesh.ARRAY_TEX_UV] = uv
	if arrays[Mesh.ARRAY_TANGENT] is PackedFloat32Array:
		# T' = S*T. The z mirror and the V flip each flip the bitangent sign,
		# so the sign (w) stays as it is.
		var t: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT].duplicate()
		for i: int in range(0, t.size() - 3, 4):
			t[i + 2] = -t[i + 2]
		arrays[Mesh.ARRAY_TANGENT] = t
	if primitive != Mesh.PRIMITIVE_TRIANGLES:
		return
	var indices: PackedInt32Array
	if arrays[Mesh.ARRAY_INDEX] is PackedInt32Array and not (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
		indices = arrays[Mesh.ARRAY_INDEX]
	else:
		var count: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		indices.resize(count)
		for i: int in range(count):
			indices[i] = i
	arrays[Mesh.ARRAY_INDEX] = reverse_triangles(indices)


# Converts a generated glTF scene in place: node transforms, meshes (vertices,
# normals, tangents, winding), skeleton rests/poses, skin binds, animations.
static func scene(root: Node) -> void:
	var converted := {}
	var nodes: Array = [root]
	nodes.append_array(root.find_children("*", "", true, false))
	for n: Node in nodes:
		if n is Node3D:
			(n as Node3D).transform = xform((n as Node3D).transform)
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi := n as MeshInstance3D
			var key: int = mi.mesh.get_instance_id()
			if not converted.has(key):
				converted[key] = mesh(mi.mesh)
			mi.mesh = converted[key]
			if mi.skin != null and not converted.has(mi.skin.get_instance_id()):
				converted[mi.skin.get_instance_id()] = true
				for i: int in range(mi.skin.get_bind_count()):
					mi.skin.set_bind_pose(i, xform(mi.skin.get_bind_pose(i)))
		if n is Skeleton3D:
			var sk := n as Skeleton3D
			for b: int in range(sk.get_bone_count()):
				sk.set_bone_rest(b, xform(sk.get_bone_rest(b)))
				sk.set_bone_pose_position(b, pos(sk.get_bone_pose_position(b)))
				sk.set_bone_pose_rotation(b, quat(sk.get_bone_pose_rotation(b)))
		if n is AnimationPlayer:
			var ap := n as AnimationPlayer
			for lib_name: StringName in ap.get_animation_library_list():
				var lib: AnimationLibrary = ap.get_animation_library(lib_name)
				for anim_name: StringName in lib.get_animation_list():
					var anim: Animation = lib.get_animation(anim_name)
					if converted.has(anim.get_instance_id()):
						continue
					converted[anim.get_instance_id()] = true
					animation(anim)


static func animation(anim: Animation) -> void:
	for t: int in range(anim.get_track_count()):
		var kind: int = anim.track_get_type(t)
		for k: int in range(anim.track_get_key_count(t)):
			var v: Variant = anim.track_get_key_value(t, k)
			if kind == Animation.TYPE_POSITION_3D or (kind == Animation.TYPE_VALUE and v is Vector3 and str(anim.track_get_path(t)).ends_with("position")):
				anim.track_set_key_value(t, k, pos(v))
			elif kind == Animation.TYPE_ROTATION_3D or (kind == Animation.TYPE_VALUE and v is Quaternion):
				anim.track_set_key_value(t, k, quat(v))
			elif kind == Animation.TYPE_VALUE and v is Transform3D:
				anim.track_set_key_value(t, k, xform(v))
			elif kind == Animation.TYPE_VALUE and v is Basis:
				anim.track_set_key_value(t, k, basis(v))


# Loads a glTF file and returns the converted scene (or null).
static func load_gltf(path: String, state: GLTFState = null) -> Node3D:
	preload("res://ui/loading_screen.gd").tick()
	if not FileAccess.file_exists(path):
		return null
	ModelMaterial.share_pictures()
	var doc := GLTFDocument.new()
	var st: GLTFState = state if state != null else GLTFState.new()
	if doc.append_from_file(path, st) != OK:
		return null
	var root := doc.generate_scene(st) as Node3D
	if root != null:
		scene(root)
		ModelMaterial.apply(path, root, st)
	return root
