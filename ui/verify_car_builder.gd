# Verify suite for the car builder (ui/car_builder.gd, progression/custom_cars.gd,
# worlds/custom_car_model.gd) and its race hook.
# Run (APPDATA isolated to work/appdata):
#   godot --path . -s res://ui/verify_car_builder.gd [-- --screenshot=work/x.png]
# Marker: CAR_BUILDER_CHECKS=<n> FAILURES=0
# Storage goes to work/car-builder-test/ only; user:// is written solely when
# it resolves below this project's work/ folder (isolated APPDATA).
extends SceneTree

const BuilderScene: PackedScene = preload("res://ui/car_builder.tscn")
const MenuScene: PackedScene = preload("res://ui/original_menu.tscn")
const CustomCars = preload("res://progression/custom_cars.gd")
const CustomModel = preload("res://worlds/custom_car_model.gd")
const RaceScript = preload("res://gameplay/original_track_race.gd")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _action(builder: Control, action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	builder.handle(event)


func _pad(builder: Control, button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = true
	builder.handle(event)


func _clear_dir(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file in dir.get_files():
		DirAccess.remove_absolute(path.path_join(file))


func _run() -> void:
	var screenshot_path: String = ""
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--screenshot="):
			screenshot_path = argument.substr(13)
	var store_dir: String = ProjectSettings.globalize_path("res://").path_join("work/car-builder-test/")
	_clear_dir(store_dir)

	# Catalog / templates (evidence data).
	check(CustomModel.catalog().size() == 377, "catalog has all 377 UniqueBricks entries")
	check(CustomModel.chassis_ids().size() == 39 and not CustomModel.chassis_ids().has(7), "39 chassis offered (bonus car chassis excluded)")
	check(CustomModel.templates().size() == 7, "7 prebuilt Sandy cars as templates")
	var b50: AABB = CustomModel.local_bounds(50)
	check(b50.size.distance_to(Vector3(0.8, 0.488, 0.8)) < 0.005, "2x2 brick bounds 0.8 x 0.488 x 0.8 from the glTF (got %s)" % b50)

	# CCD round trip.
	var tpl: Dictionary = CustomModel.templates()[0]
	var ccd: PackedByteArray = CustomCars.to_ccd(tpl)
	check(ccd.size() == 0x2f4 and ccd.decode_s32(0) == tpl.bricks.size() + 1 and ccd.decode_s32(4) == 0x13 and ccd.decode_s32(8) == int(tpl.chassis_id), "CCD header: count, 0x13, chassis id")
	var last: int = 0x24 + tpl.bricks.size() * 20
	check(ccd.decode_s32(last + 12) == int(tpl.chassis_id) and is_zero_approx(ccd.decode_float(last)), "chassis is the last CCD record at the origin")
	var back: Dictionary = CustomCars.from_ccd(ccd, str(tpl.name))
	check(back.bricks.size() == tpl.bricks.size() and int(back.bricks[0].id) == int(tpl.bricks[0].id), "CCD decodes back to the same bricks")

	# Builder.
	var builder: Control = BuilderScene.instantiate()
	builder.store_dir = store_dir
	builder.return_enabled = false
	root.add_child(builder)
	await process_frame
	check(builder.car.get("name", "") == "BEACH BUGGY 1" and builder.car.bricks.size() == tpl.bricks.size(), "starts from the first prebuilt Sandy car")
	check(builder._car_node != null and builder._car_node.get_node("Body").get_child_count() > tpl.bricks.size(), "3D preview built (bricks + chassis + wheels)")
	builder.new_car()
	check(builder.car.bricks.is_empty() and int(builder.car.chassis_id) == builder.chassis_list()[builder.chassis_index], "new car on the current chassis")
	builder.set_chassis(2)
	check(int(builder.car.chassis_id) == builder.chassis_list()[2], "chassis can be changed")
	var count_before: int = builder.car.bricks.size()
	_action(builder, &"ui_accept")
	check(builder.car.bricks.size() == count_before + 1 and builder.last_action.kind == "placed", "A / ui_accept places the brick")
	var placed: Dictionary = builder.car.bricks[-1]
	check(is_zero_approx(fmod(absf(placed.position[0]) + 1e-4, 0.2) - 1e-4) and is_zero_approx(fmod(absf(placed.position[2]) + 1e-4, 0.2) - 1e-4), "position snapped to the 0.2 grid")
	var same: Dictionary = builder.place()
	check(same.kind == "place_blocked" or builder.car.bricks[-1].position[1] > placed.position[1], "same spot is blocked or stacked, never overlapping")
	if same.kind == "place_blocked":
		check(str(same.reason).begins_with("Kollision"), "collision reason reported")
	else:
		check(true, "stacked on top")
	_pad(builder, JOY_BUTTON_RIGHT_SHOULDER)
	check(builder.quarter_turns == 1, "RB turns the brick a quarter")
	var cur_x: float = builder.cursor.x
	var cur_z: float = builder.cursor.z
	_action(builder, &"ui_right")
	check(not is_equal_approx(builder.cursor.x, cur_x) or not is_equal_approx(builder.cursor.z, cur_z), "D-pad moves the cursor")
	for _i in range(40):
		_action(builder, &"ui_right")
	var vol: AABB = CustomModel.build_volume(int(builder.car.chassis_id))
	check(vol.grow(0.001).has_point(Vector3(builder.cursor.x, 1.0, builder.cursor.z)), "cursor stays inside the build volume")
	builder.cursor = Vector3(0, 1.2, 0)
	var id_before: int = builder.current_brick_id()
	_pad(builder, JOY_BUTTON_Y)
	check(builder.current_brick_id() != id_before, "Y selects the next brick")
	builder.select_category(1)
	check(builder.current_category() != "alle" and builder.bricks().all(func(b): return b.category == builder.current_category()), "category filter")
	var n: int = builder.car.bricks.size()
	builder.cursor = Vector3(placed.position[0], placed.position[1], placed.position[2])
	_pad(builder, JOY_BUTTON_X)
	check(builder.car.bricks.size() == n - 1 and builder.last_action.kind == "removed", "X removes the brick at the cursor")
	_pad(builder, JOY_BUTTON_BACK)
	check(builder.car.bricks.size() == n, "Back undoes the removal")
	check(builder.undo() and builder.undo(), "further undo steps available")
	builder.cursor = Vector3(50, 1.2, 0)
	check(CustomModel.placement_problem(builder.car, builder.current_brick_id(), builder.cursor, 0) == "Außerhalb des Baubereichs", "outside the build volume is rejected")

	await _mouse(builder)

	# Template + save/load + selection.
	builder.load_template(3)
	check(builder.car.bricks.size() == CustomModel.templates()[3].bricks.size(), "template 4 loaded")
	check(builder.save() == OK and FileAccess.file_exists(store_dir + CustomCars.slug(builder.car.name) + ".json"), "save writes JSON under the isolated store")
	var saved_name: String = builder.car.name
	builder.new_car()
	check(builder.load_saved(saved_name) and builder.car.bricks.size() == CustomModel.templates()[3].bricks.size(), "load restores the saved car")
	check(builder.use_for_player(2) == saved_name and CustomCars.new(store_dir).selected_name(2) == saved_name, "car picked for player 2")
	check(builder.store.list_cars().has(saved_name), "saved car listed")

	# Menu overlay with B / ui_cancel.
	_action(builder, &"ui_cancel")
	check(builder.menu_open, "B opens the builder menu")
	_action(builder, &"ui_down")
	_action(builder, &"ui_right")
	check(builder.chassis_index == builder.chassis_list().find(int(builder.car.chassis_id)), "menu changes chassis with left/right")
	_action(builder, &"ui_cancel")
	check(not builder.menu_open, "B closes the menu")
	builder.open_menu(true)
	builder.menu_index = builder.menu_entries().size() - 1
	_action(builder, &"ui_accept")
	check(builder.last_action.kind == "menu", "last menu entry returns to the main menu")
	builder.open_menu(false)

	# Built car model for the race.
	var built: Node3D = CustomModel.build(CustomModel.templates()[3])
	var body_children: Array = built.get_node("Body").get_children() if built != null else []
	var wheels: int = body_children.filter(func(n): return str(n.name).begins_with("Wheel")).size()
	var upgrade_blocks: int = body_children.filter(func(n): return str(n.name).begins_with("Upgrade_")).size()
	check(built != null and wheels == 4 and body_children.size() == CustomModel.templates()[3].bricks.size() + 1 + 4 + 3, "custom car assembles with four wheels (Sandy chassis)")
	check(upgrade_blocks == 3, "custom car carries the three mandatory multiplayer blocks")
	# Upgrade rules (rebuild deviation): min 1 each, max 5, total <= 7.
	var UR = load("res://progression/upgrade_rules.gd")
	check(UR.is_valid({"engine": 1, "tyres": 1, "shield": 1}) and UR.is_valid({"engine": 5, "tyres": 1, "shield": 1}), "upgrades: 1/1/1 and 5/1/1 allowed")
	check(not UR.is_valid({"engine": 5, "tyres": 1, "shield": 5}) and not UR.is_valid({"engine": 0, "tyres": 3, "shield": 3}), "upgrades: total > 7 and level 0 refused")
	check(UR.step({"engine": 5, "tyres": 1, "shield": 1}, "shield", 1).shield == 1, "upgrades: step past the 7-point limit is refused")
	var UE = load("res://progression/upgrade_effects.gd")
	var base_t := {"max_forward_speed": 12.0, "drive_to_acceleration": 0.025, "steer_to_yaw_rate": 1.5, "brake_to_deceleration": 6.0, "coast_deceleration": 2.0}
	var l1: Dictionary = UE.apply(base_t, {"engine": 1, "tyres": 1, "shield": 1})
	check(is_equal_approx(l1.max_forward_speed, 12.0) and is_equal_approx(l1.steer_to_yaw_rate, 1.5), "upgrade effects: level 1 equals the stock car")
	var l5: Dictionary = UE.apply(base_t, {"engine": 5, "tyres": 1, "shield": 1})
	check(l5.max_forward_speed > 12.0 and l5.drive_to_acceleration > 0.025 and l5.steer_to_yaw_rate < 1.5, "upgrade effects: engine 5 is faster but handles worse")
	var sh: Dictionary = UE.apply(base_t, {"engine": 1, "tyres": 1, "shield": 5})
	check(sh.steer_to_yaw_rate < 1.5 and sh.max_forward_speed < 12.0 and UE.damage_factor({"engine": 1, "tyres": 1, "shield": 5}) < 1.0, "upgrade effects: shield 5 protects but costs handling and speed")
	var gr: Dictionary = UE.apply(base_t, {"engine": 1, "tyres": 5, "shield": 1})
	check(gr.steer_to_yaw_rate > 1.5 and is_equal_approx(gr.max_forward_speed, 12.0), "upgrade effects: tyres 5 improve handling only")
	var mix: Dictionary = UE.apply(base_t, {"engine": 3, "tyres": 3, "shield": 1})
	check(mix.steer_to_yaw_rate > l5.steer_to_yaw_rate, "upgrade effects: grip offsets the power handling cost")
	var CW = load("res://progression/car_weight.gd")
	var light_car := {"chassis_id": 0, "bricks": []}
	var heavy_car := {"chassis_id": 0, "bricks": []}
	for i in range(40):
		heavy_car.bricks.append({"id": int(CustomModel.bricks_in("square")[0].id), "position": [0.0, 0.0, 0.0], "field16": 0})
	var window_id: int = int(CustomModel.bricks_in("window")[0].id)
	check(is_equal_approx(CW.brick_weight(window_id), 0.5) and is_equal_approx(CW.weight(heavy_car), 40.0), "weight: windows 0.5, normal bricks 1.0")
	var hf: Dictionary = CW.factors(heavy_car)
	var lf: Dictionary = CW.factors(light_car)
	check(hf.accel < lf.accel and hf.steer < lf.steer and hf.damage < lf.damage, "weight: heavy car is slower and less agile but takes less damage")
	check(CustomModel.MAX_BRICKS > 35, "builder allows more bricks than the original 35")
	var SU = load("res://progression/stock_upgrades.gd")
	var all_valid := true
	for stock_name in ["BEACH BUGGY", "CG4X4", "DIGGER", "DUMP TRUCK", "FIRE TRUCK", "POLICE CAR", "POST VAN", "UNKNOWN CAR"]:
		var prof: Dictionary = SU.for_car(stock_name)
		all_valid = all_valid and UR.is_valid(prof) and UR.total(prof) == 7
	check(all_valid, "stock cars: every multiplayer profile is valid and uses 7 points")
	var bad: Dictionary = UE.apply(base_t, {"engine": 5, "tyres": 5, "shield": 5})
	check(is_equal_approx(bad.max_forward_speed, 12.0), "upgrade effects: invalid set falls back to level 1")
	check(UE.damage_factor({"engine": 1, "tyres": 1, "shield": 5}) < UE.damage_factor({"engine": 1, "tyres": 1, "shield": 1}), "upgrade effects: shield lowers damage taken")
	builder.car["upgrades"] = {"engine": 1, "tyres": 1, "shield": 1}
	builder.set_upgrade("engine", 1)
	builder._render()
	# Since 18.11.2026 (the bars show the overall rating
	# (progression/car_rating.gd), not the part level: they must match it and
	# one engine step must move Beschleunigung & Tempo up.
	var bars: Dictionary = builder.bar_levels()
	var expected: Dictionary = load("res://progression/car_rating.gd").bars(builder.car)
	check(bars == expected, "builder bars show the overall rating")
	# One level is about 7 % net (engine gain minus one brick of weight), less
	# than one 10 % segment, so compare the rating factor, not the segments.
	var before_f: float = load("res://progression/car_rating.gd").factors(builder.car).accel
	builder.set_upgrade("engine", -1)
	builder._render()
	check(load("res://progression/car_rating.gd").factors(builder.car).accel < before_f, "builder rating: an engine step lowers Beschleunigung")
	var CR = load("res://progression/car_rating.gd")
	var ref_car := {"chassis_id": 0, "bricks": [], "upgrades": {"engine": 1, "tyres": 1, "shield": 1}}
	for i in range(10):
		ref_car.bricks.append({"id": int(CustomModel.bricks_in("square")[0].id), "position": [0.0, 0.0, 0.0], "field16": 0})
	check(CR.bars(ref_car) == {"shield": 5, "engine": 5, "tyres": 5}, "reference car (10 bricks, parts 1/1/1) sits in the middle")
	var big := ref_car.duplicate(true)
	for i in range(25):
		big.bricks.append(ref_car.bricks[0])
	var bb: Dictionary = CR.bars(big)
	check(bb.engine < 5 and bb.tyres < 5 and bb.shield > 5, "35 bricks: speed and handling left, robustness right")
	big.upgrades = {"engine": 4, "tyres": 2, "shield": 1}
	check(CR.bars(big).engine >= 5, "engine parts bring a heavy car back to the middle")
	if built != null:
		built.free()

	# Race hook: only when user:// is the isolated work/appdata profile.
	var user_dir: String = OS.get_user_data_dir().replace("\\", "/")
	var work_dir: String = ProjectSettings.globalize_path("res://work/").replace("\\", "/")
	if user_dir.begins_with(work_dir):
		var user_store = CustomCars.new()
		user_store.save_car(builder.car)
		user_store.set_selected(1, builder.car.name)
		var race: Node3D = RaceScript.new()
		var vehicle := Node3D.new()
		vehicle.name = "PlayerVehicle1"
		race._add_vehicle_visual(vehicle, Color.RED)
		check(vehicle.get_child_count() == 1 and str(vehicle.get_child(0).name).begins_with("CustomCar_"), "race uses the picked custom car for player 1")
		var opponent := Node3D.new()
		opponent.name = "OpponentVehicle1"
		race._add_vehicle_visual(opponent, Color.BLUE)
		check(opponent.get_children().filter(func(n): return str(n.name) != "Driver").size() == 1 and str(opponent.get_child(0).name).begins_with("OriginalCar_"), "opponents keep the prebuilt cars")
		user_store.set_selected(1, "")
		user_store.delete_car(builder.car.name)
		vehicle.free()
		opponent.free()
		race.free()
	else:
		print("SKIP race hook: user:// is not isolated (%s)" % user_dir)

	# Saved file away, car still there; test drive and back.
	builder.save()
	builder.store.set_selected(2, builder.car.name)
	check(builder.delete_saved() == OK and not builder.store.list_cars().has(builder.car.name) and builder.store.selected_name(2).is_empty(), "delete removes the file and the choice of the players")
	check(builder._dirty and not builder.car.bricks.is_empty() and builder.delete_saved() != OK, "the car stays on the stage, a second delete finds nothing")
	builder.return_enabled = false
	await builder.test_drive()
	var ride: Dictionary = builder.last_action.config
	check(ride.humans == 1 and ride.ai == 0 and ride.test_car.car.bricks.size() == builder.car.bricks.size() and ride.test_car.dirty, "test drive takes the unsaved car along")
	var test_race: Node3D = load("res://gameplay/original_track_race.gd").new()
	test_race._race_config = ride
	var tried := Node3D.new()
	tried.name = "PlayerVehicle1"
	test_race._add_vehicle_visual(tried, Color.RED)
	check(tried.get_child_count() >= 1 and str(tried.get_child(0).name).begins_with("CustomCar_"), "the race drives it")
	tried.free()
	test_race.free()
	root.set_meta(builder.TEST_META, ride.test_car)
	var again: Control = BuilderScene.instantiate()
	again.store_dir = store_dir
	again.return_enabled = false
	root.add_child(again)
	await process_frame
	check(again.car.bricks.size() == builder.car.bricks.size() and again._dirty and not root.has_meta(builder.TEST_META), "back in the builder with the same car")
	again.queue_free()

	# Main menu entry.
	var menu: Control = MenuScene.instantiate()
	menu.launch_enabled = false
	menu.quit_on_exit = false
	root.add_child(menu)
	await process_frame
	menu.show_screen("world")
	check(menu.visible_labels()[-1] == menu.assets.text("CHANGECAR"), "world choice ends with original CHANGECAR entry")
	menu.selected = menu.entries().size() - 1
	var act: Dictionary = menu.confirm()
	check(act.get("kind") == "car_builder" and act.get("scene") == "res://ui/car_builder.tscn", "menu entry opens the car builder")
	root.set_meta(menu.MENU_RETURN_META, {"screen": "world", "humans": 2})
	menu._restore_return_point()
	check(menu.screen == "world" and menu.humans == 2 and menu.back() == "two_player", "way back lands on the world choice of 2 player")
	menu.queue_free()

	if not screenshot_path.is_empty():
		builder.load_template(5)
		builder.cursor = Vector3(0.4, 2.4, -0.4)
		builder.move_cursor(Vector3i(0, 0, 0))
		for _i in range(10):
			await process_frame
		await RenderingServer.frame_post_draw
		var image: Image = root.get_viewport().get_texture().get_image()
		var absolute: String = ProjectSettings.globalize_path("res://").path_join(screenshot_path)
		check(image != null and image.save_png(absolute) == OK, "screenshot saved to " + screenshot_path)
	builder.queue_free()
	_clear_dir(store_dir)
	print("CAR_BUILDER_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


# Mouse, palette, colours, mirror, redo.
func _mouse(builder: Control) -> void:
	builder.new_car()
	builder.take_brick(50, 0) # 2X2 BLACK
	check(builder.current_brick_id() == 50 and builder._list.is_selected(builder.brick_index), "palette shows the brick in the hand")
	var colours: Dictionary = builder.colours_of(50)
	check(colours.size() == 6 and CustomModel.brick_label(colours.RED) == "2X2 RED", "colours of a 2x2: %s" % str(colours))
	builder.look_from(0.0, -1.5)
	for _i: int in range(90):
		await process_frame
	var point := func(raw: Vector3) -> Vector2: return builder._camera.unproject_position(builder._car_node.get_node("Body").global_transform * CustomModel.OriginalCar.LH.pos(raw))
	check(builder.over_view(point.call(Vector3(0, 0.8, 0))) and not builder.over_view(Vector2(100, 500)), "the car lies free between the panels")
	builder.aim(point.call(Vector3(0.0, 0.8, 0.0)))
	builder.place()
	var first: AABB = builder._bounds(builder.car.bricks[0])
	check(absf(first.get_center().x) < 0.21 and absf(first.get_center().z) < 0.21, "the brick lands under the mouse: %s" % first)
	builder.aim(point.call(Vector3(first.get_center().x, first.end.y, first.get_center().z)))
	check(builder.hover == 0 and builder.cursor.y > 0.4 + builder.car.bricks[0].position[1], "pointing at a brick stacks on it")
	builder.look_from(0.0, -0.3) # from behind: the face to raw -z is seen
	for _i: int in range(90):
		await process_frame
	builder.aim(point.call(Vector3(first.get_center().x, first.get_center().y, first.position.z)))
	check(builder.hover == 0 and absf(builder.cursor.y - builder.car.bricks[0].position[1]) < 0.09 and builder.cursor.z < builder.car.bricks[0].position[2] - 0.7, "pointing at its side sets beside it: %s" % builder.cursor)
	builder.empty_hand()
	builder.hover = 0
	builder._press()
	check(builder.hand and builder.car.bricks.is_empty() and builder.current_brick_id() == 50, "an empty hand picks the brick up")
	builder.empty_hand()
	check(builder.car.bricks.size() == 1 and not builder.hand, "letting it go puts it back")
	builder.set_mirror(true)
	builder.take_brick(50, 1)
	builder.cursor = Vector3(0.8, 2.0, 0.4)
	builder.place()
	var a: AABB = builder._bounds(builder.car.bricks[1])
	var b: AABB = builder._bounds(builder.car.bricks[2]) if builder.car.bricks.size() == 3 else AABB()
	check(absf(a.get_center().x + b.get_center().x) < 0.02 and absf(a.get_center().z - b.get_center().z) < 0.02, "mirror sets the twin on the other side")
	builder.undo()
	check(builder.car.bricks.size() == 1 and builder.redo() and builder.car.bricks.size() == 3, "undo and redo take both")
	builder.empty_hand()
	builder.hover = 1
	builder.remove_at_cursor()
	check(builder.car.bricks.size() == 1, "mirror removes both")
	builder.set_mirror(false)
	builder.search = "2x2 red"
	check(builder.bricks().size() > 0 and builder.bricks().all(func(x): return CustomModel.brick_label(int(x.id)).contains("2X2") and CustomModel.brick_label(int(x.id)).contains("RED")), "search finds by words")
	builder.search = ""
	builder.take_brick(50, 0)
	for i: int in [1, 2]:
		builder.show_tab(i)
		check(builder._list.item_count == [39, 7][i - 1], "tab %d is filled" % i)
	builder.show_tab(0)
	check(builder._list.item_count == builder.bricks().size(), "palette holds every brick")


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + label)
		print("FAIL: " + label)
