# Verify suite for ui/original_menu.gd.
# Run: godot --path . -s res://ui/verify_original_menu.gd [-- --screenshot=work/x.png]
# Marker: ORIGINAL_MENU_CHECKS=<n> FAILURES=0
extends SceneTree

const MenuScene: PackedScene = preload("res://ui/original_menu.tscn")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _press(menu: Control, action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	menu._handle(event)


func _run() -> void:
	var screenshot_path: String = ""
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--screenshot="):
			screenshot_path = argument.substr(13)
	var menu: Control = MenuScene.instantiate()
	menu.launch_enabled = false
	menu.quit_on_exit = false
	root.add_child(menu)
	await process_frame
	var a = menu.assets
	check(a.has_strings() and a.strings_language == "ger", "original German strings loaded from lego-strings-v1")
	check(menu.screen == "title" and menu.visible_labels() == [a.text("ONEPLAYER"), a.text("MULTIPLAYER"), a.text("NETWORK"), a.text("BUILDER"), a.text("OPTIONS"), a.text("EXIT"), "Rebuild-Menü"], "title entries use original strings")
	check(menu.visible_labels()[0] == "Ein Spieler" and menu.visible_labels()[1] == "Zwei spieler", "title labels are the literal original German text")
	check(not menu.visible_labels().any(func(label: String) -> bool: return label.begins_with("[")), "no missing string keys on title")
	for key: String in ["background", "box", "wheel", "builder", "one_player", "two_player"]:
		check(menu.assets.texture(menu.TEX[key]) != null, "original texture loads: " + key)
	var bg_report: Dictionary = a.texture_report.get(menu.TEX.background, {})
	check(str(bg_report.get("bundle", "")) == "frontend-textures-v1" and str(bg_report.get("file", "")).begins_with("../original-textures-upscaled-v1/pixels/"), "background comes from the 4x upscaled pixels (frontend subset)")
	check(menu.get_node("MenuColumn/Footer").text.contains("Enter"), "footer resolves UDS_XC_TB with original PC button name")

	# The chosen entry's symbol stands large at the front of the wheel, the one behind small.
	var Wheel = preload("res://ui/menu_wheel.gd")
	check(is_equal_approx(Wheel.place(0.0)[1], 2.5) and is_equal_approx(Wheel.place(PI)[1], 0.5) and Wheel.place(0.0)[0].distance_to(Vector2(0.2606, 0.6922)) < 0.001, "front and back of the symbol wheel")
	_press(menu, &"ui_down")
	for _i in range(90):
		await process_frame
	check(menu._wheel._sets[0].size() == 5 and absf(angle_difference(menu._wheel._turns[0], TAU / 5.0)) < 0.01, "the wheel turns to the chosen entry")
	_press(menu, &"ui_up")
	for row: Control in menu._rows:
		check(Rect2(Vector2.ZERO, menu.size).encloses(row.get_rect()), "entry %s is on the picture" % row.text)
	menu.show_screen("builder")
	check(menu.visible_labels() == [a.text("CHARACTER"), a.text("CAR"), a.text("EXIT")] and menu.back() == "title", "menu 0x04 leads to both builders")

	# The way out asks first; the back key leads there too.
	_press(menu, &"ui_cancel")
	check(menu.screen == "quit" and menu.header_text() == a.text("R_U_SURE") and menu.selected == 1, "back on the title asks before it ends, NO first")
	_press(menu, &"ui_accept")
	check(menu.screen == "title", "NO goes back")
	menu.show_screen("quit")
	menu.selected = 0
	check(menu.confirm().kind == "exit", "YES ends the game")
	menu.back()
	menu.show_screen("options")
	check(menu.background_colour() == "ORANGE" and menu._background.get_child_count() == 4, "orange behind the options")
	menu.selected = menu.entries().find_custom(func(e): return e.id == "catch_up")
	check(menu.confirm().on == false and not menu.GraphicsSettings.load_settings().catch_up and menu.confirm().on, "the catch-up help is switched and kept")
	menu.back()
	menu.selected = 0
	var Box = menu.Overlay
	check(Box.box_open(0.0) == 1.0 and Box.box_open(0.25) == 0.0 and Box.box_open(0.425) > 0.999, "a box closes and opens again")

	# 1 Player = source state 2.
	_press(menu, &"ui_accept")
	check(menu.screen == "one_player", "ui_accept on 1 Player opens state-2 screen")
	check(menu.header_text() == a.text("ONEPLAYER"), "state-2 header is ONEPLAYER (ordinal 100)")
	check(menu.visible_labels() == [a.text("ADVENTURE"), a.text("ARCADE"), a.text("BESTTIMES"), a.text("TIMEATTACK"), a.text("BONUSGAME"), a.text("EXIT")], "state-2 entries follow source text order 103,104,105,106,321,6")
	_press(menu, &"ui_accept")
	check(menu.screen == "adventure" and menu.visible_labels() == [a.text("NEWADVGAME"), a.text("LOADADVGAME"), a.text("EXIT")], "Adventure opens New/Load Adventure")
	check(menu.confirm().get("kind") == "enter_name" and is_instance_valid(menu.name_entry), "New Adventure asks for the name first")
	menu.name_entry.confirm()
	var story: Dictionary = menu.last_action
	check(story.get("kind") == "story" and story.get("scene") == "res://gameplay/story/story_scene.tscn", "New Adventure starts with the first film")
	var over := InputEventMouseMotion.new()
	menu._rows[1].gui_input.emit(over)
	check(menu.selected == 1 and menu._rows[1].get_theme_color("font_color") != Color.WHITE and menu._rows[0].get_theme_color("font_color") == Color.WHITE, "the entry under the mouse is marked")
	menu.selected = 1
	menu.confirm()
	check(menu.screen == "load" and menu.visible_labels().back() == a.text("EXIT"), "Load Adventure opens the load list ending with EXIT")
	_press(menu, &"ui_cancel")
	check(menu.screen == "adventure", "cancel leaves the load list")
	_press(menu, &"ui_cancel")
	check(menu.screen == "one_player" and menu.selected == 0, "ui_cancel returns to state 2 and keeps selection")
	_press(menu, &"ui_down")
	_press(menu, &"ui_down")
	# Since 18.11.2026 Best Times is built: it opens the world choice.
	var best: Dictionary = menu.confirm()
	check(best.get("kind") == "screen" and menu.screen == "world" and best.get("best_times", false), "Best Times opens the world choice")
	_press(menu, &"ui_cancel")
	_press(menu, &"ui_up")
	_press(menu, &"ui_up")
	_press(menu, &"ui_up")
	check(menu.selected == 5, "ui_up wraps to EXIT")
	_press(menu, &"ui_accept")
	check(menu.screen == "title", "EXIT in state 2 goes back to the title")

	# 2 Player = source state 19 -> Arcade -> Sandy Bay -> Track.
	_press(menu, &"ui_down")
	_press(menu, &"ui_accept")
	check(menu.screen == "two_player" and menu.header_text() == a.text("SPLITSCREEN"), "2 Player opens state 19 with SPLITSCREEN header (ordinal 117)")
	check(menu.visible_labels() == [a.text("ARCADE"), a.text("LEAGUE"), a.text("BATTLE"), a.text("EXIT")], "state-19 entries follow source order 104,120,121,6")
	_press(menu, &"ui_accept")
	check(menu.screen == "world" and menu.humans == 2, "splitscreen Arcade opens world choice for two humans")
	check(menu.visible_labels().slice(0, 5) == ["SANDY", "DINO", "MARS", "ARCTIC", "XALAX"].map(func(w): return a.text("WRLD_" + w)), "the worlds in the order of menu 0x1b")
	check(menu.background_colour() == "RED", "red for two players")
	_press(menu, &"ui_accept")
	check(menu.screen == "track", "Sandy Bay opens the track choice")
	check(menu.visible_labels() == [a.text("TRK_NM_SAN1"), a.text("TRK_NM_SAN2"), a.text("TRK_NM_SAN3"), a.text("TRK_NM_SAN4"), a.text("EXIT")], "tracks 1-4 carry the original Sandy track names")
	for track: int in [1, 2, 3, 4]:
		menu.selected = track - 1
		# The laps menu 0x1d follows the track choice, the cursor on the track's own number (0x53EE64).
		var laps: int = [2, 3, 3, 3][track - 1]
		menu.confirm()
		check(menu.screen == "laps" and menu.selected == laps - 1, "track %d opens the laps menu on %d laps" % [track, laps])
		menu.confirm()
		check(menu.screen == "opponents" and menu.selected == (6 if track == 1 else [0, 6, 3][track - 2]), "track %d asks for the computer opponents, the cursor on the last choice" % track)
		menu.back()
		check(menu.screen == "laps", "back leads to the laps")
		menu.confirm()
		var count: int = [0, 6, 3, 2][track - 1]
		menu.selected = count
		var race: Dictionary = menu.confirm()
		check(menu.screen == "track" and race.get("config", {}).get("ai") == count, "track %d starts with %d computer opponents" % [track, count])
		var config: Dictionary = race.get("config", {})
		check(race.get("kind") == "race" and config.get("humans") == 2 and config.get("track") == track and config.get("laps") == laps and config.has("ai"), "track %d builds lr2_race_config for 2-player splitscreen" % track)
		check(race.get("scene") == "res://gameplay/original_track_race.tscn", "track %d targets original_track_race.tscn" % track)
	# "Classic" leaves out what this rebuild adds: no question for opponents.
	menu.GraphicsSettings._cached = menu.GraphicsSettings.sanitize({"style": 0})
	menu.selected = 1
	menu.confirm()
	var classic: Dictionary = menu.confirm()
	check(menu.screen == "track" and classic.get("config", {}).get("ai") == 6, "Classic starts with the eight cars of the original")
	menu.GraphicsSettings._cached = {}
	check(menu.assets.texture(menu.LoadingScreen.quarters("sandy")[1]) != null, "Sandy loading screen MIP loads")

	if not screenshot_path.is_empty():
		_press(menu, &"ui_cancel")
		_press(menu, &"ui_cancel")
		_press(menu, &"ui_cancel")
		menu.selected = 1
		menu._render_selection()
		for _i in range(8):
			await process_frame
		await RenderingServer.frame_post_draw
		var image: Image = root.get_viewport().get_texture().get_image()
		var absolute: String = ProjectSettings.globalize_path("res://").path_join(screenshot_path)
		check(image != null and image.save_png(absolute) == OK, "screenshot saved to " + screenshot_path)
	print("ORIGINAL_MENU_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + label)
		print("FAIL: " + label)
