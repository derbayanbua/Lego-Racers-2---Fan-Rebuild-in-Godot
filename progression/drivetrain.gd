# Realistic drivetrains (rebuild extension, ),
# optional via the setting "Realistische Antriebe" (default off).
#
# The original drives all four wheels for every car (own notes
# rad_parameter: drive share front 4 / rear 6). This option gives every
# builder chassis a drivetrain like its real-world counterpart:
#  - AWD (Allrad): off-road and work vehicles. The police car is AWD by the
#    original story text TOWNHALL4 ("mein Allrad-Polizeiauto").
#  - RWD (Hinterrad): buggies, trucks, sports and racing cars.
#  - FWD (Frontantrieb): the post van, light hover/surf vehicles.
# Real-world trade-offs (rebuild balancing):
#  - FWD: stable and safe under braking, but understeers and pulls away less.
#  - RWD: quickest pull and top speed, agile (oversteer), brakes a bit worse.
#  - AWD: best traction off the line, but the extra shafts weigh +2 bricks
#    and cost a little top speed.
extends RefCounted

const FWD := "front"
const RWD := "rear"
const AWD := "all"
const LABELS := {FWD: "Frontantrieb", RWD: "Hinterradantrieb", AWD: "Allrad"}

const BY_CHASSIS := {
	0: AWD, 1: RWD, 2: AWD, 3: AWD, 4: RWD, 5: RWD, 6: FWD, 7: RWD,
	8: AWD, 9: AWD, 10: RWD, 11: AWD, 12: AWD, 13: AWD, 14: FWD, 15: AWD,
	16: AWD, 17: RWD, 18: RWD, 19: AWD, 20: RWD, 21: AWD, 22: AWD, 23: RWD,
	24: RWD, 25: RWD, 26: RWD, 27: RWD, 28: FWD, 29: FWD, 30: FWD, 31: AWD,
	32: RWD, 33: RWD, 34: RWD, 35: RWD, 36: RWD, 37: RWD, 38: RWD, 39: RWD,
}

const FACTORS := {
	FWD: {"accel": 0.96, "speed": 1.00, "steer": 0.94, "brake": 1.04},
	RWD: {"accel": 1.04, "speed": 1.03, "steer": 1.06, "brake": 0.96},
	AWD: {"accel": 1.08, "speed": 0.97, "steer": 1.00, "brake": 1.02},
}
const EXTRA_WEIGHT := {FWD: 0.0, RWD: 0.0, AWD: 2.0}

const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const SETTINGS_PATH := "user://settings/gameplay.cfg"
static var _enabled_cache: int = -1


static func enabled() -> bool:
	if _enabled_cache < 0:
		var cfg := ConfigFile.new()
		_enabled_cache = 1 if cfg.load(SETTINGS_PATH) == OK and bool(cfg.get_value("gameplay", "realistic_drive", false)) else 0
	return _enabled_cache == 1


# The option belongs to the version "Modified".
static func active() -> bool:
	return enabled() and GraphicsSettings.improved()


static func set_enabled(on: bool) -> Error:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("gameplay", "realistic_drive", on)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SETTINGS_PATH.get_base_dir()))
	_enabled_cache = 1 if on else 0
	return cfg.save(SETTINGS_PATH)


# For tests: force the value without touching the settings file.
static func override_enabled(on: bool) -> void:
	_enabled_cache = 1 if on else 0


static func of_chassis(chassis_id: int) -> String:
	return str(BY_CHASSIS.get(chassis_id, AWD))


# Neutral (all 1.0, no weight) while the option is off.
static func factors(chassis_id: int) -> Dictionary:
	if not active():
		return {"accel": 1.0, "speed": 1.0, "steer": 1.0, "brake": 1.0}
	return FACTORS[of_chassis(chassis_id)]


static func extra_weight(chassis_id: int) -> float:
	return float(EXTRA_WEIGHT[of_chassis(chassis_id)]) if active() else 0.0


static func apply(tuning: Dictionary, chassis_id: int) -> Dictionary:
	var f: Dictionary = factors(chassis_id)
	var t: Dictionary = tuning.duplicate(true)
	t.drive_to_acceleration = float(t.drive_to_acceleration) * f.accel
	t.max_forward_speed = float(t.max_forward_speed) * f.speed
	t.steer_to_yaw_rate = float(t.steer_to_yaw_rate) * f.steer
	t.brake_to_deceleration = float(t.brake_to_deceleration) * f.brake
	return t


# Wheel indices that drive: 0/1 front, 2/3 rear (original_car_model order).
static func driven_wheels(chassis_id: int) -> Array:
	match of_chassis(chassis_id):
		FWD:
			return [0, 1]
		RWD:
			return [2, 3]
	return [0, 1, 2, 3]


static var _blink_material: ShaderMaterial = null


# Soft pulsing glow on the driven wheels (only with the option on).
static func mark_wheels(body: Node3D, chassis_id: int) -> void:
	if not active():
		return
	if _blink_material == null:
		var shader := Shader.new()
		shader.code = "shader_type spatial;\nrender_mode blend_add, unshaded, cull_back;\nuniform vec4 tint : source_color = vec4(1.0, 0.75, 0.15, 1.0);\nvoid fragment() {\n\tfloat p = 0.5 + 0.5 * sin(TIME * 3.0);\n\tALBEDO = tint.rgb * (0.15 + 0.35 * p);\n}\n"
		_blink_material = ShaderMaterial.new()
		_blink_material.shader = shader
	for i: int in driven_wheels(chassis_id):
		var wheel: Node = body.find_child("Wheel%d" % i, true, false)
		if wheel == null:
			continue
		for mi: Node in wheel.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).material_overlay = _blink_material
		if wheel is MeshInstance3D:
			(wheel as MeshInstance3D).material_overlay = _blink_material
