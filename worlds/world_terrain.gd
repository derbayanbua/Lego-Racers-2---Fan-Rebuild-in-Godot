# Terrain of a further world (Arctic, Mars, Dino, Car Craze) from
# world-terrains-v1/<id>: stored TDF heights, original terrain textures and the
# per-patch texture slots/weights. Same rules as the Sandy Island path
# (sandy_source_region.gd + island_terrain_material.gd), generalised:
#  - vertex = ((sample - 256) * scale.xz + translation.xz, u16 * scale.y +
#    translation.y), formula and values from the bundle manifest "transform";
#  - texture binding: local material index L -> TEXTURE<L+1> (REA
#    FUN_004c84c0, export report), slots per patch in record-slots.json;
#  - per point blend weights: u16 at point +6, four 4-bit weights
#    (FUN_004cb780, same TDF format as Sandy).
# Slot blend BELEGT (FUN_004ea690, manifest render_rule): slot 0 opaque,
# slots 1..3 alpha-blended in order with nibble*16/255, not normalised; +Y up.
# The picture runs over a patch (16 samples) as the record says (manifest
# uv_range). Light: shared/world_light.gd.
# Rebuild assumption (as for Sandy): regular-grid triangulation.
extends Node3D

const WorldCache = preload("res://assets/world_cache_root.gd")
const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const LH = preload("res://shared/lh_to_godot.gd")
const RECORDS := 32
const POINTS := 17
const GRID := 513

const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, shadows_disabled;
//LIGHT
uniform sampler2DArray surfaces : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slots : filter_nearest;
uniform sampler2D weights : filter_linear;
uniform vec2 sample_scale = vec2(2.0, 2.0);
uniform vec2 origin_xz = vec2(0.0, 0.0);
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
	grid = (vec2(VERTEX.x, -VERTEX.z) - origin_xz) / sample_scale + vec2(grid_center);
	height_grid = VERTEX.y / sample_scale.x;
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
	col = (total > 0.5 ? col : vec3(0.5, 0.5, 0.5)) * lit;
	ALBEDO = OUTPUT_IS_SRGB ? col : lr2_linear(col);
}"""

var terrain_id: String = ""
var bounds: AABB
var textured: bool = false
var topology_proven: bool = false
var hole_cells: int = 0
var _heights: PackedFloat32Array
var _uv_repeat: float = 16.0 # samples per picture
var _scale := Vector3.ONE
var _translation := Vector3.ZERO
var _slot_numbers: Array = [] # per record: texture numbers of its slots
var _slot_weights := PackedInt32Array() # per record and point: four 4-bit weights
var _friction := PackedFloat32Array() # per texture number - 1


# Returns {ok, error, bounds, vertices, textured, surfaces}.
func load_terrain(id: String) -> Dictionary:
	terrain_id = id
	var resolved: Dictionary = WorldCache.resolve_world_terrain_bundle(id)
	if not resolved.get("ok", false):
		return _fail(str(resolved.get("error", "")))
	var root: String = resolved.root
	var manifest = JSON.parse_string(FileAccess.get_file_as_string(resolved.manifest_path))
	if not manifest is Dictionary or manifest.get("status") != "ORIGINAL_STORED_HEIGHTS_PROVISIONAL_MESH":
		return _fail("Gelaende-Manifest ungueltig")
	var range_of: Dictionary = manifest.get("uv_range", {})
	_uv_repeat = 16.0 / maxf(float(range_of.get("u1", 1)) - float(range_of.get("u0", 0)), 0.01)
	# Since 17.11.2026 13:06 the export proves the cell topology (manifest
	# cell_topology, Ghidra FUN_004c4200/FUN_004c3f40): diagonal (x,z)-(x+1,z+1)
	# and a hole flag (point byte +5 bit 0 -> no ground in that cell). Older
	# bundles without it keep the provisional grid without holes.
	var topology: Dictionary = manifest.get("cell_topology", {}) if manifest.get("cell_topology") is Dictionary else {}
	var proven: bool = bool(manifest.get("original_topology_verified", false)) and str(topology.get("diagonal", "")) == "(x,z)-(x+1,z+1)"
	if bool(manifest.get("original_topology_verified", false)) and not proven:
		return _fail("Unbekannte Zelltopologie")
	var grid: Dictionary = manifest.get("grid", {})
	if int(grid.get("width", 0)) != GRID or int(grid.get("depth", 0)) != GRID:
		return _fail("Gelaenderaster ist nicht 513x513")
	var transform: Dictionary = manifest.get("transform", {})
	var s: Array = transform.get("scale", [])
	var t: Array = transform.get("translation", [])
	if s.size() != 3 or t.size() != 3 or transform.get("quaternion", []) != [0, 0, 0, 1] and transform.get("quaternion", []) != [0.0, 0.0, 0.0, 1.0]:
		return _fail("Gelaendetransformation fehlt")
	_scale = Vector3(float(s[0]), float(s[1]), float(s[2]))
	_translation = Vector3(float(t[0]), float(t[1]), float(t[2]))
	var heights_path: String = root + "terrain-heights.u16le"
	var declared_sha: String = ""
	for item in manifest.get("files", []):
		if item is Dictionary and str(item.get("name", "")) == "terrain-heights.u16le":
			declared_sha = str(item.get("sha256", ""))
	var raw: PackedByteArray = FileAccess.get_file_as_bytes(heights_path)
	if raw.size() != GRID * GRID * 2:
		return _fail("Hoehendaten unvollstaendig")
	if not declared_sha.is_empty() and FileAccess.get_sha256(heights_path) != declared_sha:
		return _fail("Hoehendaten-Pruefsumme weicht ab")
	var vertices := PackedVector3Array()
	vertices.resize(GRID * GRID)
	_heights.resize(GRID * GRID)
	for i: int in range(GRID * GRID):
		if i % GRID == 0:
			preload("res://ui/loading_screen.gd").tick()
		var y: float = raw.decode_u16(i * 2) * _scale.y + _translation.y
		_heights[i] = y
		vertices[i] = Vector3((i % GRID - 256.0) * _scale.x + _translation.x, y, (i / GRID - 256.0) * _scale.z + _translation.z)
	bounds = AABB(vertices[0], Vector3.ZERO)
	for v: Vector3 in vertices:
		bounds = bounds.expand(v)
	var declared: Dictionary = manifest.get("preview_aabb", {})
	if declared.has("min") and declared.has("max"):
		var lo: Array = declared.min
		var hi: Array = declared.max
		if bounds.position.distance_to(Vector3(lo[0], lo[1], lo[2])) > 0.01 or bounds.end.distance_to(Vector3(hi[0], hi[1], hi[2])) > 0.01:
			return _fail("Gelaendegrenzen weichen vom Manifest ab")
	var normals := PackedVector3Array()
	normals.resize(GRID * GRID)
	for z: int in range(GRID):
		preload("res://ui/loading_screen.gd").tick()
		for x: int in range(GRID):
			var hl: float = _heights[z * GRID + maxi(x - 1, 0)]
			var hr: float = _heights[z * GRID + mini(x + 1, GRID - 1)]
			var hd: float = _heights[maxi(z - 1, 0) * GRID + x]
			var hu: float = _heights[mini(z + 1, GRID - 1) * GRID + x]
			normals[z * GRID + x] = Vector3((hl - hr) / (2.0 * _scale.x), 1.0, (hd - hu) / (2.0 * _scale.z)).normalized()
	var holes := PackedByteArray()
	if proven:
		var read: Dictionary = read_holes(root)
		if not read.get("ok", false):
			return _fail(str(read.error))
		holes = read.holes
	var indices := PackedInt32Array()
	indices.resize((GRID - 1) * (GRID - 1) * 6)
	var at: int = 0
	hole_cells = 0
	for z: int in range(GRID - 1):
		preload("res://ui/loading_screen.gd").tick()
		for x: int in range(GRID - 1):
			var a: int = z * GRID + x
			if proven:
				if holes[z * GRID + x] != 0:
					hole_cells += 1
					continue
				# Original triangles (x,z),(x,z+1),(x+1,z+1) and (x,z),(x+1,z+1),(x+1,z),
				# emitted in Godot's clockwise top-face order.
				indices[at] = a; indices[at + 1] = a + GRID + 1; indices[at + 2] = a + GRID
				indices[at + 3] = a; indices[at + 4] = a + 1; indices[at + 5] = a + GRID + 1
			else:
				# Provisional layout and winding as the Sandy mesh-data.
				indices[at] = a; indices[at + 1] = a + 1; indices[at + 2] = a + GRID
				indices[at + 3] = a + 1; indices[at + 4] = a + GRID + 1; indices[at + 5] = a + GRID
			at += 6
	indices.resize(at)
	topology_proven = proven
	# Built and validated in raw (left-handed) bundle space; the scene gets
	# Godot axes once: z -> -z, triangle order reversed (shared/lh_to_godot.gd).
	vertices = LH.points(vertices)
	normals = LH.points(normals)
	indices = LH.reverse_triangles(indices)
	bounds = AABB(Vector3(bounds.position.x, bounds.position.y, -bounds.end.z), bounds.size)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var instance := MeshInstance3D.new()
	instance.name = "WorldTerrainMesh"
	instance.mesh = mesh
	var built: Dictionary = _build_material(root, manifest)
	if built.get("ok", false):
		instance.material_override = built.material
		textured = true
		preload("res://worlds/ground_cover.gd").add(self, built.material, holes)
	else:
		push_warning("Gelaendetexturen %s: %s" % [id, str(built.get("error", ""))])
		var plain := StandardMaterial3D.new()
		plain.albedo_color = Color(0.55, 0.5, 0.45)
		instance.material_override = plain
	add_child(instance)
	var faces := PackedVector3Array()
	faces.resize(indices.size())
	for k: int in range(indices.size()):
		if k % 4096 == 0:
			preload("res://ui/loading_screen.gd").tick()
		faces[k] = vertices[indices[k]]
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	body.name = "WorldTerrainCollision"
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	add_child(body)
	return {"ok": true, "error": "", "bounds": bounds, "vertices": vertices.size(), "textured": textured,
		"surfaces": int(built.get("surfaces", 0)), "terrain": id, "external_cache": resolved.external,
		"topology_proven": topology_proven, "hole_cells": hole_cells}


# Hole flag per grid point (= cell with that point as (x,z) corner), from the
# 17x17 point records: record index column*32+row, column = x/16, row = z/16.
static func read_holes(root: String) -> Dictionary:
	var holes := PackedByteArray()
	holes.resize(GRID * GRID)
	for column: int in range(RECORDS):
		preload("res://ui/loading_screen.gd").tick()
		for row: int in range(RECORDS):
			var bytes := FileAccess.get_file_as_bytes(root + "terrain-record-%d-points8.bin" % (column * RECORDS + row))
			if bytes.size() != POINTS * POINTS * 8:
				return {"ok": false, "error": "Punktsatz %d ungueltig" % (column * RECORDS + row)}
			for lz: int in range(POINTS):
				for lx: int in range(POINTS):
					if bytes[(lz * POINTS + lx) * 8 + 5] & 1:
						holes[(row * 16 + lz) * GRID + column * 16 + lx] = 1
	return {"ok": true, "holes": holes}


# Terrain height under (x, z) by bilinear lookup in the stored grid, or NAN
# outside. Used by the verify suite to place start/AI points against it.
# (x, z) are Godot axes; the stored grid is raw, raw z = -z.
func height_at(x: float, z: float) -> float:
	var gx: float = (x - _translation.x) / _scale.x + 256.0
	var gz: float = (-z - _translation.z) / _scale.z + 256.0
	if gx < 0.0 or gz < 0.0 or gx > GRID - 1 or gz > GRID - 1:
		return NAN
	var x0: int = mini(int(gx), GRID - 2)
	var z0: int = mini(int(gz), GRID - 2)
	var fx: float = gx - x0
	var fz: float = gz - z0
	var a: float = lerpf(_heights[z0 * GRID + x0], _heights[z0 * GRID + x0 + 1], fx)
	var b: float = lerpf(_heights[(z0 + 1) * GRID + x0], _heights[(z0 + 1) * GRID + x0 + 1], fx)
	return lerpf(a, b, fz)


# Surface friction: the terrain record (cLegoTerrain, payload 292) names a
# surface per texture, the surface manager its friction. Only Arctic has values
# other than 1.0 (snow 0.7), so elsewhere nothing is looked up.
func read_friction(records: Array) -> void:
	var slippery: Dictionary = preload("res://worlds/world_scenery.gd").read_friction(records)
	var terrains: Array = records.filter(func(r): return str(r["class"]) == "cLegoTerrain")
	if slippery.is_empty() or terrains.size() != 1 or _slot_weights.is_empty():
		return
	var b: PackedByteArray = Marshalls.base64_to_raw(str(terrains[0].payload_base64))
	_friction.resize(16)
	for i: int in range(16):
		_friction[i] = float(slippery.get(b.decode_u32(292 + i * 4), 1.0))
	$WorldTerrainCollision.set_meta(&"lr2_friction", friction_at)


# Mean of the surfaces around a point, weighted with their 4-bit weights
# (FUN_004C4D30 picks the points, FUN_004CB780 mixes).
func friction_at(at: Vector3) -> float:
	var gx: int = clampi(floori((at.x - _translation.x) / _scale.x + 256.0), 0, GRID - 2)
	var gz: int = clampi(floori((-at.z - _translation.z) / _scale.z + 256.0), 0, GRID - 2)
	var total: float = 0.0
	var sum: float = 0.0
	for z: int in [gz, gz + 1]:
		for x: int in [gx, gx + 1]:
			var record: int = mini(x / 16, RECORDS - 1) * RECORDS + mini(z / 16, RECORDS - 1)
			var local: int = (z - mini(z / 16, RECORDS - 1) * 16) * POINTS + x - mini(x / 16, RECORDS - 1) * 16
			var word: int = _slot_weights[record * POINTS * POINTS + local]
			for number: int in _slot_numbers[record]:
				total += word & 15
				sum += (word & 15) * _friction[clampi(number - 1, 0, 15)]
				word >>= 4
	return sum / total if total > 0.0 else 1.0


func _build_material(root: String, manifest: Dictionary) -> Dictionary:
	var slot_data = JSON.parse_string(FileAccess.get_file_as_string(root + "record-slots.json"))
	if not slot_data is Dictionary or int(slot_data.get("record_count", 0)) != RECORDS * RECORDS:
		return {"ok": false, "error": "record-slots.json ungueltig"}
	var textures: Dictionary = manifest.get("textures", {})
	var numbers: Array = []
	for key in textures.keys():
		numbers.append(int(key))
	numbers.sort()
	if numbers.is_empty():
		return {"ok": false, "error": "keine Texturen"}
	var layer_of := {}
	var images: Array[Image] = []
	for n: int in numbers:
		preload("res://ui/loading_screen.gd").tick()
		var img := Image.load_from_file(root + str(textures[str(n)].file))
		if img == null or img.is_empty():
			return {"ok": false, "error": "Textur %d fehlt" % n}
		img.convert(Image.FORMAT_RGBA8)
		if not images.is_empty() and img.get_size() != images[0].get_size():
			img.resize(images[0].get_width(), images[0].get_height(), Image.INTERPOLATE_BILINEAR)
		img.generate_mipmaps()
		layer_of[n] = images.size()
		images.append(img)
	var array := Texture2DArray.new()
	if array.create_from_images(images) != OK:
		return {"ok": false, "error": "Texturarray"}
	_slot_numbers.resize(RECORDS * RECORDS)
	_slot_weights.resize(RECORDS * RECORDS * POINTS * POINTS)
	var slot_img := Image.create(RECORDS, RECORDS, false, Image.FORMAT_RGBA8)
	var weight_img := Image.create(RECORDS * POINTS, RECORDS * POINTS, false, Image.FORMAT_RGBA8)
	for record: Dictionary in slot_data.records:
		var index: int = int(record.index)
		var column: int = index / RECORDS
		var row: int = index % RECORDS
		var c := [255, 255, 255, 255]
		var slots: Array = record.get("slots", [])
		for i: int in range(mini(slots.size(), 4)):
			var entry = slots[i]
			var number: int = int(entry[0]) if entry is Array else int(entry)
			if not layer_of.has(number):
				return {"ok": false, "error": "Patch %d verweist auf fehlende Textur %d" % [index, number]}
			c[i] = int(layer_of[number])
		_slot_numbers[index] = slots.slice(0, 4).map(func(e): return int(e[0]) if e is Array else int(e))
		slot_img.set_pixel(column, row, Color8(c[0], c[1], c[2], c[3]))
		var bytes := FileAccess.get_file_as_bytes(root + "terrain-record-%d-points8.bin" % index)
		if bytes.size() != POINTS * POINTS * 8:
			return {"ok": false, "error": "Punktsatz %d ungueltig" % index}
		for z: int in range(POINTS):
			preload("res://ui/loading_screen.gd").tick()
			for x: int in range(POINTS):
				var word := bytes.decode_u16((z * POINTS + x) * 8 + 6)
				_slot_weights[index * POINTS * POINTS + z * POINTS + x] = word
				weight_img.set_pixel(column * POINTS + x, row * POINTS + z, Color8(
					(word & 15) * 17, ((word >> 4) & 15) * 17, ((word >> 8) & 15) * 17, ((word >> 12) & 15) * 17))
	var shader := Shader.new()
	shader.code = preload("res://shared/world_look.gd").ground_shader(SHADER_CODE)
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("surfaces", array)
	material.set_shader_parameter("slots", ImageTexture.create_from_image(slot_img))
	material.set_shader_parameter("weights", ImageTexture.create_from_image(weight_img))
	material.set_shader_parameter("sample_scale", Vector2(_scale.x, _scale.z))
	material.set_shader_parameter("origin_xz", Vector2(_translation.x, _translation.z))
	material.set_shader_parameter("uv_repeat", _uv_repeat)
	preload("res://shared/world_look.gd").ground_parts(material, images, _heights)
	GraphicsSettings.apply_to_terrain_material(material)
	return {"ok": true, "error": "", "material": material, "surfaces": images.size()}


func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}
