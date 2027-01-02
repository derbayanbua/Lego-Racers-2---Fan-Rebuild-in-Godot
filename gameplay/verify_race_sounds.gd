# Engine, skid and turbo loops, start signal, gate and finish sounds, sounds of
# the world objects (gameplay/race_sounds.gd).
extends SceneTree

const Sounds = preload("res://gameplay/race_sounds.gd")

var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _near(got: Array, want: Array) -> bool:
	return is_equal_approx(got[0], want[0]) and is_equal_approx(got[1], want[1])


func _initialize() -> void:
	# Values read from 0x444DB0; below 12 the engine idles.
	_check(_near(Sounds.engine(1, 40.0).run, [1.1, 0.8]) and _near(Sounds.engine(1, 40.0).idle, [0.75 + 40.0 / 85.0, 0.3]), "small engine")
	_check(Sounds.engine(0, 0.0) == Sounds.engine(0, 12.0) and _near(Sounds.engine(5, 64.0).run, [1.3, 0.6]), "idling and hovering")
	root.set_meta(&"lr2_race_config", {"humans": 2, "ai": 1, "laps": 2, "track": 1, "world": "sandy"})
	var race = load("res://gameplay/original_track_race.tscn").instantiate()
	root.add_child(race)
	for _i: int in range(1500):
		await physics_frame
		if race.ready_for_race and race.players[0].race.snapshot().phase == "racing":
			break
	for _i: int in range(3):
		await physics_frame
	var sounds = race.sounds
	for kind: Array in Sounds.ENGINES:
		_check(kind.all(func(f): return sounds._stream(f, true) != null), "files of %s" % str(kind))
	for file: String in [Sounds.SKID, Sounds.TURBO, Sounds.TURBO_START, Sounds.PIT_HUM, "COMMON/321", "COMMON/GO", "COMMON/CHECKPT",
			"FANFARE/FF_FLAP", "FANFARE/FF_WIN", "FANFARE/FF_LOSE", "FANFARE/FF_GOLD", "FANFARE/FF_CARBO", "FRONT END/DELETE", "FRONT END/NEWBRICK"] + Sounds.STEPS.values():
		_check(sounds._stream(file, false) != null, "file " + file)
	_check(sounds.played.count("COMMON/321") == 3 and sounds.played.count("COMMON/GO") == 1, "start signal: " + str(sounds.played))
	_check(sounds.cars.size() == race.players.size() and race.players[1].viewport.audio_listener_enable_3d, "every car, every view")
	var car: Dictionary = sounds.cars[0]
	_check(car.loops.size() == 5 and car.loops.run.playing and car.loops.idle.playing and not car.loops.turbo.playing, "engine runs at the start")
	_check(not sounds.world.is_empty() and sounds.world.all(func(p): return p.playing), "%d sounds of the world" % sounds.world.size())
	# Strong turbo: one bang, the loop fades in and out.
	var vehicle = race.players[0].vehicle
	vehicle.turbo_strength = 0.5
	for _i: int in range(5):
		sounds._tick_car(car, vehicle, 1.0 / 30.0)
	_check(sounds.played.count(Sounds.TURBO_START) == 1 and is_equal_approx(car.turbo, 0.5) and car.loops.turbo.playing, "turbo")
	vehicle.turbo_strength = 0.0
	vehicle.wheel_slip.fill(8.0)
	for _i: int in range(6):
		sounds._tick_car(car, vehicle, 1.0 / 30.0)
	_check(not car.loops.turbo.playing and car.loops.skid.playing and is_equal_approx(car.skid, 0.6), "skidding")
	sounds.hum(0)
	sounds._tick_car(car, vehicle, 1.0 / 30.0)
	_check(car.loops.hum.playing, "pit hums")
	# Finish.
	race.players[0].finished = true
	race.players[0].place = 1
	race.players[1].finished = true
	race.players[1].place = 2
	for i: int in range(2):
		sounds._tick_signals(sounds.cars[i], race.players[i])
		sounds._tick_signals(sounds.cars[i], race.players[i])
	_check(sounds.played.count("FANFARE/FF_WIN") == 1 and sounds.played.count("FANFARE/FF_LOSE") == 1, "one fanfare each")
	var music: Node = root.get_node("Music")
	var bus: float = AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")) + AudioServer.get_bus_volume_db(0)
	_check(music._player.volume_db + bus <= linear_to_db(0.11) + 0.01, "the music steps back for it")
	music._process(4.0)
	_check(is_equal_approx(music._player.volume_db, 0.0), "and comes back after 3.9 s")
	race.free()
	print("RACE_SOUNDS_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
