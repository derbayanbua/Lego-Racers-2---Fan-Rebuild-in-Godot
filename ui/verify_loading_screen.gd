# Loading picture over a scene change: right picture, covers the change, gone
# once the race is ready; a restarted battle starts anew.
extends SceneTree

const Loading = preload("res://ui/loading_screen.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	create_timer(120.0, true, false, true).timeout.connect(func(): print("LOADING_SCREEN FAILED: timeout"); quit(1))
	var assets = load("res://ui/original_menu_assets.gd").new()
	for world: String in ["sandy", "arctic", "dino", "mars", "carcraze"]:
		_check(Loading.quarters(world).all(func(q): return assets.texture(q) != null), "picture %s" % world)
	_check(assets.texture(Loading.word_path()) != null, "loading word")
	_check(Loading.change(self, "res://missing.tscn") == ERR_FILE_NOT_FOUND, "missing scene is reported")
	root.set_meta(&"lr2_race_config", {"humans": 2, "ai": 0, "track": 1, "world": "arctic", "battle": true})
	_check(Loading.change(self, "res://gameplay/world_track_race.tscn") == OK, "change accepted")
	await process_frame
	var layer: Node = root.get_node_or_null("LoadingScreen")
	_check(layer != null, "picture is up before the scene changes")
	_check(layer.get_node("PlayerName").text == preload("res://shared/player_settings.gd").of(0).name, "player name on the picture")
	var drawn: int = 0
	while is_instance_valid(layer):
		drawn = layer._drawn - layer._began
		await process_frame
	_check(drawn > 500, "the bar moved while the race was built (%d ms)" % drawn)
	_check(not root.disable_3d and not root.is_input_disabled(), "picture and keys are back")
	_check(Loading._took.size() == 1, "remembers how long it took")
	var race: Node = current_scene
	_check(race != null and "ready_for_race" in race and race.ready_for_race, "picture goes away when the race is ready")
	if race == null or not race.ready_for_race:
		finish()
		return
	race._battle_league_tick(0.1)
	race.battle.state = 6
	race._result_shown = true
	_check(race._everyone_home(), "battle is over")
	_check(race.restart_race().valid and not race._everyone_home() and not race._result_shown, "restart starts the battle anew")
	finish()


func finish() -> void:
	print("LOADING_SCREEN_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
