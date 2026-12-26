# Names, key bindings, pad buttons and vibration (shared/player_settings.gd,
# ui/controls_options.gd, ui/name_entry.gd): entered with real input events,
# stored, and used by a running race.
extends SceneTree

const Settings = preload("res://shared/player_settings.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	call_deferred("run")


func _key(key: int, pressed: bool = true, unicode: int = 0) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	ev.keycode = key
	ev.unicode = unicode if pressed else 0
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	await process_frame


func _button(button: int, pressed: bool = true) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = 0
	ev.button_index = button
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	await process_frame


func _tap(key: int, unicode: int = 0) -> void:
	await _key(key, true, unicode)
	await _key(key, false)


func _unique() -> bool:
	var seen: Dictionary = {}
	for i: int in range(4):
		for key: int in Settings.of(i).keys.values():
			seen[key] = true
	return seen.size() == 32


func run() -> void:
	create_timer(60.0, true, false, true).timeout.connect(func(): print("CONTROLS FAILED: timeout"); quit(1))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.reload()
	_check(_unique(), "default keys never overlap")
	_check(Settings.DEFAULT_PAD.values().all(func(b): return Settings.DEFAULT_PAD.values().count(b) == 1), "default pad buttons never overlap")
	var ui = load("res://ui/controls_options.tscn").instantiate()
	ui.leave_on_back = false
	root.add_child(ui)
	await process_frame
	# Name by typing: a space or letter must not trigger a menu action.
	await _tap(KEY_DOWN)
	_check(ui.rows[ui.selected].kind == "name", "second row is the name")
	await _tap(KEY_ENTER)
	for _i: int in range(12):
		await _tap(KEY_BACKSPACE)
	for letter: String in "Lena W":
		await _tap(OS.find_keycode_from_string(letter.to_upper()) if letter != " " else KEY_SPACE, letter.unicode_at(0))
	await _tap(KEY_ENTER)
	_check(Settings.of(0).name == "Lena W" and ui.row_text(1).contains("Lena W"), "typed name")
	# The same on the pad: one letter up, one added.
	await _button(JOY_BUTTON_A)
	await _button(JOY_BUTTON_A, false)
	_check(is_instance_valid(ui.name_entry) and ui.name_entry.text == "Lena W", "pad opens the name entry")
	await _button(JOY_BUTTON_DPAD_UP)
	await _button(JOY_BUTTON_DPAD_UP, false)
	await _button(JOY_BUTTON_DPAD_RIGHT)
	await _button(JOY_BUTTON_DPAD_RIGHT, false)
	await _button(JOY_BUTTON_A)
	await _button(JOY_BUTTON_A, false)
	_check(Settings.of(0).name == "Lena XA", "name by pad: %s" % Settings.of(0).name)
	# Keys: new key, reserved key refused, taken key exchanged.
	ui.selected = 2
	await _tap(KEY_ENTER)
	await _tap(KEY_F5)
	_check(ui.waiting and Settings.of(0).keys.forward == KEY_W, "reserved key refused")
	await _tap(KEY_T)
	_check(not ui.waiting and Settings.of(0).keys.forward == KEY_T, "gas on T")
	ui.selected = 3
	await _tap(KEY_ENTER)
	await _tap(KEY_UP)
	_check(Settings.of(0).keys.back == KEY_UP and Settings.of(1).keys.forward == KEY_S and _unique(), "taken key is exchanged")
	await _tap(KEY_ENTER)
	await _tap(KEY_ESCAPE)
	_check(not ui.waiting and Settings.of(0).keys.back == KEY_UP, "Esc keeps the old key")
	for i: int in range(ui.rows.size()):
		if ui.rows[i].kind == "button" and ui.rows[i].action == "turbo":
			ui.selected = i
	await _tap(KEY_ENTER)
	await _button(JOY_BUTTON_X)
	await _button(JOY_BUTTON_X, false)
	_check(Settings.of(0).pad.turbo == JOY_BUTTON_X and Settings.of(0).pad.back == JOY_BUTTON_LEFT_SHOULDER, "pad buttons exchanged")
	ui.selected = ui.rows.size() - 3
	for _i: int in range(4):
		await _tap(KEY_LEFT)
	_check(Settings.of(0).vibration == 6, "vibration slider")
	_check(range(ui.rows.size()).all(func(i): return not ui.row_text(i).contains("[")), "every row has its text")
	Settings.reload()
	_check(Settings.of(0).name == "Lena XA" and Settings.of(0).keys.forward == KEY_T and Settings.of(0).pad.turbo == JOY_BUTTON_X and Settings.of(0).vibration == 6 and Settings.of(1).keys.forward == KEY_S, "all stored")
	ui.queue_free()
	await process_frame
	# In a running race.
	root.set_meta(&"lr2_race_config", {"humans": 2, "ai": 0, "laps": 1})
	var race = load("res://gameplay/splitscreen_race.tscn").instantiate()
	root.add_child(race)
	while not race.ready_for_race:
		await process_frame
	_check(race.players[0].name == "Lena XA" and race.players[1].name == "Spieler 2", "names in the race")
	await _key(KEY_T)
	_check((race._player_input(0) >> 8) & 0xFF == 4 and race._player_input(1) == 0, "T drives player 1 only")
	await _key(KEY_T, false)
	await _key(KEY_W)
	_check(race._player_input(0) == 0, "W no longer drives")
	await _key(KEY_W, false)
	await _key(KEY_S)
	_check((race._player_input(1) >> 8) & 0xFF == 4 and race._player_input(0) == 0, "S drives player 2")
	await _key(KEY_S, false)
	race.pad_override = [0]
	race._assign_pads()
	await _button(JOY_BUTTON_X)
	_check((race._player_input(0) >> 8) & 0xFF == 0x10, "pad X is turbo without reverse")
	await _button(JOY_BUTTON_X, false)
	await _button(JOY_BUTTON_LEFT_SHOULDER)
	_check((race._player_input(0) >> 8) & 0xFF == 1, "pad LB is reverse")
	await _button(JOY_BUTTON_LEFT_SHOULDER, false)
	race.queue_free()
	Settings.reset_controls(0)
	Settings.reset_controls(1)
	_check(_unique() and Settings.of(0).keys == Settings.DEFAULT_KEYS[0] and Settings.of(1).keys == Settings.DEFAULT_KEYS[1], "defaults restored")
	# New game: the name is in the savegame and comes back with a backup.
	var menu = load("res://ui/original_menu.tscn").instantiate()
	menu.launch_enabled = false
	root.add_child(menu)
	await process_frame
	var progress = menu._progress()
	progress.player_name = "Tom"
	progress.save()
	_check(str(menu.load_entries()).contains("Aktueller Spielstand  Tom"), "name in the load list")
	menu.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(progress.path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	await process_frame
	print("CONTROLS_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)