# Brick catalog and assembly for player-built cars (car builder).
#
# Evidence: catalog = cars-v1/bricks.json (UniqueBricks.txt, loader 0x404300),
# 377 bricks, ids 0..39 are the chassis models (category "chassis"); prebuilt
# templates = sandy-cars-v1/cars.json (decoded .CCD). Assembly reuses
# worlds/original_car_model.gd (same CCD placement and wheel table).
#
# REBUILD-ANNAHMEN (original grid/snap/collision rules are not traced):
#  - GRID_XZ 0.2: half a stud. 1 stud = 0.4 follows from the models (2x2 brick
#    glTF spans 0.8 = BCD dims 2), and 878 of ~1000 brick positions in
#    cars-v1/cars.json are multiples of 0.2.
#  - GRID_Y 0.08: half a plate (brick height 0.48 = BCD dims y 3 -> 0.16 per
#    unit); most prebuilt y values are multiples of 0.08.
#  - Collision: axis-aligned bounds of the glTF meshes (after the quarter
#    turn), shrunk by COLLISION_SLACK; the chassis is not tested (bricks sit
#    inside its recesses in the prebuilt cars).
#  - Build volume: chassis footprint plus one stud each side, y 0..BUILD_TOP.
#  - MAX_BRICKS 35 = CCD capacity ((0x2f4-0x24)/20 = 36 records incl. chassis).
extends RefCounted

const UpgradeRules = preload("res://progression/upgrade_rules.gd")
const UpgradeBlocks = preload("res://worlds/upgrade_blocks.gd")
const DECK_HEIGHT_FOR_BLOCKS := 0.8 # [design] same deck height the builder uses
const WorldCache = preload("res://assets/world_cache_root.gd")
const OriginalCar = preload("res://worlds/original_car_model.gd")
const CustomCars = preload("res://progression/custom_cars.gd")

const GRID_XZ := 0.2
const GRID_Y := 0.08
const COLLISION_SLACK := 0.03
const BUILD_MARGIN := 0.4
const BUILD_TOP := 4.0
# Rebuild extension (: more bricks than the original 35; a car
# above the CCD capacity can no longer be exported as .CCD.
const MAX_BRICKS := 60 # Classic: CCD_MAX_BRICKS
const CCD_MAX_BRICKS := CustomCars.CCD_MAX_RECORDS - 1


static func max_bricks() -> int:
	return MAX_BRICKS if preload("res://shared/graphics_settings.gd").improved() else CCD_MAX_BRICKS

# The bonus car chassis is a one-brick special car, not a build base.
const EXCLUDED_CHASSIS := [7]

static var _catalog: Array = []
static var _by_id: Dictionary = {}
static var _templates: Array = []
static var _bounds: Dictionary = {}


static func catalog() -> Array:
	_load_catalog()
	return _catalog


static func brick(id: int) -> Dictionary:
	_load_catalog()
	return _by_id.get(id, {})


static func chassis_ids() -> Array:
	_load_catalog()
	var ids: Array = []
	for b: Dictionary in _catalog:
		if b.category == "chassis" and not EXCLUDED_CHASSIS.has(int(b.id)):
			ids.append(int(b.id))
	return ids


static func categories() -> Array:
	_load_catalog()
	var cats: Array = ["alle"]
	for b: Dictionary in _catalog:
		if b.category != "chassis" and not cats.has(b.category):
			cats.append(b.category)
	return cats


# Placeable bricks (no chassis), optionally filtered by category.
static func bricks_in(category: String) -> Array:
	_load_catalog()
	return _catalog.filter(func(b): return b.category != "chassis" and (category == "alle" or b.category == category))


static func brick_label(id: int) -> String:
	var b := brick(id)
	if b.is_empty():
		return "#%d" % id
	return str(b.md2).get_file().get_basename().to_upper()


static func templates() -> Array:
	if _templates.is_empty():
		var bundle: Dictionary = WorldCache._resolve_bundle("sandy-cars-v1")
		if bundle.get("ok", false):
			var data = JSON.parse_string(FileAccess.get_file_as_string(bundle.root + "cars.json"))
			if data is Dictionary:
				for car: Dictionary in data.cars:
					if car.bricks.size() > 1:
						_templates.append(CustomCars.from_prebuilt(car))
	return _templates


static func is_available() -> bool:
	return not catalog().is_empty() and WorldCache._resolve_bundle("source-models-gltf-v1").get("ok", false)


# Assembled car (Node3D, front +Z turned to -Z like the prebuilt cars) or null.
static func build(car: Dictionary) -> Node3D:
	if not CustomCars.is_valid(car):
		return null
	var list: Array = []
	for b: Dictionary in car.bricks:
		var entry := brick(int(b.id))
		if entry.is_empty():
			continue
		list.append({"gltf": entry.gltf, "position": b.position, "field16": int(b.get("field16", 0))})
	var chassis := brick(int(car.chassis_id))
	if not chassis.is_empty():
		list.append({"gltf": chassis.gltf, "position": [0.0, 0.0, 0.0], "field16": 0})
	var root := OriginalCar.build_from_list(str(car.get("name", "Auto")), int(car.chassis_id), list)
	if root != null:
		_add_upgrade_blocks(root, car, str(chassis.get("world", "sandy")))
	return root


# The three mandatory multiplayer blocks (rebuild design, worlds/upgrade_blocks.gd)
# sit in a row on the rear deck. [design] position: rear end of the build volume.
static func _add_upgrade_blocks(root: Node3D, car: Dictionary, world: String) -> void:
	var body: Node3D = root.get_node_or_null("Body")
	if body == null:
		return
	var u: Dictionary = UpgradeRules.of(car)
	var vol := build_volume(int(car.chassis_id))
	var z: float = vol.position.z + 0.4
	var xs := [-0.8, 0.0, 0.8]
	for i in range(3):
		var kind: String = UpgradeRules.KINDS[i]
		var block := UpgradeBlocks.build(kind, world, int(u[kind]))
		# Build volume is raw chassis space; the Body node has Godot axes.
		block.position = OriginalCar.LH.pos(Vector3(xs[i], DECK_HEIGHT_FOR_BLOCKS, z))
		body.add_child(block)


static func brick_node(id: int) -> Node3D:
	var entry := brick(id)
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	if entry.is_empty() or not models.get("ok", false):
		return null
	return OriginalCar.brick_node(models.root, str(entry.gltf))


# Local mesh bounds of a brick model (unrotated), in raw CCD (left-handed)
# space like all builder logic: the model is loaded in Godot axes, so its
# bounds are mirrored back (z -> -z).
static func local_bounds(id: int) -> AABB:
	if _bounds.has(id):
		return _bounds[id]
	var box := AABB()
	var node := brick_node(id)
	if node != null:
		var boxes: Array[AABB] = []
		_collect_bounds(node, Transform3D.IDENTITY, boxes)
		if not boxes.is_empty():
			box = boxes[0]
			for other in boxes:
				box = box.merge(other)
			box = AABB(Vector3(box.position.x, box.position.y, -box.end.z), box.size)
		node.free()
	_bounds[id] = box
	return box


static func _collect_bounds(node: Node, parent: Transform3D, boxes: Array[AABB]) -> void:
	var here := parent
	if node is Node3D:
		here = parent * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		boxes.append(here * (node as MeshInstance3D).mesh.get_aabb())
	for child in node.get_children():
		_collect_bounds(child, here, boxes)


# Bounds of a placed brick in chassis space.
static func placed_bounds(id: int, position: Vector3, quarter_turns: int) -> AABB:
	var xf := Transform3D(Basis(Vector3.UP, posmod(quarter_turns, 4) * OriginalCar.QUARTER_TURN), position)
	return xf * local_bounds(id)


static func build_volume(chassis_id: int) -> AABB:
	var box := local_bounds(chassis_id)
	if box.size == Vector3.ZERO:
		box = AABB(Vector3(-0.8, 0, -2), Vector3(1.6, 1.4, 4))
	var lo := Vector3(box.position.x - BUILD_MARGIN, 0.0, box.position.z - BUILD_MARGIN)
	var hi := Vector3(box.end.x + BUILD_MARGIN, BUILD_TOP, box.end.z + BUILD_MARGIN)
	return AABB(lo, hi - lo)


# "" when the brick can go there, otherwise a short German reason.
static func placement_problem(car: Dictionary, id: int, position: Vector3, quarter_turns: int) -> String:
	if brick(id).is_empty():
		return "Unbekannter Stein"
	if car.bricks.size() >= max_bricks():
		return "Maximal %d Steine" % max_bricks()
	var box := placed_bounds(id, position, quarter_turns)
	var volume := build_volume(int(car.chassis_id)).grow(0.001)
	if not volume.encloses(box):
		return "Außerhalb des Baubereichs"
	var shrunk := box.grow(-COLLISION_SLACK)
	for b: Dictionary in car.bricks:
		var p: Array = b.position
		var other := placed_bounds(int(b.id), Vector3(p[0], p[1], p[2]), int(b.get("field16", 0)))
		if shrunk.intersects(other.grow(-COLLISION_SLACK)):
			return "Kollision mit %s" % brick_label(int(b.id))
	return ""


# Index of the brick whose bounds contain the point (nearest origin wins), -1 if none.
static func brick_at(car: Dictionary, point: Vector3) -> int:
	var best := -1
	var best_d := INF
	for i in car.bricks.size():
		var b: Dictionary = car.bricks[i]
		var p := Vector3(b.position[0], b.position[1], b.position[2])
		if placed_bounds(int(b.id), p, int(b.get("field16", 0))).grow(0.05).has_point(point):
			var d := p.distance_to(point)
			if d < best_d:
				best_d = d
				best = i
	return best


static func snap(v: Vector3) -> Vector3:
	return Vector3(snappedf(v.x, GRID_XZ), snappedf(v.y, GRID_Y), snappedf(v.z, GRID_XZ))


static func _load_catalog() -> void:
	if not _catalog.is_empty():
		return
	var bundle: Dictionary = WorldCache._resolve_bundle("cars-v1")
	if not bundle.get("ok", false):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(bundle.root + "bricks.json"))
	if data is Dictionary:
		_catalog = data.bricks
		for b: Dictionary in _catalog:
			_by_id[int(b.id)] = b
