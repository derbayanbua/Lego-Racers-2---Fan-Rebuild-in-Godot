# Builds an original prebuilt Sandy Island car (sandy-cars-v1, decoded .CCD)
# from the original brick models (source-models-gltf-v1).
#
# Evidence: brick positions relative to the chassis and brick ids from the CCD
# (writer FUN_00403060), id -> model through UniqueBricks.txt (loader 0x404300).
# The windscreen and "angled front" bricks sit at raw +Z, so the car front is
# raw +Z. Raw data is left-handed (shared/lh_to_godot.gd); converted to Godot
# axes the front is -Z, the rebuild vehicle's driving direction, so no extra
# turn is needed (the former 180 degree turn compensated the unconverted data).
# field16 = quarter turns about Y, k=1 maps raw (x,z)->(z,-x) (FUN_00404ff0).
# Converted: S*R_y(t)*S = R_y(-t), so the Godot turn is -k quarter turns.
# Rebuild assumption: no scale applied.
extends RefCounted

const WorldCache = preload("res://assets/world_cache_root.gd")
const LH = preload("res://shared/lh_to_godot.gd")
const QUARTER_TURN := PI / 2.0 # field16 step, FUN_00404ff0

# Wheels are not in the CCD. The exe holds them in static tables keyed by the
# chassis id (CCD +0x08): wheel models 0x56d998, chassis 0x570e08 (code
# 0x4420a2..0x442207); cars-v1/cars.json carries them per car: model, position
# and the half turn of the wheels on one side. Tracked vehicles have none.
# [assumption] the car is lifted so the wheel bottoms sit at the root origin.

static var _cars: Array = []
static var _every_car: Array = [] # cars-v1, all worlds
static var _protos: Dictionary = {}


static func car_names() -> Array:
	_load_cars()
	return _cars.map(func(c): return c.name)


# Returns a Node3D with the assembled car, or null when the data is missing.
static func build(car_index: int) -> Node3D:
	_load_cars()
	if _cars.is_empty():
		return null
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	if not models.get("ok", false):
		return null
	var car: Dictionary = _cars[posmod(car_index, _cars.size())]
	var root := Node3D.new()
	root.name = "OriginalCar_%s" % str(car.name).replace(" ", "_")
	var body := Node3D.new()
	root.add_child(body)
	for brick: Dictionary in car.bricks:
		var path: String = models.root + str(brick.gltf)
		if not _protos.has(path):
			_protos[path] = _load(path)
		var proto: Node3D = _protos[path]
		if proto == null:
			continue
		var node: Node3D = proto.duplicate()
		place_brick(node, brick.position, int(brick.field16))
		apply_uv_rotation(node, str(brick.gltf), int(brick.field16))
		body.add_child(node)
	_add_wheels(body, models.root, int(car.get("chassis_id", -1)))
	root.set_meta(&"lr2_chassis_id", int(car.get("chassis_id", -1)))
	return root


static func every_car() -> Array:
	if _every_car.is_empty():
		var bundle: Dictionary = WorldCache.resolve_world_cars_bundle()
		var data = JSON.parse_string(FileAccess.get_file_as_string(bundle.root + "cars.json")) if bundle.get("ok", false) else null
		if data is Dictionary:
			_every_car = data.cars
	return _every_car


# Prebuilt car of any world, null when the data is missing.
static func build_named(car_name: String) -> Node3D:
	for car: Dictionary in every_car():
		if str(car.name) == car_name:
			var bricks: Array = car.bricks.map(func(b): return {"gltf": b.gltf, "position": b.position, "field16": int(b.get("orientation", 0))})
			var built: Node3D = build_from_list(car_name, int(car.chassis_id), bricks)
			if built != null:
				built.name = "OriginalCar_%s" % car_name.replace(" ", "_").validate_node_name()
			return built
	return null


# Car builder addition: assembles a car from an explicit brick list
# ({gltf, position, field16} per brick, chassis included as record at the
# origin like in the CCD) with the same placement and wheel rules as build(.
static func build_from_list(car_name: String, chassis_id: int, bricks: Array) -> Node3D:
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	if not models.get("ok", false):
		return null
	var root := Node3D.new()
	root.name = "CustomCar_%s" % car_name.replace(" ", "_").validate_node_name()
	var body := Node3D.new()
	body.name = "Body"
	root.add_child(body)
	for brick: Dictionary in bricks:
		var node := brick_node(models.root, str(brick.gltf))
		if node == null:
			continue
		place_brick(node, brick.position, int(brick.get("field16", 0)))
		apply_uv_rotation(node, str(brick.gltf), int(brick.get("field16", 0)))
		body.add_child(node)
	_add_wheels(body, models.root, chassis_id)
	root.set_meta(&"lr2_chassis_id", chassis_id)
	return root


# Raw CCD placement (left-handed chassis space) -> Godot axes: position
# z -> -z, quarter turn about Y reversed (shared/lh_to_godot.gd).
static func place_brick(node: Node3D, raw_position: Array, field16: int) -> void:
	node.position = LH.vec(raw_position)
	node.rotation.y = -field16 * QUARTER_TURN


# UV rotation of oriented bricks (cars-v1/bricks.json uv_rotation, export
# session; FUN_00404ff0 drives geometry and UVs with the same index k).
# Raw rule: k=1 (u,v)->(v,-u), k=2 (-u,-v), k=3 (-v,u); our meshes already carry
# the central V flip w = 1 - v, so the rule is applied as:
#   k=1 (u,w)->(1-w, 1+u), k=2 (-u, 2-w), k=3 (w-1, 1-u).
# Only the listed primitives rotate; other surfaces of the brick stay as they are.
static var _uv_rules: Dictionary = {} # gltf rel path -> Array of {mesh_name, primitive}
static var _uv_loaded: bool = false
static var _uv_meshes: Dictionary = {} # "path|mesh|k" -> ArrayMesh


static func apply_uv_rotation(node: Node3D, gltf: String, field16: int) -> void:
	var k: int = posmod(field16, 4)
	if k == 0:
		return
	_load_uv_rules()
	var rules: Array = _uv_rules.get(gltf, [])
	if rules.is_empty():
		return
	for mi: Node in node.find_children("*", "MeshInstance3D", true, false):
		var inst := mi as MeshInstance3D
		if inst.mesh == null:
			continue
		var prims: Array = []
		for r: Dictionary in rules:
			# Godot names imported meshes "<node>_<mesh>"; accept both forms.
			var rn: String = inst.mesh.resource_name
			if str(r.mesh_name) == rn or rn.ends_with("_" + str(r.mesh_name)):
				prims.append(int(r.primitive))
		if prims.is_empty():
			continue
		var key := "%s|%s|%d" % [gltf, inst.mesh.resource_name, k]
		if not _uv_meshes.has(key):
			_uv_meshes[key] = _rotated_mesh(inst.mesh, prims, k)
		inst.mesh = _uv_meshes[key]


static func _rotated_mesh(source: Mesh, prims: Array, k: int) -> ArrayMesh:
	var out := ArrayMesh.new()
	out.resource_name = source.resource_name
	for s: int in range(source.get_surface_count()):
		var arrays: Array = source.surface_get_arrays(s)
		if prims.has(s) and arrays[Mesh.ARRAY_TEX_UV] is PackedVector2Array:
			var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV].duplicate()
			for i: int in range(uv.size()):
				var a: float = uv[i].x
				var w: float = uv[i].y
				match k:
					1: uv[i] = Vector2(1.0 - w, 1.0 + a)
					2: uv[i] = Vector2(-a, 2.0 - w)
					3: uv[i] = Vector2(w - 1.0, 1.0 - a)
			arrays[Mesh.ARRAY_TEX_UV] = uv
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(s, source.surface_get_material(s))
	return out


static func _load_uv_rules() -> void:
	if _uv_loaded:
		return
	_uv_loaded = true
	var bundle: Dictionary = WorldCache._resolve_bundle("cars-v1")
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	if not bundle.get("ok", false) or not models.get("ok", false):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(bundle.root + "bricks.json"))
	if not data is Dictionary:
		return
	for b in data.get("bricks", []):
		var rot = b.get("uv_rotation")
		if not rot is Dictionary or not bool(rot.get("rotates_with_orientation_k", false)) or not b.get("gltf"):
			continue
		var gjson = JSON.parse_string(FileAccess.get_file_as_string(models.root + str(b.gltf)))
		if not gjson is Dictionary:
			continue
		var meshes: Array = gjson.get("meshes", [])
		var list: Array = []
		for p in rot.get("primitives", []):
			var mi: int = int(p.get("mesh", -1))
			if mi >= 0 and mi < meshes.size():
				list.append({"mesh_name": str(meshes[mi].get("name", "")), "primitive": int(p.get("primitive", 0))})
		if not list.is_empty():
			_uv_rules[str(b.gltf)] = list


static func release() -> void:
	for proto: Variant in _protos.values():
		if proto != null:
			(proto as Node).free()
	_protos.clear()
	_uv_meshes.clear()


# One brick model instance (cached prototype), or null.
static func brick_node(models_root: String, gltf: String) -> Node3D:
	var path: String = models_root + gltf
	if not _protos.has(path):
		_protos[path] = _load(path)
	var proto: Node3D = _protos[path]
	return proto.duplicate() if proto != null else null


static func _add_wheels(body: Node3D, models_root: String, chassis_id: int) -> void:
	var same: Array = every_car().filter(func(c): return int(c.chassis_id) == chassis_id)
	var wheels: Array = same[0].wheels if not same.is_empty() and same[0].wheels != null else []
	for i: int in range(wheels.size()):
		var file: String = str(wheels[i].model).to_upper().replace(" ", "_").trim_suffix(".MD2")
		var wheel: Node3D = brick_node(models_root, "models/%s.gltf" % file)
		if wheel == null:
			return
		if i == 0:
			var mesh: MeshInstance3D = wheel if wheel is MeshInstance3D else wheel.find_children("*", "MeshInstance3D", true, false)[0]
			body.position.y = mesh.mesh.get_aabb().size.y / 2.0 - float(wheels[0].position[1])
		wheel.name = "Wheel%d" % i
		wheel.position = LH.vec(wheels[i].position)
		var q: Array = wheels[i].quaternion # about y by 0 or 180 degrees, the same in both systems
		wheel.quaternion = Quaternion(q[0], q[1], q[2], q[3])
		wheel.set_meta(&"lr2_side", wheel.basis)
		body.add_child(wheel)
	# Optional realistic drivetrains: the driven wheels glow softly.
	preload("res://progression/drivetrain.gd").mark_wheels(body, chassis_id)


static func _load_cars() -> void:
	if not _cars.is_empty():
		return
	var bundle: Dictionary = WorldCache._resolve_bundle("sandy-cars-v1")
	if not bundle.get("ok", false):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(bundle.root + "cars.json"))
	if data is Dictionary:
		# The bonus car has a single brick; keep it out of the default line-up.
		_cars = data.cars.filter(func(c): return c.bricks.size() > 1)


# Converted to Godot axes (vertices, normals, winding, node transforms).
static func _load(path: String) -> Node3D:
	return LH.load_gltf(path)
