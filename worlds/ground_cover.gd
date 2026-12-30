# Tufts and pebbles on the ground round every camera (rebuild, version "Modified",
# from quality "Hoch"). The graphics card does it all: each piece belongs to a
# fixed place of the world, the field of places follows the camera, and height,
# kind and colour come from the textures of the terrain material. No shadows, no
# collision: only decoration.
# shortcut: knows only the terrain, not floors of models lying on it, add a mask if pieces stick through one.
extends RefCounted

const GraphicsSettings = preload("res://shared/graphics_settings.gd")

const CODE := """
shader_type spatial;
render_mode cull_disabled, skip_vertex_transform;
global uniform sampler2D lr2_lights;
uniform sampler2DArray surfaces : filter_linear_mipmap, repeat_enable;
uniform sampler2D slots : filter_nearest;
uniform sampler2D weights : filter_linear;
uniform sampler2D heights : filter_linear_mipmap, repeat_disable;
uniform sampler2D holes : filter_nearest, repeat_disable;
uniform vec2 sample_scale = vec2(2.0);
uniform vec2 origin_xz = vec2(0.0);
uniform float uv_repeat = 16.0;
uniform int side = 96;
uniform float space = 1.1;
uniform bool grass = true;
varying vec3 colour;
varying vec3 upright;
vec2 dice(vec2 p) {
	return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453);
}
vec3 linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
void vertex() {
	vec2 cell = floor(CAMERA_POSITION_WORLD.xz / space) + vec2(float(INSTANCE_ID % side), float(INSTANCE_ID / side)) - float(side / 2);
	vec2 luck = dice(cell);
	vec2 more = dice(cell + 71.0);
	vec2 at = (cell + luck) * space;
	vec2 grid = (vec2(at.x, -at.y) - origin_xz) / sample_scale + 256.0;
	vec2 spot = (grid + 0.5) / 513.0;
	float ground = textureLod(heights, spot, 0.0).r;
	vec2 slope = vec2(textureLod(heights, spot + vec2(1.0 / 513.0, 0.0), 0.0).r, textureLod(heights, spot + vec2(0.0, 1.0 / 513.0), 0.0).r) - ground;
	vec2 rec = clamp(floor(grid / 16.0), vec2(0.0), vec2(31.0));
	vec4 s = texelFetch(slots, ivec2(rec), 0) * 255.0;
	vec4 w = textureLod(weights, (rec * 17.0 + clamp(grid - rec * 16.0, vec2(0.0), vec2(16.0)) + 0.5) / 544.0, 0.0);
	vec3 col = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		if (s[i] > 254.5) break;
		vec3 t = textureLod(surfaces, vec3(vec2(grid.x, -grid.y) / uv_repeat, s[i]), 5.0).rgb;
		col = i == 0 ? t : mix(col, t, clamp(w[i] * (240.0 / 255.0), 0.0, 1.0));
	}
	bool green = col.g > col.r && col.g > col.b * 1.4;
	float away = distance(CAMERA_POSITION_WORLD, vec3(at.x, ground, at.y));
	float size = green == grass ? mix(0.5, 1.0, more.x) : 0.0;
	if (!grass && col.b > col.r) size *= smoothstep(0.45, 0.65, col.g); // lumps on snow, none on bare ice
	size *= step(more.y, grass ? 0.8 : 0.3) * (1.0 - smoothstep(0.3, 0.48, away / (space * float(side))));
	size *= step(max(abs(grid.x - 256.0), abs(grid.y - 256.0)), 254.0) * step(length(slope), 1.4 * sample_scale.x * 0.5);
	size *= 1.0 - step(0.002, texelFetch(holes, ivec2(clamp(floor(grid), vec2(0.0), vec2(512.0))), 0).r);
	float turn = luck.x * 6.283;
	vec3 v = VERTEX * size;
	v.xz = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * v.xz;
	vec3 n = NORMAL;
	n.xz = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * n.xz;
	if (grass) {
		v.x += sin(TIME * 1.7 + at.x * 0.3 + at.y * 0.2) * VERTEX.y * VERTEX.y * 0.12 * size;
		n = vec3(0.0, 1.0, 0.0);
	}
	vec3 light = min(texelFetch(lr2_lights, ivec2(0, 4), 0).rgb + texelFetch(lr2_lights, ivec2(0, 3), 0).rgb, vec3(1.0));
	colour = col * light * (grass ? mix(0.95, 1.55, UV.y) * mix(0.85, 1.15, luck.y) : mix(0.65, 1.05, luck.y));
	VERTEX = (VIEW_MATRIX * vec4(vec3(at.x, ground, at.y) + v, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	upright = NORMAL;
}
void fragment() {
	NORMAL = normalize(upright); // not turned round on the back of a blade
	vec3 c = clamp(colour, 0.0, 1.0);
	ALBEDO = OUTPUT_IS_SRGB ? c * 0.75 : linear(c); // the Compatibility renderer adds light in screen values
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}"""


# region = the terrain's node, ground = its material (shared/world_look.gd ground_parts().
static func add(region: Node3D, ground: ShaderMaterial, holes: PackedByteArray) -> void:
	var quality: int = int(GraphicsSettings.current().quality)
	if not GraphicsSettings.improved() or quality < GraphicsSettings.QUALITY_HIGH or ground.get_shader_parameter("heights") == null:
		return
	var shader := Shader.new()
	shader.code = CODE
	holes.resize(513 * 513) # empty for terrains without holes
	var mask := ImageTexture.create_from_image(Image.create_from_data(513, 513, false, Image.FORMAT_L8, holes))
	var ultra: bool = quality == GraphicsSettings.QUALITY_ULTRA
	for grass: bool in [true, false]:
		var side: int = (220 if ultra else 130) if grass else (120 if ultra else 80)
		var material := ShaderMaterial.new()
		material.shader = shader
		for key: String in ["surfaces", "slots", "weights", "heights", "uv_repeat"]:
			material.set_shader_parameter(key, ground.get_shader_parameter(key))
		for key: String in ["sample_scale", "origin_xz"]:
			if ground.get_shader_parameter(key) != null:
				material.set_shader_parameter(key, ground.get_shader_parameter(key))
		material.set_shader_parameter("holes", mask)
		material.set_shader_parameter("side", side)
		material.set_shader_parameter("grass", grass)
		material.set_shader_parameter("space", 0.65 if grass else 1.1)
		var field := MultiMesh.new()
		field.transform_format = MultiMesh.TRANSFORM_3D
		field.mesh = _tuft() if grass else _pebble()
		field.instance_count = side * side
		var node := MultiMeshInstance3D.new()
		node.name = "Tufts" if grass else "Pebbles"
		node.multimesh = field
		node.material_override = material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		node.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0) # always round the camera
		region.add_child(node)


# Blades leaning outwards, UV.y = 1 at the tip.
static func _tuft() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in range(8):
		var way := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4)
		var foot: Vector3 = way * 0.07 * (i % 3)
		var across: Vector3 = way.cross(Vector3.UP) * 0.07
		tool.set_normal(Vector3.UP)
		tool.set_uv(Vector2(0.0, 0.0))
		tool.add_vertex(foot - across + Vector3.DOWN * 0.08)
		tool.set_uv(Vector2(1.0, 0.0))
		tool.add_vertex(foot + across + Vector3.DOWN * 0.08)
		tool.set_uv(Vector2(0.5, 1.0))
		tool.add_vertex(foot + way * (0.16 + 0.07 * (i % 3)) + Vector3.UP * (0.5 - 0.07 * (i % 4)))
	return tool.commit()


static func _pebble() -> ArrayMesh:
	var ball := SphereMesh.new()
	ball.radial_segments = 7
	ball.rings = 3
	ball.radius = 0.16
	ball.height = 0.2
	var arrays: Array = ball.get_mesh_arrays()
	var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i: int in range(at.size()): # dents, equal for corners in the same place
		at[i] *= 1.0 + 0.25 * sin(at[i].x * 40.0 + 1.0) * cos(at[i].z * 33.0)
	arrays[Mesh.ARRAY_VERTEX] = at
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
