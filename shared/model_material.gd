# Materials of the original models. The glTF files carry the original light
# values in their extras; model_blending.gd and model_material_data.gd add what
# they leave out: see-through, second picture layer, picture sequences and the
# materials the program moves by name (0x45E880..0x45F600).
#
# Corner colours take the place of the emissive value (render state 0x94,
# 0x4DD504). A second layer is a second pass in the same light, added to the
# first. A reflection layer looks up 0.25 x reflection + 0.5 in the camera's
# axes (0x54AE30), a turning one 0.5 x reflection + 0.5 (0x54AE70).
extends RefCounted

const Light = preload("res://shared/world_light.gd")
const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const Blending = preload("res://shared/model_blending.gd")
const Data = preload("res://shared/model_material_data.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
const FOLDER: String = "models/GAME_DATA/"

const CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled//MODE;
//LIGHT
uniform sampler2D picture : repeat_enable, filter_linear_mipmap_anisotropic, hint_default_white;
uniform sampler2D second : repeat_enable, filter_linear_mipmap_anisotropic, hint_default_black;
uniform vec3 diffuse = vec3(0.38);
uniform vec3 ambient = vec3(0.5);
uniform vec3 specular = vec3(0.0);
uniform vec3 emissive = vec3(0.0);
uniform float power = 0.0;
uniform float opacity = 1.0;
uniform vec2 shift = vec2(0.0);
uniform vec2 second_shift = vec2(0.0);
uniform vec2 box_at = vec2(0.0);
uniform vec2 box_size = vec2(1.0);
varying vec3 lit;
varying vec3 gloss;
varying vec2 at_picture;
varying vec2 at_second;
varying float fade;
mat3 turned(vec3 a) {
	vec3 s = sin(a), c = cos(a);
	return mat3(vec3(c.z, s.z, 0.0), vec3(-s.z, c.z, 0.0), vec3(0.0, 0.0, 1.0))
		* mat3(vec3(c.y, 0.0, -s.y), vec3(0.0, 1.0, 0.0), vec3(s.y, 0.0, c.y))
		* mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, c.x, s.x), vec3(0.0, -s.x, c.x));
}
void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = normalize(mat3(MODEL_MATRIX) * NORMAL);
	vec3 eye = normalize(CAMERA_POSITION_WORLD - at);
	vec3 d = diffuse;
	vec3 a = ambient;
	vec3 e = emissive;
	vec3 turn = vec3(0.0);
	at_picture = UV + shift;
	at_second = vec2(0.0);
	fade = opacity;
	//MOVE
	vec3 amb;
	vec3 dif;
	vec3 shine;
	lr2_light(at, n, eye, power, amb, dif, shine);
	gloss = shine * specular;
	lit = min(e + a * (texelFetch(lr2_lights, ivec2(0, 0), 0).rgb + amb) + d * dif, vec3(1.0));
	//LAYER
}
void fragment() {
	vec4 t = texture(picture, at_picture);
	//CUT
	vec3 c = min(t.rgb * lit + texture(second, at_second).rgb * lit + gloss, vec3(1.0));
	ALBEDO = OUTPUT_IS_SRGB ? c : lr2_linear(c);
	//ALPHA
}
"""
# The improved look (shared/world_look.gd): the same colours as a real material.
# Corner colours are baked light, so they belong to the albedo; the emissive
# value of the others really glows. Materials with gloss are smooth bricks.
const FINE_CODE := """
shader_type spatial;
render_mode cull_disabled//MODE;
//LIGHT
uniform sampler2D picture : repeat_enable, filter_linear_mipmap_anisotropic, hint_default_white;
uniform sampler2D second : repeat_enable, filter_linear_mipmap_anisotropic, hint_default_black;
uniform vec3 diffuse = vec3(0.38);
uniform vec3 ambient = vec3(0.5);
uniform vec3 specular = vec3(0.0);
uniform vec3 emissive = vec3(0.0);
uniform float power = 0.0;
uniform float opacity = 1.0;
uniform vec2 shift = vec2(0.0);
uniform vec2 second_shift = vec2(0.0);
uniform vec2 box_at = vec2(0.0);
uniform vec2 box_size = vec2(1.0);
varying vec3 full;
varying vec3 own;
varying vec3 lamps;
varying vec3 day;
varying vec2 at_picture;
varying vec2 at_second;
varying float fade;
//TURNED
void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = normalize(mat3(MODEL_MATRIX) * NORMAL);
	vec3 eye = normalize(CAMERA_POSITION_WORLD - at);
	vec3 d = diffuse;
	vec3 a = ambient;
	vec3 e = emissive;
	vec3 turn = vec3(0.0);
	at_picture = UV + shift;
	at_second = vec2(0.0);
	fade = opacity;
	//MOVE
	vec3 amb;
	vec3 dif;
	vec3 shine;
	lr2_light(at, n, eye, 0.0, amb, dif, shine);
	lamps = a * amb + d * dif;
	full = a * texelFetch(lr2_lights, ivec2(0, 2), 0).rgb + d * texelFetch(lr2_lights, ivec2(0, 3), 0).rgb;
	day = a * texelFetch(lr2_lights, ivec2(0, 2), 0).rgb + d * shine;
	own = e;
	//BAKED
	full = min(full, vec3(1.0));
	//LAYER
}
void fragment() {
	vec4 t = texture(picture, at_picture);
	//CUT
	vec3 c = min(t.rgb + texture(second, at_second).rgb, vec3(1.0));
	if (dot(NORMAL, VIEW) < -0.1) NORMAL = -NORMAL;
	ALBEDO = lr2_out(c * full, OUTPUT_IS_SRGB);
	EMISSION = lr2_out(min(c * own, vec3(1.0)), OUTPUT_IS_SRGB) * 1.25 + lr2_extra(c, day, lamps, OUTPUT_IS_SRGB);
	float smooth_part = power > 0.0 ? clamp(max(specular.r, max(specular.g, specular.b)) * 1.5, 0.0, 1.0) : 0.0;
	smooth_part *= smoothstep(0.02, 0.2, max(ALBEDO.r, max(ALBEDO.g, ALBEDO.b))); // rubber and shades stay dull
	ROUGHNESS = mix(0.85, 0.3, smooth_part);
	SPECULAR = mix(0.2, 0.5, smooth_part);
	CLEARCOAT = smooth_part; // polished plastic
	CLEARCOAT_ROUGHNESS = 0.12;
	//ALPHA
}
"""
const SOFT_CUT := """ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = at_picture * vec2(textureSize(picture, 0));"""
const REFLECTION := """vec3 r = mat3(VIEW_MATRIX) * (2.0 * dot(n, eye) * n - eye);
	r = turned(turn) * r;
	at_second = vec2(r.x, -r.y) * %s + 0.5;"""
# One frame of the original = 1/30 s. The amplitude of SHAFTS changes every round.
const MOVES := {
	"CRYSTL": "float s = sin(TIME * TAU / 8.0); d = vec3(0.45 + 0.15 * s); a = vec3(0.5 + 0.5 * s); turn = TIME * 30.0 * vec3(0.0013, 0.0025, 0.004);",
	"CRYSTL2": "float s = sin(TIME * TAU / 16.0); d = vec3(0.45 + 0.15 * s); a = vec3(0.7 + 0.3 * s); turn = TIME * 30.0 * vec3(0.0013, 0.0025, 0.004);",
	"SHAFTS": "float dice = fract(sin(floor(TIME / 8.0) * 12.9898) * 43758.5453); e = vec3(vec2(0.5 + (dice > 0.8 ? 0.4 : fract(dice * 97.0) * 0.25) * sin(TIME * TAU / 8.0)), 0.0);",
	"PORTAL": """d = vec3(0.0); a = vec3(0.0); e = vec3(0.0);
	fade = 0.6 - 0.2 * sin(TIME * TAU / 8.0);
	float zoom = 0.5 + 0.4 * sin(TIME * PI / 8.0);
	vec2 p = (VERTEX.xy - box_at) / box_size - 0.5 + (1.0 - zoom) * 0.5 * vec2(sin(TIME * TAU / 10.0), sin(TIME * TAU / 14.0));
	p *= zoom;
	float w = -3.0 * TIME * 30.0 * 0.004;
	p = vec2(p.x * cos(w) - p.y * sin(w), p.x * sin(w) + p.y * cos(w)) + 0.5;
	at_picture = vec2(p.x, 1.0 - p.y);
	turn = TIME * 30.0 * vec3(0.004);""",
}

static var _shaders: Dictionary = {}
static var _clips: Dictionary = {} # list -> [hold times, textures]
static var _moving: Dictionary = {} # list -> AnimatedTexture
static var _pictures: Dictionary = {} # file -> WeakRef, every picture is in the graphics memory once
static var _sharing: Sharing = null


# Takes the pictures out of a model before they are read, `picture` reads them.
class Sharing extends GLTFDocumentExtension:
	func _import_preflight(state: GLTFState, _extensions: PackedStringArray) -> Error:
		var json: Dictionary = state.json
		var textures: Array = json.get("textures", [])
		var images: Array = json.get("images", [])
		for image: Dictionary in images:
			if not str(image.get("uri", "")).contains("/original-textures-upscaled-v1/pixels/"):
				return OK
		for material: Dictionary in json.get("materials", []):
			var look: Dictionary = material.get("pbrMetallicRoughness", {})
			if look.has("baseColorTexture"):
				material.get_or_add("extras", {}).picture = str(images[int(textures[int(look.baseColorTexture.index)].source)].uri).get_file().get_basename()
				look.erase("baseColorTexture")
		json.erase("textures")
		json.erase("images")
		state.json = json
		return OK


static func share_pictures() -> void:
	if _sharing == null:
		_sharing = Sharing.new()
		GLTFDocument.register_gltf_document_extension(_sharing)


# Gives every surface of a freshly loaded scene its original material.
static func apply(path: String, root: Node, state: GLTFState) -> void:
	if Light.lights.is_empty() and Light._texture == null:
		Light.set_menu()
	var model: String = _model_of(path)
	var numbers: Dictionary = Blending.TABLE.get(model, {})
	var layers: Dictionary = Data.LAYERS.get(model, {})
	var names: Dictionary = Data.NAMED.get(model, {})
	var sources: Array = state.get_materials()
	var notes: Array = state.json.get("materials", [])
	var made: Dictionary = {}
	var meshes: Array = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		meshes.append(root)
	for part: MeshInstance3D in meshes:
		for s: int in range(part.mesh.get_surface_count() if part.mesh is ArrayMesh else 0):
			var old := part.mesh.surface_get_material(s) as BaseMaterial3D
			if old == null:
				continue
			var coloured: bool = part.mesh.surface_get_format(s) & Mesh.ARRAY_FORMAT_COLOR != 0
			var key: Array = [old, coloured]
			if not made.has(key):
				var at: int = sources.find(old)
				var extras: Dictionary = notes[at].get("extras", {}) if at >= 0 and at < notes.size() else {}
				var number: int = int(old.resource_name.get_slice("#", old.resource_name.count("#")))
				made[key] = _build(old, extras, numbers.get(number, []), layers.get(old.resource_name.to_lower(), []), str(names.get(number, "")), coloured, part.mesh.get_aabb())
			part.mesh.surface_set_material(s, made[key])


# Key of the tables. Moving figures come from their own bundle, named like the
# model of the same name below ANIMATION.
static func _model_of(path: String) -> String:
	var at: int = path.find(FOLDER)
	if at >= 0:
		return path.substr(at + FOLDER.length()).get_basename()
	var file: String = path.get_file().get_basename().to_upper()
	for table: Dictionary in [Data.LAYERS, Data.NAMED, Blending.TABLE]:
		for key: String in table:
			if key.begins_with("ANIMATION/") and key.count("/") == 2 and key.get_file() == file:
				return key
	return ""


static func _build(old: BaseMaterial3D, extras: Dictionary, see_through: Array, layer: Array, moved: String, coloured: bool, box: AABB) -> ShaderMaterial:
	var values: Dictionary = extras.get("d3dmaterial", {})
	var material := ShaderMaterial.new()
	material.resource_name = old.resource_name
	var kind: int = int(see_through[1]) if not see_through.is_empty() else 0
	if moved == "PORTAL":
		kind = 1
	var glass: float = 1.0 - see_through[0] if kind == 1 else 1.0
	material.set_meta(&"look", [kind, bool(extras.get("cutout", false)), coloured, int(layer[0]) if not layer.is_empty() else 0, moved if MOVES.has(moved) else ""])
	material.shader = _shader(material.get_meta(&"look"))
	for slot: String in ["diffuse", "ambient", "specular", "emissive"]:
		if values.has(slot):
			material.set_shader_parameter(slot, Vector3(values[slot][0], values[slot][1], values[slot][2]))
	material.set_shader_parameter("power", float(values.get("power", 0.0)))
	material.set_shader_parameter("opacity", glass)
	material.set_shader_parameter("picture", picture(extras.picture) if extras.has("picture") else old.albedo_texture)
	if not layer.is_empty():
		material.set_shader_parameter("second", picture(layer[1]))
	if moved == "PORTAL":
		material.set_shader_parameter("specular", Vector3.ONE * 0.7)
		material.set_shader_parameter("box_at", Vector2(box.position.x, box.position.y))
		material.set_shader_parameter("box_size", Vector2(maxf(box.size.x, 0.001), maxf(box.size.y, 0.001)))
	var list: String = str(extras.get("animation", {}).get("ifl", "")).to_upper()
	if Data.CLIPS.has(list):
		var frames: Array = clip(list)
		if moved == "TRACKS":
			material.set_meta(&"belt", list) # the car's speed moves it
			material.set_shader_parameter("picture", frames[1][0])
		else:
			material.set_shader_parameter("picture", _running(list, frames))
	return material


# look: [blending, cut out, corner colours, second layer, moved]
static func _shader(look: Array) -> Shader:
	# Added pictures and the portal are light themselves, they stay as they are.
	var fine: bool = GraphicsSettings.improved() and look[0] != 4 and look[4] != "PORTAL"
	# Leaves, nets and chains: their edges are smoothed with the samples of MSAA.
	var soft: bool = fine and look[1] and look[0] == 0 and GraphicsSettings.full_renderer()
	var key: Array = look + [fine, soft]
	if _shaders.has(key):
		return _shaders[key]
	var layer: String = ""
	if look[3] == 4:
		layer = "at_second = vec2(UV2.x, 1.0 - UV2.y) + second_shift;"
	elif look[3] in [1, 9]:
		layer = REFLECTION % ("0.25" if look[4].is_empty() else "0.5")
	var shader := Shader.new()
	var turned: String = CODE.substr(CODE.find("mat3 turned"), CODE.find("void vertex") - CODE.find("mat3 turned"))
	shader.code = (FINE_CODE.replace("//TURNED", turned) if fine else CODE) \
		.replace("//LIGHT", preload("res://shared/world_look.gd").lamps_only() if fine else Light.SHADER) \
		.replace("//BAKED", "full += e;\n\tday += e;\n\town = vec3(0.0);" if look[2] else "") \
		.replace("//MODE", ", blend_add" if look[0] == 4 else ", alpha_to_coverage" if soft else "") \
		.replace("//MOVE", ("e = COLOR.rgb;\n\t" if look[2] else "") + str(MOVES.get(look[4], ""))) \
		.replace("//LAYER", layer) \
		.replace("//CUT", SOFT_CUT if soft else "if (t.a < 0.5) discard;" if look[1] else "") \
		.replace("//ALPHA", "ALPHA = fade;" if look[0] == 4 else "ALPHA = t.a * fade;" if look[0] != 0 else "")
	_shaders[key] = shader
	return shader


# A copy that can be faded with its parameter "opacity".
static func faded(material: ShaderMaterial) -> ShaderMaterial:
	var copy: ShaderMaterial = material.duplicate()
	var look: Array = material.get_meta(&"look").duplicate()
	if look[0] == 0:
		look[0] = 1
		copy.set_meta(&"look", look)
		copy.shader = _shader(look)
	return copy


# Only its own light (screen values), as the program sets it for lamps.
static func set_glow(material: ShaderMaterial, colour: Color) -> void:
	for slot: String in ["diffuse", "ambient", "specular"]:
		material.set_shader_parameter(slot, Vector3.ZERO)
	material.set_shader_parameter("emissive", Vector3(colour.r, colour.g, colour.b))


# [hold times in 1/30 s, pictures] of a picture sequence.
static func clip(list: String) -> Array:
	if not _clips.has(list):
		_clips[list] = [Data.CLIPS[list][0], Data.CLIPS[list][1].map(picture)]
	return _clips[list]


static func _running(list: String, frames: Array) -> AnimatedTexture:
	if not _moving.has(list):
		var film := AnimatedTexture.new()
		film.frames = frames[1].size()
		for i: int in range(film.frames):
			film.set_frame_texture(i, frames[1][i])
			film.set_frame_duration(i, frames[0][i] / 30.0)
		_moving[list] = film
	return _moving[list]


static func picture(file: String) -> Texture2D:
	var known: Texture2D = _pictures[file].get_ref() if _pictures.has(file) else null
	if known == null:
		var bundle: Dictionary = WorldCache._resolve_bundle("original-textures-upscaled-v1")
		var image := Image.new()
		if image.load_png_from_buffer(FileAccess.get_file_as_bytes(str(bundle.get("root", "")) + "pixels/%s.png" % file)) == OK:
			image.generate_mipmaps()
			known = ImageTexture.create_from_image(image)
			_pictures[file] = weakref(known)
		else:
			push_warning("Bild fehlt: " + file)
	return known
