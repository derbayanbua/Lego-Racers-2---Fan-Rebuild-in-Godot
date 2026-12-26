# Original kill spheres/boxes per world load, and no race start position lies
# inside one (otherwise cars would be reset at the start: a layout check).
extends SceneTree

const KV = preload("res://worlds/kill_volumes.gd")
const LH = preload("res://shared/lh_to_godot.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	for world: String in ["sandy", "arctic", "dino", "mars", "carcraze"]:
		var bundle: Dictionary = WorldCache._resolve_bundle("world-objects-v1/" + world)
		var data = LH.load_objects(str(bundle.root) + "objects.json")
		var bad: int = 0
		var total: int = 0
		for e: Dictionary in data.get("start_positions", []):
			var t = e.get("track")
			if typeof(t) != TYPE_INT and typeof(t) != TYPE_FLOAT:
				continue
			total += 1
			var kv = KV.new()
			var r: Dictionary = kv.load_world(world, "Track %d" % int(t))
			if not r.get("ok", false):
				bad += 1000
			var p: Array = e.position
			if kv.inside(Vector3(float(p[0]), float(p[1]), float(p[2]))):
				bad += 1
		var any = KV.new()
		var ar: Dictionary = any.load_world(world, "Track 1")
		print("KILL %s %s" % [world, str(ar)])
		_check(ar.get("ok", false) and int(ar.spheres) + int(ar.boxes) > 0, "%s: boundaries loaded" % world)
		_check(total > 0 and bad == 0, "%s: no start place inside a boundary (%d/%d)" % [world, bad, total])
	print("KILL_VOLUMES_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
