# Sky, weather and other effects placed by the world records. Display only,
# apart from the bricks of the award displays, which are solid.
#
# Decoded from the original program (static reading, addresses in brackets) [O]:
#  steps     30 per second (0049A690 returns 30, stored at 0x579140 by 004A5E90);
#            all "per step" values below count these
#  sprites   half edge = 1.25 * size (004DE410: 400/640 of the view width),
#            limited to a part `cap` of half the view width (004DF7D0)
#  blending  as in weapon_effects.gd, 6 = zero/inv-src-colour (004DCCC0)
#  cSkyBox   box round the camera, unlit, never turns (004E8FC0)
#  cClouds   3 layers of flat squares drifting over the world, bent down with the
#            distance, weaker outwards and when seen from their height (0046AAB0,
#            0046AFD0)
#  cWorldRain  box of 20 ahead of every camera, streaks 1.5 * wind long plus up to
#            0.5 of the camera's way, gusts, thunder, drops on the lens (0046B4D0,
#            0046C360, 0046CBA0)
#  cWorldSnow  box of 50, flakes on the lens, no thunder (0046DA20..0046E3A0)
#  cover     rain and snow fade out inside a cReverbArea; its gateways are
#            rectangles that count when crossed (0043CF40, 0043D2D0, 0043D8D0)
#  cSunFlare 21 pictures from the sun through the middle of the view, only with a
#            single view, 150 ms fade (0046F0A0, 0046F130, tables 5471A0, 5471F4)
#  cFlareCircle  still ring of lights, turned by their place in the view (0043C7A0)
#  cSteamPoint   smoke sprites rising in a disc (004D0480)
#  cFireWork 4 rockets of Sandy Bay, once Xalax is beaten and all 35 golden bricks
#            are there (00411760; rockets 00474E70, sparks 00475574)
#  cAwardDisplay grey or golden brick by the saved game (004392D0)
#  cBoulderSpitter   burning rocks, 30 fast up to `spread` off the vertical, 20 s
#            (0046F840, 00474170, 004725D0; flames 00472900, 004721B0)
#  cShootingStars    0.2 / 0.25 s a second, head runs 250 ms, fades 1 s (00479540)
#  cLightning    waves plus moving noise plus jitter, two crossed bands (004FC770..)
# Rebuild assumptions [A]: wind, thunder and flash are shared by all views, streaks
# are at least one pixel wide instead of having an extra line, drops on the lens
# count from their upper left corner, the sun is hidden by what a ray hits, rocks
# rest on the scenery but do not touch cars and shrink instead of fading, bounce
# of the rocks, sky and clouds lie behind everything else.
extends Node3D

const LH = preload("res://shared/lh_to_godot.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
const WorldObjects = preload("res://worlds/island_world_objects.gd")
const WorldMobiles = preload("res://worlds/world_mobiles.gd")
const WeaponEffects = preload("res://gameplay/weapons/weapon_effects.gd")
const GameProgress = preload("res://progression/game_progress.gd")

const STEP_RATE: float = 30.0
const SPRITE: float = 2.5 # edge per original size
const VIEW_BIT: int = 16 # render layers 17..20 belong to one view each
const EVERYWHERE := AABB(Vector3.ONE * -1.0e5, Vector3.ONE * 2.0e5)
const ROCK: String = "models/GAME_DATA/COMMON/EFFECTS/EXPLOSIONS/MODELS/ROCK2.gltf"
const GREY_BRICK: String = "models/GAME_DATA/COMMON/MODELS/GOLD_BRICK/GREY_BRICK.gltf"
const GOLD_BRICK: String = "models/GAME_DATA/COMMON/MODELS/GOLD_BRICK/GOLD_BRICK.gltf"
# Files of original-textures-v1.
const TEXTURES := {
	"rain": "pixels/8x8-bc49f3784cbb8e31d551d38cd5921854413e4f44b57c74b63217adc6337f4dbf.png",
	"lens_dark": "pixels/64x64-cc41dd09fd59ba192608583294665592c4844a077abe0adacffe06312b829268.png",
	"lens_light": "pixels/64x64-4687ef0a896269e39717c3c8a085d985264e4f2facc52715bd9e5309b1f2f4e6.png",
	"flake1": "pixels/16x16-5e4398e505f4db172d85c69b3044cd8ccfc209db6c46fafe46d13640ab36a64a.png",
	"flake2": "pixels/16x16-39cec16fa29e550ee0a6eb48c4aa234ddae1b6ac4e892c2c4ce7cc3dfa9447df.png",
	"cloud1": "pixels/256x256-6e977d36c9e10e4d2c5c74c555a8db94d6454366ea05009cc211a64e5405240a.png",
	"clouds2": "pixels/256x256-a89929f166321408c82ca82016d2f35041482b2407d2d3315a775228952d9256.png",
	"clouds3": "pixels/256x256-1b196c0fa10296776b82f5d6beb30c085bb16c686518073f51a5ac9c984ea752.png",
	"clouds4": "pixels/256x256-06d238960f757a19c8b868a2dd604e14aad68491bf9c113f200e39edbdaf45d8.png",
	"big_flare": "pixels/256x256-2545d32ecabcbbe1736cd946714c8bbe9a1ba67935fc168bbe614eff5cc02a8f.png",
	"sml_flare": "pixels/64x64-7be6df6f31b520b6b839f11587b3ef9be8c05a6499bf043c833f5f31d8874a07.png",
	"sml_flare2": "pixels/64x64-70a76fdf797b6bedd525f071aec8aa2bc12bc7786762ace6067c1fb77f3494f8.png",
	"sml_flare3": "pixels/32x32-afe2ac6e5d0e40a453471faa8e8a57634b05a22bd2c00b5680c83f3fc76cbe4f.png",
	"bh_flare": "pixels/64x64-5824f2a659b4a39f19daf8678ec2a356fa83c7f7ac4f8bc436fee9e199b59304.png",
	"light_flare": "pixels/128x128-23c0d144db63347a116ce61a6d5073d967ad749346dbdd3bd4575e190b01e408.png",
	"floaty_flare": "pixels/128x128-edf966dd61df579029106ea95095ed034bd21378beb9192d47881d495ff66e27.png",
	"smoke1": "pixels/64x64-34a7b2eb721b0f2f3fb4e87786f9a25c0054a881cc389b647b5f0a57fd67f00c.png",
	"puff": "pixels/64x64-3c80b16124a24ae967b9713796bcd607fb5a6fb108eaef4e9c8859edb273b598.png",
	"spark": "pixels/16x16-39cec16fa29e550ee0a6eb48c4aa234ddae1b6ac4e892c2c4ce7cc3dfa9447df.png",
	"ember": "pixels/16x16-e18bab804e394cabfeed3b20910ea03da6d156e1bd1e2baa4309c36e5d95eea0.png",
	"fireball": "pixels/128x64-754ffdc15c3037e02102f1f1f83dfa1fed830074929fa096ec2bb71eb8a14b04.png",
	"lightning": "pixels/32x64-824ab2c9be3c03bf7cf43f8391d3a8cf63ae3b901147367453bd174538a71677.png",
}
const FLARE_SIZES: Array[float] = [0.3333, 0.0667, 0.0556, 0.0, 0.0133, 0.05, 0.0667, 0.0667, 0.05, 0.0133, 0.0, 0.0556, 0.0667, 0.04, 0.0, 0.05, 0.0133, 0.04, 0.025, 0.0, 0.0133]
const FLARE_PICTURES: Array[int] = [0, 1, 2, 1, 3, 2, 1, 1, 2, 3, 1, 2, 1, 1, 1, 1, 3, 1, 1, 1, 1]
const FLARE_COLOURS: Array[int] = [0xffff80, 0xd08040, 0xa08040, 0, 0xffffb0, 0xc08040, 0x808020, 0x808020, 0xc08040, 0xffffb0, 0,
	0xa08040, 0xd08040, 0x808040, 0, 0x808040, 0xffffb0, 0x808040, 0x808020, 0, 0x808040]
const ROCKET_COLOURS: Array[Vector3] = [Vector3(192, 192, 192), Vector3(192, 192, 64), Vector3(64, 192, 64), Vector3(192, 64, 64)]

const SHADER := """
shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D tex : repeat_enable, filter_linear_mipmap, hint_default_white;
uniform int kind = 0;
uniform int blend = 4; // 0 opaque, the others as in the original
uniform vec4 tint = vec4(1.0);
uniform float glow = 1.0;
uniform float cap = 1.0;
uniform float size = 1.0;
uniform float range = 1.0;
uniform float age = 0.0;
uniform float span = 1.0;
uniform float speed = 0.0;
uniform vec3 wind = vec3(0.0);
uniform vec3 drift = vec3(0.0);
uniform vec2 sheet = vec2(1.0);
varying float bright;
varying vec2 at_uv;

void vertex() {
	bright = glow;
	at_uv = UV;
	vec3 at = MODEL_MATRIX[3].xyz;
//BODY
}

void fragment() {
	vec4 c = clamp(texture(tex, at_uv) * COLOR * tint * bright, 0.0, 1.0);
	if (blend == 0) { c.a = 1.0; }
	else if (blend == 1) { c.rgb *= c.a; }
	else if (blend == 2) { c.a = min(c.r, min(c.g, c.b)); } // one factor for all channels
	else if (blend == 3) { c.rgb *= c.a; c.a = 0.0; }
	else if (blend == 6) { c.a = dot(c.rgb, vec3(0.3333)); c.rgb = vec3(0.0); }
	else { c.a = 0.0; }
	ALBEDO = OUTPUT_IS_SRGB ? c.rgb : max(pow(c.rgb + (1.0 - c.a) * 0.3, vec3(2.2)) - (1.0 - c.a) * 0.0707, vec3(0.0)); // the big renderer adds in linear light: exact over a ground of 0.3
	ALPHA = c.a;
}
"""
# kind 0 mesh, 1 sprite, 2 burst, 3 rain, 4 snow, 5 sprite turned by its place
const IN_WORLD := """
	vec3 corner = CAMERA_POSITION_WORLD - INV_VIEW_MATRIX[2].xyz * 0.5 * range - 0.5 * range;
	if (kind == 3 || kind == 4) { at = corner + mod(INSTANCE_CUSTOM.xyz * range + drift - corner, range); }
	if (kind == 3) {
		vec2 back = INV_VIEW_MATRIX[2].xz;
		back = length(back) > 0.0001 ? normalize(back) : vec2(1.0);
		vec3 fall = 1.5 * wind + min(speed, 0.5) * vec3(back.x, 0.0, back.y);
		float depth = max(-(VIEW_MATRIX * vec4(at, 1.0)).z, 0.0);
		float wide = max(0.015, depth / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y));
		if (distance(at.xz, CAMERA_POSITION_WORLD.xz) < 1.5) { bright = 0.0; }
		VERTEX = at + fall * VERTEX.y + vec3(VERTEX.x, 0.0, VERTEX.z) * wide;
		MODELVIEW_MATRIX = VIEW_MATRIX;
	} else if (kind != 0) {
		vec2 edge = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
		float roll = 0.0;
		if (kind == 1) {
			roll = INSTANCE_CUSTOM.x;
			at_uv = (UV + vec2(mod(INSTANCE_CUSTOM.y, sheet.x), floor(INSTANCE_CUSTOM.y / sheet.x))) / sheet;
		} else if (kind == 2) {
			float n = age * 30.0;
			float u = age / span;
			float way = (1.0 - pow(0.99, n)) / 0.01;
			at += INSTANCE_CUSTOM.xyz * way - vec3(0.0, 0.05 * (n - way), 0.0);
			edge = vec2(size);
			float twinkle = 0.5 + 0.5 * sin(age * 12.566371 + INSTANCE_CUSTOM.w);
			bright = mix(1.0, twinkle, min(u * 4.0, 1.0)) * clamp((1.0 - u) / 0.35, 0.0, 1.0);
		} else if (kind == 4) {
			edge = vec2(size);
		}
		vec4 eye = VIEW_MATRIX * vec4(at, 1.0);
		if (kind == 5) {
			vec4 clip = PROJECTION_MATRIX * eye;
			roll = (clip.x + clip.y) / max(clip.w, 0.001) * 1.5707963;
		}
		edge *= min(1.0, cap * 2.0 * max(-eye.z, 0.0) / (PROJECTION_MATRIX[0][0] * max(edge.x, 0.0001)));
		float c = cos(roll);
		float s = sin(roll);
		MODELVIEW_MATRIX = mat4(vec4(c * edge.x, s * edge.x, 0.0, 0.0), vec4(-s * edge.y, c * edge.y, 0.0, 0.0),
			vec4(0.0, 0.0, 1.0, 0.0), vec4(eye.xyz, 1.0));
	}
"""
# Writes the place on the screen. kind 0 round the camera, 1 cloud, both at the
# far end of the depth range whatever its direction is; 2 straight on the screen.
const ON_SCREEN := """
	float ahead = (PROJECTION_MATRIX * vec4(0.0, 0.0, -1.0, 0.0)).z;
	float last = ahead < -0.5 ? -1.0 : (ahead > 0.5 ? 1.0 : 0.0);
	// Views are drawn upside down, the projection says so.
	vec4 clip = vec4(VERTEX.x, VERTEX.y * sign(PROJECTION_MATRIX[1][1]), 0.5, 1.0);
	if (kind == 0) {
		clip = PROJECTION_MATRIX * vec4(mat3(VIEW_MATRIX) * (mat3(MODEL_MATRIX) * VERTEX), 1.0);
		clip.z = last * clip.w;
	} else if (kind == 1) {
		vec3 place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec2 off = place.xz - CAMERA_POSITION_WORLD.xz;
		place.y -= dot(off, off) / (15.0 * range);
		vec2 middle = at.xz - CAMERA_POSITION_WORLD.xz;
		float grey = max(1.0 - dot(middle, middle) / (range * range), 0.0) * 350.0;
		float above = at.y - CAMERA_POSITION_WORLD.y;
		if (above < 100.0) { grey = min(grey, max(above, 0.0) * 3.5); }
		bright = min(grey, 255.0) / 255.0;
		clip = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(place, 1.0));
		clip.z = last * clip.w;
	}
	POSITION = clip;
"""
static var _shaders: Array[Shader] = [] # in the world, round the camera, on the lens

var race: Node = null
var built: Dictionary = {} # class -> how many
var steam: Dictionary = {} # record name -> its part; "on" lets it smoke
var views: Array[Dictionary] = []
var wind := Vector3.ZERO
var _fx: Node3D # keeps the nodes, makes meshes and multimeshes
var _parts: Array[Dictionary] = []
var _weather: Dictionary = {}
var _gates: Array[Dictionary] = []
var _areas: Dictionary = {} # name -> lies below the ground
var _awards: Array[Dictionary] = []
var _progress = null
var _progress_time: int = -1
var _progress_check: float = 0.0
var _sky_box: Node3D = null
var _pictures: Dictionary = {}
var _templates: Dictionary = {}
var _models: String = ""
var _clock: float = 0.0


func build(records: Array, layers, owner_race: Node) -> void:
	name = "WorldEffects"
	top_level = true
	race = owner_race
	_models = str(WorldCache._resolve_bundle("source-models-gltf-v1").get("root", ""))
	_fx = WeaponEffects.new()
	add_child(_fx)
	var makers := {"cSkyBox": _add_sky, "cClouds": _add_clouds, "cWorldRain": _add_rain, "cWorldSnow": _add_snow,
		"cSunFlare": _add_sun, "cFlareCircle": _add_circle, "cSteamPoint": _add_steam, "cFireWork": _add_firework,
		"cAwardDisplay": _add_award, "cBoulderSpitter": _add_spitter, "cShootingStars": _add_stars, "cLightning": _add_lightning,
		"cReverbArea": _add_area, "cReverbGateway": _add_gate}
	for r: Dictionary in records:
		var kind: String = str(r["class"])
		if not makers.has(kind) or layers != null and not layers.active(r):
			continue
		makers[kind].call(r, Marshalls.base64_to_raw(str(r.payload_base64)))
		built[kind] = int(built.get(kind, 0)) + 1
	_read_progress()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for model: Variant in _templates.values():
			if is_instance_valid(model):
				(model as Node).free()


func _process(delta: float) -> void:
	if race == null:
		return
	_look(delta)
	_clock += delta * STEP_RATE
	var steps: int = mini(int(_clock), 5)
	_clock = fmod(_clock, 1.0)
	_tick_weather(delta, steps)
	for part: Dictionary in _parts:
		part.step.call(part, delta, steps)
	_progress_check += delta
	if _progress_check > 1.0:
		_progress_check = 0.0
		_read_progress()


# ---------------------------------------------------------------- building blocks

static func _at(b: PackedByteArray, offset: int) -> Vector3:
	return Vector3(b.decode_float(offset), b.decode_float(offset + 4), -b.decode_float(offset + 8))


static func _turn(b: PackedByteArray, offset: int) -> Basis:
	return Basis(LH.quat(Quaternion(b.decode_float(offset), b.decode_float(offset + 4), b.decode_float(offset + 8), b.decode_float(offset + 12)).normalized()))


static func _text(b: PackedByteArray, offset: int, length: int) -> String:
	var part: PackedByteArray = b.slice(offset, offset + length)
	var end: int = part.find(0)
	return (part if end < 0 else part.slice(0, end)).get_string_from_ascii()


static func _colour(b: PackedByteArray, offset: int) -> Color:
	return Color8(b[offset], b[offset + 1], b[offset + 2])


static func _grey(value: float) -> Color:
	return Color(value, value, value, value)


func _texture(key: String) -> Texture2D:
	if not _pictures.has(key):
		var path: String = str(WorldCache._resolve_bundle("original-textures-v1").get("root", "")) + str(TEXTURES.get(key, "?"))
		var image: Image = Image.load_from_file(path) if FileAccess.file_exists(path) else null
		if image == null:
			push_warning("Welteffekt: Textur fehlt: " + key)
		else:
			image.convert(Image.FORMAT_RGBA8)
			image.generate_mipmaps()
		_pictures[key] = ImageTexture.create_from_image(image) if image != null else null
	return _pictures[key]


# place: 0 in the world, 1 round the camera, 2 on the lens
func _material(texture: Texture2D, blend: int, kind: int, place: int = 0, values: Dictionary = {}) -> ShaderMaterial:
	if _shaders.is_empty():
		var screen: String = SHADER.replace("//BODY", ON_SCREEN).replace("repeat_enable", "repeat_disable")
		for code: String in [SHADER.replace("//BODY", IN_WORLD), screen, screen.replace("fog_disabled;", "fog_disabled, depth_test_disabled;")]:
			var shader := Shader.new()
			shader.code = code
			_shaders.append(shader)
	var material := ShaderMaterial.new()
	material.shader = _shaders[place]
	material.set_shader_parameter("tex", texture)
	material.set_shader_parameter("blend", blend)
	material.set_shader_parameter("kind", kind)
	for key: String in values:
		material.set_shader_parameter(key, values[key])
	return material


func _sprites(texture: String, blend: int, count: int, cap: float = 1.0, kind: int = 1) -> MultiMeshInstance3D:
	var node: MultiMeshInstance3D = _fx._many(WeaponEffects._square(), _material(_texture(texture), blend, kind, 0, {"cap": cap}), count, true)
	node.custom_aabb = EVERYWHERE
	for i: int in range(count):
		node.multimesh.set_instance_transform(i, Transform3D.IDENTITY)
	return node


# size in original units
static func _put(mm: MultiMesh, i: int, at: Vector3, size: float, colour: Color, roll: float = 0.0, frame: int = 0) -> void:
	mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * maxf(size * SPRITE, 0.0001)), at))
	mm.set_instance_custom_data(i, Color(roll, frame, 0.0, 0.0))
	mm.set_instance_color(i, colour)


func _surface(quads: WeaponEffects.Quads, material: ShaderMaterial, priority: int = 0) -> MeshInstance3D:
	var node: MeshInstance3D = _fx._instance(quads.mesh, material)
	node.custom_aabb = EVERYWHERE
	material.render_priority = priority
	return node


# at: upper left corner and size as parts of the view, y downwards.
static func _screen_quad(quads: WeaponEffects.Quads, at: Vector2, size: Vector2, colour: Color, roll: float = 0.0) -> void:
	var corners: Array[Vector3] = []
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var p: Vector2 = at + size * 0.5 * (Vector2.ONE + corner.rotated(roll))
		corners.append(Vector3(p.x * 2.0 - 1.0, 1.0 - p.y * 2.0, 0.0))
	quads.add(corners[0], corners[1], corners[2], corners[3], Rect2(0, 0, 1, 1), colour, colour, colour, colour)


func _model(path: String, collide: bool) -> Node3D:
	if not _templates.has(path):
		_templates[path] = WorldObjects._load(_models + path, collide)
	return _templates[path].duplicate() if _templates[path] != null else null


func _sound(file: String, at: Variant = null) -> void:
	var sounds: Variant = race.get("sounds")
	if sounds == null:
		return
	if at == null:
		sounds.announce(file, 1.0)
	else:
		sounds.play(file, at, 1.0)


# ---------------------------------------------------------------- views

# Follows the cameras of the human players; they exist only after build(.
func _look(delta: float) -> void:
	var seen: Array = []
	var players: Variant = race.get("players")
	for player: Dictionary in players if players is Array else []:
		if player.get("human", false) and is_instance_valid(player.get("camera")):
			seen.append(player)
	var same: bool = seen.size() == views.size()
	for i: int in range(mini(seen.size(), views.size())):
		same = same and is_same(views[i].camera, seen[i].camera)
	if not same:
		for view: Dictionary in views:
			for node: Node in view.nodes:
				node.queue_free()
		views.clear()
		for i: int in range(seen.size()):
			_add_view(i, seen[i], seen.size())
	for view: Dictionary in views:
		var camera: Camera3D = view.camera
		var now: Vector3 = camera.global_position
		var from: Vector3 = view.last if view.last != null else now
		var way: Vector3 = (now - from) / maxf(delta * STEP_RATE, 0.0001)
		view.speed = way.length()
		view.ahead = way.dot(-camera.global_basis.z)
		var jumped: bool = view.last == null or now.distance_to(from) > 5.0
		_cover(view, from, now, jumped)
		view.last = now
		if jumped:
			view.strength = 0.0 if view.area != "" else 1.0
		var fade: float = 1.0 / 120.0 if view.area == "" else -1.0 / 15.0
		view.strength = clampf(view.strength + fade * delta * STEP_RATE, 0.0, 1.0)


func _add_view(i: int, player: Dictionary, count: int) -> void:
	var camera: Camera3D = player.camera
	var bit: int = 1 << (VIEW_BIT + i)
	camera.cull_mask = camera.cull_mask & ~(0xF << VIEW_BIT) | bit
	var view: Dictionary = {"camera": camera, "vehicle": player.get("vehicle"), "last": null, "speed": 0.0, "ahead": 0.0, "area": "", "strength": 1.0,
		"nodes": [], "falling": [], "lens": [], "drops": []}
	views.append(view)
	if _weather.is_empty():
		return
	var rain: bool = _weather.rain
	for texture: String in ["rain"] if rain else ["flake1", "flake2"]:
		var many: int = int(_weather.count / float(count)) if rain else int(_weather.count / 2.0 / count)
		var material: ShaderMaterial = _material(_texture(texture), 2, 3, 0, {"range": 20.0, "tint": Color(0.1875, 0.1875, 0.25, 0.25)}) if rain \
			else _material(_texture(texture), 2, 4, 0, {"range": 50.0, "size": 0.5 * SPRITE, "cap": 0.04})
		var node: MultiMeshInstance3D = _fx._many(_streak() if rain else WeaponEffects._square(), material, many, true)
		node.custom_aabb = EVERYWHERE
		for k: int in range(many):
			node.multimesh.set_instance_transform(k, Transform3D.IDENTITY)
			node.multimesh.set_instance_color(k, Color.WHITE)
			node.multimesh.set_instance_custom_data(k, Color(randf(), randf(), randf(), 0.0))
		view.falling.append(node)
	for part: Array in [["lens_dark", 6], ["lens_light", 2]] if rain else [["flake1", 2]]:
		var quads := WeaponEffects.Quads.new()
		view.lens.append({"quads": quads, "node": _surface(quads, _material(_texture(part[0]), part[1], 2, 2), 120 + view.lens.size())})
	view.nodes = view.falling + view.lens.map(func(lens: Dictionary) -> Node: return lens.node)
	for node: VisualInstance3D in view.nodes:
		node.layers = bit


# Drop from y 0 to 1 along its way, four thin triangles to the sides (0046CFC4).
# The dark end of the picture is the upper one.
static func _streak() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	for side: Vector3 in [Vector3(1, 0.8, 0), Vector3(-1, 0.8, 0), Vector3(0, 0.8, 1), Vector3(0, 0.8, -1)]:
		vertices.append_array([Vector3.ZERO, Vector3.UP, side])
		uvs.append_array([Vector2(0.5, 0.0), Vector2(0.5, 1.0), Vector2(1.0, 0.8)])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _add_area(r: Dictionary, b: PackedByteArray) -> void:
	_areas[str(r.name)] = b.decode_s32(0x40) != 0


# kind 1 only bounds the area, 2 is only a passage, 0 both.
func _add_gate(r: Dictionary, b: PackedByteArray) -> void:
	var turn: Basis = _turn(b, 0x40)
	_gates.append({"area": str(r.parent), "at": _at(b, 0x34), "side": turn.x, "up": turn.y, "normal": -turn.z,
		"half": Vector2(b.decode_float(0x50), b.decode_float(0x54)) * 0.5, "kind": b.decode_s32(0x58)})


func _cover(view: Dictionary, from: Vector3, to: Vector3, jumped: bool) -> void:
	if jumped:
		view.area = _area_at(to)
		return
	for gate: Dictionary in _gates:
		if gate.kind == 1 or view.area != "" and gate.area != view.area:
			continue
		var before: float = (gate.at - from).dot(gate.normal)
		var after: float = (gate.at - to).dot(gate.normal)
		if (before > 0.0) == (after > 0.0):
			continue
		var hit: Vector3 = from.lerp(to, before / (before - after)) - gate.at
		if absf(hit.dot(gate.side)) <= gate.half.x and absf(hit.dot(gate.up)) <= gate.half.y:
			view.area = gate.area if before > 0.0 else ""
			return


# Area round a place that was not driven to (0043DC40).
# shortcut: Sandy Bay's region has no height_at, so a restart inside its tunnel counts as open until the next gateway.
func _area_at(at: Vector3) -> String:
	var region: Variant = race.get("region")
	var ground: float = region.height_at(at.x, at.z) if region != null and region.has_method("height_at") else NAN
	for area: String in _areas:
		var gates: Array = _gates.filter(func(gate: Dictionary) -> bool: return gate.area == area)
		if not gates.is_empty() and _areas[area] == (not is_nan(ground) and at.y < ground) \
				and gates.all(func(gate: Dictionary) -> bool: return gate.kind == 2 or (gate.at - at).dot(gate.normal) < 0.0):
			return area
	return ""


# ---------------------------------------------------------------- sky

func _add_sky(r: Dictionary, _b: PackedByteArray) -> void:
	var model: Node3D = null if r.files.is_empty() else WorldObjects._load(_models + str(r.files[0].get("gltf", "?")), false)
	if model == null:
		push_warning("Himmel fehlt: " + str(r.name))
		return
	if _sky_box != null:
		_sky_box.queue_free() # both lie round the camera, the later one covers the other
	_sky_box = model
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mesh.custom_aabb = EVERYWHERE
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for s: int in range(mesh.mesh.get_surface_count()):
			var old := mesh.mesh.surface_get_material(s) as ShaderMaterial
			var material: ShaderMaterial = _material(old.get_shader_parameter("picture") if old != null else null, 0, 0, 1)
			material.render_priority = -128
			mesh.set_surface_override_material(s, material)
	_fx.add_child(model)
	var surroundings: Node = race.get_node_or_null("Surroundings") if race != null else null
	if surroundings != null:
		preload("res://shared/world_look.gd").tone(surroundings.environment, model)


func _add_clouds(_r: Dictionary, b: PackedByteArray) -> void:
	var half := Vector2(b.decode_float(0x58), b.decode_float(0x5c))
	var reach: float = b.decode_float(0x60)
	var angle: float = randf() * TAU
	var clouds: Array = [[], []]
	for layer: int in range(3):
		var turn: float = angle + randf() * 0.35 * PI
		var speed: float = b.decode_float(0x40 + 4 * layer)
		for i: int in range(b.decode_s32(0x34 + 4 * layer)):
			clouds[(i + 1) % 2].append({"at": Vector3(randf_range(-reach, reach), b.decode_float(0x4c + 4 * layer), randf_range(-reach, reach)),
				"way": Vector3(sin(turn), 0.0, cos(turn)) * (speed + 0.25 * speed * randf() - 0.125),
				"size": Vector3(half.x * randf_range(0.875, 1.0), 1.0, half.y * randf_range(0.875, 1.0)),
				"light": b.decode_float(0x174 + 4 * layer)})
	var quads := WeaponEffects.Quads.new()
	quads.add(Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(-1, 0, 1), Vector3(1, 0, 1), Rect2(0, 0, 1, 1), Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE)
	quads.commit()
	for i: int in range(2):
		var file: String = _text(b, 0x70 + 0x80 * i, 0x80).replace("\\", "/").get_file().get_basename().to_lower()
		if clouds[i].is_empty():
			continue
		var material: ShaderMaterial = _material(_texture(file), 2 if b.decode_s32(0x170) == 0 else 6, 1, 1, {"range": reach - maxf(half.x, half.y)})
		material.render_priority = -127
		var node: MultiMeshInstance3D = _fx._many(quads.mesh, material, clouds[i].size(), false)
		node.custom_aabb = EVERYWHERE
		for k: int in range(clouds[i].size()):
			node.multimesh.set_instance_color(k, _grey(clouds[i][k].light))
		_parts.append({"step": _tick_clouds, "node": node, "clouds": clouds[i], "reach": reach})


func _tick_clouds(part: Dictionary, delta: float, _steps: int) -> void:
	for i: int in range(part.clouds.size()):
		var cloud: Dictionary = part.clouds[i]
		cloud.at += cloud.way * delta * STEP_RATE
		cloud.at.x = wrapf(cloud.at.x, -part.reach, part.reach)
		cloud.at.z = wrapf(cloud.at.z, -part.reach, part.reach)
		part.node.multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(cloud.size), cloud.at))


func _add_stars(_r: Dictionary, b: PackedByteArray) -> void:
	var quads := WeaponEffects.Quads.new()
	_surface(quads, _material(null, 1, 0, 1), -126)
	_parts.append({"step": _tick_stars, "quads": quads, "stars": [], "most": b.decode_s32(0x34), "rate": b.decode_float(0x38) / 0.25})


func _tick_stars(part: Dictionary, delta: float, _steps: int) -> void:
	if part.stars.size() < part.most and randf() < part.rate * delta:
		var turn: float = randf() * TAU
		var far: float = randf_range(3072.0, 4608.0)
		var at := Vector3(sin(turn) * far, 1536.0, cos(turn) * far)
		part.stars.append({"age": 0.0, "head": at, "tail": at, "speed": 6144.0 * randf_range(0.75, 1.0)})
	for star: Dictionary in part.stars:
		star.age += delta
		if star.age < 0.25:
			star.head.x += star.speed * delta
		var head: Vector3 = star.head - Vector3.UP * 8.13802e-6 * (star.head.x * star.head.x + star.head.z * star.head.z)
		var tail: Vector3 = star.tail - Vector3.UP * 8.13802e-6 * (star.tail.x * star.tail.x + star.tail.z * star.tail.z)
		var side: Vector3 = (head - tail).cross(head).normalized() * 5.0
		var colour := Color8(255, 176, 0)
		colour.a = 0.5 if star.age < 0.25 else maxf((1.25 - star.age) * 0.5, 0.0)
		part.quads.add(tail - side, head - side, tail + side, head + side, Rect2(0, 0, 1, 1), colour, colour, colour, colour)
	part.stars = part.stars.filter(func(star: Dictionary) -> bool: return star.age < 1.25)
	part.quads.commit()


func _add_sun(_r: Dictionary, b: PackedByteArray) -> void:
	var layers: Array = []
	for texture: String in ["big_flare", "sml_flare", "sml_flare2", "sml_flare3"]:
		var quads := WeaponEffects.Quads.new()
		_surface(quads, _material(_texture(texture), 4, 2, 2), 118)
		layers.append(quads)
	var glare := WeaponEffects.Quads.new()
	_surface(glare, _material(null, 2, 2, 2), 119)
	layers.append(glare)
	_parts.append({"step": _tick_sun, "way": _turn(b, 0x34) * Vector3(0, 0, -1), "layers": layers, "fade": 0.0})


func _tick_sun(part: Dictionary, delta: float, _steps: int) -> void:
	var light: float = 0.0
	if views.size() == 1:
		var camera: Camera3D = views[0].camera
		var view: Vector2 = camera.get_viewport().get_visible_rect().size
		var from: Vector3 = camera.global_position
		if not camera.is_position_behind(from + part.way * 100.0):
			var sun: Vector2 = camera.unproject_position(from + part.way * 100.0) / view * 2.0 - Vector2.ONE
			var edge: float = 1.0 - 0.5 * maxf(absf(sun.x), absf(sun.y))
			var ray := PhysicsRayQueryParameters3D.create(from, from + part.way * 2000.0, 1)
			if views[0].vehicle is CollisionObject3D:
				ray.exclude = [views[0].vehicle.get_rid()]
			var open: bool = edge > 0.0 and get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
			part.fade = move_toward(part.fade, 1.0 if open else 0.0, delta / 0.15)
			light = maxf(edge, 0.0) * part.fade
			for i: int in range(21 if light > 0.0 else 0):
				if FLARE_COLOURS[i] == 0:
					continue
				var tall: float = 2.0 * FLARE_SIZES[i]
				var size := Vector2(tall * view.y / view.x, tall)
				var middle: Vector2 = (sun * (1.0 - i / 8.0) + Vector2.ONE) * 0.5
				_screen_quad(part.layers[FLARE_PICTURES[i]], middle - size * 0.5, size, Color.hex(FLARE_COLOURS[i] << 8 | 0xff) * light)
			if light > 0.75:
				_screen_quad(part.layers[4], Vector2.ZERO, Vector2.ONE, Color8(255, 255, 128) * ((light - 0.75) * 4.0))
	for quads: WeaponEffects.Quads in part.layers:
		quads.commit()


func _add_circle(_r: Dictionary, b: PackedByteArray) -> void:
	var count: int = b.decode_s32(0x44)
	var node: MultiMeshInstance3D = _sprites(["bh_flare", "light_flare", "floaty_flare"][clampi(b.decode_s32(0x50), 0, 2)], 2, count, 1.0, 5)
	for i: int in range(count):
		var turn: float = TAU * i / count
		_put(node.multimesh, i, _at(b, 0x34) + Vector3(cos(turn), 0.0, -sin(turn)) * b.decode_float(0x40), b.decode_float(0x48), _colour(b, 0x4c))


# ---------------------------------------------------------------- rain and snow

func _add_rain(_r: Dictionary, b: PackedByteArray) -> void:
	var flash := WeaponEffects.Quads.new()
	_screen_quad(flash, Vector2.ZERO, Vector2.ONE, Color.WHITE)
	flash.commit()
	var node: MeshInstance3D = _surface(flash, _material(null, 3, 2, 2), 125)
	node.visible = false
	_weather = {"rain": true, "count": b.decode_s32(0x34), "start": Vector3(0, -0.3, 0), "drift": Vector3.ZERO, "gust": Vector3.ZERO, "left": -300,
		"thunder": int(7 * STEP_RATE), "bright": false, "flash": node}
	wind = _weather.start


# shortcut: only snow of kind 1 falls evenly, the other kind (a way per flake, 0046E650) is in no world.
func _add_snow(_r: Dictionary, b: PackedByteArray) -> void:
	_weather = {"rain": false, "count": b.decode_s32(0x34), "start": Vector3(0, -0.1, 0), "drift": Vector3.ZERO, "gust": Vector3.ZERO, "left": -300}
	wind = _weather.start


func _tick_weather(delta: float, steps: int) -> void:
	if _weather.is_empty():
		return
	var rain: bool = _weather.rain
	for _step: int in range(steps):
		if _weather.left > -300:
			if _weather.left > 0:
				wind += _weather.gust
			_weather.left -= 1
		elif randf() < 0.005:
			_weather.left = 400 if rain else 200
			var wide: float = 0.15 if rain else 0.2
			var target := Vector3((randf() - 0.5) * wide, -0.3 if rain else -0.15, (randf() - 0.5) * wide)
			_weather.gust = (target - wind) / _weather.left
		if rain:
			_thunder()
	var reach: float = 20.0 if rain else 50.0
	# kind 1 snow has its own fall and takes only the change of the wind
	_weather.drift = (_weather.drift + wind * delta * STEP_RATE).posmod(reach)
	for view: Dictionary in views:
		for node: MultiMeshInstance3D in view.falling:
			node.visible = view.strength > 0.0
			var material: ShaderMaterial = node.material_override
			material.set_shader_parameter("glow", view.strength)
			material.set_shader_parameter("drift", _weather.drift)
			material.set_shader_parameter("wind", wind)
			material.set_shader_parameter("speed", view.speed)
		_tick_lens(view, steps, rain)


func _thunder() -> void:
	_weather.thunder -= 1
	var t: int = _weather.thunder
	if t == 0:
		var second: bool = randf() >= 0.5
		_sound("COMMON/WEATHER/THUND_03" if second else "COMMON/WEATHER/THUND_02")
		_weather.bright = second and randf() * 4.0 > 2.5
	elif t == -120:
		_sound("COMMON/WEATHER/THUND_04")
	elif t < -120 and views.any(func(view: Dictionary) -> bool: return view.area == ""):
		_weather.thunder = maxi(roundi(randf() * STEP_RATE * 30.0), 1)
	_weather.flash.visible = _weather.bright and t <= 0 and t > -50
	if _weather.flash.visible:
		_weather.flash.material_override.set_shader_parameter("tint", Color(192 / 255.0, 192 / 255.0, 1.0, minf(t * 4.0 + 200.0, 255.0) / 255.0))


func _tick_lens(view: Dictionary, steps: int, rain: bool) -> void:
	var screen: Vector2 = view.camera.get_viewport().get_visible_rect().size
	var aspect: float = screen.x / maxf(screen.y, 1.0)
	for _step: int in range(steps):
		for drop: Dictionary in view.drops:
			drop.left -= 1.0
			drop.turn += 1
			if drop.turn % 30 == 0:
				drop.target = roundi(randf() * (8.0 if rain else 0.8)) + 2
			drop.slide = move_toward(drop.slide, drop.target, 1.0)
			drop.at.y += drop.slide * 0.000125
			if rain:
				drop.at += Vector2(view.speed * 0.012 * (drop.at.x - 0.5), view.speed * 0.005 * (drop.at.y + 1.0))
			else:
				drop.roll += drop.slide * 0.00390625 * drop.spin
		view.drops = view.drops.filter(func(drop: Dictionary) -> bool: return drop.left > 0.0)
		var moving: bool = view.ahead > 0.005 and randf() > 1.0 - 0.5 * minf(view.speed, 1.0)
		var standing: bool = view.speed <= 0.005 and wind.dot(-view.camera.global_basis.z) < 0.0 and randf() > 0.95
		if view.area == "" and (moving or standing) and view.drops.size() < (32 if rain else 15):
			var wide: float = 0.015 + 0.01 * randf() if rain else 0.05 + 0.03 * randf()
			view.drops.append({"at": Vector2(randf() - 0.1, randf() - 0.1) * 1.2, "size": Vector2(wide, wide * aspect * (1.3 if rain else 1.0)),
				"left": (100.0 if rain else 150.0) + 100.0 * randf(), "turn": 0, "slide": 0.0, "target": 0, "spin": randf_range(-1.0, 1.0), # sticks for a second, then slides (0x46D880)
				"roll": 0.0 if rain else randf() * TAU})
	if steps > 0:
		for lens: Dictionary in view.lens:
			for drop: Dictionary in view.drops:
				_screen_quad(lens.quads, drop.at, drop.size, _grey(minf(drop.left, 255.0) / 255.0), drop.roll)
			lens.quads.commit()


# ---------------------------------------------------------------- steam

# Points marked with +0x9C begin switched off (004D0394) and hang on an object:
# the shuttle's rockets, which its film starts ($rendersleep).
# +0x6C, a way along the axis, only counts with a turned record; none has both.
func _add_steam(r: Dictionary, b: PackedByteArray) -> void:
	var count: int = int(16.0 * b.decode_float(0x68))
	var part: Dictionary = {"step": _tick_steam, "node": _sprites("smoke1", 2, count), "at": _at(b, 0x34), "colour": _colour(b, 0x50),
		"life": b.decode_float(0x54), "growth": b.decode_float(0x58), "size": b.decode_float(0x5c), "radius": b.decode_float(0x60),
		"rise": b.decode_float(0x64), "spin": b.decode_float(0x70), "opacity": b.decode_float(0x74), "carrier": _text(b, 0x78, 0x18),
		"offset": _at(b, 0x90), "on": b.decode_s32(0x9c) == 0, "puffs": []}
	part.puffs.resize(count)
	steam[str(r.name)] = part
	_parts.append(part)


# The film command SMOKE (0x470630): 64 puffs on a ring of radius 3 (0x470430),
# each drifts its own way, grows and fades over its last three seconds.
func add_smoke(at: Vector3) -> void:
	var puffs: Array[Dictionary] = []
	for i: int in range(64):
		puffs.append({"at": at + Vector3(sin(i * TAU / 64.0), 0.0, cos(i * TAU / 64.0)) * 3.0, "size": randf_range(0.5, 1.0), "left": randf_range(2.0, 6.0),
			"way": Vector3(randf_range(-0.009, 0.009), 0.01 + randf_range(-0.009, 0.009), randf_range(-0.009, 0.009)) * STEP_RATE})
	_parts.append({"step": _tick_smoke, "node": _sprites("smoke1", 2, 64), "puffs": puffs})


func _tick_smoke(part: Dictionary, delta: float, _steps: int) -> void:
	for i: int in range(part.puffs.size()):
		var puff: Dictionary = part.puffs[i]
		puff.left -= delta
		puff.at += (puff.way + wind * STEP_RATE) * delta
		puff.size += 0.005 * STEP_RATE * delta
		_put(part.node.multimesh, i, puff.at, puff.size, _grey(0.5 * clampf(puff.left / 3.0, 0.0, 1.0)))


static func steam_light(u: float) -> float:
	return clampf(minf(u / 0.2, (1.0 - u) / 0.4), 0.0, 1.0)


func _tick_steam(part: Dictionary, delta: float, _steps: int) -> void:
	part.node.visible = part.on
	if not part.on:
		return
	if part.carrier != "":
		var mobiles: Variant = race.get("mobiles")
		if mobiles != null and not mobiles is Dictionary: # a race; the film stage has the names itself
			mobiles = mobiles.nodes
		var carrier: Variant = mobiles.get(part.carrier) if mobiles != null else null
		if is_instance_valid(carrier):
			part.at = carrier.global_transform * part.offset
	for i: int in range(part.puffs.size()):
		if part.puffs[i] == null or part.puffs[i].age >= part.life:
			var turn: float = randf() * TAU
			var out: float = randf()
			# 004D05FE: the age runs 1000 / (ms per step) * 0.001 = 0.03 per step
			part.puffs[i] = {"at": part.at + Vector3(sin(turn), 0.0, -cos(turn)) * out * part.radius, "age": 0.0,
				"pace": 0.03 * STEP_RATE * (1.0 + 0.25 * randf()) * (0.5 + 0.5 * out), "rise": part.rise / part.life * (0.75 + 0.5 * randf())}
		var puff: Dictionary = part.puffs[i]
		puff.age += puff.pace * delta
		puff.at.y += puff.rise * delta
		_put(part.node.multimesh, i, puff.at, part.growth * puff.age + part.size,
			part.colour * (part.opacity * steam_light(puff.age / part.life)), part.spin * puff.age)


# ---------------------------------------------------------------- saved game

# 0..3 a track, 4..6 a hidden golden brick, 7 the champion of the world.
static func award_won(progress, world: int, index: int) -> bool:
	if index >= 0 and index < 4:
		return progress.track_done(world, index + 1)
	if index >= 4 and index < 7:
		return progress.has_bonus_item(world, index - 4)
	return index == 7 and progress.track_done(world, 5)


static func fireworks_due(progress) -> bool:
	return progress.xalax_boss and progress.b_count() >= 35


func _world() -> int:
	return race._world_number() if race.has_method("_world_number") else 0


func _add_award(r: Dictionary, b: PackedByteArray) -> void:
	var holder := Node3D.new()
	holder.transform = WorldMobiles._place(r)
	_fx.add_child(holder)
	_awards.append({"holder": holder, "index": b.decode_s32(0x15c), "won": null})


# The original looks every step; here only a new file counts.
func _read_progress() -> void:
	if _awards.is_empty() and not built.has("cFireWork"):
		return
	var time: int = FileAccess.get_modified_time(GameProgress.DEFAULT_PATH) if FileAccess.file_exists(GameProgress.DEFAULT_PATH) else 0
	if time == _progress_time:
		return
	_progress_time = time
	_progress = GameProgress.new()
	_progress.load_file()
	show_progress(_progress)


func show_progress(progress) -> void:
	_progress = progress
	for award: Dictionary in _awards:
		var won: bool = award_won(progress, _world(), award.index)
		if award.won == won:
			continue
		award.won = won
		for old: Node in award.holder.get_children():
			old.queue_free()
		var brick: Node3D = _model(GOLD_BRICK if won else GREY_BRICK, true)
		if brick != null:
			award.holder.add_child(brick)


# ---------------------------------------------------------------- fireworks

func _add_firework(_r: Dictionary, b: PackedByteArray) -> void:
	_parts.append({"step": _tick_firework, "at": _at(b, 0x34), "wait": b.decode_float(0x40), "state": 1, "style": 0, "crackle": false,
		"node": null, "smoke": null, "pool": [], "next": 0, "puffs": [], "bursts": [], "place": Vector3.ZERO, "way": Vector3.ZERO, "colour": Vector3.ZERO})


# Only in the adventure (0x53E3C0 + 4 and + 0xC) [A: exploring, foyer and adventure here].
func _firework_on() -> bool:
	var config: Variant = race.get("_race_config")
	return config is Dictionary and (config.get("adventure", false) or config.get("explore", false) or config.get("foyer", false)) \
		and _progress != null and fireworks_due(_progress)


# States: 1 waits, 2 climbs, 3 coasts, 5 until every spark is out.
# shortcut: 256 sparks per rocket in GDScript, move them to a shader if four rockets cost too much.
func _tick_firework(part: Dictionary, delta: float, steps: int) -> void:
	if not _firework_on():
		return
	if part.node == null:
		part.node = _sprites("ember", 4, 256)
		part.smoke = _sprites("puff", 2, 96, 0.25)
		for i: int in range(256):
			part.pool.append({"phase": 0, "at": Vector3.ZERO, "way": Vector3.ZERO, "colour": Vector3.ZERO, "size": 0.0, "wait": 0.0, "ball": false})
	for burst: Dictionary in part.bursts:
		burst.age += delta
		burst.node.material_override.set_shader_parameter("age", burst.age)
		if burst.age >= 12.0:
			burst.node.queue_free()
	part.bursts = part.bursts.filter(func(burst: Dictionary) -> bool: return burst.age < 12.0)
	for _step: int in range(steps):
		_step_rocket(part)
		for i: int in range(256):
			if part.pool[i].phase > 0:
				_step_spark(part, part.pool[i], i)
		for puff: Dictionary in part.puffs:
			puff.n += 1
		part.puffs = part.puffs.filter(func(puff: Dictionary) -> bool: return puff.n < 15)
	if steps == 0:
		return
	for i: int in range(256):
		var spark: Dictionary = part.pool[i]
		if spark.phase > 0:
			_put(part.node.multimesh, i, spark.at, spark.size, Color(spark.colour.x / 255.0, spark.colour.y / 255.0, spark.colour.z / 255.0))
		else:
			part.node.multimesh.set_instance_color(i, Color.BLACK)
	for i: int in range(96):
		if i < part.puffs.size():
			var puff: Dictionary = part.puffs[i]
			_put(part.smoke.multimesh, i, puff.at, puff.size, _grey(puff.grey * (0.2 * puff.n if puff.n < 5 else 1.0 - 0.1 * (puff.n - 5))))
		else:
			part.smoke.multimesh.set_instance_color(i, Color.BLACK)


func _step_rocket(part: Dictionary) -> void:
	if part.state == 1:
		if part.wait > 0.0:
			part.wait -= 1.0 / STEP_RATE
			return
		part.colour = ROCKET_COLOURS[randi() % 4]
		part.place = part.at
		part.way = Vector3(randf() * 0.3 - 0.15, 0.0, randf() * 0.3 - 0.15)
		part.state = 2
		_sound("FIREWORK/LAUNCH01", part.at)
		_sound("FIREWORK/SQUEAL01", part.at)
	if part.state == 2:
		if part.way.y < 1.545:
			part.way.y += 0.045
		else:
			part.state = 3
	if part.state == 5:
		if part.pool.all(func(spark: Dictionary) -> bool: return spark.phase == 0):
			part.state = 1
		return
	if part.way.y < 0.0:
		_explode(part)
		return
	part.way.y -= 0.025
	var from: Vector3 = part.place
	part.place += part.way
	part.puffs.append({"at": part.place, "n": 0, "size": 0.1, "grey": 0.5})
	for i: int in range(4):
		_light(part, from.lerp(part.place, i / 4.0) + Vector3(randf() * 0.3 - 0.15, 0.0, randf() * 0.3 - 0.15),
			Vector3.ZERO, Vector3(252, randi() % 128, 52), 0.15, 1.0 / STEP_RATE, false)


func _light(part: Dictionary, at: Vector3, way: Vector3, colour: Vector3, size: float, wait: float, ball: bool) -> void:
	part.pool[part.next] = {"phase": 1, "at": at, "way": way, "colour": colour, "size": size, "wait": wait, "ball": ball}
	part.next = (part.next + 1) % 256


# The styles follow each other: ball, sparks, crackling ball (0047508D).
func _explode(part: Dictionary) -> void:
	if part.style != 2:
		_sound("FIREWORK/BANG04", part.at)
	if part.style != 0:
		_sound("FIREWORK/BANG03", part.at)
	if part.style == 1:
		part.bursts.append(_burst(part.place, part.colour))
		part.state = 1
	else:
		part.crackle = part.style == 2
		part.next = 0
		for i: int in range(16):
			for j: int in range(32):
				if (i + j) % 2 == 0:
					var tilt: float = i * PI / 16.0
					var turn: float = j * PI / 8.0
					_light(part, part.place, Vector3(sin(turn) * sin(tilt), -cos(tilt), cos(turn) * sin(tilt)), part.colour, 0.5, randf() * 2.0, true)
		part.state = 5
	part.style = (part.style + 1) % 3


# 512 sparks for 12 s, 0.6 fast plus up to 0.2 of it (00473FB0, 004718D0).
func _burst(at: Vector3, colour: Vector3) -> Dictionary:
	var node: MultiMeshInstance3D = _sprites("spark", 4, 512, 0.05, 2)
	node.position = at
	var material: ShaderMaterial = node.material_override
	material.set_shader_parameter("size", 0.75 * SPRITE)
	material.set_shader_parameter("span", 12.0)
	material.set_shader_parameter("tint", Color(colour.x / 255.0, colour.y / 255.0, colour.z / 255.0))
	for i: int in range(512):
		var way: Vector3 = WeaponEffects._direction() * 0.6 + Vector3(randf(), randf(), randf()) * 0.12
		node.multimesh.set_instance_color(i, Color.WHITE)
		node.multimesh.set_instance_custom_data(i, Color(way.x, way.y, way.z, TAU * (randi() % 16) / 16.0))
	return {"node": node, "age": 0.0}


func _step_spark(part: Dictionary, spark: Dictionary, i: int) -> void:
	spark.at += spark.way
	match spark.phase:
		1: # brighter until one channel is full
			spark.colour += Vector3(4, 4, 4) if spark.ball else Vector3(0, 16, 0)
			if spark.size < 0.3:
				spark.size += 0.04
			if maxf(spark.colour.x, maxf(spark.colour.y, spark.colour.z)) >= 255.0:
				spark.phase = 2
			spark.colour = spark.colour.min(Vector3(255, 255, 255))
		2: # fades, waits in the dark, then ends or crackles
			spark.colour = (spark.colour - Vector3.ONE * (2.0 if spark.ball else 16.0)).max(Vector3.ZERO)
			spark.size = maxf(spark.size - 0.001, 0.0)
			if spark.colour == Vector3.ZERO:
				spark.wait -= 1.0 / STEP_RATE
				if spark.wait < 0.0:
					spark.phase = 0
					if part.crackle and spark.ball and randi() % 4 == 0:
						spark.phase = 3
						spark.colour = Vector3(250, 250, 250)
						spark.size = 2.0
						part.puffs.append({"at": spark.at, "n": 0, "size": 1.0, "grey": 0.25})
						if i % 2 == 1:
							_sound("FIREWORK/BANG02", part.at)
		3: # one short flash
			spark.size -= 0.2
			spark.colour = (spark.colour - Vector3(25, 25, 25)).max(Vector3.ZERO)
			if spark.size <= 0.0:
				spark.phase = 0
	if spark.ball:
		spark.way = spark.way * 0.975 + Vector3.DOWN * 0.005
	else:
		spark.way.y -= 0.0005


# ---------------------------------------------------------------- burning rocks

func _add_spitter(_r: Dictionary, b: PackedByteArray) -> void:
	var flames: MultiMeshInstance3D = _sprites("fireball", 4, 256, 0.5)
	flames.material_override.set_shader_parameter("sheet", Vector2(4, 2))
	_parts.append({"step": _tick_spitter, "at": _at(b, 0x44), "radius": b.decode_float(0x50), "speed": b.decode_float(0x54),
		"spread": b.decode_float(0x58), "pause": b.decode_float(0x5c), "wait": 0.0, "rocks": [], "flames": [], "node": flames})


func _tick_spitter(part: Dictionary, delta: float, steps: int) -> void:
	part.wait -= delta
	if part.wait <= 0.0:
		part.wait = 0.5 if randf() < 0.25 else (0.5 + randf()) * part.pause
		_spit(part)
	for rock: Dictionary in part.rocks:
		rock.age += delta
		rock.model.scale = Vector3.ONE * clampf((20.0 - rock.age) / 2.0, 0.001, 1.0)
		if rock.age >= 20.0:
			rock.body.queue_free()
	part.rocks = part.rocks.filter(func(rock: Dictionary) -> bool: return rock.age < 20.0)
	for _step: int in range(steps):
		for flame: Dictionary in part.flames:
			flame.n += 1
		part.flames = part.flames.filter(func(flame: Dictionary) -> bool: return flame.n < 30)
		for rock: Dictionary in part.rocks:
			var at: Vector3 = rock.body.global_position
			if at.distance_squared_to(rock.last) > 0.25 and part.flames.size() < 256:
				rock.last = at
				part.flames.append({"n": 0, "at": at + Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 0.8, "light": randf_range(0.5, 1.0)})
	if steps == 0:
		return
	for i: int in range(256):
		if i >= part.flames.size():
			part.node.multimesh.set_instance_color(i, Color.BLACK)
			continue
		var flame: Dictionary = part.flames[i]
		var light: float = flame.n / 3.0 if flame.n < 3 else minf(1.0 - (flame.n - 15) / 15.0, 1.0)
		_put(part.node.multimesh, i, flame.at, 1.5 - flame.n / 60.0, _grey(flame.light * light), 0.0, int(flame.n / 3.0) % 8)


func _spit(part: Dictionary) -> void:
	var model: Node3D = _model(ROCK, false)
	if model == null:
		return
	var radius: float = 0.5
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		radius = maxf(mesh.get_aabb().size.y * 0.5, 0.1)
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	(shape.shape as SphereShape3D).radius = radius
	var body := RigidBody3D.new()
	body.collision_layer = 0
	body.collision_mask = WorldMobiles.REST_LAYER
	body.physics_material_override = PhysicsMaterial.new()
	body.physics_material_override.bounce = 0.3
	var gravity: Variant = race.get("source_gravity")
	if gravity is float and gravity != 0.0:
		body.gravity_scale = absf(gravity) / float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	body.add_child(shape)
	body.add_child(model)
	var turn: float = randf() * TAU
	var tilt: float = randf() * part.spread
	var start: float = randf() * TAU
	body.position = part.at + Vector3(sin(start), 0.0, cos(start)) * randf() * part.radius
	body.linear_velocity = part.speed * (Vector3(sin(tilt) * sin(turn), cos(tilt), sin(tilt) * cos(turn)) + 0.2 * Vector3(randf(), randf(), -randf()))
	body.angular_velocity = Vector3(randf(), randf(), randf()) * 10.0
	_fx.add_child(body)
	part.rocks.append({"body": body, "model": model, "age": 0.0, "last": body.position})
	var sounds: Variant = race.get("sounds")
	var shot: AudioStreamPlayer3D = sounds.player_for(sounds._stream("COMMON/LAVASHOT", false), 150.0, 250.0) if sounds != null else null
	if shot != null: # flies along (0x47267E)
		body.add_child(shot)
		shot.finished.connect(shot.queue_free)
		shot.play()


# ---------------------------------------------------------------- lightning

func _add_lightning(_r: Dictionary, b: PackedByteArray) -> void:
	var points: int = b.decode_s32(0x50)
	var bolts: Array = []
	for _i: int in range(b.decode_s32(0x4c)):
		bolts.append({"phase": randf() * TAU, "wave": (1.0 + 2.0 * randf()) * PI / points, "shown": true,
			"from": _curve(points, b.decode_float(0x5c)), "to": _curve(points, b.decode_float(0x5c)), "mix": 0.0})
	var quads := WeaponEffects.Quads.new()
	_surface(quads, _material(_texture("lightning"), 4, 0))
	_parts.append({"step": _tick_lightning, "quads": quads, "ends": _sprites("big_flare", 4, 2), "a": _at(b, 0x34), "b": _at(b, 0x40), "points": points, "bolts": bolts,
		"half": b.decode_float(0x54), "wave": b.decode_float(0x58), "noise": b.decode_float(0x5c), "time": b.decode_float(0x60),
		"jitter": b.decode_float(0x64), "flicker": b.decode_float(0x68), "flare": b.decode_float(0x6c)})


# Bezier curve through 8 random points (0050D890), sampled for every bolt point.
static func _curve(points: int, wide: float) -> PackedVector2Array:
	var control := PackedVector2Array()
	for _j: int in range(8):
		control.append(Vector2(randf() - 0.5, randf() - 0.5) * wide)
	var out := PackedVector2Array()
	for i: int in range(points):
		var t: float = i / float(points - 1)
		var sum := Vector2.ZERO
		for j: int in range(8):
			sum += control[j] * [1.0, 7.0, 21.0, 35.0, 35.0, 21.0, 7.0, 1.0][j] * pow(t, j) * pow(1.0 - t, 7 - j)
		out.append(sum)
	return out


func _tick_lightning(part: Dictionary, _delta: float, steps: int) -> void:
	if steps == 0:
		return
	var a: Vector3 = part.a
	var whole: Vector3 = part.b - a
	var way: Vector3 = whole.normalized()
	var side: Vector3 = (Vector3.UP if absf(way.z) > 0.9 else Vector3.BACK).cross(way)
	var up: Vector3 = side.cross(way)
	var count: int = part.points
	for bolt: Dictionary in part.bolts:
		for _step: int in range(steps):
			bolt.phase += PI / 60.0
			bolt.mix += 1.0 / maxf(part.time * STEP_RATE, 1.0)
			if bolt.mix >= 1.0:
				bolt.mix = 0.0
				bolt.from = bolt.to
				bolt.to = _curve(count, part.noise)
			if part.flicker < 1.0 and randf() < part.flicker:
				bolt.shown = not bolt.shown
		if not bolt.shown:
			continue
		var line := PackedVector3Array()
		for i: int in range(count):
			var noise: Vector2 = bolt.from[i].lerp(bolt.to[i], bolt.mix)
			line.append(a + whole * i / count + Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * part.jitter
				+ (side * (part.wave + noise.x) + up * noise.y) * sin(bolt.phase + i * bolt.wave) * sin(PI * i / (count - 1)))
		line[0] = a
		line[count - 1] = part.b
		for across: Vector3 in [side * part.half, up * part.half]:
			for i: int in range(count - 1):
				part.quads.add(line[i] - across, line[i] + across, line[i + 1] - across, line[i + 1] + across, Rect2(0, 0.5, 1, 0),
					Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE)
	part.quads.commit()
	for i: int in range(2):
		_put(part.ends.multimesh, i, part.b if i == 1 else a, (1.0 + randf()) * part.flare, Color.WHITE)
