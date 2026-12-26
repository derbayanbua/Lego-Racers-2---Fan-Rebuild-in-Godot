# Living and moving things of the original worlds that are no loose objects:
# animals, mechs and other figures, floating lights, spotlights, the loose wheel.
# Decoded from the original program (static reading, addresses in brackets), one
# original tick = 1/30 s:
#  cSkeleton         loops RUN_LOOP; without a path it stays where it stands (004C1F50)
#  cSplineSkeleton   carries a skeleton along a spline by the root velocity of
#                    its animation times the speed factor; sideways and upward
#                    motion lies on top, start in percent, always round (004D65D0)
#  cLegoStomperMech  sounds and a short quake at fixed frames (30 per second) of
#                    the animation, chosen by the record's name (00491AB0, 00493260)
#  quake 3           jolts of +-0.01 * a per axis and tick, x 0.8, a = strength
#                    falling to 0 in 0.2 s, seen from within 45 units (0046FB60)
#  cThrusterMobile   an object on a spline with a glow and a flame at two marked
#                    places and a flare at a third (00451D80, 00452110); the
#                    flame is the steam emitter (004CFE60, 004D0480)
#  cSpotLightLinker  moves the point a fixed spotlight looks at (00501C40)
# Contact with a car is an ordinary contact with a moving body: nothing in the
# stomper class hurts or flattens a car.
# Rebuild assumptions [A]: one animation round = frames / fps, collision shapes
# keep the model's rest pose, flames do not trail behind a moving light.
# cWheel joins two bodies (004CCC40); the one of Mars has no partner and is a
# plain loose object.
extends Node3D

const LH = preload("res://shared/lh_to_godot.gd")
const WorldLight = preload("res://shared/world_light.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
const WorldObjects = preload("res://worlds/island_world_objects.gd")
const WorldMobiles = preload("res://worlds/world_mobiles.gd")
const WorldWater = preload("res://worlds/world_water.gd")
const SplineLink = preload("res://worlds/spline_link.gd")
const FilmSpline = preload("res://gameplay/story/film_spline.gd")
const MARK_RATE: float = 30.0
const QUAKE_TIME: float = 0.2
const QUAKE_RANGE: float = 45.0
const WHEEL := "models/GAME_DATA/ARCTIC/CARS/MODELS/BUGGY_WHEEL.gltf"
# Start of the upper-case name -> [frame, quake strength, sound].
const MARKS := {
	"BLUE": [[0, 8, "MARS/BLUEMECH/FOOT"], [2, 0, "MARS/BLUEMECH/PRESSURE"], [5, 0, "MARS/BLUEMECH/TURNER"],
		[15, 8, "MARS/BLUEMECH/FOOT"], [17, 0, "MARS/BLUEMECH/PRESSURE"], [20, 0, "MARS/BLUEMECH/TURNER"]],
	"HOPPER": [[16, 0, "MARS/FROGHOP"], [30, 4, "MARS/FROGFOOT"]],
	"BEAST": [[1, 0, "MARS/SCORLEG"], [40, 10, "MARS/BLUEMECH/FOOT"], [51, 0, "MARS/SCORLEG"], [90, 10, "MARS/BLUEMECH/FOOT"]],
	"TREX": [[3, 5, "MARS/BLUEMECH/FOOT"], [17, 5, "MARS/BLUEMECH/FOOT"]],
	"STEG": [[0, 6, "MARS/BLUEMECH/FOOT"], [30, 6, "MARS/BLUEMECH/FOOT"]]}
const FLAMES: int = 16 # per marked place

# INSTANCE_CUSTOM: x kind (0 flame, 1 glow, 2 flare), y z w dice of the flame.
const FLAME_CODE := """
shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D smoke : filter_linear_mipmap, hint_default_black;
uniform sampler2D glow : filter_linear_mipmap, hint_default_black;
uniform sampler2D flare : filter_linear_mipmap, hint_default_black;
varying float bright;
varying float kind;
void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 look = normalize(at - CAMERA_POSITION_WORLD);
	float roll = (look.x + look.y) * PI * 0.5;
	float size = INSTANCE_CUSTOM.x > 1.5 ? 6.0 : 1.25;
	kind = INSTANCE_CUSTOM.x;
	bright = 1.0;
	if (kind < 0.5) {
		// Life 0.5, its clock runs 3.6 to 4.5 times as fast, slower near the middle.
		float pace = 3.6 * (1.0 + 0.25 * INSTANCE_CUSTOM.y) * (0.5 + 0.5 * INSTANCE_CUSTOM.z);
		float round_ = TIME * pace * 2.0 + INSTANCE_CUSTOM.w;
		float age = fract(round_) * 0.5;
		float angle = fract(sin(floor(round_) * 12.9898 + INSTANCE_CUSTOM.w * 78.233) * 43758.5453) * TAU;
		at += vec3(sin(angle), 0.0, cos(angle)) * 0.5 * INSTANCE_CUSTOM.z;
		at.y += age / pace * 0.5 * (0.75 + 0.5 * INSTANCE_CUSTOM.y);
		size = 0.75 - 0.45 * age;
		roll = 0.5 * age;
		bright = age < 0.1 ? age * 10.0 : (age < 0.3 ? 1.0 : (0.5 - age) * 5.0);
	}
	float c = cos(roll) * size * 2.5; // edge per size, 004DF8DA
	float s = sin(roll) * size * 2.5;
	MODELVIEW_MATRIX = mat4(vec4(c, s, 0.0, 0.0), vec4(-s, c, 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0),
		vec4((VIEW_MATRIX * vec4(at, 1.0)).xyz, 1.0));
}
void fragment() {
	vec3 a = texture(smoke, UV).rgb;
	vec3 b = texture(glow, UV).rgb;
	vec3 d = texture(flare, UV).rgb;
	vec3 c = (kind < 0.5 ? a : (kind < 1.5 ? b : d)) * COLOR.rgb * bright;
	ALBEDO = OUTPUT_IS_SRGB ? c : max(pow(c + (1.0 - min(c.r, min(c.g, c.b))) * 0.3, vec3(2.2)) - (1.0 - min(c.r, min(c.g, c.b))) * 0.0707, vec3(0.0)); // the big renderer adds in linear light: exact over a ground of 0.3
	ALPHA = min(c.r, min(c.g, c.b));
}
"""

var nodes: Dictionary = {} # record name -> Node3D
var walkers: Array = [] # Walker
var floaters: Array = [] # {node, link}
var spots: Array = [] # {node, path, distance, speed}
var quakes: Array = [] # {at, strength, left, offset, shake}
var problems: Array[String] = []

var _race: Node
var _bodies: Dictionary = {} # skinned file -> {scene, way, cycle}, only while building
var _models: Dictionary = {}
var _root: String = ""
var _rng := RandomNumberGenerator.new()
var _due: float = 0.0


# A figure that repeats its animation, on the spot or along a spline.
class Walker:
	extends RefCounted
	var node: Node3D
	var player: AnimationPlayer
	var way := PackedVector3Array() # root path of one round, one point per frame
	var cycle: float = 1.0
	var speed: float = 1.0
	var time: float = 0.0
	var path = null # film_spline.gd
	var start: float = 0.0
	var side: float = 0.0
	var height: float = 0.0
	var marks: Array = []
	var solid: Array = []
	var _round: int = 0
	var _next: int = 0

	# Returns the marks that were passed.
	func step(delta: float) -> Array:
		time += delta * speed
		var round_: int = floori(time / cycle)
		var part: float = clampf(time - round_ * cycle, 0.0, cycle)
		player.seek(part, true)
		if path != null:
			var moved: Vector3 = way_at(part)
			var distance: float = start + round_ * way[way.size() - 1].z + moved.z
			var now: Transform3D = path.pose(fposmod(distance, path.length) if path.length > 0.0 else 0.0)
			now.origin += now.basis * Vector3(side + moved.x, height + moved.y, 0.0)
			for body: Node in solid:
				body.set_meta(WorldMobiles.MOTION_META, now * node.transform.affine_inverse())
			node.transform = now
		if round_ != _round:
			_round = round_
			_next = 0
		var passed: Array = []
		while _next < marks.size() and part * MARK_RATE >= float(marks[_next][0]):
			passed.append(marks[_next])
			_next += 1
		return passed

	func way_at(part: float) -> Vector3:
		var at: float = part / cycle * (way.size() - 1)
		var i: int = clampi(int(at), 0, way.size() - 2)
		return way[i].lerp(way[i + 1], at - i)


# records: raw records of the world; objects: objects.json in Godot axes;
# layers: world_layers.gd or null; race: for sounds and the loose objects.
func build(records: Array, objects: Dictionary, layers, race: Node) -> void:
	name = "WorldLife"
	_race = race
	_rng.seed = 1
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	_root = str(models.get("root", ""))
	var active: Array = records.filter(func(r): return layers == null or layers.active(r))
	var splines := {}
	for s: Dictionary in objects.get("splines", []):
		splines[str(s.name)] = s
	var rides := {} # skeleton name -> payload of its cSplineSkeleton
	var homes := {}
	var aims := {} # spotlight name -> [spline name, payload]
	for r: Dictionary in active:
		match str(r["class"]):
			"cSplineSkeleton":
				var b: PackedByteArray = Marshalls.base64_to_raw(str(r.payload_base64))
				rides[_text(b, 0x4c)] = b
			"cThrusterMobile":
				homes[str(r.name)] = WorldMobiles._place(r)
			"cSpotLightLinker":
				var b: PackedByteArray = Marshalls.base64_to_raw(str(r.payload_base64))
				aims[_text(b, 0x34)] = [str(r.parent), b]
	var links: Dictionary = SplineLink.read(records, objects.get("splines", []), homes, layers)
	var material: ShaderMaterial = null
	for r: Dictionary in active:
		var key: String = str(r.name)
		var b: PackedByteArray = Marshalls.base64_to_raw(str(r.payload_base64))
		match str(r["class"]):
			"cSkeleton", "cLegoStomperMech":
				_add_figure(r, rides.get(key, PackedByteArray()), splines)
			"cThrusterMobile":
				if material == null:
					material = _flame_material()
				_add_floater(r, b, homes[key], links.get(key), material)
			"cModelAndSpotLight":
				_add_spot(r, b, aims.get(key, []), splines)
			"cWheel":
				_add_wheel(r, b)
	for body: Dictionary in _bodies.values():
		body.scene.free()
	_bodies.clear()
	for entry: Dictionary in _models.values():
		if entry.scene != null:
			entry.scene.free()
	_models.clear()


static func _text(b: PackedByteArray, at: int) -> String:
	return b.slice(at, at + 24).get_string_from_ascii()


static func _colour(b: PackedByteArray, at: int) -> Color:
	var c: Vector3 = WorldWater.packed_colour(b, at)
	return Color(c.x, c.y, c.z)


# --- figures -----------------------------------------------------------------

# The skin of a record is its .SKN, or the model when that is the empty default.
static func body_file(r: Dictionary) -> String:
	var skin: String = str(r.files[0].path)
	for file: Dictionary in r.files:
		if str(file.kind) == "SKN" and not str(file.path).to_lower().ends_with("minifig body.skn"):
			skin = str(file.path)
	return skin.replace("\\", "/").get_file().get_basename().to_lower().replace("-", "_")


func _body(file: String) -> Dictionary:
	if _bodies.has(file):
		return _bodies[file]
	var bundle: Dictionary = WorldCache._resolve_bundle("skinned-models-v1")
	var state := GLTFState.new()
	var scene: Node3D = LH.load_gltf(str(bundle.get("root", "")) + file + ".gltf", state)
	if scene == null:
		return {}
	var way := PackedVector3Array([Vector3.ZERO])
	var cycle: float = 0.0
	for entry: Dictionary in state.json.get("animations", []):
		var extras: Dictionary = entry.get("extras", {})
		if str(entry.name) != "run_loop" or float(extras.get("fps", 0.0)) <= 0.0:
			continue
		if int(extras.get("frames", 0)) > 1:
			cycle = float(extras.frames) / float(extras.fps)
		for v: Array in extras.get("root_velocity", []): # original axes: x right, y up, z ahead
			way.append(way[way.size() - 1] + Vector3(v[0], v[1], v[2]) / float(extras.fps))
	if way.size() == 1:
		way.append(Vector3.ZERO)
	var players: Array = scene.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty() or not players[0].has_animation("run_loop"):
		scene.free()
		return {}
	var animation: Animation = players[0].get_animation("run_loop")
	animation.loop_mode = Animation.LOOP_LINEAR
	if cycle > 0.0:
		animation.length = cycle # the step from the last frame back to the first
	_bodies[file] = {"scene": scene, "way": way, "cycle": animation.length}
	return _bodies[file]


func _add_figure(r: Dictionary, ride: PackedByteArray, splines: Dictionary) -> void:
	var file: String = body_file(r)
	var body: Dictionary = _body(file)
	if body.is_empty():
		problems.append("body " + file)
		return
	var walker := Walker.new()
	walker.node = Node3D.new()
	walker.node.name = "Figure%d" % walkers.size()
	walker.node.transform = WorldMobiles._place(r)
	add_child(walker.node)
	var model: Node3D = body.scene.duplicate()
	walker.node.add_child(model)
	walker.player = model.find_children("*", "AnimationPlayer", true, false)[0]
	walker.player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	walker.player.play("run_loop")
	walker.way = body.way
	walker.cycle = body.cycle
	_add_solid(walker, str(r.files[0].get("gltf", "")))
	if not ride.is_empty() and splines.has(_text(ride, 0x34)):
		walker.path = FilmSpline.new(splines[_text(ride, 0x34)])
		walker.side = ride.decode_float(0x64)
		walker.height = ride.decode_float(0x68)
		walker.start = walker.path.length * ride.decode_float(0x6c) * 0.01
		walker.speed = ride.decode_float(0x70)
	if str(r["class"]) == "cLegoStomperMech":
		for start: String in MARKS:
			if str(r.name).to_upper().begins_with(start):
				walker.marks = MARKS[start]
		walker.node.add_to_group(&"lr2_stompers")
	walkers.append(walker)
	nodes[str(r.name)] = walker.node
	walker.step(0.0)
	walker._next = 0 # a mark on frame 0 sounds with the first real step


# Stored COLD shapes of the unskinned model; animals of the air have none.
func _add_solid(walker: Walker, gltf: String) -> void:
	if gltf.is_empty():
		return
	if not _models.has(gltf):
		_models[gltf] = {"scene": WorldObjects._load(_root + gltf)}
	var scene: Node3D = _models[gltf].scene
	if scene == null:
		return
	for body: Node3D in scene.find_children("*", "StaticBody3D", true, false):
		var copy: Node3D = body.duplicate()
		copy.transform = WorldObjects._relative(scene, body)
		walker.node.add_child(copy)
		walker.solid.append(copy)


# --- floating lights ---------------------------------------------------------

func _flame_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = FLAME_CODE
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("smoke", WorldWater.load_picture("COMMON/EFFECTS/COMMON/TEXTURES/SMOKE1.TGA"))
	material.set_shader_parameter("glow", WorldWater.load_picture("COMMON/TEXTURES/BH_FLARE.TGA"))
	material.set_shader_parameter("flare", WorldWater.load_picture("COMMON/EFFECTS/COMMON/TEXTURES/FLARES/FLOATY_FLARE.TGA"))
	return material


# The model without its marker surfaces, and where those were.
func _marked_model(gltf: String) -> Dictionary:
	if _models.has(gltf):
		return _models[gltf]
	var scene: Node3D = WorldObjects._load(_root + gltf)
	var marks := {}
	_models[gltf] = {"scene": scene, "marks": marks}
	if scene == null:
		return _models[gltf]
	var meshes: Array = [scene] if scene is MeshInstance3D else []
	meshes.append_array(scene.find_children("*", "MeshInstance3D", true, false))
	for part: MeshInstance3D in meshes:
		var at: Transform3D = WorldObjects._relative(scene, part)
		var kept := ArrayMesh.new()
		for s: int in range(part.mesh.get_surface_count()):
			var material: Material = part.mesh.surface_get_material(s)
			var mark: String = material.resource_name.to_lower().get_slice(".", 0) if material != null else ""
			var arrays: Array = part.mesh.surface_get_arrays(s)
			if mark in ["thrusterpos01", "thrusterpos02", "flarepos01"]:
				var sum := Vector3.ZERO
				var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				for p: Vector3 in points:
					sum += p
				marks[mark] = at * (sum / maxf(points.size(), 1.0))
				continue
			kept.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			kept.surface_set_material(kept.get_surface_count() - 1, material)
		part.mesh = kept
	return _models[gltf]


func _add_floater(r: Dictionary, b: PackedByteArray, home: Transform3D, link, material: ShaderMaterial) -> void:
	var entry: Dictionary = _marked_model(str(r.files[0].get("gltf", "")) if not r.files.is_empty() else "")
	if entry.scene == null:
		problems.append("model of " + str(r.name))
		return
	var node: Node3D = entry.scene.duplicate()
	node.transform = home
	add_child(node)
	nodes[str(r.name)] = node
	if link != null:
		node.transform = link.step(0.0)
		floaters.append({"node": node, "link": link})
	var sprites: Array = [] # [place, custom, colour]
	for mark: String in entry.marks:
		if mark == "flarepos01":
			sprites.append([entry.marks[mark], Color(2.0, 0.0, 0.0, 0.0), _colour(b, 0xf8)])
			continue
		sprites.append([entry.marks[mark], Color(1.0, 0.0, 0.0, 0.0), _colour(b, 0xf0)])
		for i: int in range(FLAMES):
			sprites.append([entry.marks[mark], Color(0.0, _rng.randf(), _rng.randf(), _rng.randf()), _colour(b, 0xf4)])
	if sprites.is_empty():
		return
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	many.use_custom_data = true
	many.mesh = QuadMesh.new()
	many.instance_count = sprites.size()
	for i: int in range(sprites.size()):
		many.set_instance_transform(i, Transform3D(Basis.IDENTITY, sprites[i][0]))
		many.set_instance_custom_data(i, sprites[i][1])
		many.set_instance_color(i, sprites[i][2])
	var glow := MultiMeshInstance3D.new()
	glow.name = "Flames"
	glow.multimesh = many
	glow.material_override = material
	glow.custom_aabb = AABB(Vector3.ONE * -32.0, Vector3.ONE * 64.0)
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(glow)


# --- spotlights --------------------------------------------------------------

func _add_spot(r: Dictionary, b: PackedByteArray, aim: Array, splines: Dictionary) -> void:
	var node := Node3D.new()
	node.name = "Spot%d" % spots.size()
	node.position = LH.pos(WorldWater._vector(b, 0x64))
	add_child(node)
	nodes[str(r.name)] = node
	var gltf: String = str(r.files[0].get("gltf", "")) if not r.files.is_empty() else ""
	var model: Node3D = WorldObjects._load(_root + gltf) if not gltf.is_empty() else null
	if model != null:
		node.add_child(model)
	else:
		problems.append("model of " + str(r.name))
	_look(node, LH.pos(WorldWater._vector(b, 0x80)))
	if aim.size() == 2 and splines.has(aim[0]):
		var path = FilmSpline.new(splines[aim[0]])
		var spot := {"name": str(r.name), "node": node, "path": path, "speed": aim[1].decode_float(0x4c),
			"distance": path.length * aim[1].decode_float(0x50) * 0.01}
		spots.append(spot)
		_step_spot(spot, 0.0) # the light itself: shared/world_light.gd


static func _look(node: Node3D, way: Vector3) -> void:
	if way.length() > 0.001:
		var up: Vector3 = Vector3.UP if absf(way.normalized().y) < 0.999 else Vector3.RIGHT
		node.basis = Basis.looking_at(way, up)


func _step_spot(spot: Dictionary, delta: float) -> void:
	if spot.path.length <= 0.0:
		return
	spot.distance = fposmod(spot.distance + spot.speed * delta, spot.path.length)
	var way: Vector3 = spot.path.position_at(spot.distance) - spot.node.position
	_look(spot.node, way)
	WorldLight.aim(spot.name, way)


# --- the loose wheel ---------------------------------------------------------

func _add_wheel(r: Dictionary, b: PackedByteArray) -> void:
	var model: Node3D = WorldObjects._load(_root + WHEEL)
	if model == null:
		problems.append("model of " + str(r.name))
		return
	var home: Transform3D = WorldMobiles._place(r)
	var mobiles = _race.get("mobiles") if _race != null else null
	var solid: Array = model.find_children("*", "StaticBody3D", true, false)
	if mobiles == null or solid.is_empty():
		model.transform = home
		add_child(model)
		nodes[str(r.name)] = model
		return
	# Same first part of the payload as a cGeneralMobile: friction, mass, inertia.
	nodes[str(r.name)] = mobiles._add_loose(model, solid, home, b, absf(float(_race.get("source_gravity"))))


# --- running -----------------------------------------------------------------

func _physics_process(delta: float) -> void:
	step(delta)


func step(delta: float) -> void:
	_due += delta * MARK_RATE
	var jolts: bool = _due > 0.999
	if jolts:
		_due = 0.0
	for quake: Dictionary in quakes:
		quake.left -= delta
		if not jolts:
			continue
		var a: float = quake.strength * maxf(quake.left, 0.0) / QUAKE_TIME
		var jolt := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0))
		quake.offset = (quake.offset + jolt * a * 0.01) * 0.8
		quake.shake = quake.offset * a
	quakes = quakes.filter(func(q): return q.left > 0.0)
	for walker: Walker in walkers:
		for mark: Array in walker.step(delta):
			_stomp(walker.node.global_position, mark)
	for ride: Dictionary in floaters:
		ride.node.transform = ride.link.step(delta)
	for spot: Dictionary in spots:
		_step_spot(spot, delta)


func _stomp(at: Vector3, mark: Array) -> void:
	var sounds = _race.get("sounds") if is_instance_valid(_race) else null
	if sounds != null:
		sounds.play(mark[2], at, 1.0)
	if mark[1] > 0:
		quakes.append({"at": at, "strength": float(mark[1]), "left": QUAKE_TIME, "offset": Vector3.ZERO, "shake": Vector3.ZERO})


# How far the view of a car at this place is pushed by the footsteps now
# (right, up, back in view axes), for the camera's h_offset and v_offset.
func shake_at(place: Vector3) -> Vector3:
	var sum := Vector3.ZERO
	for quake: Dictionary in quakes:
		sum += quake.shake * maxf(1.0 - place.distance_to(quake.at) / QUAKE_RANGE, 0.0)
	return sum
