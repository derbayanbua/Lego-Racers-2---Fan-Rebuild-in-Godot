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
	print("WORLD_LIGHT checks=%d failures=%d" % [_checks, _failed])
	quit(1 if _failed > 0 else 0)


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
