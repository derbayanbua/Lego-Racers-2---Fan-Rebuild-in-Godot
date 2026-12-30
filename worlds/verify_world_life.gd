# Water and living things of the original worlds (worlds/world_water.gd,
# worlds/world_life.gd): every record of every world is built, and the decoded
# rules hold: sea heights, water field, falls, spline riders, footsteps, quake.
extends SceneTree

const WorldCache = preload("res://assets/world_cache_root.gd")
const LH = preload("res://shared/lh_to_godot.gd")
const WorldCatalog = preload("res://worlds/world_catalog.gd")
const WorldScenery = preload("res://worlds/world_scenery.gd")
const WorldObjects = preload("res://worlds/island_world_objects.gd")
const WorldLife = preload("res://worlds/world_life.gd")
const WorldWater = preload("res://worlds/world_water.gd")
const SEA := {"sandy": 18.632, "arctic": 36.257, "dino": 6.254}

var checks: int = 0
var failures: Array = []


class FakeSounds:
	extends RefCounted
	var played: Array = []

	func play(file: String, _at: Vector3, _volume: float = 1.0) -> void:
		played.append(file)


class FakeRace:
	extends Node
	var players: Array = []
	var mobiles = null
	var source_gravity: float = 20.0
	var sounds = FakeSounds.new()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _count(records: Array, classes: Array) -> int:
	return records.filter(func(r): return str(r["class"]) in classes).size()


func _initialize() -> void:
	WorldObjects.occlusion_enabled = false
	WorldObjects.layer_filter = null
	WorldScenery.layer_filter = null
	for world: String in ["sandy", "arctic", "dino", "mars", "carcraze"]:
		await _world(world)
	print("WORLD_LIFE_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)


func _world(world: String) -> void:
	var began: int = Time.get_ticks_msec()
	var bundle: Dictionary = WorldCache._resolve_bundle("world-objects-v1/" + world)
	var records: Array = JSON.parse_string(FileAccess.get_file_as_string(str(bundle.root) + "records.json")).records
	var objects: Dictionary = LH.load_objects(str(bundle.root) + "objects.json")
	var race := FakeRace.new()
	root.add_child(race)
	var region
	if world == "sandy":
		region = preload("res://worlds/sandy_source_region.gd").new()
		_check(region.load_region(region.ISLAND_BASE).get("ok", false), "sandy terrain")
		race.add_child(region)
		WorldObjects.build(region)
	else:
		region = preload("res://worlds/world_terrain.gd").new()
		_check(region.load_terrain(str(WorldCatalog.info(world).terrain[1])).get("ok", false), world + " terrain")
		race.add_child(region)
		WorldScenery.build(region, objects, "", Vector3.ZERO, 0.0, records.filter(func(r): return str(r["class"]) == "cWaterFall"))
	var water = WorldWater.new()
	region.add_child(water)
	water.build(records, objects, null, region)
	var life = WorldLife.new()
	region.add_child(life)
	life.build(records, objects, null, race)
	_check(water.sheets.size() == _count(records, ["cWaterSheet"]), "%s: sheets %d" % [world, water.sheets.size()])
	_check(water.courses.size() == _count(records, ["cWaterCourse"]), "%s: rivers %d" % [world, water.courses.size()])
	_check(water.falls.size() == _count(records, ["cWaterFall"]), "%s: falls %d, without object %s" % [world, water.falls.size(), str(water.unresolved)])
	_check(water.falls.all(func(f): return not f.materials.is_empty() and f.has("spray")), world + ": falls run and spray")
	_check(life.walkers.size() == _count(records, ["cSkeleton", "cLegoStomperMech"]), "%s: figures %d" % [world, life.walkers.size()])
	_check(life.floaters.size() == _count(records, ["cThrusterMobile"]), "%s: floating lights %d" % [world, life.floaters.size()])
	_check(life.nodes.size() == _count(records, ["cSkeleton", "cLegoStomperMech", "cThrusterMobile", "cModelAndSpotLight", "cWheel"]), world + ": every record has its node")
	_check(life.problems.is_empty(), "%s: %s" % [world, str(life.problems)])
	var shores: Array = water.sheets.map(func(s): return s.node) + water.courses + ([water.sea] if water.sea != null else [])
	shores = shores.filter(func(n): return n.material_override.get_shader_parameter("shore") != null)
	for node: MeshInstance3D in shores: # the ground picture lies where the ground is
		var m: ShaderMaterial = node.material_override
		var points: PackedVector3Array = WorldWater._terrain_points(region)
		var spot: Vector3 = points[200 * 513 + 77]
		var g: Vector2 = (Vector2(spot.x, spot.z) - m.get_shader_parameter("land_from")) / m.get_shader_parameter("land_size") * 512.0
		_check(g.distance_to(Vector2(77, 200)) < 0.01 and absf(m.get_shader_parameter("land").get_image().get_pixel(77, 200).r - spot.y) < 0.001 and not m.shader.code.contains("LAVA"), "%s: ground below %s" % [world, node.name])
	print("SHORES ", world, " ", shores.map(func(n): return n.name))
	_check(water.sea == null or shores.has(water.sea) == WorldWater.GraphicsSettings.improved(), world + ": the sea has a shore")
	if SEA.has(world):
		_check(absf(water.sea_level - SEA[world]) < 0.01 and water.sea != null, "%s: sea at %.3f" % [world, water.sea_level])
	else:
		_check(is_nan(water.sea_level), world + ": no sea")
	if not water.sheets.is_empty():
		_sheet(water.sheets[0], world)
	if not life.walkers.is_empty():
		_figures(life, race, world)
	if world == "carcraze":
		_lights(life)
	for _i: int in range(3): # the nodes' own processing
		await physics_frame
	print("WORLD_LIFE %s sheets=%d falls=%d rivers=%d sea=%s figures=%d lights=%d spots=%d %d ms" % [world, water.sheets.size(),
		water.falls.size(), water.courses.size(), str(water.sea_level), life.walkers.size(), life.floaters.size(), life.spots.size(), Time.get_ticks_msec() - began])
	race.free()


# Droplets move the water, the mean level stays, the waves die down.
func _sheet(sheet, world: String) -> void:
	for _i: int in range(sheet.every * 2 + 5):
		sheet.step()
	var sum: float = 0.0
	var top: float = 0.0
	for h: float in sheet.heights:
		sum += h
		top = maxf(top, absf(h))
	_check(top > 0.0 and top < 2.0 and absf(sum / sheet.heights.size()) < 0.001, "%s: waves %.4f" % [world, top])


func _figures(life, race: FakeRace, world: String) -> void:
	var riders: Array = life.walkers.filter(func(w): return w.path != null)
	var standing: Array = life.walkers.filter(func(w): return w.path == null)
	var before: Array = riders.map(func(w): return w.node.position)
	var stood: Array = standing.map(func(w): return w.node.transform)
	var bones: Skeleton3D = (riders + standing)[0].node.find_children("*", "Skeleton3D", true, false)[0]
	var pose: Array = range(bones.get_bone_count()).map(func(i): return bones.get_bone_pose(i))
	race.sounds.played.clear()
	var shaken: float = 0.0
	for _i: int in range(150):
		life.step(1.0 / 60.0)
		if not life.quakes.is_empty():
			shaken = maxf(shaken, life.shake_at(life.quakes[0].at).length())
			_check(life.shake_at(Vector3.UP * 5000.0) == Vector3.ZERO, world + ": quakes end after 45 units")
	if not riders.is_empty():
		_check(range(bones.get_bone_count()).any(func(i): return not bones.get_bone_pose(i).is_equal_approx(pose[i])), world + ": figures move their limbs")
	for i: int in range(riders.size()):
		_check(riders[i].node.position.distance_to(before[i]) > 0.5, "%s: %d moves along its spline" % [world, i])
	for i: int in range(standing.size()):
		_check(standing[i].node.transform.is_equal_approx(stood[i]), "%s: %d stays" % [world, i])
	var stompers: Array = life.walkers.filter(func(w): return not w.marks.is_empty())
	_check(stompers.is_empty() == race.sounds.played.is_empty(), "%s: footsteps %d" % [world, race.sounds.played.size()])
	_check(stompers.is_empty() or shaken > 0.0 and shaken < 5.0, "%s: quake %.3f" % [world, shaken])
	if world == "mars":
		# Hop at 16/30 s, landing at 1 s, a round of 20 frames at 15 per second.
		var hopper = life.walkers.filter(func(w): return w.marks.size() == 2 and w.marks[0][0] == 16)[0]
		hopper.time = 0.0
		hopper._round = 0
		hopper._next = 0
		var heard: Array = []
		for i: int in range(161):
			for mark: Array in hopper.step(1.0 / 60.0):
				heard.append([i + 1, mark[2]])
		_check(heard.size() == 4 and absi(heard[0][0] - 32) <= 1 and absi(heard[1][0] - 60) <= 1 and absi(heard[2][0] - 112) <= 1, "hopper: " + str(heard))
	if world == "dino":
		_check(stompers.size() == 6 and stompers.all(func(w): return not w.solid.is_empty()), "dinosaurs are solid")
		_check(stompers[0].solid[0].has_meta(&"lr2_motion"), "and carry their motion")


func _lights(life) -> void:
	var first: Dictionary = life.floaters[0]
	_check(first.node.has_node("Flames") and first.node.get_node("Flames").multimesh.instance_count == 35, "two flames, two glows, a flare")
	_check(life.spots.size() == 4, "moving spotlights %d" % life.spots.size())
	for spot: Dictionary in life.spots:
		var before: Vector3 = -spot.node.basis.z
		life._step_spot(spot, 1.0)
		var aim: Vector3 = (spot.path.position_at(spot.distance) - spot.node.position).normalized()
		_check((-spot.node.basis.z).distance_to(aim) < 0.001 and aim.distance_to(before) > 0.01, "spotlight follows its spline")
