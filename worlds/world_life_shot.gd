# Pictures of the original water, animals, mechs and lights for looking at them:
# work/life-<world>-<what>.png. Argument: one world, or nothing for all.
extends SceneTree

const WorldLife = preload("res://worlds/world_life.gd")
const WorldWater = preload("res://worlds/world_water.gd")
const LH = preload("res://shared/lh_to_godot.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
var out: String = ProjectSettings.globalize_path("res://work/")


func _initialize() -> void: call_deferred("run")


func run() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	var only: String = "" if OS.get_cmdline_user_args().is_empty() else OS.get_cmdline_user_args()[0]
	for world: String in ["sandy", "arctic", "dino", "mars", "carcraze"]:
		if only.is_empty() or only == world:
			await _world(world)
	print("WORLD_LIFE_SHOTS_OK")
	quit(0)


func _world(world: String) -> void:
	root.set_meta(&"lr2_race_config", {"humans": 1, "ai": 0, "laps": 1, "track": 1, "world": world})
	var race = load("res://gameplay/original_track_race.tscn" if world == "sandy" else "res://gameplay/world_track_race.tscn").instantiate()
	root.add_child(race)
	for _i: int in range(4000):
		if race.ready_for_race:
			break
		await process_frame
	race.set_physics_process(false)
	race.set_process(false)
	# Own copies as long as the race does not bring them.
	var bundle: Dictionary = WorldCache._resolve_bundle("world-objects-v1/" + world)
	var records: Array = race.read_records(str(bundle.root))
	var objects: Dictionary = LH.load_objects(str(bundle.root) + "objects.json")
	var water = race.region.get_node_or_null("WorldWater")
	if water == null:
		water = WorldWater.new()
		race.region.add_child(water)
		water.build(records, objects, race.explore_layers, race.region)
	var life = race.region.get_node_or_null("WorldLife")
	if life == null:
		life = WorldLife.new()
		race.region.add_child(life)
		life.build(records, objects, race.explore_layers, race)
	var camera := Camera3D.new()
	camera.far = 2000.0
	root.add_child(camera)
	var shots: Array = [] # [name, focus, distance]
	for i: int in range(water.sheets.size()):
		shots.append(["sheet%d" % i, water.sheets[i].node.global_position, 45.0])
	for i: int in range(water.falls.size()):
		if water.falls[i].has("spray"):
			shots.append(["fall%d" % i, water.falls[i].spray.custom_aabb.get_center(), 40.0])
	for i: int in range(water.courses.size()):
		shots.append(["river%d" % i, water.courses[i].global_transform * water.courses[i].mesh.get_aabb().get_center(), 90.0])
	if water.sea != null:
		shots.append(["sea", Vector3(480.0, water.sea_level, 480.0), 160.0])
	for i: int in range(life.walkers.size()):
		shots.append(["figure%d" % i, life.walkers[i].node, 22.0])
	for i: int in range(mini(life.floaters.size(), 2)):
		shots.append(["light%d" % i, life.floaters[i].node, 18.0])
	for i: int in range(life.spots.size()):
		shots.append(["spot%d" % i, life.spots[i].node, 40.0])
	for shot: Array in shots:
		for _i: int in range(12): # let the water in view move
			var focus: Vector3 = shot[1].global_position if shot[1] is Node3D else shot[1]
			camera.look_at_from_position(focus + Vector3(0.6, 0.5, 0.6) * float(shot[2]), focus)
			camera.make_current()
			for view: Node in race.find_children("*", "SubViewport", true, false):
				if (view as SubViewport).get_camera_3d() != null:
					(view as SubViewport).get_camera_3d().global_transform = camera.global_transform
			await physics_frame
			await process_frame
		await RenderingServer.frame_post_draw
		var views: Array = race.find_children("*", "SubViewport", true, false)
		var image: Image = (views[0] if not views.is_empty() else root).get_texture().get_image()
		image.save_png(out + "life-%s-%s.png" % [world, shot[0]])
	camera.free()
	race.free()
