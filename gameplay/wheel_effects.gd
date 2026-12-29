# What cars leave on the ground: shadows, tyre marks, ice cracks, dust and the
# flames behind a turbo; and the bricks they lose and get back.
#
# Original (values only, VERIFIED in the program): marks 0x44BBFC / 0x47A000,
# ice cracks 0x44C4F0, dust 0x44C630 / 0x4403F0, flames 0x4766C0, shadows
# 0x43EB40 / 0x4C6FE0, bricks 0x43F560 / 0x43F9B0 / 0x47AC40. Everything steps
# 30 times a second. [A] loose bricks touch the ground and walls, not the cars.
extends "res://gameplay/weapons/weapon_effects.gd"

const GroundLook = preload("res://worlds/ground_look.gd")
const Sounds = preload("res://gameplay/race_sounds.gd")
const Types = preload("res://gameplay/weapons/weapon_types.gd")
const GROUND: int = preload("res://worlds/world_mobiles.gd").REST_LAYER

const MARKS_KIND: String = "skid" # names of their pictures
const CRACKS_KIND: String = "icecracks"
const SLIP_FROM: float = 8.0 # sliding speed where a mark begins, full at 15
const SLIP_FULL: float = 15.0
const LIFT: float = 0.1
const PIECE: int = 8        # quads in one mesh
const MARK_PIECES: int = 64 # 512 quads, the oldest go first
const CRACK_PIECES: int = 16
const PUFFS: int = 512
const PUFF_STEPS: int = 15
const FLAME_LIFE: float = 3.0
const FLAME_GAP: float = 3.0
const AWARD_SPEED: float = 50.0 / 2.2374 # a car with a power award burns above it, half as high and long (0x44BCAD)
const FLAME_POINTS: int = 16
const FLAME_PICTURES: int = 8
const FLAME_PICTURE_SECONDS: float = 0.08
const NONE_LOOK := {"flags": 0, "dust": 0.0, "colour": Color.BLACK}
const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const SHADOW_COLOUR := Color8(160, 160, 160, 160)
const SHADOW_FADE: float = 10.0 # height above the ground where it is gone
const BRICK_LIES: float = 5.0
const BRICK_GONE: float = 7.0
const BRICK_KICK: float = 8000.0 / 10.0 / STEP_RATE # force for one step on a mass of 10
const STARS: int = 500
const STAR_COLOUR := Color8(250, 224, 30)

var race: Node = null
var ground := GroundLook.new()
var marks: Dictionary = {}  # "car wheel kind" -> open strip
var pieces: Dictionary = {MARKS_KIND: [], CRACKS_KIND: []}
var flames: Array[Dictionary] = []
var puffs: Array[Dictionary] = []
var shadows: Dictionary = {} # car index or node of another body -> {node, quads, half, state}
var _open: Dictionary = {} # "car wheel" -> burning trail
var _dust: MultiMesh = null
var _star_mesh: MultiMesh = null
var stars: Array[Dictionary] = [] # {at, age}
var _flame_materials: Array[ShaderMaterial] = []
var _mark_materials: Dictionary = {}
var _clock: float = 0.0


func setup(owner_race: Node, terrain_id: String, records: Array) -> void:
	race = owner_race
	name = "WheelEffects"
	texture_source = preload("res://gameplay/weapons/weapon_manager.gd").effect_texture
	ground.setup(terrain_id, records)
	for kind: String in pieces:
		_mark_materials[kind] = _material(kind, 6)
	for i: int in range(FLAME_PICTURES):
		_flame_materials.append(_material("rageflame%d" % (i + 1), 4))
	var many: MultiMeshInstance3D = _many(_square(), _material("smoke", 2, 1), PUFFS, true)
	many.custom_aabb = AABB(Vector3.ONE * -2000.0, Vector3.ONE * 4000.0)
	_dust = many.multimesh
	_dust.visible_instance_count = 0
	many = _many(_square(0.2), _material("star", 2, 1, STAR_COLOUR), STARS, true)
	many.material_override.set_shader_parameter("cap", 0.1)
	many.custom_aabb = AABB(Vector3.ONE * -2000.0, Vector3.ONE * 4000.0)
	_star_mesh = many.multimesh
	_star_mesh.visible_instance_count = 0


func _physics_process(delta: float) -> void:
	if race == null or not race.ready_for_race:
		return
	for player: Dictionary in race.players:
		_shadow(player.index, player.vehicle, "foot" if player.vehicle.on_foot else "boss" if player.vehicle.has_node("Boss") else "car")
	for key: Variant in shadows.keys(): # weapons end
		if key is not int and not is_instance_valid(key):
			shadows[key].node.queue_free()
			shadows.erase(key)
	for walker: Node3D in get_tree().get_nodes_in_group(&"lr2_stompers"):
		if race.is_ancestor_of(walker):
			_shadow(walker, walker, "stomper")
	if race.weapons != null:
		for effect: Dictionary in race.weapons.effects:
			if effect.type == Types.BLOODHOUND and is_instance_valid(effect.node):
				_shadow(effect.node, effect.node, "bloodhound")
	_clock += delta
	var steps: int = mini(int(_clock * STEP_RATE), 3)
	_clock = fmod(_clock, 1.0 / STEP_RATE)
	if steps == 0:
		return
	for player: Dictionary in race.players:
		_car(player.index, player.vehicle)
	_step_puffs(steps)
	_step_flames(steps / STEP_RATE)
	tick(steps / STEP_RATE)
	_step_stars(steps)


func clear() -> void:
	super.clear()
	for kind: String in pieces:
		for piece: Dictionary in pieces[kind]:
			piece.node.queue_free()
		pieces[kind].clear()
	for trail: Dictionary in flames:
		trail.node.queue_free()
	flames.clear()
	marks.clear()
	_open.clear()
	puffs.clear()
	stars.clear()


func _car(index: int, vehicle: Node3D) -> void:
	var speed: float = vehicle.velocity.length()
	if vehicle.on_foot:
		var standing: bool = vehicle.is_on_floor()
		if standing:
			_puff(vehicle.global_position, speed, ground.at(_under(vehicle), vehicle.global_position))
		flame("%d foot" % index, vehicle.global_position + Vector3.UP * 0.2, standing and vehicle.turbo_strength > 0.0)
		for i: int in range(4):
			_mark("%d %d" % [index, i], {}, 0.0, NONE_LOOK)
		return
	var small: bool = float(vehicle.source_parameters.get("car_scalar_218", 0.0)) > 0.0 and speed > AWARD_SPEED
	for i: int in range(4):
		var touch: Dictionary = vehicle.wheel_touch[i]
		var look: Dictionary = NONE_LOOK if touch.is_empty() else ground.at(touch.collider, touch.at)
		_mark("%d %d" % [index, i], touch, vehicle.wheel_slip[i], look, i >= 2)
		if i < 2:
			continue
		if not touch.is_empty():
			_puff(touch.at, speed, look)
		flame("%d %d" % [index, i], Vector3.ZERO if touch.is_empty() else touch.at,
			not touch.is_empty() and (small or vehicle.turbo_strength > 0.0) and vehicle.global_basis.y.y > 0.25, small)


func _under(vehicle: Node3D) -> Object:
	for i: int in range(vehicle.get_slide_collision_count()):
		var hit: KinematicCollision3D = vehicle.get_slide_collision(i)
		if hit.get_normal().y > 0.5:
			return hit.get_collider()
	return null


# ---------------------------------------------------------------- tyre marks

static func strength(slip: float) -> float:
	return clampf((slip - SLIP_FROM) / (SLIP_FULL - SLIP_FROM), 0.0, 1.0)


func _mark(key: String, touch: Dictionary, slip: float, look: Dictionary, rear: bool = false) -> void:
	var x: float = strength(slip)
	if touch.is_empty() or not look.flags & GroundLook.MARKS or x <= 0.0:
		marks.erase(key + MARKS_KIND)
	else:
		_draw(key, MARKS_KIND, touch, Color(x, x, x, x) * Color8(200, 200, 200, 32), 0.3, 4.0)
	if touch.is_empty() or not look.flags & GroundLook.CRACKS or not rear:
		marks.erase(key + CRACKS_KIND)
	else:
		_draw(key, CRACKS_KIND, touch, Color8(20 + randi() % 100, 20 + randi() % 100, 50 + randi() % 150),
			0.8 * (1.0 - (randf() - 0.5) * 0.4), 1.0)


# A strip follows the wheel; every fourth step its end is fixed.
func _draw(key: String, kind: String, touch: Dictionary, colour: Color, width: float, repeats: float) -> void:
	var at: Vector3 = touch.at + touch.normal * LIFT
	if not marks.has(key + kind):
		marks[key + kind] = {"at": at, "a": at, "b": at, "colour": colour, "v": 0.0, "count": 0, "piece": _piece(kind)}
		return
	var strip: Dictionary = marks[key + kind]
	var way: Vector3 = at - strip.at
	if way.length_squared() < 0.0001:
		return
	if way.length() > 10.0: # put back on the track
		marks.erase(key + kind)
		return
	if strip.piece.done:
		strip.piece = _piece(kind)
	var side: Vector3 = way.cross(touch.normal).normalized() * width * 0.5
	var v: float = strip.v + way.length() * repeats / width
	var quad: Array = [strip.a, strip.b, at - side, at + side, Rect2(0.0, strip.v, 1.0, v - strip.v), strip.colour, strip.colour, colour, colour]
	strip.count += 1
	var fixed: bool = strip.count % 4 == 0
	for q: Array in strip.piece.quads + [quad]:
		strip.piece.drawn.callv("add", q)
	strip.piece.drawn.commit()
	if fixed:
		strip.piece.quads.append(quad)
		strip.piece.done = strip.piece.quads.size() >= PIECE
		strip.merge({"at": at, "a": at - side, "b": at + side, "colour": colour, "v": fmod(v, 1.0)}, true)


func _piece(kind: String) -> Dictionary:
	var quads := Quads.new()
	var piece := {"node": _instance(quads.mesh, _mark_materials[kind]), "drawn": quads, "quads": [], "done": false}
	var ring: Array = pieces[kind]
	ring.append(piece)
	if ring.size() > (MARK_PIECES if kind == MARKS_KIND else CRACK_PIECES):
		var oldest: Dictionary = ring.pop_front()
		oldest.node.queue_free()
		oldest.done = true
	return piece


# ---------------------------------------------------------------- dust

static func puff_size(speed: float, chance: float) -> float:
	return (minf(speed, 30.0) - 10.0) * 0.05 * (0.6 + 0.8 * chance) * 0.6 + 0.4


func _puff(at: Vector3, speed: float, look: Dictionary) -> void:
	if look.dust < 0.1 or speed < 10.0:
		return
	var size: float = puff_size(speed, randf())
	var colour: Color = look.colour * minf(look.dust, 0.5) * 0.4
	puffs.append({"at": at + Vector3(randf_range(-0.25, 0.25), size * 0.5, randf_range(-0.25, 0.25)), "size": size, "colour": colour, "n": 0})
	if puffs.size() > PUFFS:
		puffs.pop_front()


func _step_puffs(steps: int) -> void:
	puffs = puffs.filter(func(p: Dictionary) -> bool: return p.n < PUFF_STEPS)
	_dust.visible_instance_count = puffs.size()
	for i: int in range(puffs.size()):
		var p: Dictionary = puffs[i]
		var light: float = 0.2 * p.n if p.n < 5 else 1.0 - 0.1 * (p.n - 5)
		_dust.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * p.size), p.at))
		_dust.set_instance_custom_data(i, Color(0, 0, 0, 0))
		_dust.set_instance_color(i, p.colour * light)
		p.n += steps


# ---------------------------------------------------------------- bricks

# A brick flies off the car, lies about and fades. It stays a child of the car, hidden.
func knock_off(brick: Node3D, velocity: Vector3) -> void:
	var copy: Node3D = brick.duplicate()
	copy.transform = Transform3D(Basis.from_scale(brick.global_basis.get_scale()), Vector3.ZERO)
	copy.visible = true
	var body := RigidBody3D.new()
	body.mass = 10.0
	body.collision_layer = 0
	body.collision_mask = GROUND
	body.physics_material_override = PhysicsMaterial.new()
	body.physics_material_override.friction = 1.5
	body.physics_material_override.bounce = 0.8
	body.gravity_scale = absf(float(race.source_gravity)) / float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	body.linear_damp = absf(float(race.source_gravity)) / preload("res://vehicles/source_drive_profile.gd").MAX_SPEED # as all loose things
	body.add_child(copy)
	add_child(body)
	var box: AABB = extent(copy)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = (box.size * copy.scale).max(Vector3.ONE * 0.1)
	shape.position = box.get_center() * copy.scale
	body.add_child(shape)
	body.global_transform = Transform3D(brick.global_basis.orthonormalized(), brick.global_position)
	body.linear_velocity = velocity + BRICK_KICK * Vector3(randf() - 0.5, randf(), randf() - 0.5)
	var item: Dictionary = _item("loose", [body], func(it: Dictionary, _delta: float) -> bool: return it.age < BRICK_GONE)
	stealth(body, func() -> float: return clampf((item.age - BRICK_LIES) / (BRICK_GONE - BRICK_LIES), 0.0, 1.0) if item.age < BRICK_GONE else -1.0)


# A brick comes back down a narrowing spiral around its place, stars behind it.
func put_back(brick: Node3D, seconds: float) -> void:
	for item: Dictionary in items:
		if item.kind == "return" and item.brick == brick:
			item.left = seconds
			return
	var home: Transform3D = brick.transform
	_item("return", [], _step_return, {"brick": brick, "home": home, "left": seconds, "undo": func() -> void:
		if is_instance_valid(brick):
			brick.transform = home})


func _step_return(item: Dictionary, delta: float) -> bool:
	item.left -= delta
	var brick: Variant = item.brick
	if not is_instance_valid(brick) or not brick.visible:
		return false
	var place: Transform3D = brick.get_parent().global_transform * item.home
	if item.left < 0.0:
		race.sounds.play("FRONT END/NEWBRICK", place.origin)
		return false
	var t: float = item.left
	brick.global_transform = Transform3D(Basis(Vector3.UP, TAU * t * t) * place.basis, place.origin + t * Vector3(1.3 * cos(TAU * t), 1.5, 1.3 * sin(TAU * t)))
	if stars.size() < STARS:
		stars.append({"at": brick.global_position, "age": 0.0})
	return true


func _step_stars(steps: int) -> void:
	for star: Dictionary in stars:
		star.age += steps / STEP_RATE
		star.at.y += 0.01 * steps
	stars = stars.filter(func(s: Dictionary) -> bool: return s.age < 0.5)
	_star_mesh.visible_instance_count = stars.size()
	for i: int in range(stars.size()):
		_star_mesh.set_instance_transform(i, Transform3D(Basis(), stars[i].at))
		_star_mesh.set_instance_custom_data(i, Color(0, 0, 0, 0))
		_star_mesh.set_instance_color(i, Color.WHITE * minf(stars[i].age * 10.0, (0.5 - stars[i].age) * 2.5))


# ---------------------------------------------------------------- turbo flames

# Head of the trail of one wheel; without fire the trail stays and burns out.
func flame(key: String, at: Vector3, burning: bool, small: bool = false) -> void:
	if not burning:
		_open.erase(key)
		return
	var trail: Dictionary = _open.get(key, {})
	if not trail.is_empty():
		var way: Vector3 = at - trail.points.back().at
		if way.length() > 5.0 or absf(way.normalized().y) > 0.75 or trail.points.size() >= FLAME_POINTS or trail.small != small:
			trail = {}
	if trail.is_empty():
		var quads := Quads.new()
		trail = {"drawn": quads, "node": _instance(quads.mesh, _flame_materials[0]), "points": [{"at": at, "age": 0.0}], "head": at, "age": 0.0, "small": small}
		if _open.has(key): # goes on where the full one ends
			trail.points = [{"at": _open[key].points.back().at, "age": 0.0}]
		_open[key] = trail
		flames.append(trail)
		if flames.size() > 32:
			flames.pop_front().node.queue_free()
	trail.head = at
	if at.distance_to(trail.points.back().at) >= FLAME_GAP:
		trail.points.append({"at": at, "age": 0.0})


func _step_flames(delta: float) -> void:
	var alive: Array[Dictionary] = []
	for trail: Dictionary in flames:
		trail.age += delta
		for p: Dictionary in trail.points:
			p.age += delta
		trail.points = trail.points.filter(func(p: Dictionary) -> bool: return p.age < _flame_life(trail))
		if trail.points.is_empty():
			trail.node.queue_free()
			for key: String in _open.keys():
				if _open[key] == trail:
					_open.erase(key)
			continue
		alive.append(trail)
		trail.node.material_override = _flame_materials[int(trail.age / FLAME_PICTURE_SECONDS) % FLAME_PICTURES]
		_draw_flames(trail)
	flames = alive


static func _flame_life(trail: Dictionary) -> float:
	return FLAME_LIFE * (0.5 if trail.small else 1.0)


# Two sheets that open upward from the wheel's line.
func _draw_flames(trail: Dictionary) -> void:
	var line: Array = trail.points.duplicate()
	if trail.head.distance_squared_to(line.back().at) > 0.01:
		line.append({"at": trail.head, "age": 0.0})
	var length: float = 0.0
	for i: int in range(1, line.size()):
		length += line[i].at.distance_to(line[i - 1].at)
	var gone: float = 0.0
	var rows: Array = []
	for i: int in range(line.size()):
		if i > 0:
			gone += line[i].at.distance_to(line[i - 1].at)
		var way: Vector3 = line[mini(i + 1, line.size() - 1)].at - line[maxi(i - 1, 0)].at
		var side: Vector3 = Vector3(way.z, 0.0, -way.x).normalized() * 0.4
		var tail: float = 0.05 * gone
		var head: float = 0.2 * (length - gone)
		var up: Vector3 = Vector3.UP * (0.75 if trail.small else 1.5) * minf(1.0, minf(tail, maxf(head, 0.5)))
		var light: float = minf(1.0, (_flame_life(trail) - line[i].age) / 0.9) * minf(1.0, minf(tail, head))
		rows.append({"at": line[i].at, "a": line[i].at + side + up, "b": line[i].at - side + up, "u": gone * 0.25, "c": _grey(light)})
	for i: int in range(1, rows.size()):
		var p: Dictionary = rows[i - 1]
		var q: Dictionary = rows[i]
		for tip: String in ["a", "b"]:
			trail.drawn.add(p[tip], q[tip], p.at, q.at, Rect2(p.u, 0.1, q.u - p.u, 0.9), p.c, q.c, p.c, q.c)
	trail.drawn.commit()


# ---------------------------------------------------------------- shadows

# Half width and length under a car; small cars get relatively more (0x43EEE0).
static func shadow_size(size: Vector3) -> Vector2:
	var wide: float = clampf(size.x, 2.0, 5.0) - 2.0
	var long: float = clampf(size.z, 2.0, 5.0) - 2.0
	return Vector2(size.x * (2.0 - wide / 3.0), size.z * (1.5 - long / 6.0)) * 0.5


# With real sun shadows only a hint of the painted one stays, as contact shade.
var _faint: float = 0.35 if GraphicsSettings.improved() and GraphicsSettings.profile().shadows else 1.0


func _shadow(index: Variant, vehicle: Node3D, state: String) -> void:
	var shadow: Dictionary = shadows.get(index, {})
	if shadow.is_empty() or shadow.state != state:
		if not shadow.is_empty():
			shadow.node.queue_free()
		shadow = _new_shadow(vehicle, state)
		shadows[index] = shadow
	var upright: float = minf((vehicle.global_basis.y.y - 0.5) * 2.0, 1.0)
	shadow.node.visible = upright > 0.0 and vehicle.is_visible_in_tree()
	if not shadow.node.visible:
		return
	var ahead: Vector3 = Vector3(-vehicle.global_basis.z.x, 0.0, -vehicle.global_basis.z.z).normalized() * shadow.half.y
	var right: Vector3 = Vector3(-ahead.z, 0.0, ahead.x).normalized() * shadow.half.x
	var ignore: Array[RID] = shadow.own.duplicate()
	for player: Dictionary in race.players:
		ignore.append(player.vehicle.get_rid())
	var space: PhysicsDirectSpaceState3D = vehicle.get_world_3d().direct_space_state
	var net: Array = []
	# shortcut: heights in a net below the body, take the triangles as 0x4C6FE0 does if a shadow cuts into sharp edges.
	var wide: float = maxf(shadow.half.x, shadow.half.y)
	var cells: int = 2 if state == "car" else clampi(ceili(wide), 2, 6)
	var over: float = 0.5 if state == "car" else maxf(wide, 0.5) # a slope rises over the feet
	for row: int in range(cells + 1):
		for column: int in range(cells + 1):
			var from: Vector3 = vehicle.global_position + ahead * (1.0 - 2.0 * row / cells) + right * (2.0 * column / cells - 1.0)
			var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from + Vector3.UP * over, from + Vector3.DOWN * SHADOW_FADE, vehicle.collision_mask if vehicle is CollisionObject3D else GROUND, ignore))
			var light: float = 0.0 if hit.is_empty() else clampf(1.0 - (from.y - hit.position.y) / SHADOW_FADE, 0.0, 1.0) * upright
			light *= _faint
			net.append([from + Vector3.DOWN * SHADOW_FADE if hit.is_empty() else hit.position + Vector3.UP * LIFT, SHADOW_COLOUR * light])
	for row: int in range(cells):
		for column: int in range(cells):
			var i: int = row * (cells + 1) + column
			var k: int = i + cells + 1
			var place := Rect2(Vector2(column, row) / cells, Vector2.ONE / cells)
			shadow.quads.add(net[i][0], net[i + 1][0], net[k][0], net[k + 1][0], place, net[i][1], net[i + 1][1], net[k][1], net[k + 1][1])
	shadow.quads.commit()


func _new_shadow(vehicle: Node3D, state: String) -> Dictionary:
	var picture: String = "shadow"
	var half := Vector2.ONE
	if state == "stomper": # 0x493129
		picture = "mini_shadow"
		half = figure_size(vehicle, Vector2(1.5, 1.25))
	elif state == "bloodhound": # 0x481F7C
		half = figure_size(vehicle.get_child(0), Vector2(1.3, 1.3))
	elif state == "foot":
		picture = "mini_shadow"
		half = figure_size(vehicle.get_node_or_null("Runner"), Vector2(1.75, 3.5))
	elif state == "boss":
		picture = "mini_shadow"
		half = figure_size(vehicle.get_node_or_null("Boss"), Vector2(1.5 if str(race._race_config.get("world", "")) == "mars" else 0.8, 1.25)) # 0x445FDE, 0x43E1A0
	else:
		half = shadow_size(body_size(vehicle))
		if Sounds.kind_of(vehicle) in [Sounds.HOVER, Sounds.SURFER]:
			picture = "fly_shadow"
	var own: Array[RID] = []
	for body: CollisionObject3D in vehicle.find_children("*", "CollisionObject3D", true, false):
		own.append(body.get_rid())
	var quads := Quads.new()
	return {"state": state, "own": own, "quads": quads, "half": half, "node": _instance(quads.mesh, _material(picture, 6))}


static func figure_size(figure: Node, scale: Vector2) -> Vector2:
	var size: Vector3 = body_size(figure) if figure != null else Vector3.ONE
	return Vector2(size.x * scale.x, size.z * scale.y) * 0.5


# Extent of everything drawn below a node, in its own axes.
static func body_size(node: Node3D) -> Vector3:
	return extent(node).size


# Farthest point of a model from its origin.
static func reach(node: Node3D) -> float:
	var far: float = 0.0
	for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		var at: Transform3D = mesh.transform
		var up: Node = mesh.get_parent()
		while up != node and mesh != node:
			at = up.transform * at
			up = up.get_parent()
		for point: Vector3 in mesh.mesh.get_faces() if mesh.mesh != null else PackedVector3Array():
			far = maxf(far, (at * point).length_squared())
	return sqrt(far)


static func extent(node: Node3D) -> AABB:
	var box := AABB()
	for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or not mesh.visible:
			continue
		var part: AABB = node.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
		box = part if box.size == Vector3.ZERO else box.merge(part)
	return box
