# Rebuild gamepad -> existing raw control format. No original actionmap or
# device/hardware parity claimed. This adapter never modifies InputMap.
# Godot standard axes: left X, right trigger throttle, left trigger brake;
# A is a temporary explicit Rebuild reverse button. Main owns device assignment.
# Steering remains analog (signed byte2). Byte1 has only DIGITAL drive/brake
# bits: trigger magnitudes are deadzoned then thresholded, not analog gas/brake.
extends RefCounted

static func project(sample: Dictionary, tuning: Dictionary) -> Dictionary:
	var error: String = _tuning_error(tuning)
	if not error.is_empty():
		return _neutral(false, error)
	if typeof(sample.get("connected")) != TYPE_BOOL:
		return _neutral(false, "sample.connected requires bool")
	if not sample.connected:
		return _neutral(true)
	for key: String in ["steering", "throttle", "brake"]:
		if not _number(sample.get(key)):
			return _neutral(false, "missing/nonfinite axis: " + key)
	if float(sample.steering) < -1.0 or float(sample.steering) > 1.0:
		return _neutral(false, "steering axis outside -1..1")
	if float(sample.throttle) < 0.0 or float(sample.throttle) > 1.0 or float(sample.brake) < 0.0 or float(sample.brake) > 1.0:
		return _neutral(false, "trigger axis outside 0..1")
	if typeof(sample.get("reverse_pressed")) != TYPE_BOOL:
		return _neutral(false, "reverse_pressed requires bool")
	var opt_error: String = _optional_error(sample)
	if not opt_error.is_empty():
		return _neutral(false, opt_error)
	var stick: float = _deadzone(float(sample.steering), float(tuning.steer_deadzone))
	# Optional D-pad steering (same sign domain as the stick: right = +1) only
	# applies while the stick rests inside its deadzone.
	if stick == 0.0 and sample.has("dpad_steering"):
		stick = float(sample.dpad_steering)
	var steering: float = stick * int(tuning.steering_sign)
	var throttle: float = _deadzone(float(sample.throttle), float(tuning.trigger_deadzone))
	var brake: float = _deadzone(float(sample.brake), float(tuning.trigger_deadzone))
	var digital_throttle: bool = throttle >= float(tuning.activation_threshold) or bool(sample.get("throttle_pressed", false))
	var digital_brake: bool = brake >= float(tuning.activation_threshold)
	var raw: int = 0
	if digital_throttle:
		raw |= 4
	if digital_brake:
		raw |= 2
	if sample.reverse_pressed:
		raw |= 1
	var signed_steering: int = int(roundf(steering * 127.0))
	var packed: int = (raw << 8) | ((signed_steering & 255) << 16)
	return {"valid": true, "packed_input": packed, "connected": true, "steering": steering, "throttle": throttle, "brake": brake, "digital_throttle": digital_throttle, "digital_brake": digital_brake, "error": ""}


# Stateless poll: no device (-1), disconnected assignment or missing device
# returns neutral every call. Never reassign another pad behind the caller's back.
# A previously held axis cannot survive disconnect through adapter-local state.
static func poll(device_id: Variant, tuning: Dictionary) -> Dictionary:
	var error: String = _tuning_error(tuning)
	if not error.is_empty():
		return _neutral(false, error)
	if typeof(device_id) != TYPE_INT or device_id < -1 or device_id > 0x7fffffff:
		return _neutral(false, "device_id requires integer -1 or nonnegative ID")
	if device_id == -1 or not Input.get_connected_joypads().has(device_id):
		return _neutral(true)
	return project({"connected": true, "steering": Input.get_joy_axis(device_id, JOY_AXIS_LEFT_X), "throttle": Input.get_joy_axis(device_id, JOY_AXIS_TRIGGER_RIGHT), "brake": Input.get_joy_axis(device_id, JOY_AXIS_TRIGGER_LEFT), "reverse_pressed": Input.is_joy_button_pressed(device_id, JOY_BUTTON_A)}, tuning)


# Splitscreen pad layout (REBUILD-ANNAHME): the original readme only says the
# controller layout was freely definable; no fixed original pad layout is
# known. Conventional XInput layout used here:
#   gas: RT or A        brake: LT        reverse: X   (buttons can be changed)
#   steer: left stick X, D-pad left/right when the stick is centred
# Item (B/RB) and pause (Start) have no consumer in the splitscreen race yet;
# pad_buttons(reports them so a later consumer can bind them.
# poll(above stays unchanged for the drive preview (A = reverse there).
# connected: optional device list (tests inject synthetic pads); null = Input.
static func poll_pad(device_id: Variant, tuning: Dictionary, connected: Variant = null, buttons: Dictionary = {}) -> Dictionary:
	var error: String = _tuning_error(tuning)
	if not error.is_empty():
		return _neutral(false, error)
	if typeof(device_id) != TYPE_INT or device_id < -1 or device_id > 0x7fffffff:
		return _neutral(false, "device_id requires integer -1 or nonnegative ID")
	var pads: Array = Input.get_connected_joypads() if connected == null else connected
	if device_id == -1 or not pads.has(device_id):
		return _neutral(true)
	var dpad: float = 0.0
	if Input.is_joy_button_pressed(device_id, JOY_BUTTON_DPAD_RIGHT):
		dpad += 1.0
	if Input.is_joy_button_pressed(device_id, JOY_BUTTON_DPAD_LEFT):
		dpad -= 1.0
	return project({"connected": true,
		"steering": clampf(Input.get_joy_axis(device_id, JOY_AXIS_LEFT_X), -1.0, 1.0),
		"throttle": clampf(Input.get_joy_axis(device_id, JOY_AXIS_TRIGGER_RIGHT), 0.0, 1.0),
		"brake": clampf(Input.get_joy_axis(device_id, JOY_AXIS_TRIGGER_LEFT), 0.0, 1.0),
		"reverse_pressed": Input.is_joy_button_pressed(device_id, buttons.get("back", JOY_BUTTON_X)),
		"throttle_pressed": Input.is_joy_button_pressed(device_id, buttons.get("forward", JOY_BUTTON_A)),
		"dpad_steering": dpad}, tuning)


static func pad_buttons(device_id: int, connected: Variant = null) -> Dictionary:
	var pads: Array = Input.get_connected_joypads() if connected == null else connected
	if device_id < 0 or not pads.has(device_id):
		return {"item": false, "pause": false}
	return {"item": Input.is_joy_button_pressed(device_id, JOY_BUTTON_B) or Input.is_joy_button_pressed(device_id, JOY_BUTTON_RIGHT_SHOULDER),
		"pause": Input.is_joy_button_pressed(device_id, JOY_BUTTON_START)}


static func _optional_error(sample: Dictionary) -> String:
	if sample.has("throttle_pressed") and typeof(sample.throttle_pressed) != TYPE_BOOL:
		return "throttle_pressed requires bool"
	if sample.has("dpad_steering") and (not _number(sample.dpad_steering) or absf(float(sample.dpad_steering)) > 1.0):
		return "dpad_steering requires -1..1"
	return ""


static func _deadzone(value: float, zone: float) -> float:
	if absf(value) <= zone:
		return 0.0
	return signf(value) * (absf(value) - zone) / (1.0 - zone)


static func _tuning_error(tuning: Dictionary) -> String:
	for key: String in ["steer_deadzone", "trigger_deadzone"]:
		if not _number(tuning.get(key)) or float(tuning[key]) < 0.0 or float(tuning[key]) >= 1.0:
			return key + " requires finite 0 <= value < 1"
	if not _number(tuning.get("activation_threshold")) or float(tuning.activation_threshold) <= 0.0 or float(tuning.activation_threshold) > 1.0:
		return "activation_threshold requires finite 0 < value <= 1"
	if typeof(tuning.get("steering_sign")) != TYPE_INT or (tuning.steering_sign != -1 and tuning.steering_sign != 1):
		return "steering_sign requires integer -1 or 1"
	return ""


static func _number(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))


static func _neutral(valid: bool, error: String = "") -> Dictionary:
	return {"valid": valid, "packed_input": 0, "connected": false, "steering": 0.0, "throttle": 0.0, "brake": 0.0, "digital_throttle": false, "digital_brake": false, "error": error}
