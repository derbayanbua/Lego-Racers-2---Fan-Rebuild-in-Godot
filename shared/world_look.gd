# The improved look (rebuild, not original; version "Modified"): real materials,
# sun shadows, indirect light, reflections and haze instead of the brightness per
# corner of 2001. Colours, light directions and materials stay the original ones.
# Forward+ shows everything, the Compatibility renderer materials and shadows.
#
# Every surface keeps the colour it has in full original light as its albedo;
# how much of it is direct sun and how much is surroundings is set here.
extends RefCounted

const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const WorldLight = preload("res://shared/world_light.gd")

const GROUND_BLOCK := """
//DETAIL
	ALBEDO = lr2_out(clamp(col * lit, 0.0, 1.0), OUTPUT_IS_SRGB);
	EMISSION = lr2_extra(col, day, lamps, OUTPUT_IS_SRGB);
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;"""


const GROUND_FUNCS := """
uniform sampler2DArray reliefs : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D heights : filter_linear_mipmap, repeat_disable;
uniform float means[16];
float lr2_dice(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}
float lr2_cloud(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(lr2_dice(i), lr2_dice(i + vec2(1.0, 0.0)), f.x), mix(lr2_dice(i + vec2(0.0, 1.0)), lr2_dice(i + vec2(1.0)), f.x), f.y);
}
// The picture at two different places, mixed by "part", so that it never repeats;
// lean = how its surface tilts along the picture's axes.
vec3 lr2_piece(vec2 uv, float layer, vec4 shift, float part, out vec2 lean) {
	vec2 dx = dFdx(uv), dy = dFdy(uv);
	vec3 c = textureGrad(surfaces, vec3(uv + shift.xy, layer), dx, dy).rgb;
	lean = textureGrad(reliefs, vec3(uv + shift.xy, layer), dx, dy).rg * 2.0 - 1.0;
	if (VARIED) {
		vec3 other = textureGrad(surfaces, vec3(uv + shift.zw, layer), dx, dy).rgb;
		float k = smoothstep(0.2, 0.8, part - 0.1 * dot(c - other, vec3(1.0)));
		c = mix(c, other, k);
		lean = mix(lean, textureGrad(reliefs, vec3(uv + shift.zw, layer), dx, dy).rg * 2.0 - 1.0, k);
	}
	return c;
}
"""
# Takes the place of the plain loop over the layers. The weights stay the original
# ones, but within a transition the higher parts of a picture (bright = high) stand
# out of the lower ones. Neighbouring records list the same pictures in a different
# order, so nothing here may depend on the order.
const GROUND_LOOP := """vec3 col = vec3(0.0);
	float total = 0.0;
	vec3 tilt = vec3(0.0);
	float seen = length(VERTEX);
	float middle = 1.0 - smoothstep(8.0, 60.0, seen);
	float near = 1.0 - smoothstep(4.0, 22.0, seen);
	float place = lr2_cloud(uv * 0.35) * 5.0;
	vec4 shift = VARIED ? sin(vec4(3.0, 7.0, 3.0, 7.0) * (floor(place) + vec4(0.0, 0.0, 1.0, 1.0))) : vec4(0.0);
	vec4 share = vec4(0.0);
	for (int i = 0; i < 4; i++) {
		if (s[i] > 254.5) break;
		float a = i == 0 ? 1.0 : clamp(w[i] * (240.0 / 255.0), 0.0, 1.0);
		share *= 1.0 - a;
		share[i] = a;
	}
	for (int i = 0; i < 4; i++) {
		if (share[i] < 0.004) continue;
		vec2 lean;
		vec3 t = lr2_piece(uv, s[i], shift, fract(place), lean) * bw.y;
		vec3 way = vec3(lean.x, 0.0, -lean.y) * bw.y;
		if (bw.x > 0.02) {
			t += lr2_piece(uv_x, s[i], shift, fract(place), lean) * bw.x;
			way += vec3(0.0, lean.y, -lean.x) * bw.x;
		}
		if (bw.z > 0.02) {
			t += lr2_piece(uv_z, s[i], shift, fract(place), lean) * bw.z;
			way += vec3(lean.x, lean.y, 0.0) * bw.z;
		}
		t /= bw.y + (bw.x > 0.02 ? bw.x : 0.0) + (bw.z > 0.02 ? bw.z : 0.0);
		float mean = means[int(s[i] + 0.5)];
		// small shares stay small: some records end with them, that must not show as an edge
		float force = share[i] * share[i] * (3.0 - 2.0 * share[i]) * exp(1.3 * clamp(dot(t, vec3(0.333)) / mean, 0.5, 1.5));
		float broad = dot(texture(surfaces, vec3(uv * 0.11 + 0.37, s[i])).rgb, vec3(0.333)) / mean;
		t *= mix(1.0, clamp(broad, 0.6, 1.4), 0.3); // hides the repeating picture
		if (middle > 0.0) { // the same picture smaller, so that the ground stays sharp close by
			float grain = dot(texture(surfaces, vec3(uv * 5.3, s[i])).rgb, vec3(0.333)) / mean;
			float crumbs = dot(texture(surfaces, vec3(uv.yx * 17.0, s[i])).rgb, vec3(0.333)) / mean;
			t *= mix(1.0, clamp(grain, 0.6, 1.4), 0.6 * middle) * mix(1.0, clamp(crumbs, 0.55, 1.45), 0.55 * near);
			vec2 fine = (texture(reliefs, vec3(uv * 5.3, s[i])).rg * 2.0 - 1.0) * 0.9 * middle;
			fine += (texture(reliefs, vec3(uv.yx * 17.0, s[i])).gr * -2.0 + 1.0) * 0.63 * near;
			way += vec3(fine.x, 0.0, -fine.y) * bw.y;
		}
		col += t * force;
		tilt += way * force;
		total += force;
	}
	col /= max(total, 0.0001);
	tilt /= max(total, 0.0001);
	total = min(total * 1000.0, 1.0);"""
const GROUND_RELIEF := """	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(normalize(obj_normal) + tilt, 0.0)).xyz);
	vec2 spot = (grid + 0.5) / 513.0; // hollows are darker, ridges a little brighter
	float deep = (textureLod(heights, spot, 3.0).r + textureLod(heights, spot, 5.0).r) * 0.5 - texture(heights, spot).r;
	col *= 1.12 - clamp(deep * 0.02, -0.08, 0.15);
"""
const GROUND_PLAIN := """	float seen = length(VERTEX);
	float mean = max(dot(textureLod(surfaces, vec3(uv, max(s.x, 0.0)), 7.0).rgb, vec3(0.333)), 0.05);
	float broad = dot(texture(surfaces, vec3(uv * 0.11 + 0.37, max(s.x, 0.0))).rgb, vec3(0.333)) / mean;
	float grain = dot(texture(surfaces, vec3(uv * 5.3, max(s.x, 0.0))).rgb, vec3(0.333)) / mean;
	col *= mix(1.0, clamp(broad, 0.6, 1.4), 0.3); // hides the repeating picture
	col *= mix(1.0, clamp(grain, 0.6, 1.4), 0.6 * (1.0 - smoothstep(8.0, 60.0, seen)));
"""
const RELIEF: float = 3.5 # steepness, brightness taken as height


# Turns the terrain shader of world_terrain.gd / island_terrain_material.gd into
# its improved form.
static func ground_shader(code: String) -> String:
	if not GraphicsSettings.improved():
		return code.replace("//LIGHT", WorldLight.SHADER)
	var full: String = "lit = min(texelFetch(lr2_lights, ivec2(0, 1), 0).rgb + amb + dif, vec3(1.0));"
	var out: String = "ALBEDO = OUTPUT_IS_SRGB ? col : lr2_linear(col);"
	assert(code.contains(full) and code.contains(out) and code.contains(") * lit;"))
	var quality: int = int(GraphicsSettings.current().quality)
	if quality >= GraphicsSettings.QUALITY_MEDIUM:
		code = code.replace("\r", "") # files may have Windows line ends
		var from: int = code.find("vec3 col = vec3(0.0);")
		var to: int = code.find("total = 1.0;\n\t}", from)
		assert(from > 0 and to > 0)
		code = code.substr(0, from) + GROUND_LOOP + code.substr(to + "total = 1.0;\n\t}".length())
		code = code.replace("varying vec2 grid;", "const bool VARIED = %s;%svarying vec2 grid;" % [quality >= GraphicsSettings.QUALITY_HIGH, GROUND_FUNCS])
	return code.replace("render_mode unshaded, shadows_disabled;", "render_mode cull_back;") \
		.replace("varying vec3 lit;", "varying vec3 lit;\nvarying vec3 lamps;\nvarying vec3 day;") \
		.replace(full, "lit = min(texelFetch(lr2_lights, ivec2(0, 4), 0).rgb + texelFetch(lr2_lights, ivec2(0, 3), 0).rgb, vec3(1.0));\n\tlamps = amb + dif;\n\tday = texelFetch(lr2_lights, ivec2(0, 4), 0).rgb + gloss;") \
		.replace(") * lit;", ");").replace(out, GROUND_BLOCK.replace("//DETAIL\n", GROUND_RELIEF if quality >= GraphicsSettings.QUALITY_MEDIUM else GROUND_PLAIN)) \
		.replace("//LIGHT", lamps_only())


# What the improved ground needs besides the original data: images = pictures of the
# layers, heights = 513 x 513 in metres.
static func ground_parts(material: ShaderMaterial, images: Array[Image], heights: PackedFloat32Array) -> void:
	if not GraphicsSettings.improved() or int(GraphicsSettings.current().quality) < GraphicsSettings.QUALITY_MEDIUM:
		return
	var reliefs: Array[Image] = []
	var means := PackedFloat32Array()
	for image: Image in images:
		preload("res://ui/loading_screen.gd").tick()
		var relief: Image = image.duplicate()
		relief.clear_mipmaps()
		relief.convert(Image.FORMAT_L8)
		relief.resize(512, 512, Image.INTERPOLATE_BILINEAR)
		var dot: Image = relief.duplicate()
		dot.resize(1, 1, Image.INTERPOLATE_TRILINEAR)
		means.append(maxf(dot.get_pixel(0, 0).r, 0.05))
		relief.bump_map_to_normal_map(RELIEF / means[-1])
		relief.convert(Image.FORMAT_RG8)
		relief.generate_mipmaps()
		reliefs.append(relief)
	means.resize(16)
	var array := Texture2DArray.new()
	array.create_from_images(reliefs)
	material.set_shader_parameter("reliefs", array)
	material.set_shader_parameter("means", means)
	var side: int = roundi(sqrt(heights.size()))
	var map := Image.create_from_data(side, side, false, Image.FORMAT_RF, heights.to_byte_array())
	map.generate_mipmaps()
	material.set_shader_parameter("heights", ImageTexture.create_from_image(map))


# The original light function without the brightest sun, that one is a real light
# now. The other suns colour the shade; their ambient part is counted elsewhere.
# lr2_extra = what the lamps add; the original adds them up in screen values,
# which gives more than the sum of both alone. The sun at this spot comes in "spec".
static func lamps_only() -> String:
	return (WorldLight.SHADER + EXTRA).replace("int count = ", "int real = int(texelFetch(lr2_lights, ivec2(0, 3), 0).a + 0.5);\n\tint count = ") \
		.replace("vec3 l = -p.xyz;", "if (i == real) { if (dot(n, -p.xyz) > 0.0) spec = texelFetch(lr2_lights, ivec2(i, 1), 0).rgb * dot(n, -p.xyz); continue; } // corners without a normal stay dark\n\t\tif (a.a < 0.5) a.rgb = vec3(0.0);\n\t\tvec3 l = -p.xyz;")


const EXTRA := """
vec3 lr2_out(vec3 c, bool srgb) { // the Compatibility renderer takes screen values
	return srgb ? c : lr2_linear(c);
}
vec3 lr2_extra(vec3 col, vec3 day, vec3 lamps, bool srgb) {
	return lr2_out(col * clamp(day + lamps, 0.0, 1.0), srgb) - lr2_out(col * clamp(day, 0.0, 1.0), srgb);
}
"""
const WATER_BLOCK := """
	vec3 lr2_spot = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float lr2_far = 1.0 - smoothstep(30.0, 220.0, length(VERTEX));
	vec3 lr2_up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	lr2_up = FRONT_FACING ? lr2_up : -lr2_up;
	vec2 lr2_wave = lr2_ripple(lr2_spot.xz * 0.55, TIME * 1.1) * 0.10 + lr2_ripple(lr2_spot.zx * 1.7 + 4.0, TIME * 1.9) * 0.07 * lr2_far;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(lr2_up + vec3(lr2_wave.x, 0.0, lr2_wave.y)), 0.0)).xyz);
	ALBEDO = (OUTPUT_IS_SRGB ? clamp(c, 0.0, 1.0) : pow(clamp(c, 0.0, 1.0), vec3(2.2))) * 0.8;
	ROUGHNESS = mix(0.22, 0.1, lr2_far);
	SPECULAR = 0.35;"""
const RIPPLE := """
vec2 lr2_ripple(vec2 p, float t) { // slope of a few crossing waves
	vec2 s = vec2(0.0);
	s += vec2(0.8, 0.6) * cos(dot(p, vec2(0.8, 0.6)) * 2.1 + t);
	s += vec2(-0.5, 0.87) * cos(dot(p, vec2(-0.5, 0.87)) * 3.3 + t * 1.3);
	s += vec2(0.98, -0.2) * cos(dot(p, vec2(0.98, -0.2)) * 4.7 - t * 1.7);
	s += vec2(-0.26, -0.97) * cos(dot(p, vec2(-0.26, -0.97)) * 6.1 + t * 2.1);
	return s * 0.5;
}
void vertex() {"""


# Depth of the water over the ground: clear and pale at the shore, dark further out,
# with foam along the edge, rolling lines on the sea and foam round things in it.
const SHORE_HEAD := """
uniform sampler2D land : filter_linear, repeat_disable; // heights of the ground, 513 x 513
uniform vec2 land_from;
uniform vec2 land_size;
uniform float ocean = -100000.0; // height of the sea, rivers fade into it
uniform float shore = 0.0; // 0 = no ground below (doors, pools of models), else strength of the foam
//BEHIND
float lr2_dice(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}
float lr2_cloud(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(lr2_dice(i), lr2_dice(i + vec2(1.0, 0.0)), f.x), mix(lr2_dice(i + vec2(0.0, 1.0)), lr2_dice(i + vec2(1.0)), f.x), f.y);
}
float lr2_land(vec2 g) {
	return texture(land, (g * 512.0 + 0.5) / 513.0).r;
}
"""
const SHORE_BLOCK := """
	vec3 lr2_here = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float lr2_foam = 0.0;
	float lr2_deep = 1.0; // 0 at the shore, 1 where the ground is out of sight
	float lr2_apart = 1.0; // 0 where a river has reached the sea
	float lr2_rim = 0.0; // 1 at the edge of the terrain, nothing lies below from there on
	if (shore > 0.0) {
		vec2 g = (lr2_here.xz - land_from) / land_size;
		vec2 inside = min(g, 1.0 - g);
		lr2_rim = 1.0 - smoothstep(0.0, 0.04, min(inside.x, inside.y));
		float ground_y = lr2_land(g);
		float depth = lr2_here.y - ground_y;
		if (depth < -0.6) {
			depth = 4.0; // a hole in the terrain
		}
		depth = max(depth, 0.0);
		lr2_apart = max(smoothstep(0.1, 1.2, lr2_here.y - ocean), smoothstep(-0.3, 0.3, ground_y - ocean));
		vec2 lean = vec2(lr2_land(g + vec2(2.0 / 512.0, 0.0)), lr2_land(g + vec2(0.0, 2.0 / 512.0))) - ground_y;
		float way = depth / clamp(length(lean / (land_size / 256.0)), 0.12, 1.5); // metres to the shore
		lr2_deep = 1.0 - exp(-0.28 * depth);
		vec2 p = lr2_here.xz;
		float seen = 1.0 - smoothstep(60.0, 260.0, length(VERTEX));
		float broad = lr2_cloud(p * 0.22 + TIME * 0.05);
		vec2 drift = p + 0.35 * vec2(lr2_cloud(p * 1.3 + TIME * 0.2), lr2_cloud(p.yx * 1.3 - TIME * 0.17));
		vec2 net = 1.0 - abs(2.0 * vec2(lr2_cloud(drift * 1.7), lr2_cloud(drift * 4.3 + 7.0)) - 1.0);
		float bubbles = mix(0.4, smoothstep(0.55, 0.95, net.x) * 0.65 + smoothstep(0.45, 0.95, net.y) * 0.5, seen); // threads, not patches
		float edge = way + (broad - 0.5) * 1.2;
		lr2_foam = 0.75 * (1.0 - smoothstep(0.0, 0.6, edge)) * (0.45 + bubbles) + 0.8 * (1.0 - smoothstep(0.3, 2.6, edge)) * bubbles;
		if (shore > 0.9) {
			float roll = 0.5 + 0.5 * sin(way * 0.9 + TIME * 0.8 + broad * 7.0);
			lr2_foam += pow(roll, 9.0) * (1.0 - smoothstep(3.0, 14.0, way)) * (0.15 + bubbles) * 0.9;
		}
		//CONTACT
		lr2_foam = clamp(lr2_foam * shore * 0.75, 0.0, 0.7) * (1.0 - lr2_rim);
		c *= mix(vec3(1.0, 1.45, 1.2), vec3(0.62, 0.78, 0.92), lr2_deep);
		c = mix(c, vec3(1.15), lr2_foam);
	}
"""
const SHORE_BEHIND := "uniform sampler2D lr2_behind : hint_depth_texture, filter_nearest, repeat_disable;"
const SHORE_CONTACT := """vec4 back = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(lr2_behind, SCREEN_UV).r, 1.0);
		vec3 thing = (INV_VIEW_MATRIX * vec4(back.xyz / back.w, 1.0)).xyz;
		float above = thing.y - lr2_land((thing.xz - land_from) / land_size); // the ground itself does not count
		float gap = distance(thing, lr2_here) + (broad - 0.5) * 0.8;
		lr2_foam = max(lr2_foam, (1.0 - smoothstep(0.4, 2.2, gap)) * smoothstep(0.2, 0.6, above) * seen * (0.35 + bubbles) * 1.3);"""


# Water shader of world_water.gd with ripples that catch sun and sky; lava glows.
static func water(code: String, picture: String = "") -> String:
	if not GraphicsSettings.improved():
		return code
	var out: String = "ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));"
	assert(code.contains(out) and code.contains("render_mode unshaded, cull_disabled, shadows_disabled;"))
	if picture.to_upper().contains("LAVA"):
		return code.replace(out, out + "\n\tALBEDO *= 1.2;")
	var block: String = WATER_BLOCK
	var head: String = RIPPLE
	var quality: int = int(GraphicsSettings.current().quality)
	if quality >= GraphicsSettings.QUALITY_MEDIUM:
		var close: bool = quality >= GraphicsSettings.QUALITY_HIGH and GraphicsSettings.full_renderer() and code.contains("ALPHA = ") # opaque water must stay so
		head = SHORE_HEAD.replace("//BEHIND", SHORE_BEHIND if close else "") + RIPPLE
		block = WATER_BLOCK.replace("lr2_ripple(lr2_spot.xz * 0.55, ", "lr2_ripple(lr2_spot.xz * 0.55 + lr2_bend, ").replace("lr2_ripple(lr2_spot.zx * 1.7 + 4.0, ", "lr2_ripple(lr2_spot.zx * 1.7 + 4.0 + lr2_bend, ") \
			.replace("* 0.10 +", "* mix(0.04, 0.10, lr2_far) +").replace("	vec2 lr2_wave", "	float lr2_wide = lr2_cloud(lr2_spot.xz * 0.06 + TIME * 0.03) * 7.0;\n	vec2 lr2_bend = vec2(lr2_wide, lr2_cloud(lr2_spot.zx * 0.09 - TIME * 0.04) * 6.0 - lr2_wide * 0.5); // no pattern of straight waves\n	vec2 lr2_wave")
		block = SHORE_BLOCK.replace("//CONTACT", SHORE_CONTACT if close else "") + block.replace("ROUGHNESS = mix(0.22, 0.1, lr2_far);", "ROUGHNESS = mix(mix(0.22, 0.1, lr2_far), 0.8, lr2_foam);")
		code = code.replace("cover = UV2.y *", "whole = UV2.y;\n\tcover = UV2.y *").replace("varying float cover;", "varying float cover;\nvarying float whole;") \
			.replace("ALPHA = cover;", "ALPHA = shore > 0.0 ? whole * clamp(mix(0.3, 0.97, lr2_deep) + lr2_foam + lr2_rim, 0.0, 1.0) : cover;") \
			.replace("ALPHA = opacity;", "ALPHA = shore > 0.0 ? clamp(opacity * mix(0.6, 1.4, lr2_deep) + lr2_foam, 0.0, 1.0) * lr2_apart : opacity;")
	return code.replace("render_mode unshaded, cull_disabled, shadows_disabled;", "render_mode cull_disabled;") \
		.replace("void vertex() {", head).replace(" + shine", "").replace(out, block)


# Mood of each world, numbers 0..4 (rebuild, not original): middle tones brighter,
# contrast, stronger pale colours, tint of the shade, tint of the bright parts.
const MOODS := [
	[1.05, 0.22, 0.00, Vector3(-0.015, -0.005, 0.040), Vector3(0.045, -0.012, 0.010)], # Sandy Bay: warm sun
	[1.00, 0.25, 0.16, Vector3(-0.030, 0.005, 0.060), Vector3(0.012, 0.006, -0.006)], # Arctic: blue shade, clean snow
	[1.18, 0.30, 0.14, Vector3(-0.015, 0.010, 0.035), Vector3(0.035, 0.012, -0.030)], # Dino Island: evening light
	[1.12, 0.34, 0.06, Vector3(-0.020, 0.000, 0.060), Vector3(0.025, 0.025, -0.010)], # Mars: cool shade, orange light
	[1.06, 0.22, 0.00, Vector3(0.030, -0.018, 0.030), Vector3(0.010, 0.010, 0.000)], # Xalax: violet shade, clear light
]
const MOOD_SIDE: int = 32
static var _moods: Dictionary = {} # world -> ImageTexture3D


# One screen colour in the mood of a world. Black and white stay what they are.
static func in_mood(colour: Vector3, world: int) -> Vector3:
	var mood: Array = MOODS[world]
	var c := Vector3(pow(colour.x, 1.0 / mood[0]), pow(colour.y, 1.0 / mood[0]), pow(colour.z, 1.0 / mood[0]))
	c = c.lerp(c * c * (Vector3.ONE * 3.0 - c * 2.0), mood[1])
	var grey: float = c.dot(Vector3(0.299, 0.587, 0.114))
	var strong: float = c[c.max_axis_index()] - c[c.min_axis_index()]
	c = Vector3.ONE * grey + (c - Vector3.ONE * grey) * (1.0 + mood[2] * (1.0 - strong))
	c += mood[3] * 6.75 * grey * (1.0 - grey) * (1.0 - grey) + mood[4] * 6.75 * grey * grey * (1.0 - grey)
	return c.clamp(Vector3.ZERO, Vector3.ONE)


static func _mood(world: int) -> ImageTexture3D:
	if not _moods.has(world):
		var layers: Array[Image] = []
		# The engine looks up without half a pixel, so the outer ones stand for 0 and 1.
		var step := func(i: int) -> float: return 0.0 if i == 0 else 1.0 if i == MOOD_SIDE - 1 else (i + 0.5) / MOOD_SIDE
		for b: int in range(MOOD_SIDE):
			var image := Image.create(MOOD_SIDE, MOOD_SIDE, false, Image.FORMAT_RGBAH)
			for g: int in range(MOOD_SIDE):
				for r: int in range(MOOD_SIDE):
					var c: Vector3 = in_mood(Vector3(step.call(r), step.call(g), step.call(b)), world)
					image.set_pixel(r, g, Color(c.x, c.y, c.z))
			layers.append(image)
		_moods[world] = ImageTexture3D.new()
		_moods[world].create(Image.FORMAT_RGBAH, MOOD_SIDE, MOOD_SIDE, MOOD_SIDE, false, layers)
	return _moods[world]


const VIEW := Vector2i(96, 48)


# Haze, light from all sides and reflections in the colours of the world's own sky pictures.
static func tone(settings: Environment, sky_box: Node3D) -> void:
	if settings == null or not GraphicsSettings.improved():
		return
	var top := Vector4.ZERO # sum of colours, count
	var edge := Vector4.ZERO
	var view := PackedVector4Array() # the sky all round, for reflections
	view.resize(VIEW.x * VIEW.y)
	for node: MeshInstance3D in sky_box.find_children("*", "MeshInstance3D", true, false):
		for s: int in range(node.mesh.get_surface_count()):
			var material := node.get_active_material(s) as ShaderMaterial
			var texture: Texture2D = material.get_shader_parameter("tex") if material != null else null
			var image: Image = texture.get_image() if texture != null else null
			if image == null or image.is_empty():
				continue
			image = image.duplicate()
			if image.is_compressed() and image.decompress() != OK:
				continue
			image.resize(64, 64, Image.INTERPOLATE_LANCZOS)
			var arrays: Array = node.mesh.surface_get_arrays(s)
			var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(at.size()))
			var steps: int = clampi(roundi(200.0 / sqrt(order.size() / 3.0)), 4, 56)
			for t: int in range(0, order.size() - 2, 3):
				for i: int in range(steps + 1):
					for j: int in range(steps + 1 - i):
						var w := Vector3(i, j, steps - i - j) / steps
						var way: Vector3 = (node.global_basis * (at[order[t]] * w.x + at[order[t + 1]] * w.y + at[order[t + 2]] * w.z)).normalized()
						var p: Vector2 = uv[order[t]] * w.x + uv[order[t + 1]] * w.y + uv[order[t + 2]] * w.z
						var c: Color = image.get_pixel(int(fposmod(p.x, 1.0) * 63.99), int(fposmod(p.y, 1.0) * 63.99))
						var cell := Vector2i(int(fposmod(atan2(way.x, -way.z) / TAU, 1.0) * (VIEW.x - 0.01)), int(acos(clampf(way.y, -1.0, 1.0)) / PI * (VIEW.y - 0.01)))
						view[cell.y * VIEW.x + cell.x] += Vector4(c.r, c.g, c.b, 1.0)
						if way.y > 0.5:
							top += Vector4(c.r, c.g, c.b, 1.0)
						elif way.y > 0.02 and way.y < 0.3:
							edge += Vector4(c.r, c.g, c.b, 1.0)
	if top.w == 0.0 or edge.w == 0.0:
		return
	var above := Color(top.x / top.w, top.y / top.w, top.z / top.w)
	var far := Color(edge.x / edge.w, edge.y / edge.w, edge.z / edge.w)
	settings.fog_light_color = far
	settings.volumetric_fog_albedo = far.lightened(0.3)
	var mean: Color = above.lerp(far, 0.5)
	settings.ambient_light_color = Color.WHITE.lerp(mean / maxf(mean.get_luminance(), 0.05), 0.2)
	if settings.sky != null: # only seen in reflections
		var round := Image.create(VIEW.x, VIEW.y, false, Image.FORMAT_RGB8)
		for y: int in range(VIEW.y):
			for x: int in range(VIEW.x):
				var sum: Vector4 = view[y * VIEW.x + x]
				var c: Color = Color(sum.x / sum.w, sum.y / sum.w, sum.z / sum.w) if sum.w > 0.0 else above.lerp(far, float(y) / VIEW.y * 2.0)
				if y > VIEW.y / 2:
					c = far.darkened(lerpf(0.4, 0.7, y * 2.0 / VIEW.y - 1.0))
				round.set_pixel(x, y, c)
		var look := PanoramaSkyMaterial.new()
		look.panorama = ImageTexture.create_from_image(round)
		settings.sky.sky_material = look


# Sun and surroundings of a world; views = pictures drawn at the same time,
# world = number for the mood of its colours, -1 without.
static func dress(settings: Environment, sun: DirectionalLight3D, sky_top: Color, horizon: Color, views: int = 1, world: int = -1) -> void:
	if not GraphicsSettings.improved():
		return
	var quality: int = int(GraphicsSettings.current().quality)
	var main: Dictionary = WorldLight.main_sun()
	# Whole valleys lie in the shade, they stay readable. The Compatibility renderer
	# adds the sun in screen values, that comes out darker.
	var share: float = lerpf(WorldLight.shade(), 1.0, 0.3 if GraphicsSettings.full_renderer() else 0.6)
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color.WHITE.lerp(sky_top, 0.25)
	settings.ambient_light_energy = share
	settings.ambient_light_sky_contribution = 0.0
	settings.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	settings.tonemap_mode = Environment.TONE_MAPPER_LINEAR # keeps the colours of the original pictures
	settings.adjustment_enabled = true
	settings.adjustment_saturation = 1.05
	if world >= 0:
		settings.adjustment_color_correction = _mood(world)
	sun.visible = not main.is_empty()
	if sun.visible:
		var way: Vector3 = main.at
		sun.global_basis = Basis.looking_at(way, Vector3.UP if absf(way.y) < 0.99 else Vector3.RIGHT)
		sun.light_color = Color(1.0, 0.975, 0.93) # its original colour is in the materials already
		# Level ground gets the full brightness of the original, slopes to the sun a little more.
		sun.light_energy = (1.0 - share) / maxf(-way.y, 0.45)
		sun.light_specular = 1.0
		sun.shadow_enabled = quality >= GraphicsSettings.QUALITY_MEDIUM
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if quality >= GraphicsSettings.QUALITY_HIGH and views <= 2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = [0.0, 90.0, 180.0, 300.0][quality] / (1.0 if views <= 2 else 1.6)
		sun.directional_shadow_blend_splits = true
		sun.shadow_bias = 0.05
		sun.shadow_normal_bias = 1.5
		sun.shadow_blur = 1.2
		sun.light_angular_distance = 0.6 if quality == GraphicsSettings.QUALITY_ULTRA else 0.0
	if quality == GraphicsSettings.QUALITY_LOW:
		return
	settings.fog_enabled = true
	settings.fog_light_color = horizon
	settings.fog_light_energy = 0.9
	settings.fog_density = 0.0004
	settings.fog_sun_scatter = 0.15
	settings.fog_sky_affect = 0.0
	settings.glow_enabled = true
	settings.glow_intensity = 0.55
	settings.glow_bloom = 0.04
	settings.glow_hdr_threshold = 1.0
	settings.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	if not GraphicsSettings.full_renderer():
		return
	settings.ssao_enabled = true
	settings.ssao_radius = 1.4
	settings.ssao_intensity = 2.2
	settings.ssao_power = 1.4
	settings.ssao_light_affect = 0.15
	if quality < GraphicsSettings.QUALITY_HIGH:
		return
	settings.ssr_enabled = views == 1 or quality == GraphicsSettings.QUALITY_ULTRA
	settings.ssr_max_steps = 48 if quality == GraphicsSettings.QUALITY_HIGH else 96
	if quality < GraphicsSettings.QUALITY_ULTRA:
		return
	settings.ssil_enabled = true
	settings.ssil_intensity = 0.8
	# No SDFGI: it takes the light from all sides out of every shadow.
	# Haze with depth only while a single picture is drawn.
	settings.volumetric_fog_enabled = views == 1
	settings.volumetric_fog_density = 0.004
	settings.volumetric_fog_albedo = horizon.lightened(0.3)
	settings.volumetric_fog_length = 160.0
	settings.volumetric_fog_sky_affect = 0.0
	settings.volumetric_fog_ambient_inject = 0.2
