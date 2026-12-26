# Font, places and icon run of the original race display (ui/race_hud.gd).
# Godot --headless --path . --script res://ui/verify_race_hud.gd
extends SceneTree

const Hud = preload("res://ui/race_hud.gd")
const Arrow = preload("res://ui/guide_arrow.gd")
const OriginalFont = preload("res://ui/original_font.gd")
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	_check(OriginalFont.ORDER.length() == 86, "86 characters in the strip (%d)" % OriginalFont.ORDER.length())
	_check(Hud.available(), "picture sheet found")
	var font: Font = OriginalFont.font()
	_check(font != ThemeDB.fallback_font and font.has_char("Ä".unicode_at(0)), "font built")
	var wide: float = font.get_string_size("RUNDE", HORIZONTAL_ALIGNMENT_LEFT, -1, 80).x
	_check(wide > 150.0 and wide < 300.0, "five letters are %.0f wide" % wide)
	_check(absf(font.get_string_size("RUNDE", HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x - wide * 0.5) < 3.0, "half the size, half the width")
	_check(is_equal_approx(font.get_string_size("runde", HORIZONTAL_ALIGNMENT_LEFT, -1, 80).x, wide), "small letters look like capitals")
	# Corners upper left, lower left, lower right of a map 200 wide and 100 high.
	var three := [Vector2(10, 20), Vector2(10, 120), Vector2(210, 120)]
	for spot: Array in [[Vector3(10, 0, 20), Vector2(0, 0)], [Vector3(10, 5, 120), Vector2(0, 1)], [Vector3(210, 0, 120), Vector2(1, 1)], [Vector3(110, 0, 70), Vector2(0.5, 0.5)], [Vector3(160, 0, 45), Vector2(0.75, 0.25)], [Vector3(-90, 0, 20), Vector2(0, 0)]]:
		_check(Hud.map_place(three, spot[0]).distance_to(spot[1]) < 0.001, "map place of %s is %s" % [spot[0], Hud.map_place(three, spot[0])])
	for r: float in [0.7, 2.0, 4.0]: # a turned map gives the same places
		var turned: Array = three.map(func(p: Vector2) -> Vector2: return p.rotated(r))
		var p: Vector2 = Vector2(160, 45).rotated(r)
		_check(Hud.map_place(turned, Vector3(p.x, 0, p.y)).distance_to(Vector2(0.75, 0.25)) < 0.001, "turned map")
	var hud := Hud.new()
	hud.size = Vector2(1920, 1080)
	hud._measure()
	_check(hud._shape == Hud.FULL and hud._w == 1440.0, "full picture")
	_check(hud.at(Vector2(0.02, 0.82)).distance_to(Vector2(28.8, 885.6)) < 0.1 and is_equal_approx(hud.at(Vector2(0.875, 0.9)).x, 1740.0), "parts keep to their edge")
	hud.size = Vector2(1920, 540)
	hud._measure()
	_check(hud._shape == Hud.SPLIT and hud._w == 1440.0, "half a picture")
	hud.free()
	var eye := Transform3D(Basis.IDENTITY, Vector3.ZERO)
	var gate := {"position": Vector3(0, 0, -50), "normal": Vector3.FORWARD, "radius": 10.0}
	_check(Arrow.in_front(eye, gate), "gate ahead")
	_check(not Arrow.in_front(eye, {"position": Vector3(0, 0, 50), "normal": Vector3.FORWARD, "radius": 10.0}), "gate behind")
	_check(not Arrow.in_front(eye, {"position": Vector3(0, 0, -150), "normal": Vector3.FORWARD, "radius": 10.0}), "gate far away")
	print("RACE_HUD_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAILED: ", what)
