# Parts, weight and drivetrain of an own car have to reach the four-wheel
# physics: top speed, pull and braking change, a stock car stays as it is.
# Godot --headless --path . --script res://vehicles/verify_builder_tuning.gd
extends SceneTree

const P = preload("res://vehicles/source_drive_profile.gd")
const Body = preload("res://vehicles/reference_vehicle_body.gd")
const Race = preload("res://gameplay/original_track_race.gd")
const Upgrades = preload("res://progression/upgrade_effects.gd")

var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(shape)
	root.add_child(floor_body)
	var stock: Array = await _drive({"engine": 1, "tyres": 1, "shield": 1})
	var engine: Array = await _drive({"engine": 5, "tyres": 1, "shield": 1})
	var tyres: Array = await _drive({"engine": 1, "tyres": 5, "shield": 1})
	print("top speed, way to stop: stock %s, engine 5 %s, tyres 5 %s" % [stock, engine, tyres])
	_check(stock[0] > 20.0, "the stock car drives")
	var promised: float = Upgrades.factors({"engine": 5, "tyres": 1, "shield": 1}).speed
	# The drag of the air is not scaled with it, so a little more is right.
	_check(absf(engine[0] / stock[0] - promised) < 0.03, "engine 5 is as much faster as the builder says")
	_check(absf(tyres[0] - stock[0]) < 0.5, "tyres leave the top speed alone")
	_check(tyres[1] < stock[1] - 0.2, "tyres 5 brake better")
	_check(P.wheel_step(40.0, 9000.0, 0.0, 0.0, true, 0.01) == P.wheel_step(40.0, 9000.0, 0.0, 0.0, true, 0.01, 1.0), "factor 1 is the original")
	# "Classic" knows neither parts nor weight nor drivetrains.
	var Settings = preload("res://shared/graphics_settings.gd")
	var before: Dictionary = Settings.current()
	for style: int in [0, 1]:
		Settings._cached = Settings.sanitize({"style": style})
		var race = Race.new()
		var car = Body.new()
		root.add_child(car)
		car.configure(race._source_parameters(), race._vehicle_tuning())
		var plain: Dictionary = car.rebuild_tuning.duplicate()
		race._apply_upgrades(car, {"upgrades": {"engine": 5, "tyres": 1, "shield": 1}})
		_check((car.rebuild_tuning == plain and not car.has_meta(&"lr2_shield")) == (style == 0), "%s %s the parts" % [Settings.STYLE_NAMES[style], "ignores" if style == 0 else "uses"])
		_check(preload("res://worlds/custom_car_model.gd").max_bricks() == [35, 60][style], "%s allows %d bricks" % [Settings.STYLE_NAMES[style], [35, 60][style]])
		car.free()
		race.free()
	Settings._cached = before
	print("BUILDER_TUNING_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), failures])
	quit(1 if not failures.is_empty() else 0)


# [top speed, way until it stands]
func _drive(parts: Dictionary) -> Array:
	var race = Race.new()
	var car = Body.new()
	root.add_child(car)
	car.configure(race._source_parameters(), race._vehicle_tuning())
	race.free()
	car.rebuild_tuning = Upgrades.apply(car.rebuild_tuning, parts)
	car.global_position = Vector3(0.0, 1.0, 0.0)
	for _i: int in range(1500):
		car.set_raw_input(0x400) # forward
		await physics_frame
	var top: float = car.velocity.length()
	var from: Vector3 = car.global_position
	for _i: int in range(900):
		car.set_raw_input(0x200) # brake
		await physics_frame
		if car.velocity.length() < 1.0:
			break
	var way: float = car.global_position.distance_to(from)
	car.free()
	return [snappedf(top, 0.01), snappedf(way, 0.01)]
