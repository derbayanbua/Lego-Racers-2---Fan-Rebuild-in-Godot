# Hidden things of a world in the adventure: the three golden bricks and the
# bonus vortices, active by the original layers of the running configuration
# ("Explore", "Foyer").
# Original (values only):
#  - a brick's number is the last character of its name (1..3); it is there
#    until its bit world*3 + n is set (FUN_004111B0, FUN_00411260);
#  - a vortex carries its place (0/1) in the last field of its record. While
#    exploring both are open: the first one entered becomes the easy game, the
#    other place the hard one. In the foyer a vortex shows once the place was
#    found out there (FUN_004112B0, FUN_004113E0).
#  - both are taken by contact; the vortex model is only its (unseen) contact
#    box, what shows is the whirl (weapon_effects.gd);
#  - a brick stands still; six shards circle it, 1.3 out and 1.5 up, tilted by
#    30 degrees, 40 turns a minute, bobbing 0.2 at 4 pi/s, 4 rad apart
#    (0043B550, 0043B980, 0043BCE0).
# The contact boxes are the COLD boxes of the models.
extends Node3D

const WorldCache = preload("res://assets/world_cache_root.gd")
const LH = preload("res://shared/lh_to_godot.gd")
const GameProgress = preload("res://progression/game_progress.gd")
const BRICK_MODEL: String = "models/GAME_DATA/COMMON/MODELS/PICKUPS/GOLDEN_BRICK.gltf"
const WeaponEffects = preload("res://gameplay/weapons/weapon_effects.gd")
const WeaponManager = preload("res://gameplay/weapons/weapon_manager.gd")
const SHARD_MODEL: String = "models/GAME_DATA/COMMON/MODELS/PICKUPS/GBSHARD_0%d.gltf"
const BRICK_HALF := Vector3(0.84, 0.6, 0.84)
const VORTEX_HALF := Vector3(3.2, 1.92, 3.2)
const NOTE_SECONDS: float = 4.0 # line of this rebuild, "Classic" goes without

var bricks: Array = [] # {n, position, node}
var vortices: Array = [] # {place, position}
var world: int = 0
var note: String = ""
var _fx := WeaponEffects.new()
var _age: float = 0.0
var _note_left: float = 0.0


func setup(world_id: String, world_number: int, layers, foyer: bool) -> Dictionary:
	name = "Explore"
	world = world_number
	_fx.texture_source = WeaponManager.effect_texture
	add_child(_fx)
	var bundle: Dictionary = WorldCache._resolve_bundle("world-objects-v1/" + world_id)
	var data = JSON.parse_string(FileAccess.get_file_as_string(str(bundle.get("root", "")) + "records.json"))
	if not data is Dictionary:
		return {"ok": false, "error": "Weltobjekte %s nicht lesbar" % world_id}
	var progress = GameProgress.new()
	progress.load_file()
	for r: Dictionary in data.records:
		var cls: String = str(r.get("class", ""))
		if cls != "cGoldenBrick" and cls != "cBonusVortex" or layers != null and not layers.active(r):
			continue
		var at: Vector3 = LH.vec(r.transform.position)
		if cls == "cGoldenBrick":
			var n: int = str(r.name).right(1).to_int() - 1
			if n >= 0 and n <= 2 and not progress.has_bonus_item(world, n):
				var node: Node3D = _add(_model(BRICK_MODEL), at)
				_fx.brick_dust(node)
				var shards: Array = range(6).map(func(i: int) -> Node3D: return _model(SHARD_MODEL % (i % 2 + 1)))
				for shard: Node3D in shards:
					node.add_child(shard)
				bricks.append({"n": n, "position": at, "node": node, "shards": shards})
			continue
		var payload: PackedByteArray = Marshalls.base64_to_raw(str(r.payload_base64))
		var place: int = payload.decode_u32(payload.size() - 4)
		if foyer and not progress.vortex_found(world, place):
			continue
		vortices.append({"place": place, "position": at})
		var found: bool = progress.vortex_found(world, 0) or progress.vortex_found(world, 1)
		_fx.vortex(at, place if foyer else progress.vortex_variant(world, place) if found else -1)
	return {"ok": true, "error": ""}


# Collects what the car touches; returns the place of an entered vortex or -1.
func tick(delta: float, cars: Array) -> int:
	_fx.tick(delta)
	_age += delta
	_note_left -= delta
	if _note_left <= 0.0:
		note = ""
	for brick: Dictionary in bricks.duplicate():
		for i: int in range(6):
			var turn := Basis(Vector3.UP, TAU * i / 6.0 + _age * TAU * 40.0 / 60.0)
			brick.shards[i].transform = Transform3D(turn * Basis(Vector3.RIGHT, PI / 6.0),
				turn * Vector3(0, 0, 1.3) + Vector3.UP * (1.5 + 0.2 * sin(_age * 2.0 * TAU + 4.0 * i)))
		for car: Node3D in cars:
			if car.touches(brick.position, BRICK_HALF):
				_take(brick)
				break
	for v: Dictionary in vortices:
		for car: Node3D in cars:
			if car.touches(v.position + Vector3.DOWN * VORTEX_HALF.y, VORTEX_HALF):
				return int(v.place)
	return -1


func _take(brick: Dictionary) -> void:
	bricks.erase(brick)
	brick.node.queue_free()
	var progress = GameProgress.new()
	progress.load_file()
	progress.add_bonus_item(world, brick.n)
	progress.save()
	if not preload("res://shared/graphics_settings.gd").improved():
		return
	note = "Goldener Stein!  %d / 3" % range(3).filter(func(n): return progress.has_bonus_item(world, n)).size()
	_note_left = NOTE_SECONDS


func _add(node: Node3D, at: Vector3) -> Node3D:
	add_child(node)
	node.global_position = at
	return node


func _model(path: String) -> Node3D:
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	var model: Node3D = LH.load_gltf(str(models.root) + path) if models.get("ok", false) else null
	return model if model != null else Node3D.new()
