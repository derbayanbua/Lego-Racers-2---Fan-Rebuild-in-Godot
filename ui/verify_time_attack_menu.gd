# One player Time Attack / Best Times and the world locks from the progress.
extends SceneTree

const MenuScene: PackedScene = preload("res://ui/original_menu.tscn")
const Progress = preload("res://progression/game_progress.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _pick(menu, id: String) -> Dictionary:
	for i: int in range(menu.entries().size()):
		if str(menu.entries()[i].id) == id:
			menu.selected = i
			return menu.confirm()
	failures.append("entry %s missing on %s" % [id, menu.screen])
	return {}


func _initialize() -> void:
	var p = Progress.new()
	p.path = "res://work/test_menu_progress.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.path))
	var menu = MenuScene.instantiate()
	menu.launch_enabled = false
	menu.quit_on_exit = false
	menu.progress = p
	root.add_child(menu)
	await process_frame
	_check(menu.world_open("xalax") or menu.world_open("carcraze"), "no stored progress: all worlds open")
	p.record_race(0, 1, 1)
	p.save()
	_check(not menu.world_open("mars") and menu.world_open("sandy"), "stored progress: original locks")
	_pick(menu, "goto:one_player")
	_pick(menu, "time_attack")
	_check(menu.screen == "world", "time attack -> world")
	_check(str(_pick(menu, "goto:track_mars").kind) == "locked", "locked world refused")
	_pick(menu, "goto:track")
	var started: Dictionary = _pick(menu, "race:2")
	_check(started.config.time_attack and started.config.ai == 0 and started.config.humans == 1 and started.config.laps == 999, "time attack: alone, no opponents, no end (0x428789)")
	p.submit_time(0, 2, "time_attack", 75.25, "Spieler 1")
	_check(menu.side_lines()[1] == "1:15.25" and menu.side_lines()[2] == "Spieler 1", "the best lap stands beside the chosen track")
	while menu.screen != "title":
		menu.back()
	_pick(menu, "goto:one_player")
	_pick(menu, "bonus_game")
	_pick(menu, "goto:track")
	_check(str(_pick(menu, "bonus:1").kind) == "not_implemented" and menu.background_colour() == "ORANGE", "a bonus game nobody found stays locked")
	p.enter_vortex(0, 0)
	var place: int = 0 if p.vortex_found(0, 0) else 1
	_check(menu.entries()[place].enabled and not menu.entries()[1 - place].enabled, "the found one is open")
	while menu.screen != "title":
		menu.back()
	_pick(menu, "goto:one_player")
	_pick(menu, "best_times")
	var shown: Dictionary = _pick(menu, "goto:track")
	_check(str(shown.kind) == "best_times" and str(shown.lines[1]).contains("1:15.25"), "best times list Sandy track 2")
	for i: int in range(1, 5):
		p.record_race(0, i, 1)
	p.save()
	_check(menu.world_open("dino"), "four Sandy wins open Dino Island")
	var complete := Progress.new()
	complete.from_dict(JSON.parse_string(FileAccess.get_file_as_string("res://work/savegames/lr2_progress.json")))
	_check(complete.unlocked_worlds().size() == 5 and complete.track_unlocked(4, 5), "complete savegame opens everything")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.path))
	print("TIME_ATTACK_MENU_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
