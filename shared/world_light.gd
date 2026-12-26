# The lights of the original worlds and the way they colour models and ground:
#   colour = picture x min(emissive + ambient x (world + lights) + diffuse x lights x N.L, 1) + gloss
# at every corner, on screen values (not linear ones), gloss on top without the
# picture (0x4DCF30, light records 0x34 ambient, 0x44 diffuse, 0x54 specular,
# 0x64 direction or place, 0x70 reach, 0x74 fall-off, 0x80 aim, 0x8C cone).
# The ground is white and has an ambient light of its own (cLegoTerrain +0x108,
# 0x4EA690). Each world layer brings its own lights.
#
# All shaders read them from the global texture lr2_lights: column 0 = world
# ambient + count, ground ambient, and for the improved look (shared/world_look.gd)
# ambient of all suns, diffuse of the brightest + its number, ground ambient of all
# suns; then one column per light.
extends RefCounted

const LH = preload("res://shared/lh_to_godot.gd")
const MAX_LIGHTS: int = 24
enum {SUN, POINT, SPOT}
const KINDS := {"cDirectionalLight": SUN, "cPointLight": POINT, "cModelAndSpotLight": SPOT}

const SHADER := """
global uniform sampler2D lr2_lights;
void lr2_light(vec3 at, vec3 n, vec3 eye, float power, out vec3 amb, out vec3 dif, out vec3 spec) {
	amb = vec3(0.0); dif = vec3(0.0); spec = vec3(0.0);
	int count = int(texelFetch(lr2_lights, ivec2(0, 0), 0).a + 0.5);
	for (int i = 1; i <= count; i++) {
		vec4 a = texelFetch(lr2_lights, ivec2(i, 0), 0);
		vec4 p = texelFetch(lr2_lights, ivec2(i, 3), 0);
		vec3 l = -p.xyz;
		float f = 1.0;
		if (a.a > 0.5) {
			l = p.xyz - at;
			float d = max(length(l), 0.001);
			if (d > p.w) continue;
			l /= d;
			vec4 k = texelFetch(lr2_lights, ivec2(i, 4), 0);
			f = 1.0 / max(k.x + k.y * d + k.z * d * d, 0.001);
			if (a.a > 1.5) {
				vec4 aim = texelFetch(lr2_lights, ivec2(i, 5), 0);
				float outer = texelFetch(lr2_lights, ivec2(i, 6), 0).x;
				float c = dot(-l, aim.xyz);
				if (c <= outer) continue;
				if (c < aim.w) f *= pow((c - outer) / (aim.w - outer), k.w);
			}
		}
		amb += a.rgb * f;
		float facing = dot(n, l);
		if (facing > 0.0) {
			dif += texelFetch(lr2_lights, ivec2(i, 1), 0).rgb * f * facing;
			if (power > 0.0) spec += texelFetch(lr2_lights, ivec2(i, 2), 0).rgb * f * pow(max(dot(n, normalize(l + eye)), 0.0), power);
		}
	}
}
vec3 lr2_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
"""

# [A] the menus' own lights are not read: a bright room.
const MENU := [{"kind": SUN, "name": "", "ambient": Vector3(0.3, 0.3, 0.3), "diffuse": Vector3(1.2, 1.2, 1.2),
	"specular": Vector3(0.5, 0.5, 0.5), "at": Vector3(0.37, -0.74, 0.56)}]

static var ambient := Vector3.ONE
static var ground := Vector3.ZERO
static var lights: Array = []
static var _image: Image
static var _texture: ImageTexture


# {ambient, ground, lights} of the active layers. The only ambient light of a
# world may stand in no layer.
static func read(records: Array, layers) -> Dictionary:
	var found := {"ambient": Vector3.ONE, "ground": Vector3.ZERO, "lights": []}
	var sure: bool = false
	for r: Dictionary in records:
		var cls: String = str(r["class"])
		if not cls in ["cAmbientLight", "cLegoTerrain"] and not KINDS.has(cls):
			continue
		var active: bool = layers == null or layers.active(r)
		var b: PackedByteArray = Marshalls.base64_to_raw(str(r.payload_base64))
		if cls == "cAmbientLight":
			if active or not sure:
				found.ambient = _bytes(b, 0x34)
			sure = sure or active
		elif cls == "cLegoTerrain":
			if active:
				found.ground = _bytes(b, 0x108)
		elif active and found.lights.size() < MAX_LIGHTS:
			var light := {"kind": KINDS[cls], "name": str(r.name), "ambient": _floats(b, 0x34), "diffuse": _floats(b, 0x44),
				"specular": _floats(b, 0x54), "at": LH.pos(_floats(b, 0x64))}
			if light.kind == SUN:
				light.at = light.at.normalized()
			else:
				light.reach = b.decode_float(0x70)
				light.fall = _floats(b, 0x74)
			if light.kind == SPOT:
				light.aim = LH.pos(_floats(b, 0x80)).normalized()
				light.inner = cos(b.decode_float(0x8c) * 0.5)
				light.outer = cos(b.decode_float(0x90) * 0.5)
				light.edge = b.decode_float(0x94)
			found.lights.append(light)
	return found


static func set_world(records: Array, layers) -> void:
	var found: Dictionary = read(records, layers)
	ambient = found.ambient
	ground = found.ground
	lights = found.lights
	_write()


static func set_menu() -> void:
	ambient = Vector3(0.8, 0.8, 0.8)
	ground = Vector3.ZERO
	lights = MENU.duplicate(true)
	_write()


static func aim(light_name: String, way: Vector3) -> void:
	for light: Dictionary in lights:
		if light.name == light_name and light.kind == SPOT and way.length() > 0.001:
			light.aim = way.normalized()
			_write()
			return


# A lamp the program adds itself; colour black takes it away.
static func lamp(lamp_name: String, at: Vector3, colour: Vector3, reach: float) -> void:
	lights = lights.filter(func(l: Dictionary) -> bool: return l.name != lamp_name)
	if colour != Vector3.ZERO:
		lights.append({"kind": POINT, "name": lamp_name, "ambient": Vector3.ZERO, "diffuse": colour, "specular": Vector3.ZERO,
			"at": at, "reach": reach, "fall": Vector3(1.0, 0.0, 0.02)}) # [A] fall-off
	_write()


# What a surface looks like in this light, as the shader reckons it (suns only).
static func lit(diffuse: Vector3, material_ambient: Vector3, emissive: Vector3, normal: Vector3) -> Vector3:
	var sum: Vector3 = emissive + material_ambient * ambient
	for light: Dictionary in lights:
		if light.kind == SUN:
			sum += material_ambient * light.ambient + diffuse * light.diffuse * maxf(-normal.dot(light.at), 0.0)
	return sum.clamp(Vector3.ZERO, Vector3.ONE)


# Brightest sun, empty indoors.
static func main_sun() -> Dictionary:
	var best: Dictionary = {}
	for light: Dictionary in lights:
		if light.kind == SUN and (best.is_empty() or light.diffuse.length() > best.diffuse.length()):
			best = light
	return best


# How bright a brick in the shadow of the sun is against one in the sun, kept in
# a range where both are readable. Indoors there is no sun to be shaded from.
static func shade() -> float:
	if main_sun().is_empty():
		return 1.0
	var way: Vector3 = main_sun().at
	var dark: Vector3 = lit(Vector3.ZERO, Vector3.ONE * 0.5, Vector3.ZERO, -way)
	var bright: Vector3 = lit(Vector3.ONE * 0.38, Vector3.ONE * 0.5, Vector3.ZERO, -way)
	return clampf(pow(dark.length() / maxf(bright.length(), 0.01), 2.2), 0.3, 0.5)


static func _write() -> void:
	if _image == null:
		_image = Image.create(MAX_LIGHTS + 2, 7, false, Image.FORMAT_RGBAF)
	var count: int = mini(lights.size(), MAX_LIGHTS + 1)
	_put(0, 0, ambient, count)
	_put(0, 1, ground, 0.0)
	var around := Vector3.ZERO
	var sun: Dictionary = main_sun()
	var direct: Vector3 = sun.get("diffuse", Vector3.ZERO)
	for light: Dictionary in lights:
		if light.kind == SUN:
			around += light.ambient
	_put(0, 2, ambient + around, 0.0)
	_put(0, 3, direct, lights.find(sun) + 1)
	_put(0, 4, ground + around, 0.0)
	for i: int in range(count):
		var light: Dictionary = lights[i]
		_put(i + 1, 0, light.ambient, light.kind)
		_put(i + 1, 1, light.diffuse, 0.0)
		_put(i + 1, 2, light.specular, 0.0)
		_put(i + 1, 3, light.at, light.get("reach", 0.0))
		_put(i + 1, 4, light.get("fall", Vector3.ZERO), light.get("edge", 1.0))
		_put(i + 1, 5, light.get("aim", Vector3.DOWN), light.get("inner", 1.0))
		_put(i + 1, 6, Vector3(light.get("outer", -1.0), 0.0, 0.0), 0.0)
	if _texture == null:
		_texture = ImageTexture.create_from_image(_image)
		RenderingServer.global_shader_parameter_set(&"lr2_lights", _texture)
	else:
		_texture.update(_image)


static func _put(x: int, y: int, v: Vector3, a: float) -> void:
	_image.set_pixel(x, y, Color(v.x, v.y, v.z, a))


static func _floats(b: PackedByteArray, at: int) -> Vector3:
	return Vector3(b.decode_float(at), b.decode_float(at + 4), b.decode_float(at + 8))


static func _bytes(b: PackedByteArray, at: int) -> Vector3:
	return Vector3(b[at], b[at + 1], b[at + 2]) / 255.0
