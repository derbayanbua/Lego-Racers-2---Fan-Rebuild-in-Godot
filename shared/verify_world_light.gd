# Checks the light of the original worlds as shared/world_light.gd reads it.
extends SceneTree

const WorldLight = preload("res://shared/world_light.gd")
const Layers = preload("res://worlds/world_layers.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")

var _failed: int = 0
var _checks: int = 0


func _init() -> void:
	for world: String in ["sandy", "arctic", "dino", "mars", "carcraze"]:
		var bundle: Dictionary = WorldCache._resolve_bundle("world-objects-v1/" + world)
		var records: Array = JSON.parse_string(FileAccess.get_file_as_string(str(bundle.root) + "records.json")).records
		for configuration: String in ["Explore", "Foyer", "Track 1", "Track 2", "Track 3", "Track 4", "Track 5", "Bonus"]:
			var layers = Layers.new()
			layers.load_world(world, configuration)
			# Sandy stores "all layers" for tracks it does not have.
			if not layers.configs.has(configuration.to_lower()) or int(layers.configs[configuration.to_lower()]) == 0xFFFFFFF:
				continue
			WorldLight.set_world(records, layers)
			var suns: int = WorldLight.lights.filter(func(l: Dictionary) -> bool: return l.kind == WorldLight.SUN).size()
			# The commonest brick, seen from above.
			var top: Vector3 = WorldLight.lit(Vector3.ONE * 0.38, Vector3.ONE * 0.5, Vector3.ZERO, Vector3.UP)
			var ground: Vector3 = WorldLight.lit(Vector3.ONE, Vector3.ONE, WorldLight.ground - WorldLight.ambient, Vector3.UP)
			print("LIGHT %s/%s suns=%d all=%d ambient=%s brick=%s ground=%s" % [world, configuration, suns, WorldLight.lights.size(), WorldLight.ambient, top, ground])
			if world == "arctic" and configuration == "Foyer": # indoors: lamps only
				_check(suns == 0 and WorldLight.lights.size() == 12, "arctic foyer has its lamps")
				continue
			_check(suns in range(1, 5), "%s/%s has %d suns" % [world, configuration, suns])
			_check(top[top.max_axis_index()] > 0.3 and ground[ground.max_axis_index()] > 0.3, "%s/%s is bright enough" % [world, configuration])
	_check(WorldLight.read([{"class": "cAmbientLight", "name": "", "payload_base64": Marshalls.raw_to_base64(_payload())}], null).ambient.is_equal_approx(Vector3(1.0, 0.0, 51.0 / 255.0)), "ambient colour is red, green, blue")
	var before: int = WorldLight.lights.size()
	WorldLight.lamp("test", Vector3.ZERO, Vector3.ONE, 5.0, Vector3(1.0, 0.0, 0.02))
	WorldLight.lamp("test", Vector3.ONE, Vector3.ONE, 5.0, Vector3(1.0, 0.0, 0.02))
	_check(WorldLight.lights.size() == before + 1, "a lamp exists once")
	WorldLight.lamp("test", Vector3.ZERO, Vector3.ZERO, 5.0, Vector3(1.0, 0.0, 0.02))
	_check(WorldLight.lights.size() == before, "a black lamp is gone")
	_ground()
	_water()
	print("WORLD_LIGHT checks=%d failures=%d" % [_checks, _failed])
	quit(1 if _failed > 0 else 0)


# The improved ground of every quality; Classic keeps the plain one.
func _ground() -> void:
	var settings = load("res://shared/graphics_settings.gd")
	var look = load("res://shared/world_look.gd")
	var before: Dictionary = settings._cached
	for style: int in [0, 1]:
		for quality: int in range(4):
			settings._cached = settings.sanitize({"style": style, "quality": quality})
			var fine: bool = style == 1 and quality >= 1
			for file: String in ["res://worlds/world_terrain.gd", "res://worlds/island_terrain_material.gd"]:
				var code: String = look.ground_shader(load(file).SHADER_CODE)
				_check(code.contains("lr2_piece") == fine and not code.contains("//LIGHT") and not code.contains("//DETAIL") and code.count("{") == code.count("}"), "ground shader style %d quality %d" % [style, quality])
			var material := ShaderMaterial.new()
			var grey := Image.create(8, 8, false, Image.FORMAT_RGBA8)
			grey.fill(Color(0.4, 0.4, 0.4))
			var heights := PackedFloat32Array()
			heights.resize(16)
			look.ground_parts(material, [grey] as Array[Image], heights)
			var means = material.get_shader_parameter("means")
			_check((means != null) == fine and (not fine or absf(means[0] - 0.4) < 0.01), "ground parts style %d quality %d" % [style, quality])
	settings._cached = before


# Shores from Medium on; Classic and lava keep the plain water, opaque water stays opaque.
func _water() -> void:
	var settings = load("res://shared/graphics_settings.gd")
	var look = load("res://shared/world_look.gd")
	var world_water = load("res://worlds/world_water.gd")
	var before: Dictionary = settings._cached
	for style: int in [0, 1]:
		for quality: int in range(4):
			settings._cached = settings.sanitize({"style": style, "quality": quality})
			var fine: bool = style == 1 and quality >= 1
			for alpha: String in ["", "ALPHA = opacity;"]:
				for plain: String in [world_water.SEA_CODE, world_water.SHEET_CODE.replace("//ALPHA", alpha), world_water.COURSE_CODE.replace("//ALPHA", alpha)]:
					var code: String = look.water(plain)
					var what: String = "water style %d quality %d" % [style, quality]
					_check(code.contains("land_from") == fine and (style == 1 or code == plain) and code.count("{") == code.count("}"), what)
					_check(not code.contains("//CONTACT") and not code.contains("//BEHIND") and code.contains("lr2_behind") == (code.contains("hint_depth_texture")), what + " complete")
					_check(code.contains("ALPHA = ") == plain.contains("ALPHA = ") and (plain.contains("ALPHA = ") or not code.contains("hint_depth_texture")), what + " opaque stays opaque")
					_check(not look.water(plain, "x/Lava.tga").contains("land_from"), what + " lava")
	settings._cached = before


func _payload() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(0x38)
	b[0x34] = 255
	b[0x36] = 51
	return b


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failed += 1
		print("FAIL ", what)
