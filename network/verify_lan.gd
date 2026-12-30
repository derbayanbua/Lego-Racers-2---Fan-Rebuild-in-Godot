# Network game with two real instances on this computer, from the menu to the
# result and back: this one opens the game and starts a second one that joins.
#   godot --headless --path . -s res://network/verify_lan.gd -- --part=race|league|battle|leave
# Marker: LAN_CHECKS=<n> FAILURES=0
extends SceneTree

const LanSession = preload("res://network/lan_session.gd")
const PlayerSettings = preload("res://shared/player_settings.gd")
const Types = preload("res://gameplay/weapons/weapon_types.gd")
const FLAGS := "res://work/lan-test/"

var part: String = "race"
var joins: bool = false
var pictures: bool = false # --pictures: the one who joins opens a window and saves what it shows
var checks: int = 0
var failures: Array = []
var _over: bool = false


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--part="):
			part = arg.substr(7)
		joins = joins or arg == "--join"
		pictures = pictures or arg == "--pictures"
	var speed: float = 1.0 if pictures else 3.0
	Engine.time_scale = speed
	Engine.physics_ticks_per_second = int(60 * speed)
	Engine.max_physics_steps_per_frame = 24
	process_frame.connect(func(): if Time.get_ticks_msec() > 300000 and not _over: _check(false, "timeout"); _finish())
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
	print("%s %s: %s" % ["JOIN" if joins else "HOST", "ok  " if ok else "FAIL", label])


func _until(done: Callable, label: String, seconds: float = 60.0) -> bool:
	var end: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call():
		if _over or Time.get_ticks_msec() > end or _flagged("failed"): # the other one would wait in vain
			if not _over:
				_check(false, label)
				_flag("failed")
				_finish()
			return false
		await process_frame
	_check(true, label)
	return true


# Small files tell the other instance how far this one is.
func _flag(name: String, value: Variant = 1) -> void:
	var file := FileAccess.open(FLAGS + name + ".tmp", FileAccess.WRITE)
	file.store_string(var_to_str(value))
	file.close()
	DirAccess.rename_absolute(FLAGS + name + ".tmp", FLAGS + name)


func _flagged(name: String) -> bool:
	return FileAccess.file_exists(FLAGS + name)


func _told(name: String) -> Variant:
	return str_to_var(FileAccess.get_file_as_string(FLAGS + name))


func _menu():
	return current_scene.find_child("OriginalFrontend", true, false) if current_scene != null else null


func _at(screen: String) -> bool:
	var menu = _menu()
	return menu != null and menu.is_node_ready() and menu.screen == screen and not menu._leaving


func _race():
	return current_scene if current_scene != null and "lan" in current_scene and current_scene.lan != null else null


func _racing() -> bool:
	return _race() != null and _race().ready_for_race and _race().lan.running


func _pick(id: String) -> void:
	var menu = _menu()
	for i: int in range(menu.entries().size()):
		if str(menu.entries()[i].id).begins_with(id):
			menu.selected = i
			menu.confirm()
			return
	_check(false, "entry %s missing on %s" % [id, menu.screen])


func _picture(name: String) -> void:
	if pictures:
		await create_timer(1.0, true, false, true).timeout
		root.get_texture().get_image().save_png(FLAGS + name + ".png")


func _choose(race: Node, action: String) -> void:
	race._race_menu()
	race._on_race_menu(action)


func _key(action: String, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = PlayerSettings.own(0).keys[action]
	event.pressed = down
	Input.parse_input_event(event)


func _run() -> void:
	var other: int = -1
	if not joins:
		_static_checks()
		DirAccess.make_dir_recursive_absolute(FLAGS)
		for old: String in DirAccess.get_files_at(FLAGS):
			DirAccess.remove_absolute(FLAGS + old)
		var shown: Array = ["--rendering-method", "gl_compatibility", "--resolution", "1280x720", "--position", "5000,5000"] if pictures else ["--headless"]
		other = OS.create_process(OS.get_executable_path(), shown + ["--path", ProjectSettings.globalize_path("res://"),
			"--log-file", ProjectSettings.globalize_path(FLAGS + "join.log"), "-s", "res://network/verify_lan.gd", "--", "--part=" + part, "--join"] + (["--pictures"] if pictures else []))
	PlayerSettings.own(0).name = "BEN" if joins else "ANNA"
	var graphics = load("res://shared/graphics_settings.gd")
	graphics._cached = graphics.sanitize({"style": 1, "quality": 0})
	preload("res://ui/key_codes.gd").worlds = 0x1F
	change_scene_to_file("res://ui/main_menu.tscn")
	await _until(func(): return _at("title"), "menu is there")
	_pick("lan")
	if joins:
		await _join()
		await call("_join_" + part)
		_flag("joined_done", failures)
	else:
		_pick("lan_host")
		_check(_at("lan_lobby"), "host waits in the lobby")
		_pick("lan_mode:arcade")
		_check(_at("lan_lobby"), "no race without somebody else")
		await _until(_everybody_here, "somebody joined", 90.0)
		var ben: Dictionary = LanSession.current(self).members.back()
		if pictures:
			await create_timer(8.0, true, false, true).timeout
		_check(ben.name == "BEN" and ben.figure.size() == 4, "with name and figure")
		await call("_host_" + part)
		await _until(func(): return _flagged("joined_done"), "the other one is through", 90.0)
		if _flagged("joined_done"):
			for failure: String in _told("joined_done"):
				failures.append("JOIN " + failure)
		if other > 0 and OS.is_process_running(other):
			await create_timer(2.0, true, false, true).timeout
			if OS.is_process_running(other):
				OS.kill(other)
	_finish()


func _finish() -> void:
	if _over:
		return
	_over = true
	print("LAN_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)


func _everybody_here() -> bool:
	var session: Node = LanSession.current(self)
	return session != null and session.members.size() == 2 and session.why_not().is_empty()


# What comes over the net is checked before it is used.
func _static_checks() -> void:
	_check(LanSession.unpack(LanSession.pack(["state", 1.5])) == ["state", 1.5], "message there and back")
	_check(LanSession.unpack(PackedByteArray([1, 2, 3])).is_empty() and LanSession.unpack(PackedByteArray([255, 255, 255, 255, 1, 2])).is_empty(), "junk is dropped")
	_check(LanSession.unpack(PackedByteArray([20, 0, 0, 0, 1, 2, 3, 4])).is_empty(), "so is what does not unpack")
	var searching: Node = LanSession.new()
	for host: Array in [["10.0.0.2", 1], ["10.0.0.3", 2], ["10.0.0.4", 1]]:
		searching._note({"address": host[0], "port": 1, "name": "ANNA", "players": 1, "busy": false, "mark": host[1]})
	_check(searching.found.map(func(f): return f.address) == ["10.0.0.2", "10.0.0.3"], "two games of the same name stay two")
	searching.free()
	var dirty: Dictionary = LanSession.clean_profile({"name": 5, "figure": [1, 2, 99, 0], "car": {"chassis_id": 1, "bricks": [{"id": 1, "position": [NAN, 0, 0]}]}}, 1)
	_check(dirty.name is String and dirty.figure == PlayerSettings.DEFAULT_FIGURES[1] and dirty.car.is_empty(), "a broken profile becomes an ordinary one")
	_check(LanSession.clean_config({"lan": [{}, {}], "world": "../x"}).is_empty() and LanSession.clean_config({}).is_empty(), "no unknown world")
	var config: Dictionary = LanSession.clean_config({"lan": [{}, {}], "world": "mars", "ai": 99, "track": 9, "laps": 0, "story": true})
	_check(config.ai == 6 and config.track == 5 and config.laps == 1 and not config.has("story"), "race settings stay in range")


func _join() -> void:
	await _until(func(): return _at("lan") and LanSession.current(self).found.size() == 1, "finds the game by itself", 90.0)
	_pick("lan_join")
	await _until(func(): return _at("lan_lobby"), "in the lobby")
	_check(LanSession.current(self).members.map(func(m): return m.name) == ["ANNA", "BEN"], "sees both names")
	if part == "race":
		await _picture("lobby")


# Takes a car through every gate that is left, up to the end of its race.
func _finish_race(race: Node, index: int) -> void:
	var tracker = race.players[index].race
	for i: int in range(2000):
		if tracker.snapshot().phase != "racing":
			return
		var gate: Dictionary = tracker.gate_ahead()
		if gate.is_empty():
			tracker.observe_motion(Vector3.ZERO, Vector3.UP * 0.01) # names the first gate
		else:
			tracker.observe_motion(gate.position - gate.normal * 0.8, gate.position + gate.normal * 0.8)


# --------------------------------------------------------------- a whole race

func _host_race() -> void:
	for id: String in ["lan_mode:arcade", "goto:track", "race:1", "laps:1", "ai:1"]:
		_pick(id)
	await _until(_racing, "race runs once both have loaded", 120.0)
	var race = _race()
	_check(race.players.size() == 3 and race.players[1].name == "BEN" and not race.players[1].has("viewport"), "two people, one computer car, one view")
	await _until(func(): return race.players[1].race.snapshot().phase == "racing", "start")
	var start: Vector3 = race.players[1].vehicle.global_position
	await _until(func(): return race.players[1].vehicle.global_position.distance_to(start) > 8.0, "the other one drives with their own keys")
	_check(race._player_input(0) == 0 and race.lan.inputs[1].packed != 0, "without touching the host's: %s %s" % [race._player_input(0), race.lan.inputs[1]])
	_flag("driven")
	await _until(func(): return _flagged("released"), "keys are let go")
	race.players[0].human = false # the computer drives for the host
	race.players[0].ai = race._autopilot()
	var biggest: int = 0
	var last: Vector3 = race.players[0].vehicle.global_position
	var driven: float = 0.0 # the way, a lap ends where it began
	var end: int = Time.get_ticks_msec() + 20000 # about a minute of racing
	while Time.get_ticks_msec() < end:
		biggest = maxi(biggest, LanSession.pack(["rest", race.weapons.to_row(), race.mobiles.to_row()]).size())
		await physics_frame
		driven += minf(last.distance_to(race.players[0].vehicle.global_position), 3.0) # being put back is no driving
		last = race.players[0].vehicle.global_position
	_check(driven > 50.0, "the race goes on")
	for i: int in [2, 0, 1]:
		_finish_race(race, i)
		await physics_frame
	await _until(func(): return race.players.all(func(p): return p.finished), "everybody is home", 10.0)
	print("HOST biggest weapons and objects: %d bytes" % biggest)
	_flag("places", race.players.map(func(p): return [p.place, snappedf(p.finish_time, 0.01)]))
	await _until(func(): return race.race_menu != null and race.race_menu.visible, "result")
	await _until(func(): return _flagged("seen_result"), "the other one sees it too")
	race.players[0].human = true
	_choose(race, "restart")
	await _until(func(): return race.players[0].race.snapshot().phase == "racing" and _flagged("again"), "once more for both")
	_choose(race, "quit")
	await _until(func(): return _at("lan_lobby") and _everybody_here(), "both back in the lobby")
	_flag("back")


func _join_race() -> void:
	await _until(_racing, "race shows", 120.0)
	var race = _race()
	_check(race.lan.me == 1 and race.players[1].has("viewport") and not race.players[0].has("viewport"), "own car, own view")
	await _until(func(): return race.players[1].race.snapshot().phase == "racing", "start")
	print("JOIN states %d, fps %d" % [race.lan._states.size(), Engine.get_frames_per_second()])
	var start: Vector3 = race.players[1].vehicle.global_position
	_key("forward", true)
	await _until(func(): return race.players[1].vehicle.global_position.distance_to(start) > 5.0, "my key moves my car")
	await _until(func(): return _flagged("driven"), "the host saw it")
	_key("forward", false)
	_flag("released")
	await _picture("race")
	await create_timer(8.0, true, false, true).timeout
	await _picture("race2")
	await _until(func(): return race.race_menu != null and race.race_menu.visible, "result", 200.0)
	var seen: Array = race.players.map(func(p): return [p.place, snappedf(p.finish_time, 0.01)])
	_check(str(seen) == str(_told("places")), "same places and times as at the host: %s %s" % [seen, _told("places")])
	_check(race.race_menu.entries.map(func(e): return e.action) == ["replay", "continue"], "a replay of one's own, the rest is the host's")
	await _picture("result")
	_choose(race, "replay")
	await _until(func(): return race.replay.time > 1.0, "replay runs")
	_check(race.replay.length() > 10.0 and not race.race_menu.visible, "of the whole race: %.0f s" % race.replay.length())
	await _picture("replay")
	_flag("seen_result")
	await _until(func(): return race.lan.turn == 1 and race.players[0].race.snapshot().phase == "racing" and not race.race_menu.visible and race.replay.time < 0.0, "restart arrives in the middle of it")
	_flag("again")
	await _until(func(): return _at("lan_lobby"), "back in the lobby")
	await _until(func(): return _flagged("back"), "seen by the host")


# ------------------------------------------------------ league of two races

func _host_league() -> void:
	_pick("lan_mode:league")
	var menu = _menu()
	menu.league.races = [{"world": 0, "track": 1, "laps": 1}, {"world": 3, "track": 1, "laps": 1}]
	_pick("league_start")
	for number: int in [1, 2]:
		await _until(func(): return _racing() and not _race().players[0].finished, "league race %d runs" % number, 120.0)
		var race = _race()
		await _until(func(): return race.players[1].race.snapshot().phase == "racing", "start")
		_finish_race(race, 1)
		await _until(func(): return race.players[1].finished, "the other one wins")
		_finish_race(race, 0)
		await _until(func(): return race.race_menu != null and race.race_menu.visible, "result")
		_check(race.league.wins_of(1) == number and race.league.wins_of(0) == 0, "the win counts for them")
		_flag("wins%d" % number, race._result_lines())
		await _until(func(): return _flagged("seen%d" % number), "the other one sees the score")
		_choose(race, "next_race" if number == 1 else "quit")
		await _until(func(): return current_scene != race, "on")
	await _until(func(): return _at("lan_lobby") and _everybody_here(), "both back in the lobby")
	_flag("back")


func _join_league() -> void:
	for number: int in [1, 2]:
		await _until(func(): return _racing() and not _race().players[0].finished, "league race %d shows" % number, 120.0)
		var race = _race()
		await _until(func(): return race.race_menu != null and race.race_menu.visible, "result")
		await _until(func(): return _flagged("wins%d" % number), "the host has it")
		var lines: Array = race._result_lines()
		_check(var_to_str(lines) == var_to_str(_told("wins%d" % number)), "same score as at the host: %s" % str(lines))
		_flag("seen%d" % number)
		await _until(func(): return not is_instance_valid(race) or current_scene != race, "on")
	await _until(func(): return _at("lan_lobby"), "back in the lobby")
	await _until(func(): return _flagged("back"), "seen by the host")


# --------------------------------------------------------- battle with weapons

func _host_battle() -> void:
	for id: String in ["lan_mode:battle", "goto:track"]:
		_pick(id)
	await _until(_racing, "battle runs", 120.0)
	var race = _race()
	await _until(func(): return race.battle != null and race.battle.state == 3, "fight")
	race.weapons.give(1, Types.SHOCKWAVE)
	_flag("armed")
	await _until(func(): return race.weapons.effects.any(func(e): return e.owner == 1 and e.type == Types.SHOCKWAVE), "the other one fires with their own key")
	await _until(func(): return race.weapons.states[0].hits_taken > 0, "and hits")
	await _until(func(): return _flagged("seen_hit"), "the other one sees it")
	_flag("go")
	await _until(func(): return race.players[1].get("gone", false), "the other one is gone", 30.0)
	await _until(func(): return race.battle.out[1] and race.battle.outcome_key(0) != race.battle.outcome_key(1), "which decides the battle")
	await _until(func(): return race.race_menu != null and race.race_menu.visible, "result")
	_choose(race, "quit")
	await _until(func(): return _at("lan_lobby") and LanSession.current(self).members.size() == 1, "back in the lobby alone")


func _join_battle() -> void:
	await _until(_racing, "battle shows", 120.0)
	var race = _race()
	await _until(func(): return race.battle != null and race.battle.state == 3 and _flagged("armed"), "fight")
	await _until(func(): return race.weapons.states[1].held == Types.SHOCKWAVE, "my weapon arrives")
	_key("fire", true)
	await _until(func(): return race.weapons.effects.any(func(e): return e.owner == 1 and e.type == Types.SHOCKWAVE and is_instance_valid(e.node)), "my shot shows")
	_key("fire", false)
	await _until(func(): return race.weapons.states[0].hits_taken > 0 and race.players[0].vehicle.health < race.players[0].vehicle.HEALTH_MAX, "and what it does")
	_flag("seen_hit")
	await _until(func(): return _flagged("go"), "enough")


# ------------------------------------------- somebody leaves, the host leaves

func _host_leave() -> void:
	for id: String in ["lan_mode:arcade", "goto:track_mars", "wrace:mars:1", "laps:1", "ai:0"]:
		_pick(id)
	await _until(_racing, "race in another world", 120.0)
	var race = _race()
	await _until(func(): return race.players[1].race.snapshot().phase == "racing", "start")
	_flag("go")
	await _until(func(): return race.players[1].get("gone", false), "the other one leaves")
	var from: Vector3 = race.players[1].vehicle.global_position
	await _until(func(): return race.players[1].vehicle.global_position.distance_to(from) > 15.0, "the computer drives on")
	_choose(race, "quit")
	await _until(func(): return _at("lan_lobby"), "back in the lobby")
	_flag("open")
	await _until(_everybody_here, "the other one is back")
	for id: String in ["lan_mode:arcade", "goto:track", "race:2", "laps:1", "ai:0"]:
		_pick(id)
	await _until(_racing, "next race", 120.0)
	LanSession.current(self).close()


func _join_leave() -> void:
	await _until(_racing, "race in another world shows", 120.0)
	_check(str(_race()._race_config.get("world", "")) == "mars", "the host's world")
	await _until(func(): return _flagged("go"), "start")
	_choose(_race(), "quit")
	await _until(func(): return _at("lan"), "back at the search")
	await _until(func(): return _flagged("open") and LanSession.current(self).found.size() == 1 and not LanSession.current(self).found[0].busy, "the game is open again")
	_pick("lan_join")
	await _until(func(): return _at("lan_lobby"), "in again")
	await _until(func(): return _race() != null, "next race", 120.0)
	await _until(func(): return _at("lan") and _menu()._status.text.contains("verloren"), "host gone: back in the menu, which says so", 90.0)
