# Pictures of whole races as the player sees them: work/view-<name>.png.
# Argument: beginning of one name, or nothing for all.
extends SceneTree

const SANDY: String = "res://gameplay/original_track_race.tscn"
const WORLD: String = "res://gameplay/world_track_race.tscn"
# name, race, seconds after the start signal
const SHOTS := [
	["one", {"humans": 1, "ai": 5, "laps": 3, "track": 1}, [1.0, 6.0]],
	["split", {"humans": 2, "ai": 4, "laps": 3, "track": 2, "world": "arctic"}, [4.0]],
	["four", {"humans": 4, "ai": 2, "laps": 3, "track": 1, "world": "mars"}, [4.0]],
	["time", {"humans": 1, "ai": 0, "laps": 999, "track": 1, "world": "dino", "time_attack": true}, [3.0]],
	["bonus", {"humans": 1, "ai": 3, "laps": 99, "track": 1, "world": "arctic", "bonus": true, "variant": 1}, [3.0]],
	["demo", {"humans": 1, "ai": 5, "laps": 1, "track": 1, "world": "carcraze", "demo": true}, [3.0, 7.0]],
	["podium", {"humans": 1, "ai": 2, "laps": 1, "track": 1, "world": "dino", "foyer": true}, []],
	["talk", {"humans": 1, "ai": 0, "laps": 99, "track": 1, "explore": true, "weapons": false}, []]]


func _initialize() -> void: call_deferred("run")


func run() -> void:
	root.size = Vector2i(1280, 720)
	var only: String = "" if OS.get_cmdline_user_args().is_empty() else OS.get_cmdline_user_args()[0]
	for shot: Array in SHOTS:
		if str(shot[0]).begins_with(only):
			await _race(shot)
	print("RACE_VIEW_SHOTS_OK")
	quit(0)


func _race(shot: Array) -> void:
	root.set_meta(&"lr2_race_config", shot[1])
	var race = load(WORLD if shot[1].has("world") else SANDY).instantiate()
	race.change_scenes = false
	root.add_child(race)
	for _i: int in range(4000):
		await physics_frame
		if race.ready_for_race and (race.players[0].race.snapshot().phase == "racing" or shot[0] == "talk"):
			break
	if shot[0] == "podium":
		race._adventure_recorded = true
		race.players[0].place = 1
		race.players[0].finished = true
		race._win_film()
		for at: int in [2, 6, 11]:
			await _wait(4.0)
			await _save("podium-%d" % at)
	elif shot[0] == "talk":
		var talker: Dictionary = race.talk.talkers[0]
		race.players[0].vehicle.reset_motion(talker.position + Vector3(0, 1, 6), 0.0)
		await _wait(1.5)
		await _save("talk")
	var done: float = 0.0
	for at: float in shot[2]:
		for player: Dictionary in race.players: # everybody drives by himself
			if player.ai == null and shot[0] != "bonus":
				player.ai = race._autopilot()
		await _wait(at - done)
		done = at
		await _save("%s-%d" % [shot[0], int(at)])
	paused = false
	race.queue_free()
	await process_frame
	await process_frame


func _wait(seconds: float) -> void:
	for _i: int in range(int(seconds * 60.0)):
		await physics_frame


func _save(title: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://work/view-%s.png" % title))
