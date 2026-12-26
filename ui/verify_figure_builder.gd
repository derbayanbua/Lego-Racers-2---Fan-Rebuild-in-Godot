# Figure builder (ui/figure_builder.gd, shared/player_figure.gd): chosen with
# real input events, stored, left without saving, and worn by the driver of a
# race car and by PLAYER in the films.
extends SceneTree

const Settings = preload("res://shared/player_settings.gd")
const PlayerFigure = preload("res://shared/player_figure.gd")
const OriginalCar = preload("res://worlds/original_car_model.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	call_deferred("run")


func _tap(key: int, times: int = 1) -> void:
	for _i: int in range(times):
		for pressed: bool in [true, false]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			ev.keycode = key
			ev.pressed = pressed
			Input.parse_input_event(ev)
			Input.flush_buffered_events()
			await process_frame


# What the figure really wears: face, torso, legs.
func _worn(actor) -> Array:
	var mesh: MeshInstance3D = actor._body_parts.mesh
	return [actor._face_material, mesh.get_surface_override_material(0), mesh.get_surface_override_material(1)].map(func(m: ShaderMaterial) -> Texture2D: return m.get_shader_parameter("picture"))


func _pictures(figure: Array) -> Array:
	var clothes: Array = PlayerFigure.clothes(figure)
	var folder := "GAME DATA/CHARACTERS/"
	return ["%sHEADS/TEXTURES/%s HAPPY1 FACE.MIP" % [folder, clothes[1]], "%sBODIES/TEXTURES/%s TORSO.MIP" % [folder, clothes[2]],
		"%sBODIES/TEXTURES/%s LEGS.MIP" % [folder, clothes[3]]].map(func(f): return PlayerFigure.FilmActor.texture(f))


func run() -> void:
	create_timer(110.0, true, false, true).timeout.connect(func(): print("FIGURE_BUILDER FAILED: timeout"); quit(1))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.reload()
	_check(Settings.of(0).figure == [6, 0, 2, 3], "figure before the first choice")
	var menu = load("res://ui/original_menu.tscn").instantiate()
	menu.launch_enabled = false
	root.add_child(menu)
	await process_frame
	menu.show_screen("world")
	menu.selected = menu.entries().map(func(e): return e.id).find("figure_builder")
	_check(menu._label(menu.entries()[menu.selected]) == "Fahrer wechseln", "menu entry")
	await _tap(KEY_ENTER)
	var builder = menu.figure_builder
	_check(is_instance_valid(builder) and builder.stage == 0 and builder.icons.size() == 8, "opens with the faces")
	# Every choice has its picture and its part.
	for place: int in range(4):
		for value: int in range(8):
			var figure: Array = [0, 0, 0, 0]
			figure[place] = value
			builder.actor.problems.clear()
			builder.actor.dress(PlayerFigure.clothes(figure))
			_check(builder.actor.problems.is_empty() and builder.assets.texture(builder.FE + "BODY PARTS/" + PlayerFigure.PARTS[place][value][0] + ".MIP") != null,
				"%s: %s" % [PlayerFigure.PARTS[place][value], builder.actor.problems])
	# Leaving on the first stage stores nothing.
	await _tap(KEY_RIGHT, 2)
	_check(builder.figure[1] == 2 and builder.box.text.contains(Settings.of(0).name), "second face, name in the text")
	await _tap(KEY_ESCAPE)
	_check(not is_instance_valid(builder) and menu.screen == "world" and Settings.of(0).figure == [6, 0, 2, 3], "left without saving")
	# The whole way, with one step back and one start over.
	await _tap(KEY_ENTER)
	builder = menu.figure_builder
	await _tap(KEY_RIGHT, 5)
	await _tap(KEY_ENTER)
	_check(builder.stage == 1 and builder.cursor == 6 and builder.actor.player.current_animation == "cb_head", "head piece after the face")
	_check(_worn(builder.actor)[1] == PlayerFigure.FilmActor.texture("GAME DATA/CHARACTERS/BODIES/TEXTURES/DEFAULT GREY TORSO.MIP"), "body still grey")
	await _tap(KEY_RIGHT, 3)
	await _tap(KEY_ENTER)
	await _tap(KEY_ESCAPE)
	_check(builder.stage == 1 and builder.cursor == 1, "one stage back keeps the choice")
	await _tap(KEY_ENTER)
	await _tap(KEY_RIGHT, 3)
	await _tap(KEY_ENTER)
	await _tap(KEY_LEFT, 4)
	await _tap(KEY_ENTER)
	_check(builder.stage == builder.CONFIRM and builder.icons.size() == 2, "tick and cross")
	await _tap(KEY_RIGHT)
	await _tap(KEY_ENTER)
	_check(builder.stage == 0 and builder.cursor == 5 and Settings.of(0).figure == [6, 0, 2, 3], "cross starts over")
	await _tap(KEY_ENTER, 5)
	_check(builder.stage == builder.FINISHED and builder.actor.player.current_animation == "cb_finished", "finished")
	_check(_worn(builder.actor) == _pictures([1, 5, 5, 7]), "wears the choice")
	await _tap(KEY_ENTER)
	_check(not is_instance_valid(builder), "closes on a key")
	Settings.reload()
	_check(Settings.of(0).figure == [1, 5, 5, 7] and Settings.of(1).figure == Settings.DEFAULT_FIGURES[1], "stored for player 1")
	# Two players choose one after the other.
	menu.humans = 2 # one entry more: own track
	menu.selected = menu.entries().map(func(e): return e.id).find("figure_builder")
	menu.confirm()
	builder = menu.figure_builder
	await _tap(KEY_ENTER, 6)
	var second = menu.get_children().filter(func(c): return "figure" in c and "player" in c and c.player == 1 and not c.is_queued_for_deletion())
	_check(second.size() == 1 and second[0].figure == Settings.DEFAULT_FIGURES[1], "player 2 follows")
	menu.queue_free()
	await process_frame
	# From the story hub.
	var hub = load("res://ui/sandy_adventure_hub.tscn").instantiate()
	root.add_child(hub)
	hub.find_child("Figure", true, false).pressed.emit()
	_check(hub.has_node("FigureBuilder") and hub.get_node("FigureBuilder").player == 0, "opens from the story hub")
	hub.queue_free()
	await process_frame
	# Bad values in the file.
	var cfg := ConfigFile.new()
	cfg.load(Settings.PATH)
	cfg.set_value("player1", "figure", [1, 99, "x", 7])
	cfg.set_value("player2", "figure", [1])
	cfg.save(Settings.PATH)
	Settings.reload()
	_check(Settings.of(0).figure == [1, 0, 0, 7] and Settings.of(1).figure == Settings.DEFAULT_FIGURES[1], "bad values")
	Settings.of(0).figure = [1, 5, 5, 7]
	Settings.save()
	# Every Sandy car has a seat, inside the car.
	for i: int in range(OriginalCar.car_names().size()):
		var car: Node3D = OriginalCar.build(i)
		var seat: Vector3 = PlayerFigure.seat(car)
		_check(seat.is_finite() and absf(seat.x) < 0.5 and absf(seat.z) < 2.0 and seat.y > 0.2 and seat.y < 3.0, "seat of %s: %s" % [OriginalCar.car_names()[i], seat])
		car.free()
	# In the race: both players, each with his own figure, and the opponent.
	root.set_meta(&"lr2_race_config", {"humans": 2, "ai": 1, "laps": 1, "track": 1})
	var race = load("res://gameplay/original_track_race.tscn").instantiate()
	root.add_child(race)
	while not race.ready_for_race and race.startup_error.is_empty():
		await process_frame
	for i: int in range(2):
		var driver = race.players[i].vehicle.get_node_or_null("Driver")
		_check(driver != null and driver.problems.is_empty() and driver.is_visible_in_tree() and driver.idle == "drive_centre" and _worn(driver) == _pictures(Settings.of(i).figure), "driver %d" % (i + 1))
	var rival = race.players[2]
	var pippin = rival.vehicle.get_node_or_null("Driver")
	_check(pippin != null and pippin.problems.is_empty() and rival.name == "Pippin" and rival.vehicle.find_child("OriginalCar_CG4X4", true, false) != null, "third car: Pippin in the CG4x4 (%s)" % rival.name)
	# Leaning: 4 per second there, 1 per second back.
	var before: Array = _bones(pippin)
	PlayerFigure.lean(pippin, 0.3, 0.1)
	var tree: AnimationTree = pippin.get_node("Lean")
	_check(is_equal_approx(tree.get("parameters/blend_position").x, -0.3) and _bones(pippin) != before, "leans to the left")
	PlayerFigure.lean(pippin, 0.0, 0.1)
	_check(is_equal_approx(tree.get("parameters/blend_position").x, -0.2), "straightens up slowly")
	PlayerFigure.lean(pippin, 0.0, 1.0)
	_check(is_zero_approx(tree.get("parameters/blend_position").x), "sits upright")
	# An impact in front: 0.2 per step for 0.2 s, 4 per second back.
	# One step of the original is 1/30 s (0x49A690).
	PlayerFigure.lean(pippin, 0.0, 1.0 / 30.0, 1.0)
	_check(is_equal_approx(tree.get("parameters/blend_position").y, 0.2 - 4.0 / 30.0), "nods forwards")
	PlayerFigure.lean(pippin, 0.0, 1.0)
	race.queue_free()
	await process_frame
	# In the films.
	var stage = load("res://gameplay/story/film_stage.gd").new()
	root.add_child(stage)
	_check(stage.open("SANDY ISLAND").ok, "stage")
	stage._cast = Node3D.new()
	stage.add_child(stage._cast)
	stage._script = {"figure_position": ""}
	stage._add_actor({"name": "PLAYER", "idle": "IDLE_LOOP"})
	_check(stage.actors[0].problems.is_empty() and _worn(stage.actors[0]) == _pictures([1, 5, 5, 7]), "PLAYER in the films")
	stage.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	await process_frame
	print("FIGURE_BUILDER_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), "\n".join(failures)])
	quit(0 if failures.is_empty() else 1)


func _bones(figure: Node) -> Array:
	var skeleton: Skeleton3D = figure.find_children("*", "Skeleton3D", true, false)[0]
	return range(skeleton.get_bone_count()).map(func(i): return skeleton.get_bone_pose_rotation(i))
