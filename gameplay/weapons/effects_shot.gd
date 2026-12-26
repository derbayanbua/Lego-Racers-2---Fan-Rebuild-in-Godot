# Pictures of every weapon effect for looking at them: work/check-*.png.
extends SceneTree

const Types = preload("res://gameplay/weapons/weapon_types.gd")
var out: String = ProjectSettings.globalize_path("res://work/")


func _initialize() -> void: call_deferred("run")


func run() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	root.set_meta(&"lr2_race_config", {"humans": 1, "ai": 1, "laps": 1, "track": 2, "weapon_seed": 1})
	var node = load("res://gameplay/original_track_race.tscn").instantiate()
	root.add_child(node)
	for _i: int in range(4000):
		if node.ready_for_race: break
		await process_frame
	for _i: int in range(600):
		await physics_frame
		if node.players[0].race.snapshot().phase == "racing": break
	node.set_physics_process(false)
	node.set_process(false)
	var w = node.weapons
	w.enable_input = false
	var car0 = node.players[0].vehicle
	var car1 = node.players[1].vehicle
	var spawn: Transform3D = node.players[0].spawn
	var heading: float = spawn.basis.get_euler().y
	var forward: Vector3 = (-spawn.basis.z * Vector3(1, 0, 1)).normalized()
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.far = 600.0
	# type, unused, hold, camera behind/side/up, seconds of the pictures
	var only: String = "" if OS.get_cmdline_user_args().is_empty() else OS.get_cmdline_user_args()[0]
	for shot: Array in [["pickup", 0, false, 0.0, Vector3(5, 2, 2), [0.1, 1.2]], ["nemesis", 1, false, 2.5, Vector3(14, 8, 5), [3.0, 7.0, 12.0]],
			["slick", 8, false, 0.0, Vector3(9, 0, 5), [0.2, 18.0]], ["ice", 9, false, 0.0, Vector3(16, 4, 7), [0.2, 2.0, 6.5]], ["shockwave", 2, false, 0.0, Vector3(16, 4, 6), [1.0, 2.0, 3.1, 3.8, 5.0]],
			["bloodhound", 3, false, 0.0, Vector3(6, 6, 2.5), [0.3, 1.3]], ["bloodhound_hit", 3, false, 0.0, Vector3(9, 5, 4), [0.1, 0.6, 1.6]],
			["corkscrew", 4, false, 0.0, Vector3(5, 6, 2.5), [0.2, 0.6]], ["corkscrew_hit", 4, false, 0.0, Vector3(16, 9, 8), [0.1, 0.5, 1.6]],
			["slizer", 5, false, 0.0, Vector3(5, 6, 4), [0.3, 0.7]], ["slizer_hit", 5, false, 0.0, Vector3(9, 5, 4), [0.1, 0.6]],
			["thunder_charge", 6, false, 9.0, Vector3(8, 4, 3), [0.3, 2.0]], ["thunder_blast", 6, false, 0.2, Vector3(22, 8, 8), [0.3, 0.6, 1.0]],
			["stealth", 7, false, 0.0, Vector3(8, 4, 3), [0.5, 1.0, 5.0]], ["shield", -1, false, 0.0, Vector3(8, 4, 3), [0.03, 0.1, 2.4]]]:
		if only != "" and not str(shot[0]).begins_with(only): continue
		w.reset()
		await process_frame
		car0.reset_motion(spawn.origin, heading)
		car1.reset_motion(spawn.origin + forward * (60.0 if str(shot[0]) in ["bloodhound", "corkscrew", "slizer"] else 8.0), heading)
		for pickup: Dictionary in w.pickups: pickup.respawn = 1000.0 if shot[0] != "pickup" else 0.0
		var hit: bool = str(shot[0]).ends_with("_hit")
		if hit:
			w._spawn({"type": shot[1], "owner": 0, "mode": "missile", "position": car0.global_position, "velocity": forward, "speed": 1.0, "target": -1, "life": 0.001})
		elif shot[1] > 7:
			w._spawn({"type": shot[1], "owner": 0, "mode": "slick" if shot[1] == 8 else "ice", "position": car0.global_position + forward * 8.0, "life": 20.0, "age": 0.0, "size": 0.0, "broken": false})
		elif shot[1] == -1:
			car1.set_meta(&"lr2_shield", 1)
			w._hit(1, Types.SLIZER, 0)
		elif shot[1] > 0:
			w.give(0, shot[1])
			w.set_buttons(0, true)
		var done: int = 0
		for at: float in shot[5]:
			while done < int(at * 60.0):
				if done == int(float(shot[3]) * 60.0): w.set_buttons(0, false)
				w.tick(1.0 / 60.0)
				done += 1
			var focus: Vector3 = car0.global_position
			if shot[1] == 1 and not shot[2] and not w.effects.is_empty(): focus = w.effects[0].position + Vector3.UP * 1.5
			elif shot[1] == -1: focus = car1.global_position
			elif shot[1] == 0:
				var best: Dictionary = w.pickups[0]
				for p: Dictionary in w.pickups:
					if p.position.distance_to(spawn.origin) < best.position.distance_to(spawn.origin): best = p
				focus = best.position + Vector3.UP * 0.5
			elif not w.effects.is_empty(): focus = w.effects[0].position
			var v: Vector3 = shot[4]
			camera.look_at_from_position(focus - forward * v.x + forward.cross(Vector3.UP) * v.y * 0.6 + Vector3.UP * v.z, focus)
			camera.make_current()
			node.visible = true
			for layer: Node in node.find_children("*", "SubViewport", true, false):
				(layer as SubViewport).get_camera_3d().global_transform = camera.global_transform
			await process_frame
			await RenderingServer.frame_post_draw
			var views: Array = node.find_children("*", "SubViewport", true, false)
			var image: Image = (views[0] if not views.is_empty() else root).get_texture().get_image()
			image.save_png(out + "check-%s-%.1f.png" % [shot[0], at])
	print("WEAPON_SHOTS_TESTS_OK")
	quit(0)
