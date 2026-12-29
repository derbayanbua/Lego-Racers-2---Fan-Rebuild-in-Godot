# Pause/result menu of a race: entries and texts as original menus 0x23/0x29.
extends SceneTree

const Menu = preload("res://ui/race_menu_overlay.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	var m = Menu.new()
	root.add_child(m)
	await process_frame
	m.open_pause("battle")
	_check(m.visible and m.entries.size() == 5, "pause has five places")
	_check(m.t("PAUSED") == "PAUSE" and m.t("RESUME") == "WEITER", "original German texts")
	_check(m.t(str(m.entries[4].key)) == "Kampf beenden", "quit text by mode")
	var got: Array = []
	m.chosen.connect(func(a): got.append(a))
	m.cursor = 1
	_check(m.confirm() == "" and m.kind == "confirm", "restart asks first")
	_check(m.t("R_U_SURE") == "BIST DU SICHER?", "confirm heading")
	_check(m.cursor == 1 and m._asked == "RESTART" and m.t(str(m.entries[1].key)) == "NEIN", "no is chosen first")
	m.move(1)
	_check(m.cursor == 1 and m._fading == null and m.get_children().any(func(n: Node) -> bool: return n.get_script() == Menu), "up and down do nothing here, the old menu fades out")
	m._draw_lines(false)
	_check(m._places.size() == 2 and m._places[0].end.x < m._places[1].position.x and m._places[0].position.y == m._places[1].position.y, "yes and no in one line")
	m.adjust(-1)
	_check(m.confirm() == "restart", "confirmed restart")
	m.open_pause("battle")
	m.cursor = 4
	_check(m.confirm() == "" and m.kind == "confirm", "quit asks first")
	m.confirm()
	_check(m.kind == "pause" and str(m.entries[4].key) == "QUIT_BATTLE", "no goes back to the same pause menu")
	m.cursor = 4
	m.confirm()
	m.adjust(-1)
	_check(m.confirm() == "quit", "confirmed quit")
	m.open_pause("adventure", false)
	_check(m.entries.size() == 4 and not str(m.entries).contains("RESTART"), "foyer pause has no restart")
	m.open_pause("race")
	m.move(-1)
	_check(m.cursor == 4, "cursor wraps 0 -> last")
	m.cursor = 2
	var before: Dictionary = m.Audio.load_settings()
	m._audio = {"master": 8, "music": 8}
	m.adjust(-1)
	_check(m._audio.music == 8 and m.confirm() == "" and m.kind == "volume", "a volume has a menu of its own")
	m.adjust(-1)
	_check(int(m.Audio.load_settings().music) == 7 and int(m.Audio.load_settings().master) == 8, "music slider is stored")
	m.Audio.save_settings(before)
	_check(m.back() == "" and m.kind == "pause" and m.cursor == 2, "back to the volume's place in the list")
	_check(Menu.pointer_at(0.5).is_equal_approx(Vector2(0, -0.0651042)) and Menu.pointer_at(0.0).x < -0.03 and is_equal_approx(Menu.pointer_at(1.0).x, -Menu.pointer_at(0.0).x), "knob from left over the top to the right")
	_check(m.back() == "resume", "back resumes")
	m.open_result(true)
	# League: "Next Race" takes the place of "Play again" (own notes 2.4, corrected 18.11.).
	# Without an adventure there is no "Continue", the last entry leaves (0x4205AC).
	_check(m.entries.size() == 2 and str(m.entries[0].key) == "NEXT_RACE" and m.t("NEXT_RACE") == "Nächstes Rennen", "result with next race")
	m.open_result(false)
	_check(m.entries.size() == 2 and m.t(str(m.entries[0].key)) == "Noch mal fahren", "result without league")
	m.open_result(false, "END_OF_RACE", [], true, true, true)
	_check(m.entries.map(func(e): return e.action) == ["continue", "play_again", "replay", "explore", "leave"], "result in the adventure")
	print("RACE_MENU_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
