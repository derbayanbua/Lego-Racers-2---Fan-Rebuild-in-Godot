# Visible weapon and pickup effects. Display only: nothing here moves a car,
# hits anyone or changes a timer of weapon_manager.gd.
#
# Decoded from the original program (static reading, addresses in brackets) [O]:
#  blending  1 alpha, 2 one/inv-src-colour, 3 alpha-additive, 4 additive,
#            5 zero/inv-src-alpha (004DCCC0). One premultiplied shader covers all.
#  fireball  1 sprite of 5 x 5, 16 frames of 80 ms, blend 4 (00473F80, 004712C0)
#  sparks    speed 0.15 * size per step plus up to 0.2 of it, x0.99 and 0.0005
#            fall per step, 0.25 large, twinkle, fade after 65 % (00473FB0, 004718D0)
#  ring      flat, 24 pieces, inner radius 0.1 * width .. 50 * a, 16 textures of
#            60 ms, fades over the outer half, blend 4 (00474010, 00471F40)
#  flash     1 to 0 over its time, weaker with the distance (00474120, 00473050)
#  Nemesis   whirl of 8 rings with 16 points, 0.3 r * 1.5^i wide, 0.8 r apart,
#            7 rings of 6 wisps, 3 behind the car, frames 15/s (004878B0, 004882E0)
#  oil slick ground square of half size 3.5, last 10 s fade to a half (00488D90, 00488BB0)
#  Shockwave 250 sparks drawn in, 6 walls running inwards 0.75 per step
#            (x1.01 per step), then ring, yellow flash (0048A2F0, 0048A650, 0048A4FE)
#  Bloodhound 8 flames and a glow 2.2 behind, 1.2 s run-up (00482B00, 004822DE)
#  Corkscrew 8 trail squares from 2 behind, one smoke puff per step (004852E0, 00470AD0)
#            hit: 5 rocks, speed 20 up to 1 rad off the vertical plus up to 4 per
#            axis, tumbling up to 10 rad/s (00474070, 004725D0); on the ground a
#            skid mark 1.5 wide, 4 pictures per width (00485160, 0047A000)
#  dust      an orange puff per step round the Nemesis' foot (00487CC0, 004706D0)
#  shaking   every view: jolts of 0.01 * strength * rest of the time, x0.8 per
#            step (0046FBA7); Shockwave 4 s, strength 10 (0048A528)
#  Slizer    one star and one band piece per step (0048CA50), 0.6 s per turn
#  Thunderball bubble round the car, 2.0 + 0.005 per step, opaque after 0.5 s,
#            dented surface, blend 2 (0048F060, 0048F850); ring at the burst
#  shield    2.5 s: 1..0 in 0.2 s, dark, 0..1 in the last 0.5 s (0044AEC0)
#  pickup    two shells of 1.34 turning against each other in opposite colours,
#            band of radius 0.95, colour circle in 5 s (00490830, 00490E50, 00491040);
#            the parts of the bonus games have two flat ones, no band (00491220, 004914B0)
# 30 steps per second (0049A690); a sprite is 2.5 times as wide as its size (004DF8DA).
# Rebuild assumptions [A]: the
# turning direction of the walls and drawn-in sparks, wall centre at car height +1,
# pace of the bubble dents, order of the shell rotations, shield texture laid on
# by view direction, rocks fly 3 s through everything, the mark stays 5 s and
# darkens by half, dust lives like the smoke, pickup shells seen from outside only,
# blend 2 with one background factor for all three colours.
extends Node3D

const ModelMaterial = preload("res://shared/model_material.gd")

const STEP_RATE: float = 30.0
const SPARKS: int = 1000
const SHOCK_SPARKS: int = 250
const SHOCK_CHARGE: float = 3.0
const TRAIL_LIFE: float = 1.0
const EVERYWHERE := AABB(Vector3(-200, -200, -200), Vector3(400, 400, 400))

const SHADER := """
shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D tex : repeat_enable, filter_linear_mipmap, hint_default_white;
uniform int kind = 0; // 0 mesh, 1 sprite, 2 sparks, 3 drawn-in sparks, 4 bubble, 5 screen, 6 shield
uniform int blend = 4;
uniform vec4 tint = vec4(1.0);
uniform float age = 0.0;
uniform float span = 1.0;
uniform vec4 region = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec2 repeat = vec2(1.0);
uniform mat3 spin = mat3(1.0);
uniform bool front_only = false;
uniform float cap = 1000.0; // sprites: edge at most this part of the view width (004DF7D0)
varying float bright;

mat4 sprite(vec3 at, mat4 view, vec2 size, float roll) {
	float c = cos(roll) * 2.5;
	float s = sin(roll) * 2.5;
	return mat4(vec4(c * size.x, s * size.x, 0.0, 0.0), vec4(-s * size.y, c * size.y, 0.0, 0.0),
		vec4(0.0, 0.0, 1.0, 0.0), vec4((view * vec4(at, 1.0)).xyz, 1.0));
}

void vertex() {
	bright = 1.0;
	vec3 at = MODEL_MATRIX[3].xyz;
	float n = age * 30.0;
	float u = age / span;
	if (kind == 1) {
		MODELVIEW_MATRIX = sprite(at, VIEW_MATRIX, vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz)), INSTANCE_CUSTOM.x);
		MODELVIEW_MATRIX[0] *= min(1.0, cap * 2.0 * max(-MODELVIEW_MATRIX[3].z, 0.0) / (PROJECTION_MATRIX[0][0] * max(length(MODELVIEW_MATRIX[0].xyz), 0.0001)));
		MODELVIEW_MATRIX[1] *= min(1.0, cap * 2.0 * max(-MODELVIEW_MATRIX[3].z, 0.0) / (PROJECTION_MATRIX[0][0] * max(length(MODELVIEW_MATRIX[1].xyz), 0.0001)));
	} else if (kind == 2) {
		float way = (1.0 - pow(0.99, n)) / 0.01;
		at += INSTANCE_CUSTOM.xyz * way - vec3(0.0, 0.05 * (n - way), 0.0);
		MODELVIEW_MATRIX = sprite(at, VIEW_MATRIX, vec2(0.25), 0.0);
		float twinkle = 0.5 + 0.5 * sin(age * 12.566371 + INSTANCE_CUSTOM.w);
		bright = mix(1.0, twinkle, min(u * 4.0, 1.0)) * clamp((1.0 - u) / 0.35, 0.0, 1.0);
	} else if (kind == 3) {
		float turn = 0.005 * n + 0.00125 * n * n;
		vec3 p = INSTANCE_CUSTOM.xyz * mix(INSTANCE_CUSTOM.w, 3.0, u);
		at += vec3(p.x * cos(turn) + p.z * sin(turn), p.y, p.z * cos(turn) - p.x * sin(turn));
		MODELVIEW_MATRIX = sprite(at, VIEW_MATRIX, vec2(0.25), 0.0);
		bright = min(min(u * 4.0, (1.0 - u) * 10.0), 1.0);
	} else if (kind == 4) {
		float row = floor(UV.y * 16.0 + 0.5);
		float t = mod(n + fract(sin(row * 12.9898) * 43758.5453) * 16.0, 16.0);
		VERTEX *= mix(1.0, 0.9375 + (8.0 - abs(t - 8.0)) / 32.0, span);
	} else if (kind == 5) {
		//SCREEN
		bright = clamp(1.0 - distance(CAMERA_POSITION_WORLD, at) / span, 0.0, 1.0) * age;
	} else {
		VERTEX = spin * VERTEX;
	}
}

void fragment() {
	if (front_only && !FRONT_FACING) { discard; }
	vec2 uv = kind == 6 ? (NORMAL.xy * 0.5 + 0.5) * 2.0 : UV * repeat;
	vec4 c = texture(tex, uv * region.zw + region.xy) * COLOR * tint * bright;
	c = clamp(c, 0.0, 1.0);
	if (blend == 1) { c.rgb *= c.a; }
	else if (blend == 2) { c.a = min(c.r, min(c.g, c.b)); } // exact for grey, no factor per channel exists
	else if (blend == 3) { c.rgb *= c.a; c.a = 0.0; }
	else if (blend == 4) { c.a = 0.0; }
	else if (blend == 6) { c = vec4(0.0, 0.0, 0.0, min(c.r, min(c.g, c.b))); } // darkens by the picture
	else { c.rgb = vec3(0.0); }
	// The original mixes display values, and so does the Compatibility renderer.
	ALBEDO = OUTPUT_IS_SRGB ? c.rgb : max(pow(c.rgb + (1.0 - c.a) * 0.3, vec3(2.2)) - (1.0 - c.a) * 0.0707, vec3(0.0)); // the big renderer adds in linear light: exact over a ground of 0.3
	ALPHA = c.a;
}
"""
static var _shader: Shader
static var _screen_shader: Shader


# Collects quads in one surface. Corners a, b carry the top of the texture cell.
class Quads:
	var mesh := ArrayMesh.new()
	var _v := PackedVector3Array()
	var _uv := PackedVector2Array()
	var _c := PackedColorArray()

	func add(a: Vector3, b: Vector3, c: Vector3, d: Vector3, cell: Rect2, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
		var x: Vector2 = Vector2(cell.size.x, 0.0)
		var y: Vector2 = Vector2(0.0, cell.size.y)
		_v.append_array([a, b, c, b, d, c])
		_uv.append_array([cell.position, cell.position + x, cell.position + y, cell.position + x, cell.end, cell.position + y])
		_c.append_array([ca, cb, cc, cb, cd, cc])

	func commit() -> void:
		mesh.clear_surfaces()
		if not _v.is_empty():
			var arrays: Array = []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = _v
			arrays[Mesh.ARRAY_TEX_UV] = _uv
			arrays[Mesh.ARRAY_COLOR] = _c
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_v = PackedVector3Array()
		_uv = PackedVector2Array()
		_c = PackedColorArray()


var items: Array[Dictionary] = []
var shake_offset := Vector3.ZERO
var gravity: float = 25.0
var texture_source: Callable
var _pickups: Array[Dictionary] = []
var _shells: Array[MultiMeshInstance3D] = []
var _shown: Array[Transform3D] = []
var _flat := Vector3.ZERO # shape of the shells around bonus parts
var _pickup_age: float = 0.0


func tick(delta: float) -> void:
	var alive: Array[Dictionary] = []
	for item: Dictionary in items:
		item.age = float(item.age) + delta
		if item.step.call(item, delta):
			alive.append(item)
		else:
			_free_item(item)
	items = alive
	_tick_pickups(delta)


func clear() -> void:
	for item: Dictionary in items:
		_free_item(item)
	items.clear()
	shake_offset = Vector3.ZERO


func kinds() -> Array:
	return items.map(func(item: Dictionary) -> String: return item.kind)


func _free_item(item: Dictionary) -> void:
	for node: Variant in item.nodes:
		if is_instance_valid(node):
			(node as Node).queue_free()
	if item.has("undo"):
		item.undo.call()


func _item(kind: String, nodes: Array, step: Callable, data: Dictionary = {}) -> Dictionary:
	var item: Dictionary = {"kind": kind, "nodes": nodes, "step": step, "age": 0.0, "clock": 0.0}
	item.merge(data)
	items.append(item)
	return item


# Whole original steps that fall into this tick.
func _steps(item: Dictionary, delta: float) -> int:
	item.clock = float(item.clock) + delta * STEP_RATE
	var count: int = int(item.clock + 0.001)
	item.clock = float(item.clock) - count
	return count


# ---------------------------------------------------------------- building blocks

func _material(texture: String, blend: int, kind: int = 0, colour: Color = Color.WHITE) -> ShaderMaterial:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
		_screen_shader = Shader.new()
		# A POSITION written in any branch replaces the position of all kinds, so
		# only the screen shader has it.
		_screen_shader.code = SHADER.replace("fog_disabled;", "fog_disabled, depth_test_disabled;").replace("//SCREEN", "POSITION = vec4(VERTEX.x, VERTEX.y * sign(PROJECTION_MATRIX[1][1]), 0.5, 1.0);")
	var material := ShaderMaterial.new()
	material.shader = _screen_shader if kind == 5 else _shader
	material.set_shader_parameter("kind", kind)
	material.set_shader_parameter("blend", blend)
	material.set_shader_parameter("tint", colour)
	if not texture.is_empty():
		material.set_shader_parameter("tex", texture_source.call(texture))
	return material


func _instance(mesh: Mesh, material: Material, parent: Node = self) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 200.0 if parent == self else 0.0
	parent.add_child(node)
	return node


func _many(mesh: Mesh, material: Material, count: int, custom: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = count
	for i: int in range(count):
		mm.set_instance_color(i, Color.BLACK)
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = EVERYWHERE
	add_child(node)
	return node


static func _square(size: float = 1.0) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	return quad


# Cell i of a picture sheet with four columns, half a texel inside its edge.
static func cell(i: int, rows: int, texels: Vector2) -> Rect2:
	var size := Vector2(0.25, 1.0 / rows)
	var inset := Vector2(0.5, 0.5) / texels
	return Rect2(Vector2(i % 4, int(i / 4.0)) * size + inset, size - inset * 2.0)


static func _grey(value: float) -> Color:
	return Color(value, value, value, value)


# ---------------------------------------------------------------- shared bursts

func fireball(at: Vector3) -> void:
	var node := _instance(_square(5.0), _material("explosion", 4, 1))
	node.position = at
	_item("fireball", [node], _step_fireball)


func _step_fireball(item: Dictionary, _delta: float) -> bool:
	var frame: int = int(item.age / 0.08)
	var c: Rect2 = cell(mini(frame, 15), 4, Vector2(256, 256))
	item.nodes[0].material_override.set_shader_parameter("region", Vector4(c.position.x, c.position.y, c.size.x, c.size.y))
	return frame < 16


func sparks(at: Vector3, count: int, size: float, colour: Color, seconds: float = 3.0) -> void:
	var node := _many(_square(), _material("spark", 4, 2, colour), count, true)
	node.position = at
	node.material_override.set_shader_parameter("span", seconds)
	var speed: float = 0.15 * size
	for i: int in range(count):
		var way: Vector3 = _direction() * speed + Vector3(randf(), randf(), randf()) * 0.2 * speed
		node.multimesh.set_instance_transform(i, Transform3D.IDENTITY)
		node.multimesh.set_instance_color(i, Color.WHITE)
		node.multimesh.set_instance_custom_data(i, Color(way.x, way.y, way.z, TAU * (randi() % 16) / 16.0))
	_item("sparks", [node], _step_timed, {"life": seconds})


func _step_timed(item: Dictionary, _delta: float) -> bool:
	item.nodes[0].material_override.set_shader_parameter("age", item.age)
	return item.age < item.life


static func _direction() -> Vector3:
	var y: float = randf_range(-1.0, 1.0)
	var turn: float = randf() * TAU
	return Vector3(cos(turn) * sqrt(1.0 - y * y), y, sin(turn) * sqrt(1.0 - y * y))


func ring(at: Vector3, a: float, width: float, seconds: float, inner: Color, outer: Color, follow: Node3D = null) -> void:
	var quads := Quads.new()
	var node := _instance(quads.mesh, _material("ring", 4))
	node.position = at
	_item("ring", [node], _step_ring, {"quads": quads, "to": 50.0 * a, "width": width, "life": seconds,
		"inner": inner, "outer": outer, "follow": follow})


func _step_ring(item: Dictionary, _delta: float) -> bool:
	if item.age >= item.life:
		return false
	if item.follow != null and is_instance_valid(item.follow):
		item.nodes[0].position = item.follow.global_position
	var r: float = lerpf(0.1 * item.width, item.to, item.age / item.life)
	var light: float = minf(2.0 * (1.0 - r / item.to), 1.0)
	var inner: Color = item.inner * light
	var outer: Color = item.outer * light
	var frame: int = int(item.age / 0.06)
	for k: int in range(24):
		var u := Vector3(cos(TAU * k / 24.0), 0.0, sin(TAU * k / 24.0))
		var v := Vector3(cos(TAU * (k + 1) / 24.0), 0.0, sin(TAU * (k + 1) / 24.0))
		item.quads.add(u * r, v * r, u * (r + item.width), v * (r + item.width),
			cell((frame + k) % 16, 4, Vector2(256, 128)), inner, inner, outer, outer)
	item.quads.commit()
	return true


# One square over every view; each camera weakens it by its own distance.
func flash(at: Vector3, colour: Color, seconds: float, distance: float) -> void:
	var node := _instance(_square(2.0), _material("", 3, 5, colour))
	node.position = at
	node.custom_aabb = AABB(Vector3.ONE * -distance, Vector3.ONE * 2.0 * distance)
	node.material_override.render_priority = 127
	node.material_override.set_shader_parameter("span", distance)
	_item("flash", [node], _step_flash, {"life": seconds})


func _step_flash(item: Dictionary, _delta: float) -> bool:
	item.nodes[0].material_override.set_shader_parameter("age", maxf(1.0 - item.age / item.life, 0.0))
	return item.age < item.life


func shake(seconds: float) -> void:
	_item("shake", [], _step_shake, {"life": seconds, "strength": 10.0, "offset": Vector3.ZERO})


func _step_shake(item: Dictionary, delta: float) -> bool:
	shake_offset -= item.offset
	if item.age >= item.life:
		return false
	var jolt: float = 0.01 * item.strength * (1.0 - item.age / item.life)
	for _step: int in range(_steps(item, delta)):
		item.offset = 0.8 * (item.offset + Vector3(randf_range(-jolt, jolt), randf_range(-jolt, jolt), randf_range(-jolt, jolt)))
	shake_offset += item.offset
	return true


# models: as many bodies as rocks.
func rocks(at: Vector3, models: Array) -> void:
	var flights: Array = []
	for rock: Node3D in models:
		add_child(rock)
		rock.position = at
		var turn: float = randf() * TAU
		var tilt: float = randf()
		flights.append({"speed": 20.0 * Vector3(sin(tilt) * sin(turn), cos(tilt), sin(tilt) * cos(turn)) + 4.0 * Vector3(randf(), randf(), -randf()),
			"spin": 10.0 * Vector3(randf(), randf(), randf())})
	_item("rocks", models, _step_rocks, {"flights": flights})


func _step_rocks(item: Dictionary, delta: float) -> bool:
	for i: int in range(item.nodes.size()):
		var flight: Dictionary = item.flights[i]
		flight.speed += Vector3.DOWN * gravity * delta
		item.nodes[i].position += flight.speed * delta
		item.nodes[i].basis = Basis(flight.spin.normalized(), flight.spin.length() * delta) * item.nodes[i].basis
	return item.age < 3.0


# ---------------------------------------------------------------- bonus vortex

# The whirl of a bonus game (00439BD0, 00439A20): 6 rings of 16 points, radius
# 1.5 * 1.2^i, 0.8 apart, from 3.5 below its place; one picture per ring and step.
# 5 rings of 6 wisps turn against each other with (3 + i) rad/s.
# game: -1 nobody was in it yet, 0 easy, 1 hard.
const VORTEX_COLOURS := {-1: [Color8(160, 160, 255, 70), Color8(255, 255, 0)],
	0: [Color8(160, 255, 160, 70), Color8(255, 0, 255)], 1: [Color8(255, 160, 160, 70), Color8(0, 255, 255)]}

func vortex(at: Vector3, game: int) -> void:
	var whirl := Quads.new()
	var wisps := Quads.new()
	var nodes: Array = [_instance(whirl.mesh, _material("nemesis_whirl", 1)), _instance(wisps.mesh, _material("nemesis_wisp", 2))]
	for node: Node3D in nodes:
		node.position = at + Vector3.DOWN * 3.5
	_item("vortex", nodes, _step_vortex, {"whirl": whirl, "wisps": wisps, "colours": VORTEX_COLOURS[game],
		"phases": range(5).map(func(_i: int) -> float: return randf() * TAU)})


func _step_vortex(item: Dictionary, delta: float) -> bool:
	var t: float = item.age
	var body: Color = item.colours[0]
	var strip: Color = item.colours[1]
	var centres := PackedVector3Array()
	var rings: Array[PackedVector3Array] = []
	for i: int in range(6):
		var turn: float = i * 0.6 + t * 0.5
		centres.append(Vector3(cos(turn) * (i + 1) * 0.2, i * 0.8, -sin(turn) * (i + 1) * 0.2))
		var points := PackedVector3Array()
		for k: int in range(17):
			var step: float = TAU * k / 16.0
			points.append(centres[i] + 1.5 * pow(1.2, i) * Vector3(cos(2.0 * t + step), 0.1 * cos(2.6 * t + step), -sin(2.0 * t + step)))
		rings.append(points)
	for i: int in range(5):
		var top: Color = Color(body, 0.0) if i == 4 else body
		for k: int in range(16):
			item.whirl.add(rings[i][k], rings[i][k + 1], rings[i + 1][k], rings[i + 1][k + 1],
				cell((int(t * STEP_RATE) + i) % 16, 4, Vector2(256, 256)), body, body, top, top)
		item.phases[i] += (3.0 + i) * (1.0 if i % 2 == 1 else -1.0) * delta
		var wide: float = 1.65 * pow(1.2, i) + 0.2
		var last := Vector3.ZERO
		for k: int in range(7):
			var step: float = deg_to_rad(15.0) * k
			var point: Vector3 = centres[i] + wide * Vector3(1.1 * cos(item.phases[i] + step), 0.1 * cos(2.6 * t + step), -1.1 * sin(item.phases[i] + step))
			if k > 0:
				var left: Color = Color.BLACK if k == 1 else strip
				var right: Color = Color.BLACK if k == 6 else strip
				var up := Vector3.UP * 0.2 * wide
				item.wisps.add(last, point, last + up, point + up, cell(k - 1, 2, Vector2(256, 64)), left, right, left, right)
			last = point
	item.whirl.commit()
	item.wisps.commit()
	return true


# Dust round a golden brick (0043B980): a flake every 20 ms on a sphere of 1.5,
# 0.25 large, for 5/3 s; brightness follows half a sine.
func brick_dust(parent: Node3D) -> void:
	var dust := CPUParticles3D.new()
	dust.amount = 85
	dust.lifetime = 5.0 / 3.0
	dust.preprocess = dust.lifetime
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	dust.emission_sphere_radius = 1.5
	dust.gravity = Vector3.ZERO
	dust.mesh = _square(0.25)
	dust.material_override = _material("spark", 4, 1)
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color.BLACK, Color(0.707, 0.707, 0.707), Color.WHITE, Color(0.707, 0.707, 0.707), Color.BLACK])
	ramp.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	dust.color_ramp = ramp
	parent.add_child(dust)


# ---------------------------------------------------------------- Nemesis

func nemesis(effect: Dictionary, car: Node3D) -> void:
	var whirl := Quads.new()
	var wisps := Quads.new()
	var phases: Array = range(7).map(func(_i: int) -> float: return randf() * TAU)
	_item("nemesis", [_instance(whirl.mesh, _material("nemesis_whirl", 2)), _instance(wisps.mesh, _material("nemesis_wisp", 2))],
		_step_nemesis, {"effect": effect, "car": car, "whirl": whirl, "wisps": wisps, "phases": phases, "base": car.global_position})
	_item("dust", [_many(_square(), _material("smoke", 2, 1, Color8(255, 144, 48)), 16, true)], _step_smoke, {"effect": effect, "born": [], "foot": items.back()})


func _step_nemesis(item: Dictionary, delta: float) -> bool:
	var effect: Dictionary = item.effect
	if effect.get("ended", false):
		return false
	item.base = effect.position
	for node: Node3D in item.nodes:
		node.position = item.base
	var r: float = effect.source_radius
	var t: float = item.age
	var lean: float = minf(r / 0.4, 1.0) * 0.2
	var frame: int = int(t * 15.0)
	var centres := PackedVector3Array()
	var rings: Array[PackedVector3Array] = []
	for i: int in range(8):
		centres.append(Vector3(cos(i * 0.6 + t) * (i + 1) * lean, i * r * 0.8, -sin(i * 0.6 + t) * (i + 1) * lean))
		var wide: float = 0.3 * r * pow(1.5, i)
		var points := PackedVector3Array()
		for k: int in range(17):
			var turn: float = TAU * k / 16.0
			points.append(centres[i] + wide * Vector3(cos(2.0 * t + turn), 0.1 * cos(2.6 * t + turn), -sin(2.0 * t + turn)))
		rings.append(points)
	var orange := Color8(255, 144, 48)
	var pink := Color8(255, 112, 112)
	for i: int in range(7):
		var top: Color = Color.BLACK if i == 6 else orange
		for k: int in range(16):
			item.whirl.add(rings[i][k], rings[i][k + 1], rings[i + 1][k], rings[i + 1][k + 1],
				cell((frame + k) % 16, 4, Vector2(256, 256)), orange, orange, top, top)
		item.phases[i] += (6.0 + i) * 1.1 * delta
		var wide: float = 0.33 * r * pow(1.5, i) + 0.2
		var last := Vector3.ZERO
		for k: int in range(7):
			var turn: float = float(item.phases[i]) + deg_to_rad(15.0) * k
			var point: Vector3 = centres[i] + wide * Vector3(1.1 * cos(turn), 0.1 * cos(2.6 * t + deg_to_rad(15.0) * k), -1.1 * sin(turn))
			if k > 0:
				var left: Color = Color.BLACK if k == 1 else pink
				var right: Color = Color.BLACK if k == 6 else pink
				var up := Vector3.UP * 0.2 * wide
				item.wisps.add(last, point, last + up, point + up, cell(k - 1, 2, Vector2(256, 64)), left, right, left, right)
			last = point
	item.whirl.commit()
	item.wisps.commit()
	return true


func slick(effect: Dictionary, ground: Dictionary) -> void:
	var node := _instance(_square(7.0), _material("oilslick", 5))
	var normal: Vector3 = ground.get("normal", Vector3.UP)
	var side: Vector3 = normal.cross(Vector3.FORWARD if absf(normal.z) < 0.9 else Vector3.RIGHT).normalized()
	node.transform = Transform3D(Basis(side, normal.cross(side), normal), Vector3(ground.get("position", effect.position)) + normal * 0.1)
	_item("slick", [node], _step_slick, {"effect": effect})


func _step_slick(item: Dictionary, _delta: float) -> bool:
	item.nodes[0].material_override.set_shader_parameter("tint", _grey(1.0 - maxf(item.age - 10.0, 0.0) / 20.0))
	return not item.effect.get("ended", false)


# ---------------------------------------------------------------- Shockwave

func shockwave(effect: Dictionary, car: Node3D) -> void:
	var drawn := _many(_square(), _material("spark", 4, 3), SHOCK_SPARKS, true)
	drawn.material_override.set_shader_parameter("span", SHOCK_CHARGE)
	for i: int in range(SHOCK_SPARKS):
		var way: Vector3 = _direction()
		drawn.multimesh.set_instance_transform(i, Transform3D.IDENTITY)
		drawn.multimesh.set_instance_color(i, Color8(255, 48 + 16 * (i % 4), 0))
		drawn.multimesh.set_instance_custom_data(i, Color(way.x, way.y, way.z, randf_range(10.0, 15.0)))
	var tube := Quads.new()
	for k: int in range(32):
		var u := Vector3(cos(TAU * k / 32.0), 0.5, sin(TAU * k / 32.0))
		var v := Vector3(cos(TAU * (k + 1) / 32.0), 0.5, sin(TAU * (k + 1) / 32.0))
		tube.add(u, v, u - Vector3.UP, v - Vector3.UP, Rect2(k / 4.0, 0.0, 0.25, 1.0), Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE)
	tube.commit()
	var walls := _many(tube.mesh, _material("shock", 4), 6, false)
	_item("shock_charge", [drawn, walls], _step_shockwave, {"effect": effect, "car": car,
		"radii": range(6).map(func(i: int) -> float: return 80.0 + 10.0 * i), "turn": 0.0, "speed": 0.75})


func _step_shockwave(item: Dictionary, delta: float) -> bool:
	if item.effect.get("ended", false) or item.age >= SHOCK_CHARGE:
		return false
	var at: Vector3 = item.car.global_position
	item.nodes[0].position = at
	item.nodes[0].material_override.set_shader_parameter("age", item.age)
	item.nodes[1].position = at + Vector3.UP
	var steps: int = _steps(item, delta)
	item.turn += TAU / 256.0 * steps
	for _step: int in range(steps):
		for i: int in range(6):
			if item.age < 0.7 * SHOCK_CHARGE:
				item.radii[i] -= item.speed
				if item.radii[i] < 5.0:
					item.radii[i] += 60.0
			elif item.radii[i] >= 5.0:
				item.radii[i] -= item.speed
		item.speed *= 1.01
	for i: int in range(6):
		var r: float = item.radii[i]
		var wide: float = maxf(r, 0.001)
		var basis_now := Basis(Vector3.UP, item.turn * (1.0 if i % 2 == 0 else -1.0)) * Basis.from_scale(Vector3(wide, (0.5 + 0.5 * wide / 80.0) * 30.0, wide))
		item.nodes[1].multimesh.set_instance_transform(i, Transform3D(basis_now, Vector3.ZERO))
		item.nodes[1].multimesh.set_instance_color(i, _grey(0.5 * _shock_curve(r)))
	return true


static func _shock_curve(r: float) -> float:
	return clampf(minf((r - 5.0) / 15.0, (80.0 - r) / 60.0), 0.0, 1.0)


# ---------------------------------------------------------------- flying weapons

func bloodhound(effect: Dictionary) -> void:
	var quads := Quads.new()
	var flames := _instance(quads.mesh, _material("engine", 2), effect.node)
	var glow := _instance(_square(0.5), _material("spark", 2, 1), effect.node)
	glow.position = Vector3(0.0, 0.3, 2.2)
	_item("bloodhound", [flames, glow], _step_bloodhound, {"effect": effect, "quads": quads})


func _step_bloodhound(item: Dictionary, _delta: float) -> bool:
	if item.effect.get("ended", false):
		return false
	var thrust: float = minf(item.age / 1.2, 1.0) * randf_range(0.7, 1.0)
	var light: Color = _grey(thrust)
	var c: Rect2 = cell(randi() % 3, 1, Vector2(128, 32))
	var tip := Vector3(0.0, 0.3, 2.2 + 3.0 * thrust)
	for k: int in range(8):
		var a := Vector3(0.28 * cos(TAU * k / 8.0), 0.3 + 0.28 * sin(TAU * k / 8.0), 2.2)
		var b := Vector3(0.28 * cos(TAU * (k + 1) / 8.0), 0.3 + 0.28 * sin(TAU * (k + 1) / 8.0), 2.2)
		item.quads.add(tip, tip, a, b, c, light, light, light, light)
	item.quads.commit()
	item.nodes[1].material_override.set_shader_parameter("tint", light)
	return true


func corkscrew(effect: Dictionary) -> void:
	var quads := Quads.new()
	var trail := _instance(quads.mesh, _material("trail", 2), effect.node)
	_item("corkscrew", [trail], _step_corkscrew, {"effect": effect, "quads": quads})
	var smoke := _many(_square(), _material("smoke", 2, 1), 16, true)
	_item("smoke", [smoke], _step_smoke, {"effect": effect, "born": []})
	var strip := Quads.new()
	var old: Array = items.filter(func(i): return i.kind == "furrow" and i.effect.get("ended", false))
	if old.size() > 3: # the original keeps the last 128 pieces
		_free_item(old[0])
		items.erase(old[0])
	var item: Dictionary = _item("furrow", [_instance(strip.mesh, _material("furrow", 6)), _instance(strip.mesh, _material("furrow_edge", 2))], _step_furrow,
		{"effect": effect, "quads": strip, "path": [], "length": 0.0})
	item.nodes[1].material_override.render_priority = 1 # first darker, then brighter (0x47A920)


func _step_corkscrew(item: Dictionary, _delta: float) -> bool:
	if item.effect.get("ended", false):
		return false
	var z: float = 2.0
	var half: float = 0.75
	for k: int in range(8):
		item.quads.add(Vector3(-half, half, z), Vector3(half, half, z), Vector3(-half, -half, z), Vector3(half, -half, z),
			cell((int(item.age * STEP_RATE) + k) % 4, 1, Vector2(512, 128)), Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE)
		z += (16.0 + randi() % 32) / 256.0
		half -= 0.09
	item.quads.commit()
	return true


func _step_furrow(item: Dictionary, delta: float) -> bool:
	var ground: Dictionary = item.effect.get("ground", {})
	if item.effect.get("ended", false) or ground.is_empty():
		return true
	var normal: Vector3 = ground.normal
	var at: Vector3 = Vector3(ground.position) + normal * 0.05
	var side: Vector3 = item.effect.velocity.cross(normal).normalized() * 0.75
	# A corner every fourth step, the last one goes with the drill.
	item.clock += delta * STEP_RATE
	if item.path.size() > 1 and item.clock < 4.0:
		item.path.pop_back()
	else:
		item.clock = 0.0
	if not item.path.is_empty():
		item.length = item.path.back().v + at.distance_to(item.path.back().at) * 4.0 / 1.5
	item.path.append({"at": at, "side": side, "v": item.length})
	var end := Color8(16, 16, 16, 32)
	var middle := Color8(128, 128, 128)
	for i: int in range(item.path.size() - 1):
		var a: Dictionary = item.path[i]
		var b: Dictionary = item.path[i + 1]
		var ca: Color = end if i == 0 else middle
		item.quads.add(a.at - a.side, a.at + a.side, b.at - b.side, b.at + b.side, Rect2(0.0, a.v, 1.0, b.v - a.v), ca, ca, middle, middle)
	item.quads.commit()
	return true


# One puff per step that lives 15 steps, in a ring of 16 places.
func _step_smoke(item: Dictionary, delta: float) -> bool:
	var mm: MultiMesh = item.nodes[0].multimesh
	var steps: int = _steps(item, delta)
	for puff: Dictionary in item.born:
		puff.n += steps
	item.born = item.born.filter(func(puff: Dictionary) -> bool: return puff.n < 15)
	var ended: bool = item.effect.get("ended", false)
	if not ended and steps > 0:
		if item.has("foot"):
			var r: float = 1.5 * float(item.effect.source_radius)
			item.born.append({"n": 0, "at": item.foot.base + Vector3(randf_range(-r, r), 0.0, randf_range(-r, r)), "size": r * randf_range(0.5, 1.0)})
		else:
			item.born.append({"n": 0, "at": item.effect.position + Vector3.DOWN * 0.5, "size": randf_range(0.5, 1.0)})
	for i: int in range(16):
		if i >= item.born.size():
			mm.set_instance_color(i, Color.BLACK)
			continue
		var puff: Dictionary = item.born[i]
		var light: float = 0.2 * puff.n if puff.n < 5 else 1.0 - 0.1 * (puff.n - 5)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * puff.size), puff.at))
		mm.set_instance_custom_data(i, Color(0, 0, 0, 0))
		mm.set_instance_color(i, _grey(0.5 * light))
	return not ended or not item.born.is_empty()


func slizer(effect: Dictionary) -> void:
	var quads := Quads.new()
	_item("slizer", [_instance(quads.mesh, _material("band", 2)), _many(_square(), _material("star", 2, 1), 48, true)],
		_step_slizer, {"effect": effect, "quads": quads, "band": [], "stars": []})


func _step_slizer(item: Dictionary, delta: float) -> bool:
	var effect: Dictionary = item.effect
	var ended: bool = effect.get("ended", false)
	for link: Dictionary in item.band:
		link.age += delta
	for star: Dictionary in item.stars:
		star.age += delta
		star.at += star.drift * delta
	item.band = item.band.filter(func(link: Dictionary) -> bool: return link.age < TRAIL_LIFE)
	item.stars = item.stars.filter(func(star: Dictionary) -> bool: return star.age * 1.5 < 1.0)
	if not ended and _steps(item, delta) > 0:
		var turn: float = TAU * item.age / 0.6
		var rim := Vector3(sin(turn), 0.0, cos(turn))
		item.band.push_front({"at": effect.position, "side": effect.velocity.cross(Vector3.UP).normalized() * 1.8, "age": 0.0})
		item.stars.append({"at": effect.position + rim + Vector3.DOWN * 0.5, "drift": 4.0 * (rim + Vector3.UP * 0.81525),
			"roll": 0.2 * turn, "age": 0.0})
	for i: int in range(mini(item.band.size(), 64) - 1):
		var a: Dictionary = item.band[i]
		var b: Dictionary = item.band[i + 1]
		var wide_a: Vector3 = a.side * (1.0 + 0.35 * a.age)
		var wide_b: Vector3 = b.side * (1.0 + 0.35 * b.age)
		var ca: Color = _grey(1.0 - a.age)
		var cb: Color = _grey(1.0 - b.age)
		item.quads.add(a.at - wide_a, a.at + wide_a, b.at - wide_b, b.at + wide_b, Rect2(0, 0, 1, 1), ca, ca, cb, cb)
	item.quads.commit()
	var mm: MultiMesh = item.nodes[1].multimesh
	var yellow := Color8(240, 224, 32)
	for i: int in range(48):
		if i >= item.stars.size():
			mm.set_instance_color(i, Color.BLACK)
			continue
		var star: Dictionary = item.stars[i]
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * (0.0125 + 0.8 * star.age)), star.at))
		mm.set_instance_custom_data(i, Color(star.roll, 0, 0, 0))
		mm.set_instance_color(i, yellow * (1.0 - 1.5 * star.age))
	return not ended or not item.band.is_empty()


# ---------------------------------------------------------------- Thunderball

func _bubble() -> MeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 16
	sphere.rings = 15
	return _instance(sphere, _material("bubble", 2, 4))


# The ball on the car or lying, until it bursts.
func charge(effect: Dictionary) -> void:
	_item("charge", [_bubble()], _step_charge, {"effect": effect})


func _step_charge(item: Dictionary, _delta: float) -> bool:
	if item.effect.mode != "ball" or item.effect.get("ended", false):
		return false
	var node: MeshInstance3D = item.nodes[0]
	node.position = item.effect.position
	node.scale = Vector3.ONE * float(item.effect.radius)
	node.material_override.set_shader_parameter("age", item.age)
	node.material_override.set_shader_parameter("tint", _grey(minf(item.age / 0.5, 1.0)))
	return true


func blast(effect: Dictionary) -> void:
	ring(effect.position, 1.0, 15.0, 2.65, Color8(128, 128, 255), Color8(16, 16, 255))
	var node := _bubble()
	node.position = effect.position
	node.material_override.set_shader_parameter("span", 0.0) # no dents while it bursts
	_item("blast", [node], _step_blast, {"effect": effect})


func _step_blast(item: Dictionary, _delta: float) -> bool:
	item.nodes[0].scale = Vector3.ONE * float(item.effect.radius)
	item.nodes[0].material_override.set_shader_parameter("tint", _grey(1.0 - 0.02 * item.effect.radius))
	return not item.effect.get("ended", false)


# ---------------------------------------------------------------- ice spike

# A broken spike: 16 splinters from its tip to its foot fly apart, turn, fall
# and fade (0x486700, 0x486080).
func shatter(at: Vector3) -> void:
	var tip := Vector3(0.0, 5.0, 0.0)
	var pieces: Array = []
	for i: int in range(16):
		var corners: Array = [Vector3(2.4, 0.0, 0.0).rotated(Vector3.UP, TAU * i / 16.0) - tip, Vector3.ZERO, Vector3(2.4, 0.0, 0.0).rotated(Vector3.UP, TAU * (i + 1) / 16.0) - tip]
		pieces.append({"at": at + tip, "corners": corners.map(func(c): return c + _jolt(0.2)), "way": _jolt(3.0), "turn": randf_range(-0.08, 0.08) * STEP_RATE})
	var quads := Quads.new()
	_item("shatter", [_instance(quads.mesh, _material("icecrystal", 1))], _step_shatter, {"pieces": pieces, "quads": quads})


func _step_shatter(item: Dictionary, delta: float) -> bool:
	var light: Color = _grey(minf(2.0 - item.age, 1.0))
	for p: Dictionary in item.pieces:
		p.at += p.way * delta
		p.way.y -= gravity * delta
		p.corners = p.corners.map(func(c): return c.rotated(Vector3.RIGHT, p.turn * delta))
		var c: Array = p.corners.map(func(c): return p.at + c)
		item.quads.add(c[0], c[1], c[2], c[2], Rect2(1, 1, -1, -1), light, light, light, light)
	item.quads.commit()
	return item.age < 1.4


static func _jolt(most: float) -> Vector3:
	return Vector3(randf_range(-most, most), randf_range(-most, most), randf_range(-most, most))


# ---------------------------------------------------------------- shield

# time_left tells the rest of the 2.5 s, 5 s for a driver on foot (0x451440).
func shield(car: Node3D, time_left: Callable) -> void:
	var overlay := _material("shield", 1, 6)
	var meshes: Array = car.find_children("*", "MeshInstance3D", true, false).filter(
		func(mesh: MeshInstance3D) -> bool: return mesh.material_overlay == null)
	for mesh: MeshInstance3D in meshes:
		mesh.material_overlay = overlay
	_item("shield", [], _step_shield, {"overlay": overlay, "left": time_left, "seconds": 5.0 if car.get(&"on_foot") == true else 2.5, "undo": func() -> void:
		for mesh: Variant in meshes:
			if is_instance_valid(mesh) and mesh.material_overlay == overlay:
				mesh.material_overlay = null})


func _step_shield(item: Dictionary, _delta: float) -> bool:
	var left: float = item.left.call()
	var light: float = maxf(1.0 - (item.seconds - left) * 5.0, 1.0 - left / (item.seconds - 2.0))
	item.overlay.set_shader_parameter("tint", _grey(clampf(light, 0.0, 1.0)))
	return left > 0.0


# ---------------------------------------------------------------- Stealth

# transparency tells the current value, below 0 at the end. The Compatibility
# renderer ignores GeometryInstance3D.transparency, so the car wears faded copies
# of its materials meanwhile.
func stealth(car: Node3D, transparency: Callable) -> void:
	for item: Dictionary in items:
		if item.kind == "stealth" and item.car == car:
			item.transparency = transparency # used again while it runs: keep the copies
			return
	var copies: Dictionary = {}
	var worn: Array = []
	for mesh: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		var whole: Material = mesh.material_override
		for surface: int in range(1 if whole != null else mesh.get_surface_override_material_count()):
			var before: Material = whole if whole != null else mesh.get_surface_override_material(surface)
			var shown: Material = whole if whole != null else mesh.get_active_material(surface)
			if not (shown is BaseMaterial3D or shown != null and shown.has_meta(&"look")):
				continue
			if not copies.has(shown):
				if shown is BaseMaterial3D:
					copies[shown] = shown.duplicate()
					copies[shown].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				else:
					copies[shown] = ModelMaterial.faded(shown)
			_wear(mesh, -1 if whole != null else surface, copies[shown])
			worn.append([mesh, -1 if whole != null else surface, before, copies[shown]])
	_item("stealth", [], _step_stealth, {"car": car, "copies": copies, "transparency": transparency, "undo": func() -> void:
		for piece: Array in worn:
			if is_instance_valid(piece[0]) and _worn(piece[0], piece[1]) == piece[3]:
				_wear(piece[0], piece[1], piece[2])})


static func _worn(mesh: MeshInstance3D, surface: int) -> Material:
	return mesh.material_override if surface < 0 else mesh.get_surface_override_material(surface)


static func _wear(mesh: MeshInstance3D, surface: int, material: Material) -> void:
	if surface < 0:
		mesh.material_override = material
	else:
		mesh.set_surface_override_material(surface, material)


func _step_stealth(item: Dictionary, _delta: float) -> bool:
	var value: float = item.transparency.call()
	var left: float = 1.0 - clampf(value, 0.0, 1.0)
	for shown: Material in item.copies:
		if shown is BaseMaterial3D:
			item.copies[shown].albedo_color.a = shown.albedo_color.a * left
		else:
			item.copies[shown].set_shader_parameter("opacity", shown.get_shader_parameter("opacity") * left)
	return value >= 0.0


# ---------------------------------------------------------------- pickups

func pickups(list: Array[Dictionary], bonus: bool = false) -> void:
	_pickups = list
	_flat = Vector3(1.5, 0.8, 1.5) if bonus else Vector3.ZERO
	_shown.resize(list.size())
	_shown.fill(Transform3D(Basis(), Vector3.INF))
	var shell := SphereMesh.new()
	shell.radius = 1.34
	shell.height = 2.68
	shell.radial_segments = 16
	shell.rings = 7
	var band := Quads.new()
	for k: int in range(32):
		var u := Vector3(0.95 * cos(TAU * k / 32.0), 0.15, 0.95 * sin(TAU * k / 32.0))
		var v := Vector3(0.95 * cos(TAU * (k + 1) / 32.0), 0.15, 0.95 * sin(TAU * (k + 1) / 32.0))
		band.add(u, v, u - Vector3.UP * 0.3, v - Vector3.UP * 0.3, Rect2(0, 0, 1, 1), Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE)
	band.commit()
	var picture: String = "bonus_shell" if bonus else "pickup_shell"
	for part: Array in [[shell, picture, 2], [shell, picture, 2]] + ([] if bonus else [[band.mesh, "pickup_band", 1]]):
		var node := _many(part[0], _material(part[1], part[2]), list.size(), false)
		node.custom_aabb = AABB() # spread over the whole track
		for i: int in range(list.size()):
			node.multimesh.set_instance_color(i, Color.WHITE)
		_shells.append(node)
	for i: int in range(2):
		_shells[i].material_override.set_shader_parameter("repeat", Vector2(2, 1))
		_shells[i].material_override.set_shader_parameter("front_only", true)
	_tick_pickups(0.0)


func _tick_pickups(delta: float) -> void:
	if _shells.is_empty():
		return
	_pickup_age += delta
	for i: int in range(_pickups.size()):
		var shape: Vector3 = _flat if _flat != Vector3.ZERO else Vector3.ONE
		var lift: float = 0.0 if _flat != Vector3.ZERO else 0.5
		var at := Transform3D(Basis.from_scale(shape * float(_pickups[i].node.visible)), _pickups[i].position + Vector3.UP * lift)
		if _shown[i] != at:
			_shown[i] = at
			for shell: MultiMeshInstance3D in _shells:
				shell.multimesh.set_instance_transform(i, at)
	var turn: float = PI * _pickup_age
	var hue: float = fmod(_pickup_age / 5.0, 1.0)
	var spin := Basis.from_euler(Vector3(turn / 2.0, -turn, 0.0))
	var colours: Array = [Color.from_hsv(fmod(hue + 0.5, 1.0), 1.0, 1.0) * (0.75 + 0.25 * sin(turn)),
		Color.from_hsv(hue, 1.0, 1.0) * (0.75 + 0.25 * cos(turn)), Color.from_hsv(hue, 1.0, 1.0)]
	if _flat != Vector3.ZERO:
		colours = [Color.from_hsv(hue, 1.0, 1.0), Color.from_hsv(fmod(hue + 0.5, 1.0), 1.0, 1.0)]
	for i: int in range(_shells.size()):
		var turned: Basis = (spin.inverse() if i == 0 else spin) if _flat == Vector3.ZERO else Basis.from_euler(Vector3(0.0, turn if i == 0 else -turn, turn / 2.0))
		_shells[i].material_override.set_shader_parameter("spin", turned)
		_shells[i].material_override.set_shader_parameter("tint", colours[i])
