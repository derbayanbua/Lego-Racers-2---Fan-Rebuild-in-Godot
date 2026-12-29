# Start lights, start push and the two pieces of music (gameplay/start_signal.gd):
# godot --headless --path . -s gameplay/verify_start_signal.gd
extends SceneTree

const StartSignal = preload("res://gameplay/start_signal.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	for want: Array in [[0.5, -1.0], [2.1, -1.0], [2.4, 1.0], [2.16, 0.28], [2.64, 0.28], [2.525, 0.625], [2.7, 0.0]]:
		_check(absf(StartSignal.worth(want[0]) - want[1]) < 0.001, "gas at %.2f s: %.3f" % [want[0], StartSignal.worth(want[0])])
	var s := StartSignal.new()
	s.gas(0, true, 1.0)
	s.gas(0, true, 2.4)
	_check(s.take(0) == 0.0, "held too early stays too early")
	s.gas(0, true, 1.0)
	s.gas(0, false, 2.0)
	s.gas(0, true, 2.4)
	_check(is_equal_approx(s.take(0), 1.0), "let go and pressed again counts")
	root.set_meta(&"lr2_race_config", {"humans": 1, "ai": 1, "laps": 1, "track": 1})
	var race = load("res://gameplay/original_track_race.tscn").instantiate()
	root.add_child(race)
	while not race.ready_for_race:
		await physics_frame
	var lights = race.start_signal
	_check(lights.lamp_count() == 3, "three lights at the start gate")
	_check(lights.flares.all(func(f: Array) -> bool: return f.size() == 2 and not f[0].visible and f[0].material_override.albedo_texture != null), "two dark flares per light")
	var seen: Dictionary = {}
	var ticks: int = 0
	while race.players[0].race.snapshot().phase == "countdown":
		await physics_frame
		ticks += 1
		var key: String = str(lights._lamps.map(func(l: Array) -> String: return "R" if l[0].get_shader_parameter("emissive") == Vector3.RIGHT else "-"))
		if not seen.has(key):
			seen[key] = ticks / 60.0
		_check(race._banner_text(0, race.players[0].race.snapshot(), [0, 1] as Array[int], false).is_empty(), "no digits") if ticks == 100 else null
		lights._held[0] = 0.5 # as if pressed at the right moment
	_check(seen.size() == 4 and absf(ticks / 60.0 - 8.2) < 0.1, "dark, one, two, three red, go after 8.2 s: %s %d" % [str(seen), ticks])
	var car = race.players[0].vehicle
	_check(lights._lamps[0][0].get_shader_parameter("emissive") == Vector3.UP, "green")
	_check(lights.flares.all(func(f: Array) -> bool: return f[1].visible and f[1].material_override.albedo_color == Color.GREEN), "green flares")
	_check((-car.global_basis.z).dot(car.velocity) > 11.0, "push of 12.5: %s" % str(car.velocity))
	_check(float(car.control_state.transient_1f4) > 0.45, "more drive")
	_check(race.players[1].vehicle.velocity.length() < 5.0, "none for the opponent")
	var model: Node3D = null
	for part: Node in car.get_children():
		if str(part.name).begins_with("OriginalCar") or str(part.name).begins_with("CustomCar"):
			model = part
	for i: int in range(60):
		await physics_frame
	_check(model != null and absf(rad_to_deg(asin((-model.basis.z).y)) - 25.06) < 0.2, "nose 25 degrees up")
	for i: int in range(180):
		await physics_frame
	_check(model != null and absf((-model.basis.z).y) < 0.001, "nose down again")
	print("START_SIGNAL_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)