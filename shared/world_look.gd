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
	float seen = length(VERTEX);
	float mean = max(dot(textureLod(surfaces, vec3(uv, max(s.x, 0.0)), 7.0).rgb, vec3(0.333)), 0.05);
	float broad = dot(texture(surfaces, vec3(uv * 0.11 + 0.37, max(s.x, 0.0))).rgb, vec3(0.333)) / mean;
	float grain = dot(texture(surfaces, vec3(uv * 5.3, max(s.x, 0.0))).rgb, vec3(0.333)) / mean;
	col *= mix(1.0, clamp(broad, 0.6, 1.4), 0.3); // hides the repeating picture
	col *= mix(1.0, clamp(grain, 0.5, 1.5), 0.45 * (1.0 - smoothstep(5.0, 35.0, seen)));
	float high = dot(col, vec3(0.333)) * RELIEF * (1.0 - smoothstep(20.0, 90.0, seen));
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 r1 = cross(dy, NORMAL);
	vec3 r2 = cross(NORMAL, dx);
	float det = dot(dx, r1);
	NORMAL = normalize(abs(det) * NORMAL - sign(det) * (dFdx(high) * r1 + dFdy(high) * r2));
	ALBEDO = lr2_linear(clamp(col * lit, 0.0, 1.0));
	EMISSION = lr2_linear(clamp(col * lamps, 0.0, 1.0));
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;"""


# Turns the terrain shader of world_terrain.gd / island_terrain_material.gd into
# its improved form.
static func ground_shader(code: String) -> String:
	if not GraphicsSettings.improved():
		return code.replace("//LIGHT", WorldLight.SHADER)
	var full: String = "lit = min(texelFetch(lr2_lights, ivec2(0, 1), 0).rgb + amb + dif, vec3(1.0));"
	var out: String = "ALBEDO = OUTPUT_IS_SRGB ? col : lr2_linear(col);"
	assert(code.contains(full) and code.contains(out) and code.contains(") * lit;"))
	return code.replace("render_mode unshaded, shadows_disabled;", "render_mode cull_back;") \
		.replace("varying vec3 lit;", "varying vec3 lit;\nvarying vec3 lamps;\nconst float RELIEF = 0.35;") \
		.replace(full, "lit = min(texelFetch(lr2_lights, ivec2(0, 4), 0).rgb + texelFetch(lr2_lights, ivec2(0, 3), 0).rgb, vec3(1.0));\n\tlamps = amb + dif;") \
		.replace(") * lit;", ");").replace(out, GROUND_BLOCK) \
		.replace("//LIGHT", lamps_only())


# The original light function without the suns: those are real lights now.
static func lamps_only() -> String:
	return WorldLight.SHADER.replace("vec3 l = -p.xyz;", "if (a.a < 0.5) continue;\n\t\tvec3 l = -p.xyz;")


const WATER_BLOCK := """
	vec3 lr2_spot = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float lr2_far = 1.0 - smoothstep(30.0, 220.0, length(VERTEX));
	vec3 lr2_up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	lr2_up = FRONT_FACING ? lr2_up : -lr2_up;
	vec2 lr2_wave = lr2_ripple(lr2_spot.xz * 0.55, TIME * 1.1) * 0.10 + lr2_ripple(lr2_spot.zx * 1.7 + 4.0, TIME * 1.9) * 0.07 * lr2_far;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(lr2_up + vec3(lr2_wave.x, 0.0, lr2_wave.y)), 0.0)).xyz);
	ALBEDO = pow(clamp(c, 0.0, 1.0), vec3(2.2)) * 0.8;
	ROUGHNESS = mix(0.16, 0.06, lr2_far);
	SPECULAR = 0.6;"""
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


# Water shader of world_water.gd with ripples that catch sun and sky; lava glows.
static func water(code: String, picture: String = "") -> String:
	if not GraphicsSettings.improved():
		return code
	var out: String = "ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));"
	assert(code.contains(out) and code.contains("render_mode unshaded, cull_disabled, shadows_disabled;"))
	if picture.to_upper().contains("LAVA"):
		return code.replace(out, out + "\n\tALBEDO *= 1.8;")
	return code.replace("render_mode unshaded, cull_disabled, shadows_disabled;", "render_mode cull_disabled;") \
		.replace("void vertex() {", RIPPLE).replace(" + shine", "").replace(out, WATER_BLOCK)


# Sun and surroundings of a world; views = pictures drawn at the same time.
static func dress(settings: Environment, sun: DirectionalLight3D, sky_top: Color, horizon: Color, views: int = 1) -> void:
	if not GraphicsSettings.improved():
		return
	var quality: int = int(GraphicsSettings.current().quality)
	var main: Dictionary = WorldLight.main_sun()
	var share: float = WorldLight.shade()
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color.WHITE.lerp(sky_top, 0.25)
	settings.ambient_light_energy = share
	settings.ambient_light_sky_contribution = 0.0
	settings.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	settings.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	settings.tonemap_white = 4.0
	settings.tonemap_exposure = 1.1
	settings.adjustment_enabled = true
	settings.adjustment_saturation = 1.1
	settings.adjustment_contrast = 1.04
	sun.visible = not main.is_empty()
	if sun.visible:
		var way: Vector3 = main.at
		sun.global_basis = Basis.looking_at(way, Vector3.UP if absf(way.y) < 0.99 else Vector3.RIGHT)
		var tone: Vector3 = main.diffuse / maxf(main.diffuse[main.diffuse.max_axis_index()], 0.01)
		sun.light_color = Color(tone.x, tone.y, tone.z).lerp(Color(1.0, 0.95, 0.86), 0.5)
		sun.light_energy = (1.0 - share) * 1.45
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
	settings.fog_density = 0.0009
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
	# The two dearest ones only while a single picture is drawn.
	settings.sdfgi_enabled = views == 1
	settings.sdfgi_use_occlusion = true
	settings.sdfgi_min_cell_size = 0.4
	settings.sdfgi_energy = 0.8
	settings.volumetric_fog_enabled = views == 1
	settings.volumetric_fog_density = 0.004
	settings.volumetric_fog_albedo = horizon.lightened(0.3)
	settings.volumetric_fog_length = 160.0
	settings.volumetric_fog_sky_affect = 0.0
	settings.volumetric_fog_ambient_inject = 0.2
