# Movable objects of a world (cGeneralMobile): what the car can push away, what
# travels on a spline (worlds/spline_link.gd) and what a spinner turns.
# Original (values only): mass, friction, bounce and inverse inertia per mass
# stand in the record; everything sleeps until something hits it (many lie
# partly in the ground, so they must not be solved before); objects on a
# spline ignore pushes but carry their own velocity to the wheels on them.
# Rebuild: Godot's rigid bodies solve the contacts. [A] from IMMOVABLE on
# an object does not move at all (stepping stones 1e6.., police car 1e18).
# shortcut: a car standing on a loose object does not weigh it down, add the wheel load once it matters.
extends Node3D

const LH = preload("res://shared/lh_to_godot.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
const WorldObjects = preload("res://worlds/island_world_objects.gd")
const WorldSpinner = preload("res://worlds/world_spinner.gd")
const SplineLink = preload("res://worlds/spline_link.gd")
const DriveProfile = preload("res://vehicles/source_drive_profile.gd")
const MOTION_META: StringName = &"lr2_motion"
const IMMOVABLE: float = 1.0e5
# Loose objects rest on the scenery through this layer, so that the cars (layer
# 1) push them only by the impulse in reference_vehicle_body.gd.
const REST_LAYER: int = 2

var loose: Array = [] # {body, home}
var _links: Array = [] # {node, link}
var _turning: Array = [] # WorldSpinner nodes stepped here, they carry collision
var _moving: Array = [] # {node, bodies, last}
var placed: int = 0
var nodes: Dictionary = {} # name -> placed object, also the loose ones
var floor_y: float = -INF
var steps: int = 0 # taken by what travels and turns
var follows: bool = false # the host of a network race says where things are
var _resting: int = 0


# ground: node whose static bodies the objects rest on; gravity: downward, positive.
func build(records: Array, objects: Dictionary, layers, ground: Node3D, gravity: float) -> void:
	name = "WorldMobiles"
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	if not models.get("ok", false):
		push_warning("Bewegliche Objekte: Modelle fehlen")
		return
	for body: Node in ground.find_children("*", "StaticBody3D", true, false):
		(body as StaticBody3D).collision_layer |= REST_LAYER
	var spinners := {}
	var homes := {}
	for r: Dictionary in records:
		if str(r["class"]) == "cSpinner":
			spinners[str(r.parent)] = r
		elif str(r["class"]) == "cGeneralMobile":
			homes[str(r.name)] = _place(r)
	var links: Dictionary = SplineLink.read(records, objects.get("splines", []), homes, layers)
	var statics := {}
	for p: Dictionary in objects.get("placements", []):
		statics[str(p.name)] = p
	var cache := {}
	for r: Dictionary in records:
		if str(r["class"]) != "cGeneralMobile" or r.files.is_empty() or layers != null and not layers.active(r):
			continue
		var file: String = str(r.files[0].get("gltf", ""))
		if file.get_file().begins_with("CP"):
			continue # moving parts of the gates
		if not cache.has(file):
			cache[file] = WorldObjects._load(models.root + file)
		if cache[file] == null:
			continue
		var model: Node3D = cache[file].duplicate()
		var key: String = str(r.name)
		var parent: Node3D = nodes.get(str(r.parent), null)
		var home: Transform3D = homes[key]
		if parent == null and statics.has(str(r.parent)):
			home = _static_place(statics[str(r.parent)]) * home
		var solid: Array = model.find_children("*", "StaticBody3D", true, false)
		if parent != null:
			for body: Node in solid:
				body.free()
			solid = []
		var numbers: PackedByteArray = Marshalls.base64_to_raw(str(r.payload_base64))
		placed += 1
		if not solid.is_empty() and not links.has(key) and not spinners.has(key) and numbers.decode_float(92) < IMMOVABLE:
			nodes[key] = _add_loose(model, solid, home, numbers, gravity)
			continue
		model.transform = home
		(self if parent == null else parent).add_child(model)
		nodes[key] = model
		if links.has(key):
			model.transform = links[key].step(0.0)
			_links.append({"node": model, "link": links[key]})
		if spinners.has(key):
			var spinner: Node = WorldSpinner.from_fields(spinners[key].fields)
			spinner.name = "Spinner"
			model.add_child(spinner)
			spinner.set_process(solid.is_empty())
			if not solid.is_empty():
				_turning.append(spinner)
		if not solid.is_empty() and (links.has(key) or spinners.has(key)):
			_moving.append({"node": model, "bodies": solid, "last": model.transform})
	for model: Variant in cache.values():
		if model != null:
			(model as Node).free()


static func _place(r: Dictionary) -> Transform3D:
	var q: Array = r.transform.quaternion
	return Transform3D(Basis(LH.quat(Quaternion(q[0], q[1], q[2], q[3]))), LH.vec(r.transform.position))


# Where a record stands in the world; a mobile object lies relative to its parent.
static func place_of(r: Dictionary, by_name: Dictionary) -> Transform3D:
	var holder: Dictionary = by_name.get(str(r.parent), {}) if str(r["class"]) == "cGeneralMobile" else {}
	return _place(r) if holder.is_empty() else place_of(holder, by_name) * _place(r)


static func _static_place(p: Dictionary) -> Transform3D:
	var m: Array = p.matrix
	return Transform3D(Basis(Vector3(m[0], m[3], m[6]), Vector3(m[1], m[4], m[7]), Vector3(m[2], m[5], m[8])),
		Vector3(p.position[0], p.position[1], p.position[2]))


func _add_loose(model: Node3D, solid: Array, home: Transform3D, numbers: PackedByteArray, gravity: float) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = str(model.name)
	for fixed: StaticBody3D in solid:
		var at: Transform3D = WorldObjects._relative(model, fixed)
		for shape: CollisionShape3D in fixed.find_children("*", "CollisionShape3D", true, false):
			var copy := CollisionShape3D.new()
			copy.shape = shape.shape
			copy.transform = at * shape.transform
			if shape.shape is ConcavePolygonShape3D: # a moving body needs a convex hull
				var hull := ConvexPolygonShape3D.new()
				hull.points = shape.shape.get_faces()
				copy.shape = hull
			body.add_child(copy)
		fixed.free()
	body.add_child(model)
	body.mass = numbers.decode_float(92)
	var inverse := Vector3(numbers.decode_float(96), numbers.decode_float(100), numbers.decode_float(104))
	if inverse.x > 0.0 and inverse.y > 0.0 and inverse.z > 0.0:
		body.inertia = Vector3.ONE * body.mass / inverse
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.physics_material_override = PhysicsMaterial.new()
	body.physics_material_override.friction = numbers.decode_float(80)
	body.physics_material_override.bounce = clampf(numbers.decode_float(84), 0.0, 1.0)
	body.gravity_scale = gravity / float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.linear_damp = gravity / DriveProfile.MAX_SPEED
	body.collision_layer = 1 | REST_LAYER
	body.collision_mask = REST_LAYER
	body.transform = home
	body.freeze = true
	body.contact_monitor = true
	body.max_contacts_reported = 4
	body.body_entered.connect(_wake)
	add_child(body)
	loose.append({"body": body, "home": home, "size": preload("res://gameplay/wheel_effects.gd").reach(model)})
	return body


# A pushed object wakes what it touches.
func _wake(other: Node) -> void:
	if follows:
		return
	if other is RigidBody3D and other.get_parent() == self and other.global_position.y >= floor_y:
		other.set_deferred("freeze", false)


# Everything back to its place, for a restarted race.
func reset() -> void:
	for entry: Dictionary in loose:
		entry.body.linear_velocity = Vector3.ZERO
		entry.body.angular_velocity = Vector3.ZERO
		entry.body.freeze = true
		entry.body.global_transform = entry.home


# Where things are, for the other computers of a network race: the steps taken and
# [number, position, rotation] of what was pushed; resting things take turns.
func to_row() -> Array:
	var moved := PackedFloat32Array()
	_resting = (_resting + 1) % maxi(loose.size(), 1)
	for i: int in range(loose.size()):
		var body: RigidBody3D = loose[i].body
		if not body.freeze and not body.sleeping or i == _resting and body.global_transform != loose[i].home:
			var p: Vector3 = body.global_position
			var q: Quaternion = body.global_basis.get_rotation_quaternion()
			moved.append_array([i, p.x, p.y, p.z, q.x, q.y, q.z, q.w])
	return [steps, moved]


func follow(row: Array) -> void:
	for _i: int in range(clampi(int(row[0]) - steps, 0, 36000)):
		_advance(get_physics_process_delta_time())
	var moved: PackedFloat32Array = row[1]
	for at: int in range(0, moved.size() - 7, 8):
		if int(moved[at]) < loose.size():
			loose[int(moved[at])].body.global_transform = Transform3D(Basis(Quaternion(moved[at + 4], moved[at + 5], moved[at + 6], moved[at + 7]).normalized()),
				Vector3(moved[at + 1], moved[at + 2], moved[at + 3]))


# For the action replay: the loose objects that have moved since `known`, and all rides.
func picture(known: Array) -> Array:
	if known.is_empty():
		known.assign(loose.map(func(entry: Dictionary) -> Transform3D: return entry.home))
	var moved: Dictionary = {}
	for i: int in range(loose.size()):
		if loose[i].body.global_transform != known[i]:
			known[i] = loose[i].body.global_transform
			moved[i] = known[i]
	return [moved, _rides().map(func(ride: Node3D) -> Transform3D: return ride.transform)]


func show_picture(kept: Array) -> void:
	for i: int in kept[0]:
		loose[i].body.global_transform = kept[0][i]
	var rides: Array = _rides()
	for i: int in range(rides.size()):
		rides[i].transform = kept[1][i]


func _rides() -> Array:
	return _links.map(func(ride: Dictionary) -> Node: return ride.node) + _turning.map(func(spinner: Node) -> Node: return spinner.get_parent())


func _physics_process(delta: float) -> void:
	if follows:
		return
	_advance(delta)
	for entry: Dictionary in loose:
		if entry.body.global_position.y < floor_y:
			entry.body.freeze = true


func _advance(delta: float) -> void:
	steps += 1
	for ride: Dictionary in _links:
		ride.node.transform = ride.link.step(delta)
	for spinner: Node in _turning:
		spinner.step(delta)
	for m: Dictionary in _moving:
		var now: Transform3D = m.node.transform
		for body: Node in m.bodies:
			body.set_meta(MOTION_META, now * m.last.affine_inverse())
		m.last = now