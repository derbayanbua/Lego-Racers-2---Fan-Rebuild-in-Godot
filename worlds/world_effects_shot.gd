# Pictures of the sky, weather and other world effects for looking at them:
# own notes/effects-*.png. Needs a window, not --headless.
# Optional argument: only pictures whose name begins with it.
extends SceneTree

const Effects = preload("res://worlds/world_effects.gd")
const GameProgress = preload("res://progression/game_progress.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
# world, track, class to look at ("" = as the car sees it), distance, seconds
const SHOTS := [["sandy", 1, "", 0.0, [0.5]], ["sandy", 0, "cFireWork", 90.0, [3.0, 6.0, 8.0]], ["arctic", 1, "", 0.0, [2.0]],
	["arctic", 0, "cAwardDisplay", 12.0, [1.0]], ["dino", 1, "", 0.0, [2.0]], ["dino", 1, "cBoulderSpitter", 40.0, [2.0]],
	["mars", 1, "", 0.0, [2.0]], ["mars", 1, "cSteamPoint", 20.0, [6.0]], ["carcraze", 1, "", 0.0, [1.0]],
	["carcraze", 1, "cLightning", 40.0, [1.0]], ["carcraze", 1, "cSteamPoint", 60.0, [8.0]], ["carcraze", 1, "cFlareCircle", 40.0, [1.0]]]


func _initialize() -> void: call_deferred("run")


func run() -> void:
	var out: String = ProjectSettings.globalize_path("res://work/check-shots/")
	DirAccess.make_dir_recursive_absolute(out)
	var only: String = "" if OS.get_cmdline_user_args().is_empty() else OS.get_cmdline_user_args()[0]
	for shot: Array in SHOTS:
		var title: String = "%s-%d-%s" % [shot[0], shot[1], "view" if shot[2] == "" else shot[2]]
		if not title.begins_with(only):
			continue
		# Track 0 = exploring; two views for the weather, to see both of them.
		var config: Dictionary = {"humans": 2 if shot[2] == "" else 1, "ai": 0, "laps": 3, "track": maxi(shot[1], 1), "world": shot[0]}
		if shot[1] == 0:
			config.merge({"explore": true, "weapons": false})
		root.set_meta(&"lr2_race_config", config)
		var race = load("res://gameplay/original_track_race.tscn" if shot[0] == "sandy" else "res://gameplay/world_track_race.tscn").instantiate()
		root.add_child(race)
		for _i: int in range(4000):
			if race.ready_for_race:
				break
			await process_frame
		var data = JSON.parse_string(FileAccess.get_file_as_string(str(WorldCache._resolve_bundle("world-objects-v1/" + str(shot[0])).get("root", "")) + "records.json"))
		var fx = race.find_child("WorldEffects", true, false)
		if fx == null: # not part of the race yet
			fx = Effects.new()
			race.add_child(fx)
			fx.build(data.records, race.explore_layers, race)
		if shot[2] == "cFireWork":
			var progress = GameProgress.new()
			progress.tracks_done = 0xFFFFF
			progress.bonus_items = 0x7FFF
			progress.xalax_boss = true
			fx.show_progress(progress)
		if shot[2] != "":
			race.set_process(false)
			race.set_physics_process(false)
			_look_at(race, data.records, shot)
		var age: float = 0.0
		var last: int = Time.get_ticks_usec()
		for at: float in shot[4]:
			while age < at:
				await process_frame
				age += minf((Time.get_ticks_usec() - last) / 1.0e6, 0.1)
				last = Time.get_ticks_usec()
			await RenderingServer.frame_post_draw
			var views: Array = race.find_children("*", "SubViewport", true, false)
			for i: int in range(views.size()):
				views[i].get_texture().get_image().save_png(out + "effects-%s-%.0f-%d.png" % [title, at, i])
		print("SHOT %s built=%s" % [title, str(fx.built)])
		race.free()
		await process_frame
	print("WORLD_EFFECTS_SHOTS_TESTS_OK")
	quit(0)


# Puts every view in front of the first active record of a class.
func _look_at(race, records: Array, shot: Array) -> void:
	for r: Dictionary in records:
		if str(r["class"]) != shot[2] or race.explore_layers != null and not race.explore_layers.active(r):
			continue
		var bytes: PackedByteArray = Marshalls.base64_to_raw(str(r.payload_base64))
		var focus: Vector3 = Effects.WorldMobiles._place(r).origin if shot[2] == "cAwardDisplay" else Effects._at(bytes, 0x44 if shot[2] == "cBoulderSpitter" else 0x34)
		focus.y += 40.0 if shot[2] == "cFireWork" else 0.0
		for view: Node in race.find_children("*", "SubViewport", true, false):
			var camera: Camera3D = (view as SubViewport).get_camera_3d()
			if camera != null:
				camera.look_at_from_position(focus + Vector3(0.5, 0.3, 0.8).normalized() * float(shot[3]), focus)
		return
	push_warning("Nichts zu sehen: " + str(shot[2]))
