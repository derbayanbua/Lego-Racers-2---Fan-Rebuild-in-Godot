# Splitscreen League (menu 0x1a) and Battle entries of the original menu,
# without starting scenes (launch_enabled = false).
extends SceneTree

const MenuScene: PackedScene = preload("res://ui/original_menu.tscn")
const Race = preload("res://gameplay/original_track_race.gd")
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
	var menu = MenuScene.instantiate()
	menu.launch_enabled = false
	menu.quit_on_exit = false
	menu.progress = preload("res://progression/game_progress.gd").new()
	menu.progress.path = "res://work/no_progress.json" # without one all worlds are open
	root.add_child(menu)
	await process_frame
	_pick(menu, "goto:two_player")
	_pick(menu, "league")
	_check(menu.screen == "league" and menu.entries().size() == 6, "league menu with six places")
	_check(str(_pick(menu, "league_start").kind) == "league_empty", "start needs a track")
	_pick(menu, "league_add")
	_check(menu.screen == "world", "add -> world choice")
	_pick(menu, "goto:track_mars")
	_pick(menu, "wrace:mars:3")
	_check(menu.screen == "laps", "track choice opens the laps menu 0x1d")
	_pick(menu, "laps:4")
	_check(menu.screen == "league" and menu.league.races.size() == 1 and menu.league.races[0].world == 3 and menu.league.races[0].track == 3 and menu.league.races[0].laps == 4, "Mars 3 with 4 laps added, back in league")
	_check(menu.side_lines().size() == 10 and menu.side_lines()[0] == menu.assets.text("TRK_NM_MAR3") + "   4" and menu.side_lines()[1] == "-------", "ten places beside it")
	for _i: int in range(40):
		await process_frame
	_check(menu._side_box.size.x > 0.0 and menu._side_box.end.x < menu.size.x, "the box beside it stays in the picture")
	_pick(menu, "league_random")
	_check(menu.league.races.size() == 2, "random track added")
	_pick(menu, "league_change")
	_pick(menu, "goto:track")
	_pick(menu, "race:4")
	_pick(menu, "laps:2")
	_check(menu.league.races.size() == 2 and menu.league.races[1].world == 0 and menu.league.races[1].track == 4, "change replaces the last entry")
	_check(menu.entries().size() == 7, "two races: one can be marked")
	_pick(menu, "league_mark")
	_check(menu._marked() == 0 and menu.entries()[menu.selected].id == "league_mark", "marker goes round to the first race and stays selected")
	_pick(menu, "league_remove")
	_check(menu.league.races.size() == 1 and menu.league.races[0].world == 0, "the marked race is removed")
	_pick(menu, "league_change")
	_pick(menu, "goto:track_mars")
	_pick(menu, "wrace:mars:3")
	_pick(menu, "laps:4")
	_check(menu.league.races.size() == 1 and menu.league.races[0].world == 3, "and changed")
	var started: Dictionary = _pick(menu, "league_start")
	_check(started.get("league", false) and started.config.world == "mars" and started.config.track == 3 and started.config.league, "league starts its first race")
	while menu.screen != "title":
		menu.back()
	_pick(menu, "goto:two_player")
	_pick(menu, "battle")
	_check(menu.screen == "world", "battle -> world choice")
	var battle: Dictionary = _pick(menu, "goto:track_dino")
	_check(battle.get("battle", false) and battle.config.world == "dino" and battle.config.humans == 2 and battle.config.ai == 0, "battle in the Dino arena, two players, no AI")
	var cfg: Dictionary = Race.league_race_config({"world": 4, "track": 5, "laps": 3}, 2)
	_check(cfg.world == "carcraze" and cfg.track == 5 and cfg.laps == 3, "league entry -> race config")
	print("LEAGUE_MENU_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
