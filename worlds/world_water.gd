# Water of the original worlds: standing sheets, the sea, waterfalls and rivers.
# Decoded from the original program (static reading, addresses in brackets), one
# original tick = 1/30 s:
#  cWaterSheet  a height field of 2^(n+3) x 2^(m+3)+1 points, jolted by a
#               droplet every few ticks (004F7690), v += (mean of the four
#               neighbours - h) * tension, v *= damping, h += v, mean removed
#               (004F78B0); bottom picture and mirrored sky by the slope (004F7D10)
#  cSea         world height = level + height of the terrain object (004FDE10,
#               004FE700); swells sin(0.6 t) * amplitude, thin over the shore,
#               two rings of 64 units and a fading skirt of 1000 around it
#  cWaterFall   moves the picture of a placed object (004CEF80); mist, foam and
#               droplets along its lower edge (004CE7A0, 004CF2B0, 004CF900)
#  cWaterCourse one Bezier ribbon over all points (00501460), two pictures that
#               run at their own speed, small waves (00500F30)
# Rebuild assumptions [A]: sprite size = edge length, ambient/diffuse/specular
# order of the world lights, both river pictures are added (the stage table says
# "add", its operands are not read), all surfaces of a fall move, every droplet
# of a fall repeats its own arc, blend 2 with one background factor for all colours.
extends Node3D

const LH = preload("res://shared/lh_to_godot.gd")
const WorldLight = preload("res://shared/world_light.gd")
const WorldLook = preload("res://shared/world_look.gd")
const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
const WorldObjects = preload("res://worlds/island_world_objects.gd")
# Placed objects that keep their own node carry their record name in this meta.
const RECORD_META: StringName = &"lr2_record"
const TICKS: float = 30.0
const MAX_LIGHTS: int = 4
const SEA_FRAME: float = 0.1 # "water anim.ifl": 3 units of 1/30 s (004C02EF)
const GRID: int = 513
const PATCH: int = 32 # terrain samples of one sea patch, 64 units
const SEA_STEP: int = 4
const SKIRT_RINGS: float = 128.0

# Original picture below "GAME DATA/" -> file below original-textures-v1/pixels
# (the manifest of the bundle is too large to read at every start).
const PICTURES := {
	"ADVENTURERS/SKY BOXES/TEXTURES/ADV_ENV": "256x256-619aca297b14bab24ee7912ccca7871f3d5be8adee9dfc2f3cd4027d1f98ab73",
	"ADVENTURERS/TEXTURES/FOYER/ADV_FOYER": "256x256-d4cb4093bb6f1829237d7815991cde34c37cbac8b282e63c3a5d2b3469ecf22d",
	"ADVENTURERS/TEXTURES/FOYER/BOSS_TRACK": "256x256-e0d0fcc75ce8306e6a63e43c20170706747bbd86d4e7ae591285f22176dfc615",
	"ADVENTURERS/TEXTURES/FOYER/TRACK_01": "256x256-683c28bc24c7ce60d4d1e708f9769b45869676fdd07d2805f590c62a19e663ad",
	"ADVENTURERS/TEXTURES/FOYER/TRACK_02": "256x256-a7a146931505b439ab79f0faf261566f6544548895fb0149386abfc41bfee320",
	"ADVENTURERS/TEXTURES/FOYER/TRACK_03": "256x256-ab35d5bc90fb1bd72b173e5858d574ca95ff9c75b2066924c56f233cd2400820",
	"ADVENTURERS/TEXTURES/FOYER/TRACK_04": "256x256-e9fd778fc18d00f2c1795339757dfe6c1c8b68c6748358942a27d0ebf02fa8df",
	"ADVENTURERS/TEXTURES/RIVER_01": "64x64-66c2a1e29a61517a1e88f4dc89fce5334a6f2537f67ac78671659a83079a6c9d",
	"ADVENTURERS/TEXTURES/VOLCANO/LAVA_BED": "128x128-db60e0444474e2d3723819dc319045024002e367680aaa9e0ca54779c4fe93f8",
	"ARCTIC/SKY BOXES/TEXTURES/ARTICENV": "256x256-31ceae5d0b79993d92edc7ec24daf9df24b51672e6a472610e4e42fc263e6bc1",
	"ARCTIC/TEXTURES/FOYER_REFLECT/ARCFOY": "128x128-c10e65d394e3ad39d2eb7b4482341017267c5696337dc280da3ab666d36d4276",
	"ARCTIC/TEXTURES/FOYER_REFLECT/BOSS_PORTAL": "256x256-21d25fae6b131fe359b12e5df4601bf6c36624ba20500da206b5162dcae8d7ce",
	"ARCTIC/TEXTURES/FOYER_REFLECT/PORTAL1": "256x256-d275deaafcaf764beada90420bd7f4ffae86f37e87b280586dfb0cd78a7c5360",
	"ARCTIC/TEXTURES/FOYER_REFLECT/PORTAL2": "256x256-9e34fe9464127a77286348351a0b8cd6703241d9d94f2788193379feb362dfb3",
	"ARCTIC/TEXTURES/FOYER_REFLECT/PORTAL3": "256x256-663acb8664f73a28782d7e1d1e8a90ba17a9039304c71571d6025bfb07b0b789",
	"ARCTIC/TEXTURES/FOYER_REFLECT/PORTAL4": "256x256-0669fd52982474354555f14b4237465caac48d43ebdd824605f3b433c9db6baa",
	"CAR CRAZE/TEXTURES/BUILDINGS/CC_FOYER/LOADING_XALAX1": "256x256-5525d933b186130f3e13f5ec7da6cd6afe3a11df60c253847805ee9f41cf868b",
	"CAR CRAZE/TEXTURES/BUILDINGS/CC_FOYER/LOADING_XALAX2": "256x256-4a00f7e227527f40d2a81e52672d3bc6754b1e6512def8bbd7a186a3fbde4eda",
	"CAR CRAZE/TEXTURES/BUILDINGS/CC_FOYER/LOADING_XALAX3": "256x256-ee7484345bb2ebc3177b6a430e4bac75943f07d875207d118d68b048afdaf1fe",
	"CAR CRAZE/TEXTURES/BUILDINGS/CC_FOYER/LOADING_XALAX4": "256x256-12e6dbee1cc379cc566c739783fe45bb5b07f6af699a76f970100d854f4944fa",
	"CAR CRAZE/TEXTURES/BUILDINGS/CC_FOYER/TRACK05": "256x256-146ad73e5528b283890d68e8e7431ab37e1c7f2007f0fa827b87863a65e052e7",
	"CAR CRAZE/TEXTURES/OBJECTS/CC_VOLCANO/CC_LAVA_BED": "128x128-f48347d72cf4a37330fa204c67c8f825c1f3b8bf27c0c943c6984a1956a9814a",
	"COMMON/EFFECTS/COMMON/TEXTURES/FLARES/FLOATY_FLARE": "128x128-edf966dd61df579029106ea95095ed034bd21378beb9192d47881d495ff66e27",
	"COMMON/EFFECTS/COMMON/TEXTURES/SMOKE1": "64x64-34a7b2eb721b0f2f3fb4e87786f9a25c0054a881cc389b647b5f0a57fd67f00c",
	"COMMON/EFFECTS/COMMON/TEXTURES/WATERFALL_EFFECTS/WATER_DROPLET": "8x8-96f4ce6c4213b950cc9a7d7567d6ad9cdcad1341b72a447ef053dd0aa33e109b",
	"COMMON/TEXTURES/BH_FLARE": "64x64-5824f2a659b4a39f19daf8678ec2a356fa83c7f7ac4f8bc436fee9e199b59304",
	"COMMON/TEXTURES/SANDY_PORTAL": "256x256-2545ac262aff8389610ac2648948371257806b54015b7be06c9ba5a1335e7430",
	"EDITOR GEN/TERRAIN/ADVENTURERS/LAKEBED": "256x256-5128c46009018772443bc712a5421d41c5ceed917c52fe9cd4be223685d0c2d3",
	"EDITOR GEN/TERRAIN/ADVENTURERS/MIKELAKEBED": "256x256-624330eef711dfdd670b613f12ab2045b6b4d53bd5a1d11e83750e6739857981",
	"EDITOR GEN/TERRAIN/ADVENTURERS/TEXTURE6": "256x256-cb3588697445e2d7101fae0831bacf7e87c601bcb29aab98ca06185a7fc147dd",
	"EDITOR GEN/TERRAIN/ARCTIC/SEABED01": "256x256-c73ac4dc14d024359da61ba9195a9dc6ad1e8f021399e948cb777d71085d8ba9",
	"EDITOR GEN/TERRAIN/SANDY ISLAND/LAKEBED": "256x256-5128c46009018772443bc712a5421d41c5ceed917c52fe9cd4be223685d0c2d3",
	"EDITOR GEN/TERRAIN/SANDY ISLAND/TEXTURE4": "256x256-1bb0251fe544c6546446e6686beb258c77996cf519304e2e0d5fbd1feaf8ee73",
	"LOM/SKY BOXES/TEXTURES/LOM": "256x256-ae1ccc7fd4d1c77b3dd2f442e2691ba7a7b4688bdfe7e171514d8d9556beb1c4",
	"LOM/TEXTURES/FOYER/BOSS_TRACK": "256x256-225601681c5de23a182fb429a508094e84c7151c6ce034a46d60a8ce7c5112d1",
	"LOM/TEXTURES/FOYER/TRACK1": "256x256-667176c5def11490acf1afa3620fa2ec92879fb251fcceadbee89f3ef9f3c078",
	"LOM/TEXTURES/FOYER/TRACK2": "256x256-a021ce356ad4d1cc2d5ff8e63c6e9d185662765f759b0fab3cfd149741cdd711",
	"LOM/TEXTURES/FOYER/TRACK3": "256x256-72ac760c5b47c4a3391f794d587b98627717326953f2c2644617d76744751f38",
	"LOM/TEXTURES/FOYER/TRACK4": "256x256-e3e8afa4e9060becf6eef8819a07338a3df08733bbf7abafd7a83ccc0c37c016",
	"LOM/TEXTURES/LAVA": "256x256-4bacf45e3edd33e8fa95501421e21e89af7546cb816f1f63b9b27ddb6c241f25",
	"LOM/TEXTURES/POWERSTORE_WATER": "64x64-cb50f6077436447d890b4f0a8fec4181fcf097eca3c173640f56f02db3cdc00e",
	"LOM/TEXTURES/REFLECTIONS/LOM": "64x64-d01a1336a14301b5123f926e191bc9905bd4c4b947fa2a7c2da3846e2d2e3ecd",
	"SANDY ISLAND/SKY BOXES/TEXTURES/SKY": "256x256-de9b82b374b3f140059d79328cab8489b7f8a9feb610987a4f25675d9a07c6f2",
	"SANDY ISLAND/TEXTURES/WATER ANIM/WATER01": "128x128-4163c0b1790eb544c834dd702320639617b75e970290c35b1b21c7bb3e963e9b",
	"SANDY ISLAND/TEXTURES/WATER ANIM/WATER02": "128x128-0dc99767874df668c9e40c0f6886fec951da813380cbc76d93e0c38cabc3f9c6",
	"SANDY ISLAND/TEXTURES/WATER ANIM/WATER03": "128x128-c5c60c053c116d5c416912d3ddf7e7839f272fd186c2be9636f9762e77a847aa",
	"SANDY ISLAND/TEXTURES/WATER ANIM/WATER04": "128x128-735af796da506074d27ad8b9adb694882536782fdd454ab1a4dd69f97050632b",
	"SANDY ISLAND/TEXTURES/WATER ANIM/WATER05": "128x128-2d8f5856a7660cdf61e02649534d6c3f9d632f355b700151035cd7816fa40dcd",
	"SANDY ISLAND/TEXTURES/WATER ANIM/WATER06": "128x128-59d81b40e8f3bf640f742208b06c04215013da742b69b24e901fe1cb62d52dcd",
	"SANDY ISLAND/TEXTURES/WATER ANIM/WATER07": "128x128-8e1d6f154edcd4e32a7fad7004756b30932eabb3660ff4121a35e5d12c364aa1",
}

const LIGHT_CODE := """
uniform vec3 light_dir[4];
uniform vec3 light_gloss[4];
uniform int light_count = 0;
uniform float power = 1.0;
vec3 gloss(vec3 n, vec3 to_eye) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < light_count; i++) {
		vec3 l = -light_dir[i];
		if (dot(n, l) > 0.0) {
			sum += light_gloss[i] * pow(max(dot(n, normalize(l + to_eye)), 0.0), power);
		}
	}
	return sum;
}
"""

const SHEET_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
uniform sampler2D ground : repeat_enable, filter_linear_mipmap, hint_default_white;
uniform sampler2D sky : repeat_enable, filter_linear_mipmap, hint_default_black;
uniform sampler2D heights : repeat_disable, filter_nearest, hint_default_black;
uniform vec2 repeats = vec2(1.0);
uniform vec3 lit = vec3(1.0);
uniform float mirror = 0.0;
uniform float opacity = 1.0;
varying vec3 shine;
varying vec2 ground_uv;
varying vec2 sky_uv;
varying float share;
//LIGHT
void vertex() {
	ivec2 size = textureSize(heights, 0);
	ivec2 at = ivec2(round(UV * vec2(size - ivec2(1))));
	float h = texelFetch(heights, at, 0).r;
	float hx = texelFetch(heights, ivec2((at.x + 1) % size.x, at.y), 0).r;
	float hz = texelFetch(heights, ivec2(at.x, (at.y + 1) % size.y), 0).r;
	vec3 slope = normalize(vec3(h - hx, 1.0, h - hz)); // original axes
	VERTEX.y += h;
	NORMAL = vec3(slope.x, slope.y, -slope.z);
	ground_uv = vec2(UV.x * repeats.x - 0.05 * slope.x, 1.0 - UV.y * repeats.y + 0.05 * slope.z);
	vec3 n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 to_eye = normalize(CAMERA_POSITION_WORLD - (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
	vec3 r = (VIEW_MATRIX * vec4(reflect(-to_eye, n), 0.0)).xyz;
	sky_uv = vec2(0.5 + 0.25 * r.x, 0.5 - 0.25 * r.y);
	share = slope.y * slope.y * mirror;
	shine = gloss(n, to_eye);
}
void fragment() {
	vec3 c = mix(texture(ground, ground_uv).rgb * lit, texture(sky, sky_uv).rgb, share) + shine;
	c = clamp(c, 0.0, 1.0);
	ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));
	//ALPHA
}
"""

const COURSE_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
uniform sampler2D ground : repeat_enable, filter_linear_mipmap, hint_default_black;
uniform sampler2D stream : repeat_enable, filter_linear_mipmap, hint_default_black;
uniform vec3 lit = vec3(1.0);
uniform vec2 pace = vec2(0.0); // picture lengths per second
uniform float wave = 0.0;
uniform float opacity = 1.0;
varying vec3 shine;
//LIGHT
void vertex() {
	VERTEX.y += sin(UV2.y + UV2.x * TIME * 3.0) * wave;
	vec3 to_eye = normalize(CAMERA_POSITION_WORLD - (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
	shine = gloss(vec3(0.0, 1.0, 0.0), to_eye);
}
void fragment() {
	vec2 run = fract(pace * TIME);
	vec3 c = texture(ground, UV - vec2(0.0, run.x)).rgb + texture(stream, UV - vec2(0.0, run.y)).rgb;
	c = clamp(clamp(c, 0.0, 1.0) * lit + shine, 0.0, 1.0);
	ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));
	//ALPHA
}
"""

# UV2 = (ground height below the mean level, 1 or 0 at the outer edge).
const SEA_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
uniform sampler2D picture : repeat_enable, filter_linear_mipmap, hint_default_white;
uniform vec3 tint = vec3(1.0);
uniform float swell = 0.0;
varying float cover;
void vertex() {
	float t = TIME * 0.6;
	VERTEX.y += sin(t) * swell;
	float depth = VERTEX.y - UV2.x;
	cover = UV2.y * (depth < 0.0 ? 64.0 / 255.0 : (depth > 2.0 ? 1.0 : (64.0 + depth * 95.0) / 255.0));
	UV += vec2(sin(t) * 0.075, -sin(t + 1.0) * 0.15);
}
void fragment() {
	vec3 c = texture(picture, UV).rgb * tint;
	ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));
	ALPHA = cover;
}
"""

# INSTANCE_CUSTOM: x kind (0 mist, 2 foam, 3 droplet), the rest see _add_spray(.
const SPRAY_CODE := """
shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D smoke : filter_linear_mipmap, hint_default_black;
uniform sampler2D droplet : filter_linear_mipmap, hint_default_black;
uniform vec3 tint = vec3(1.0);
uniform float scale = 1.0;
varying float bright;
varying float drop;
void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	float size = 0.1;
	bright = 1.0;
	drop = 0.0;
	if (INSTANCE_CUSTOM.x < 1.0) {
		float p = mod(TIME * INSTANCE_CUSTOM.y, 2.5);
		size = 3.0 * (1.0 + p * 0.5) * scale;
		bright = clamp(min(2.0 * p, 2.5 - p), 0.0, 1.0);
		at.y += p * INSTANCE_CUSTOM.z;
	} else if (INSTANCE_CUSTOM.x < 2.5) {
		size = INSTANCE_CUSTOM.z + sin(TIME * INSTANCE_CUSTOM.y + INSTANCE_CUSTOM.w) * scale;
	} else {
		drop = 1.0;
		float n = mod(TIME * 30.0 + INSTANCE_CUSTOM.w, INSTANCE_CUSTOM.y);
		at += MODEL_MATRIX[0].xyz * n - vec3(0.0, 0.01 * n * n, 0.0);
	}
	MODELVIEW_MATRIX = mat4(vec4(size * 2.5, 0.0, 0.0, 0.0), vec4(0.0, size * 2.5, 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0),
		vec4((VIEW_MATRIX * vec4(at, 1.0)).xyz, 1.0));
}
void fragment() {
	vec3 c = mix(texture(smoke, UV).rgb * tint, texture(droplet, UV).rgb, drop) * bright;
	ALBEDO = OUTPUT_IS_SRGB ? c : max(pow(c + (1.0 - min(c.r, min(c.g, c.b))) * 0.3, vec3(2.2)) - (1.0 - min(c.r, min(c.g, c.b))) * 0.0707, vec3(0.0)); // the big renderer adds in linear light: exact over a ground of 0.3
	ALPHA = min(c.r, min(c.g, c.b));
}
"""

var sea_level: float = NAN # mean height of the sea, NAN without one
var sheets: Array = [] # Sheet
var falls: Array = [] # {materials, speed, node}
var courses: Array = [] # MeshInstance3D
var sea: MeshInstance3D
var unresolved: Array[String] = [] # falls whose object has no node of its own

var _pictures: Dictionary = {}
var _ambient := Vector3.ONE
var _lights: Array = [] # shared/world_light.gd
var _sea_frames: Array = []
var _sea_time: float = 0.0
var _fall_time: float = 0.0
var _busy: Array = []
var _job: int = -1
var _rng := RandomNumberGenerator.new()


# One moving surface. step(runs on a worker thread and touches only the
# numbers; upload(hands them to the picture card on the main thread.
class Sheet:
	extends RefCounted
	var node: MeshInstance3D
	var seen: VisibleOnScreenNotifier3D
	var cols: int
	var rows: int
	var strength: float
	var every: int
	var damping: float
	var tension: float
	var heights := PackedFloat32Array()
	var speeds := PackedFloat32Array()
	var texture: ImageTexture
	var rng := RandomNumberGenerator.new()
	var _count: int = 0

	func drop() -> void:
		var x: int = 2
		var z: int = 2
		var aspect: float = float(cols) / float(rows)
		if aspect > 2.0 or aspect >= 0.5 and rng.randi() & 1 == 1:
			x = roundi(rng.randf() * (cols - 3.1) + 1.1)
		else:
			z = roundi(rng.randf() * (rows - 3.1) + 1.1)
		for j: int in range(z - 1, z + 2):
			for i: int in range(x - 1, x + 2):
				speeds[j * cols + i] -= strength

	func step() -> void:
		if every > 0:
			_count += 1
			if _count >= every:
				_count = 0
				drop()
		var h: PackedFloat32Array = heights
		var v: PackedFloat32Array = speeds
		heights = PackedFloat32Array() # the only holder may write without a copy
		speeds = PackedFloat32Array()
		# All speeds from the old heights first, then the heights (0x4F7C60).
		var sum: float = 0.0
		for j: int in range(rows):
			var row: int = j * cols
			var above: int = ((j + rows - 1) % rows) * cols
			var below: int = ((j + 1) % rows) * cols
			var left: float = h[row + cols - 1]
			for i: int in range(cols):
				var here: float = h[row + i]
				var near: float = left + h[row + (i + 1) % cols] + h[above + i] + h[below + i]
				var speed: float = (v[row + i] + (near * 0.25 - here) * tension) * damping
				v[row + i] = speed
				left = here
				sum += here + speed
		var mean: float = sum / float(cols * rows)
		for i: int in range(h.size()):
			h[i] += v[i] - mean
		heights = h
		speeds = v

	func upload() -> void:
		var image: Image = Image.create_from_data(cols, rows, false, Image.FORMAT_RF, heights.to_byte_array())
		if texture == null:
			texture = ImageTexture.create_from_image(image)
		else:
			texture.update(image)


# records, objects: see worlds/world_life.gd. scenery: the node that holds the
# terrain and the placed objects (the race's region).
func build(records: Array, _objects: Dictionary, layers, scenery: Node3D) -> void:
	name = "WorldWater"
	_rng.seed = 1
	_read_lights(records, layers)
	var homes := {} # terrain name -> height
	for r: Dictionary in records:
		if str(r["class"]) == "cLegoTerrain" and r.get("transform") is Dictionary:
			homes[str(r.name)] = float(r.transform.position[1])
	var targets := {}
	if scenery != null:
		for node: Node in scenery.find_children("*", "Node3D", true, false):
			if node.has_meta(RECORD_META):
				targets[str(node.get_meta(RECORD_META))] = node
	for r: Dictionary in records:
		if not str(r["class"]) in ["cWaterSheet", "cSea", "cWaterFall", "cWaterCourse"] or layers != null and not layers.active(r):
			continue
		var b: PackedByteArray = Marshalls.base64_to_raw(str(r.payload_base64))
		match str(r["class"]):
			"cWaterSheet":
				_add_sheet(r, b)
			"cSea":
				if sea == null:
					_add_sea(b, float(homes.get(str(r.parent), 0.0)), scenery)
			"cWaterFall":
				_add_fall(b, targets)
			"cWaterCourse":
				_add_course(b)
	_add_shores(scenery)


# The improved look: every water lying flat learns how deep the ground is below it.
func _add_shores(scenery: Node3D) -> void:
	if not GraphicsSettings.improved() or int(GraphicsSettings.current().quality) < GraphicsSettings.QUALITY_MEDIUM:
		return
	var waters: Array = [sea] if sea != null else []
	waters.append_array(sheets.map(func(s): return s.node))
	waters.append_array(courses)
	waters = waters.filter(func(n: MeshInstance3D) -> bool: return n.global_basis.y.normalized().y > 0.95 and (n.material_override as ShaderMaterial).shader.code.contains("land_from"))
	var ground: PackedVector3Array = _terrain_points(scenery) if not waters.is_empty() else PackedVector3Array()
	if ground.is_empty():
		return
	var heights := PackedFloat32Array()
	heights.resize(ground.size())
	for i: int in range(ground.size()):
		heights[i] = ground[i].y
	var land: ImageTexture = ImageTexture.create_from_image(Image.create_from_data(GRID, GRID, false, Image.FORMAT_RF, heights.to_byte_array()))
	var from := Vector2(ground[0].x, ground[0].z)
	var last: Vector3 = ground[ground.size() - 1]
	for node: MeshInstance3D in waters:
		var material: ShaderMaterial = node.material_override
		material.set_shader_parameter("land", land)
		material.set_shader_parameter("land_from", from)
		material.set_shader_parameter("land_size", Vector2(last.x, last.z) - from)
		if sea != null and node in courses:
			material.set_shader_parameter("ocean", sea_level)
		material.set_shader_parameter("shore", 1.0 if node == sea else 0.7)


# --- pictures and light ------------------------------------------------------

static func load_picture(source: String) -> Texture2D:
	var key: String = source.replace("\\", "/").to_upper().get_basename().trim_prefix("GAME DATA/")
	if not PICTURES.has(key):
		return null
	var bundle: Dictionary = WorldCache._resolve_bundle("original-textures-v1")
	var image := Image.new()
	if image.load_png_from_buffer(FileAccess.get_file_as_bytes(str(bundle.get("root", "")) + "pixels/%s.png" % PICTURES[key])) != OK:
		push_warning("Wasser: Textur fehlt: " + source)
		return null
	image.convert(Image.FORMAT_RGBA8)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _picture(source: String) -> Texture2D:
	if not _pictures.has(source):
		_pictures[source] = load_picture(source)
	return _pictures[source]


static func _text(b: PackedByteArray, at: int, size: int) -> String:
	return b.slice(at, at + size).get_string_from_ascii()


static func _vector(b: PackedByteArray, at: int) -> Vector3:
	return Vector3(b.decode_float(at), b.decode_float(at + 4), b.decode_float(at + 8))


static func packed_colour(b: PackedByteArray, at: int) -> Vector3:
	return Vector3(b[at], b[at + 1], b[at + 2]) / 255.0


# Ambient light of the layer and the directional lights.
func _read_lights(records: Array, layers) -> void:
	var found: Dictionary = WorldLight.read(records, layers)
	_ambient = found.ambient
	_lights = found.lights.filter(func(l: Dictionary) -> bool: return l.kind == WorldLight.SUN).slice(0, MAX_LIGHTS)


# Material block of sheet and river: diffuse, ambient, specular, emissive
# (four floats each), power, transparency.
func _surface_material(b: PackedByteArray, at: int, up: Vector3, code: String, picture: String) -> ShaderMaterial:
	var diffuse: Vector3 = _vector(b, at)
	var ambient: Vector3 = _vector(b, at + 16)
	var specular: Vector3 = _vector(b, at + 32)
	var power: float = b.decode_float(at + 64)
	var transparency: float = b.decode_float(at + 68)
	var lit: Vector3 = _vector(b, at + 48) + ambient * _ambient
	var dirs := PackedVector3Array()
	var gloss := PackedVector3Array()
	for light: Dictionary in _lights:
		lit += ambient * light.ambient + diffuse * light.diffuse * maxf(up.dot(-light.at), 0.0)
		dirs.append(light.at)
		gloss.append(specular * light.specular)
	dirs.resize(MAX_LIGHTS)
	gloss.resize(MAX_LIGHTS)
	var shader := Shader.new()
	# An opaque surface must not enter the transparent pass.
	shader.code = WorldLook.water(code.replace("//LIGHT", LIGHT_CODE).replace("//ALPHA", "ALPHA = opacity;" if transparency >= 0.01 else ""), picture)
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("lit", lit.clamp(Vector3.ZERO, Vector3.ONE))
	material.set_shader_parameter("opacity", 1.0 - transparency)
	material.set_shader_parameter("light_dir", dirs)
	material.set_shader_parameter("light_gloss", gloss)
	material.set_shader_parameter("light_count", _lights.size() if power > 0.0 else 0)
	material.set_shader_parameter("power", power)
	return material


# --- standing water ----------------------------------------------------------

func _add_sheet(r: Dictionary, b: PackedByteArray) -> void:
	var sheet := Sheet.new()
	sheet.cols = 1 << (b.decode_u32(0x150) + 3)
	sheet.rows = (1 << (b.decode_u32(0x154) + 3)) + 1
	sheet.strength = b.decode_float(0x168)
	sheet.every = b.decode_u32(0x16c)
	sheet.damping = b.decode_float(0x170)
	sheet.tension = b.decode_float(0x1d0)
	sheet.heights.resize(sheet.cols * sheet.rows)
	sheet.speeds.resize(sheet.cols * sheet.rows)
	sheet.rng.seed = sheets.size() + 1
	sheet.upload()
	var size := Vector2(b.decode_float(0x158), b.decode_float(0x15c))
	var node := MeshInstance3D.new()
	node.name = "Sheet%d" % sheets.size()
	node.set_meta(RECORD_META, str(r.name))
	node.mesh = _sheet_mesh(sheet.cols, sheet.rows, size)
	var turn := Quaternion(b.decode_float(0x140), b.decode_float(0x144), b.decode_float(0x148), b.decode_float(0x14c))
	node.transform = Transform3D(Basis(LH.quat(turn).normalized()), LH.pos(_vector(b, 0x134)))
	var material: ShaderMaterial = _surface_material(b, 0x174, node.transform.basis.y, SHEET_CODE, _text(b, 0x34, 128))
	var sky: Texture2D = _picture(_text(b, 0xb4, 128))
	var mirror: float = b.decode_float(0x1cc)
	material.set_shader_parameter("ground", _picture(_text(b, 0x34, 128)))
	material.set_shader_parameter("sky", sky)
	material.set_shader_parameter("mirror", mirror if sky != null and mirror >= 0.05 else 0.0)
	material.set_shader_parameter("repeats", Vector2(b.decode_float(0x160), b.decode_float(0x164)))
	material.set_shader_parameter("heights", sheet.texture)
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-size.x * 0.5, -1.0, -size.y * 0.5), Vector3(size.x, 2.0, size.y))
	add_child(node)
	sheet.node = node
	sheet.seen = VisibleOnScreenNotifier3D.new()
	sheet.seen.aabb = node.custom_aabb
	node.add_child(sheet.seen)
	sheets.append(sheet)


static func _sheet_mesh(cols: int, rows: int, size: Vector2) -> ArrayMesh:
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	for j: int in range(rows):
		for i: int in range(cols):
			var uv := Vector2(float(i) / (cols - 1), float(j) / (rows - 1))
			points.append(Vector3((uv.x - 0.5) * size.x, 0.0, (0.5 - uv.y) * size.y))
			uvs.append(uv)
	return _grid_mesh(points, uvs, PackedVector2Array(), cols, rows)


static func _grid_mesh(points: PackedVector3Array, uvs: PackedVector2Array, extra: PackedVector2Array, cols: int, rows: int) -> ArrayMesh:
	var indices := PackedInt32Array()
	for j: int in range(rows - 1):
		for i: int in range(cols - 1):
			var a: int = j * cols + i
			indices.append_array(PackedInt32Array([a, a + 1, a + cols, a + 1, a + cols + 1, a + cols]))
	return _mesh(points, uvs, extra, indices)


static func _mesh(points: PackedVector3Array, uvs: PackedVector2Array, extra: PackedVector2Array, indices: PackedInt32Array) -> ArrayMesh:
	var normals := PackedVector3Array()
	normals.resize(points.size())
	normals.fill(Vector3.UP)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	if not extra.is_empty():
		arrays[Mesh.ARRAY_TEX_UV2] = extra
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# --- sea ---------------------------------------------------------------------

func _add_sea(b: PackedByteArray, terrain_height: float, scenery: Node3D) -> void:
	sea_level = b.decode_float(0x14c) + terrain_height
	var swell: float = b.decode_float(0x150)
	var skirt: float = b.decode_float(0x154)
	var ground: PackedVector3Array = _terrain_points(scenery)
	if ground.is_empty():
		push_warning("Meer: Gelaende nicht gefunden")
		return
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	var extra := PackedVector2Array()
	var indices := PackedInt32Array()
	var side: int = PATCH / SEA_STEP + 1
	for row: int in range((GRID - 1) / PATCH):
		for column: int in range((GRID - 1) / PATCH):
			if not _patch_is_wet(ground, column * PATCH, row * PATCH, sea_level + swell):
				continue
			var first: int = points.size()
			for j: int in range(side):
				for i: int in range(side):
					var p: Vector3 = ground[(row * PATCH + j * SEA_STEP) * GRID + column * PATCH + i * SEA_STEP]
					points.append(Vector3(p.x, 0.0, p.z))
					extra.append(Vector2(p.y - sea_level, 1.0))
					if i < side - 1 and j < side - 1:
						var a: int = first + j * side + i
						indices.append_array(PackedInt32Array([a, a + 1, a + side, a + 1, a + side + 1, a + side]))
	# Open sea around the terrain, then the fading skirt.
	var from: Vector3 = ground[0].min(ground[ground.size() - 1])
	var to: Vector3 = ground[0].max(ground[ground.size() - 1])
	var xs: Array = _marks(from.x, to.x, skirt)
	var zs: Array = _marks(from.z, to.z, skirt)
	for j: int in range(5):
		for i: int in range(5):
			if i == 2 and j == 2:
				continue
			var first: int = points.size()
			for corner: Array in [[i, j], [i + 1, j], [i, j + 1], [i + 1, j + 1]]:
				points.append(Vector3(xs[corner[0]], 0.0, zs[corner[1]]))
				extra.append(Vector2(-1000.0, 0.0 if corner[0] in [0, 5] or corner[1] in [0, 5] else 1.0))
			indices.append_array(PackedInt32Array([first, first + 1, first + 2, first + 1, first + 3, first + 2]))
	var middle: Vector3 = (from + to) * 0.5
	for p: Vector3 in points:
		uvs.append(Vector2(p.x - middle.x, p.z - middle.z) / 64.0)
	for i: int in range(1, 8):
		_sea_frames.append(load_picture("SANDY ISLAND/TEXTURES/WATER ANIM/WATER0%d.TGA" % i))
	var shader := Shader.new()
	shader.code = WorldLook.water(SEA_CODE)
	var material := ShaderMaterial.new()
	material.shader = shader
	material.render_priority = -1
	material.set_shader_parameter("tint", packed_colour(b, 0x158))
	material.set_shader_parameter("swell", swell)
	material.set_shader_parameter("picture", _sea_frames[0])
	sea = MeshInstance3D.new()
	sea.name = "Sea"
	sea.mesh = _mesh(points, uvs, extra, indices)
	sea.material_override = material
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sea.position.y = sea_level
	add_child(sea)


static func _marks(from: float, to: float, skirt: float) -> Array:
	return [from - SKIRT_RINGS - skirt, from - SKIRT_RINGS, from, to, to + SKIRT_RINGS, to + SKIRT_RINGS + skirt]


# Points of the terrain mesh below the region: 513 x 513, row by row.
static func _terrain_points(scenery: Node3D) -> PackedVector3Array:
	for node: Node in scenery.get_children() if scenery != null else []:
		var part := node as MeshInstance3D
		if part != null and part.mesh is ArrayMesh and (part.mesh as ArrayMesh).surface_get_array_len(0) == GRID * GRID:
			return part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	return PackedVector3Array()


static func _patch_is_wet(ground: PackedVector3Array, x: int, z: int, height: float) -> bool:
	for j: int in range(z, z + PATCH + 1):
		for i: int in range(x, x + PATCH + 1):
			if ground[j * GRID + i].y < height:
				return true
	return false


# --- falling water -----------------------------------------------------------

func _add_fall(b: PackedByteArray, targets: Dictionary) -> void:
	var target: String = _text(b, 0x34, 24)
	if not targets.has(target):
		unresolved.append(target)
		return
	var node: Node3D = targets[target]
	var way: Vector2 = [Vector2(1, 0), Vector2(0, -1), Vector2(-1, 0), Vector2(0, 1)][b.decode_u32(0x4c) & 3] # V runs the other way here
	var fall := {"node": node, "speed": way * b.decode_float(0x58) * TICKS, "second": way * b.decode_float(0x5c) * TICKS, "materials": []}
	var meshes: Array = [node] if node is MeshInstance3D else []
	meshes.append_array(node.find_children("*", "MeshInstance3D", true, false))
	var corners: Array = [] # [point, normal]
	for part: MeshInstance3D in meshes:
		var at: Transform3D = WorldObjects._relative(node, part) if part != node else Transform3D.IDENTITY
		for s: int in range(part.mesh.get_surface_count()):
			var material := part.get_active_material(s) as ShaderMaterial
			if material != null:
				material = material.duplicate()
				part.set_surface_override_material(s, material)
				fall.materials.append(material)
			var arrays: Array = part.mesh.surface_get_arrays(s)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			for i: int in range(points.size()):
				corners.append([at * points[i], at.basis * normals[i] if i < normals.size() else Vector3.UP])
	falls.append(fall)
	_add_spray(b, foot(corners), WorldObjects._relative(null, node))


# Lower edge of a fall: up to 16 different points, the outermost first, then
# always the nearest one.
static func foot(corners: Array) -> Array:
	var lowest: float = INF
	for corner: Array in corners:
		lowest = minf(lowest, corner[0].y)
	var found: Array = []
	for corner: Array in corners:
		if corner[0].y < lowest + 0.05 and found.size() < 16 and not found.any(func(f): return f[0].distance_to(corner[0]) < 0.0001):
			found.append(corner)
	var line: Array = []
	while not found.is_empty():
		var best: int = 0
		for i: int in range(1, found.size()):
			if line.is_empty() and found[i][0].length() > found[best][0].length() \
					or not line.is_empty() and found[i][0].distance_to(line[-1][0]) < found[best][0].distance_to(line[-1][0]):
				best = i
		line.append(found.pop_at(best))
	return line


static func _on_line(line: Array, distance: float) -> Array:
	for i: int in range(line.size() - 1):
		var span: float = line[i][0].distance_to(line[i + 1][0])
		if distance <= span and span > 0.0:
			return [line[i][0].lerp(line[i + 1][0], distance / span), line[i][1]]
		distance -= span
	return line[-1]


# shortcut: the sprites are functions of time without memory (each mist cloud
# keeps its pace, each droplet its arc), throw the dice anew per life if it shows.
func _add_spray(b: PackedByteArray, line: Array, place: Transform3D) -> void:
	var length: float = 0.0
	for i: int in range(line.size() - 1):
		length += line[i][0].distance_to(line[i + 1][0])
	length *= 0.999
	var amount: float = clampf(b.decode_float(0x54), 0.0, 1.0) * clampf(length, 10.0, 50.0) * 0.02
	var mist: int = int(32.0 * amount) & ~1
	var foam: int = int(32.0 * amount)
	var drops: int = int(64.0 * amount)
	if line.is_empty() or mist + foam + drops == 0:
		return
	var scale_: float = b.decode_float(0x78)
	var quad := QuadMesh.new()
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	many.mesh = quad
	many.instance_count = mist + foam + drops
	var box := AABB(place * (line[0][0] as Vector3), Vector3.ZERO)
	for corner: Array in line:
		box = box.expand(place * (corner[0] as Vector3))
	for i: int in range(many.instance_count):
		var spot: Array
		var basis_ := Basis.IDENTITY
		var custom: Color
		if i < mist:
			var pace: float = 0.06 * (1.0 + 0.5 * _rng.randf()) # per tick
			var rise: float = 0.04 * (1.0 + 2.0 * _rng.randf()) * scale_ if i & 1 == 1 else 0.0
			spot = _on_line(line, length * float(i / 2) / float(mist / 2))
			custom = Color(0.0, pace * TICKS, rise / pace, 0.0)
		elif i < mist + foam:
			spot = _on_line(line, length * float(i - mist) / float(foam))
			custom = Color(2.0, 0.15 * (1.0 + _rng.randf()) * TICKS, (3.5 + 2.0 * _rng.randf()) * scale_, _rng.randf() * TAU)
		else:
			spot = _on_line(line, length * _rng.randf())
			var k: float = (scale_ + 1.0) * 0.5
			var out: Vector3 = place.basis * (spot[1] as Vector3)
			var speed := Vector3(_rng.randf() * 0.05 - 0.025 + out.x * 0.15, _rng.randf() * 0.25 + 0.2, _rng.randf() * 0.05 - 0.025 + out.z * 0.15) * k
			basis_ = Basis(speed, Vector3.ZERO, Vector3.ZERO) # the shader reads the speed here
			custom = Color(3.0, speed.y / 0.01, 0.0, _rng.randf() * 100.0)
		many.set_instance_transform(i, Transform3D(basis_, place * (spot[0] as Vector3)))
		many.set_instance_custom_data(i, custom)
	var shader := Shader.new()
	shader.code = SPRAY_CODE
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("smoke", _picture("COMMON/EFFECTS/COMMON/TEXTURES/SMOKE1.TGA"))
	material.set_shader_parameter("droplet", _picture("COMMON/EFFECTS/COMMON/TEXTURES/WATERFALL_EFFECTS/WATER_DROPLET.TGA"))
	material.set_shader_parameter("tint", packed_colour(b, 0x50))
	material.set_shader_parameter("scale", scale_)
	var spray := MultiMeshInstance3D.new()
	spray.name = "Spray%d" % falls.size()
	spray.multimesh = many
	spray.material_override = material
	spray.custom_aabb = box.grow(12.0)
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(spray)
	falls[-1]["spray"] = spray


# --- rivers ------------------------------------------------------------------

static func bezier(points: Array, t: float) -> Vector4:
	var p: Array = points.duplicate()
	for n: int in range(p.size() - 1, 0, -1):
		for i: int in range(n):
			p[i] = p[i].lerp(p[i + 1], t)
	return p[0]


func _add_course(b: PackedByteArray) -> void:
	const K := [1.0, 0.5, 0.25, 50000.0 / 65536.0] # 0054BA4C
	var count: int = b.decode_u32(0x1b4)
	var steps: int = 1 << (b.decode_u32(0x1ac) + 2)
	var wobble: float = b.decode_float(0x1a4) * 0.05
	var curve: Array = []
	for i: int in range(count):
		var at: int = 0x1b8 + i * 20
		var p: Vector3 = _vector(b, at)
		curve.append(Vector4(p.x, p.y, p.z, b.decode_float(at + 16)))
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	var waves := PackedVector2Array()
	for row: int in range(count * steps + 1):
		var t: float = float(row) / float(count * steps)
		var here: Vector4 = bezier(curve, t)
		var step: Vector4 = bezier(curve, t + 0.01) - bezier(curve, t - 0.01)
		var ahead: Vector3 = Vector3(step.x, step.y, step.z).normalized()
		var across := Vector3(ahead.z, 0.0, -ahead.x) * here.w
		for col: int in range(steps + 1):
			var k: float = K[col & 3]
			var u: float = float(col) / float(steps)
			points.append(LH.pos(Vector3(here.x, here.y, here.z) + across * (u - 0.5)))
			uvs.append(Vector2(u + sin(k * row) * wobble, -float(row) / float(steps)))
			waves.append(Vector2(k, k * row))
	var material: ShaderMaterial = _surface_material(b, 0x140, Vector3.UP, COURSE_CODE, _text(b, 0x34, 128))
	material.set_shader_parameter("ground", _picture(_text(b, 0x34, 128)))
	material.set_shader_parameter("stream", _picture(_text(b, 0xb4, 128)))
	material.set_shader_parameter("pace", Vector2(b.decode_float(0x198), b.decode_float(0x19c)) * 0.001 * TICKS * (1.0 if b.decode_u32(0x1b0) == 0 else -1.0))
	material.set_shader_parameter("wave", b.decode_float(0x1a0) * 0.1)
	var node := MeshInstance3D.new()
	node.name = "Course%d" % courses.size()
	node.mesh = _grid_mesh(points, uvs, waves, steps + 1, count * steps + 1)
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = LH.pos(_vector(b, 0x134))
	add_child(node)
	courses.append(node)


# --- running -----------------------------------------------------------------

func _process(delta: float) -> void:
	_fall_time += delta
	for fall: Dictionary in falls:
		for material: ShaderMaterial in fall.materials:
			material.set_shader_parameter("shift", (fall.speed * _fall_time).posmod(1.0))
			material.set_shader_parameter("second_shift", (fall.second * _fall_time).posmod(1.0))
	if sea != null:
		var before: int = int(_sea_time / SEA_FRAME)
		_sea_time = fposmod(_sea_time + delta, SEA_FRAME * _sea_frames.size())
		var now: int = mini(int(_sea_time / SEA_FRAME), _sea_frames.size() - 1)
		if now != before:
			(sea.material_override as ShaderMaterial).set_shader_parameter("picture", _sea_frames[now])


# Like the original only the sheets in view move.
func _physics_process(_delta: float) -> void:
	_finish()
	_busy = sheets.filter(func(s): return s.seen.is_on_screen())
	if not _busy.is_empty():
		_job = WorkerThreadPool.add_group_task(_step_sheet, _busy.size())


func _step_sheet(index: int) -> void:
	_busy[index].step()


func _finish() -> void:
	if _job < 0:
		return
	WorkerThreadPool.wait_for_group_task_completion(_job)
	_job = -1
	for sheet: Sheet in _busy:
		sheet.upload()


func _exit_tree() -> void:
	_finish()
