# Hidden key sequences and the view angle (ui/key_codes.gd).
# Godot --headless --path . --script res://ui/verify_key_codes.gd
extends SceneTree

const KeyCodes = preload("res://ui/key_codes.gd")
const GameProgress = preload("res://progression/game_progress.gd")
const Race = preload("res://gameplay/splitscreen_race.gd")
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	for number: int in KeyCodes.CODES:
		_check(_type(KeyCodes.CODES[number], 0.2) == number, "sequence %d" % number)
		_check(_type("UD" + KeyCodes.CODES[number], 0.2) == number, "sequence %d after other keys" % number)
	_check(_type(KeyCodes.CODES[8], 0.4) == -1, "repeats too slow")
	_check(_type("RLRUDLR", 0.2) == -1, "unfinished")
	KeyCodes.use(6)
	_check(KeyCodes.worlds == 1 << 2, "one world open")
	KeyCodes.use(1)
	_check(KeyCodes.worlds == 0x1F, "all worlds open")
	KeyCodes.use(KeyCodes.OVERHEAD)
	_check(KeyCodes.on(KeyCodes.OVERHEAD) and not KeyCodes.on(KeyCodes.WIDE), "view from above on")
	KeyCodes.use(KeyCodes.OVERHEAD)
	_check(KeyCodes.switches == 0, "and off")
	for number: int in range(5, 9):
		var p = GameProgress.new()
		KeyCodes.use_in_adventure(number, p)
		_check(p.world_unlocked(number - 4) and p.bonus_items == 0, "adventure: world %d" % (number - 4))
	var all = GameProgress.new()
	KeyCodes.use_in_adventure(0, all)
	_check(all.b_count() == 35 and all.track_done(4, 5) and all.awards.grip == 10 and all.vortex_found(4, 1), "adventure: everything")
	_check(is_equal_approx(Race.view_angle(1.0), 90.0) and absf(Race.view_angle(0.75) - 73.74) < 0.01 and absf(Race.view_angle(0.375) - 41.11) < 0.01, "view angles")
	print("KEY_CODES_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _type(code: String, gap: float) -> int:
	var codes := KeyCodes.new()
	var found: int = -1
	for i: int in range(code.length()):
		found = codes.press(code[i], 100.0 + i * gap)
	return found


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAILED: " + what)
