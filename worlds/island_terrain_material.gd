# Original terrain texturing for the whole Sandy Island mesh.
#
# Sources (all exported bundles, nothing outside them):
#  - sandy-island-materials-v1: per patch record the up to four surface slots
#    (TDF patch record +0x118, read by the original renderer FUN_004cb780) and
#    the eleven original terrain textures TEXTURE1..11 (level 0).
#  - sandy-island-terrain-v1: per record the 17x17 packed points; the u16 at
#    point +6 holds four 4-bit weights, one per slot (FUN_004cb780).
#
# UV scale: the picture runs from 0 to 2 over the 16 samples of a patch
# (cLegoTerrain +0xF4, 0x4EA690). Light: shared/world_light.gd.
#  - blend BELEGT (FUN_004ea690, manifest render_rule): slot 0 opaque, slots
#    1..3 alpha-blended in order with nibble*16/255, not normalised; +Y is up;
extends RefCounted

const WorldCache = preload("res://assets/world_cache_root.gd")
const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const RECORDS := 32
const POINTS := 17
const UV_REPEAT_SAMPLES := 8.0

const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, shadows_disabled;
//LIGHT
uniform sampler2DArray surfaces : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slots : filter_nearest;
uniform sampler2D weights : filter_linear;
uniform float sample_scale = 2.0;
uniform float grid_center = 256.0;
uniform float uv_repeat = 16.0;
varying vec2 grid;
varying float height_grid;
varying vec3 obj_normal;
varying vec3 lit;
uniform bool enhanced = true;
void vertex() {
	// Mesh is in Godot axes (raw z = -VERTEX.z, shared/lh_to_godot.gd); the
	// slot/weight lookup stays in the raw grid.
	grid = vec2(VERTEX.x, -VERTEX.z) / sample_scale + vec2(grid_center);
	height_grid = VERTEX.y / sample_scale;
	obj_normal = normalize(NORMAL);
	vec3 amb;
	vec3 dif;
	vec3 gloss;
	lr2_light((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, normalize(mat3(MODEL_MATRIX) * NORMAL), vec3(0.0, 1.0, 0.0), 0.0, amb, dif, gloss);
	lit = min(texelFetch(lr2_lights, ivec2(0, 1), 0).rgb + amb + dif, vec3(1.0));
}
void fragment() {
	vec2 rec = clamp(floor(grid / 16.0), vec2(0.0), vec2(31.0));
	vec2 local = clamp(grid - rec * 16.0, vec2(0.0), vec2(16.0));
	vec4 s = texelFetch(slots, ivec2(rec), 0) * 255.0;
	vec4 w = texture(weights, (rec * 17.0 + local + 0.5) / 544.0);
	// V flip: original texture row 0 is the bottom row of our upright PNGs
	// (FUN_004f54a0 ignores the TGA origin bit); tiling makes 1-v == -v.
	vec2 uv = vec2(grid.x, -grid.y) / uv_repeat;
	// Rebuild improvement (not original): slope-dependent triplanar projection.
	// Top plane is the original XZ mapping; on slopes the XY/ZY planes are
	// blended in by the normal, same texel scale (uv_repeat, grid units).
	vec3 bw = pow(abs(obj_normal), vec3(4.0));
	bw /= max(bw.x + bw.y + bw.z, 0.0001);
	bool tri = enhanced && bw.y < 0.98;
	vec2 uv_x = vec2(grid.y, -height_grid) / uv_repeat;
	vec2 uv_z = vec2(grid.x, -height_grid) / uv_repeat;
	// BELEGT (FUN_004ea690, manifest render_rule): slot 0 opaque, every further
	// slot i alpha-blended over it in order with nibble_i*16/255, NOT
	// normalised. The weight texture stores nibble*17/255 = nibble/15, so the
	// factor is w*15*16/255 = w*240/255.
	vec3 col = vec3(0.0);
	float total = 0.0;
	for (int i = 0; i < 4; i++) {
		if (s[i] > 254.5) break;
		vec3 t = texture(surfaces, vec3(uv, s[i])).rgb;
		if (tri) {
			t = t * bw.y + texture(surfaces, vec3(uv_x, s[i])).rgb * bw.x + texture(surfaces, vec3(uv_z, s[i])).rgb * bw.z;
		}
		col = i == 0 ? t : mix(col, t, clamp(w[i] * (240.0 / 255.0), 0.0, 1.0));
		total = 1.0;
	}
	col = (total > 0.5 ? col : vec3(0.5, 0.45, 0.3)) * lit;
	ALBEDO = OUTPUT_IS_SRGB ? col : lr2_linear(col);
}"""


# Returns {ok, error, material, surfaces, records}.
static func build() -> Dictionary:
	var mats: Dictionary = WorldCache._resolve_bundle("sandy-island-materials-v1")
	if not mats.get("ok", false):
		return {"ok": false, "error": "materials bundle: %s" % str(mats.get("error", ""))}
	var terr: Dictionary = WorldCache.resolve_island_terrain_bundle()
	if not terr.get("ok", false):
		return {"ok": false, "error": "terrain bundle: %s" % str(terr.get("error", ""))}
	var slot_data = JSON.parse_string(FileAccess.get_file_as_string(mats.root + "record-slots.json"))
	if not slot_data is Dictionary or int(slot_data.get("record_count", 0)) != RECORDS * RECORDS:
		return {"ok": false, "error": "record-slots.json invalid"}
	var surface_names: Array = slot_data.surfaces
	var layer_of := {}
	var images: Array[Image] = []
	for name in surface_names:
		preload("res://ui/loading_screen.gd").tick()
		var img := Image.load_from_file(mats.root + "textures/%s.png" % name)
		if img == null or img.is_empty():
			return {"ok": false, "error": "texture missing: %s" % name}
		img.convert(Image.FORMAT_RGBA8)
		if not images.is_empty() and img.get_size() != images[0].get_size():
			img.resize(images[0].get_width(), images[0].get_height(), Image.INTERPOLATE_BILINEAR)
		img.generate_mipmaps()
		layer_of[name] = images.size()
		images.append(img)
	var array := Texture2DArray.new()
	var err := array.create_from_images(images)
	if err != OK:
		return {"ok": false, "error": "texture array: %d" % err}

	# Slot texture: pixel (column,row) = record column*32+row.
	var slot_img := Image.create(RECORDS, RECORDS, false, Image.FORMAT_RGBA8)
	var weight_img := Image.create(RECORDS * POINTS, RECORDS * POINTS, false, Image.FORMAT_RGBA8)

	for record in slot_data.records:
		var index := int(record.index)
		var column := index / RECORDS
		var row := index % RECORDS
		var c := [255, 255, 255, 255]
		for i in range(4):
			var n = record.slots[i]
			if n == null:
				break
			c[i] = int(layer_of[n])
		slot_img.set_pixel(column, row, Color8(c[0], c[1], c[2], c[3]))
		var bytes := FileAccess.get_file_as_bytes(terr.root + "terrain-record-%d-points8.bin" % index)
		if bytes.size() != POINTS * POINTS * 8:
			return {"ok": false, "error": "point record %d invalid" % index}
		preload("res://ui/loading_screen.gd").tick()
		for z in range(POINTS):
			for x in range(POINTS):
				var word := bytes.decode_u16((z * POINTS + x) * 8 + 6)
				weight_img.set_pixel(column * POINTS + x, row * POINTS + z, Color8(
					(word & 15) * 17, ((word >> 4) & 15) * 17, ((word >> 8) & 15) * 17, ((word >> 12) & 15) * 17))

	var shader := Shader.new()
	shader.code = preload("res://shared/world_look.gd").ground_shader(SHADER_CODE)
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("surfaces", array)
	material.set_shader_parameter("slots", ImageTexture.create_from_image(slot_img))
	material.set_shader_parameter("weights", ImageTexture.create_from_image(weight_img))
	material.set_shader_parameter("uv_repeat", UV_REPEAT_SAMPLES)
	var place = JSON.parse_string(FileAccess.get_file_as_string(terr.root + "terrain-region.json"))
	var raw := FileAccess.get_file_as_bytes(terr.root + "terrain-heights.u16le")
	var heights := PackedFloat32Array()
	heights.resize(raw.size() / 2)
	for i: int in range(heights.size()):
		heights[i] = raw.decode_u16(i * 2) * float(place.source_transform.scale[1]) + float(place.source_transform.translation[1])
	preload("res://shared/world_look.gd").ground_parts(material, images, heights)
	GraphicsSettings.apply_to_terrain_material(material)
	return {"ok": true, "error": "", "material": material, "surfaces": surface_names.size(), "records": slot_data.records.size()}
