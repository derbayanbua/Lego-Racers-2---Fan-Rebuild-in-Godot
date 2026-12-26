# Key sequences of the menus: directions typed in the right order switch things
# on (static reading: listener 0x417700, comparison 0x417790, table 0x53EC88,
# effects 0x4178A0, inside an adventure 0x411EB0). Repeats of one direction may
# lie 0.3 s apart, two different ones 2 s, everything within 10 s. Number 11 only
# works with a word on the original's command line (it mirrors the targeting
# display) and is left out. The switches last until the program ends.
extends RefCounted

const CODES := {0: "LLLUUURRRDDDLURD", 1: "RUURLDDL", 2: "URRUDLLD", 3: "DLUUUDRUUU", 4: "LRLRLRLRULDR",
	5: "LLRRLLRRURL", 6: "LLRRLLRRULR", 7: "LLRRLLRRDLR", 8: "LLRRLLRRDRL", 9: "RLRUDLRUU",
	10: "LUUURUUULUUURUUU", 12: "LLLRRRUUUDDDLLLRRR", 13: "LRUDRLUDLRUDRLUDLRUD"}
const PILOT: int = 9 # Mars: everybody is Cassiopeia in the first hovercraft (0x428FA8)
const OVERHEAD: int = 10 # view from above (0x449797)
const WIDE: int = 12 # view angle grows with the speed (0x44A078)
const POWER: int = 13 # full grip and engine for the players (0x428AD3)

static var switches: int = 0
static var worlds: int = 0 # opened for the races outside the adventure
var _typed: Array = [] # [letter, second], the latest 20


static func on(number: int) -> bool:
	return switches & (1 << number) != 0


# A direction (L, R, U, D) was pressed; returns the number of the finished
# sequence or -1.
func press(letter: String, now: float = Time.get_ticks_msec() / 1000.0) -> int:
	_typed.append([letter, now])
	if _typed.size() > 20:
		_typed.pop_front()
	for number: int in CODES:
		if _ends_with(CODES[number], now):
			return number
	return -1


func _ends_with(code: String, now: float) -> bool:
	var first: int = _typed.size() - code.length()
	if first < 0:
		return false
	for i: int in range(code.length()):
		var key: Array = _typed[first + i]
		if key[0] != code[i] or now - key[1] > 10.0:
			return false
		if i > 0 and key[1] - _typed[first + i - 1][1] > (0.3 if code[i] == code[i - 1] else 2.0):
			return false
	return true


# Outside an adventure: more worlds for the free races, or a switch.
static func use(number: int) -> void:
	if number <= 2:
		worlds |= 0x1F
	elif number in range(5, 9):
		worlds |= 1 << (number - 4)
	elif number >= PILOT:
		switches ^= 1 << number


# In a running adventure the first nine change the stored game.
static func use_in_adventure(number: int, progress) -> void:
	if number > 8:
		use(number)
		return
	if number <= 1:
		progress.tracks_done = 0xFFFFF
	if number in [0, 2]:
		for world: int in range(5):
			progress.vortex_bits |= 3 << (world * 3)
	if number in [0, 4]:
		progress.bonus_items = 0x7FFF
	if number in [0, 1, 3, 8]:
		for world: int in progress.BOSS_WORLDS:
			progress.bosses[world] = true
		for kind: String in progress.AWARD_KINDS:
			progress.awards[kind] = progress.AWARD_MAX
	if number == 0:
		progress.xalax_boss = true
	if number >= 5: # Sandy Bay, then as many tracks as the world asks for
		progress.tracks_done |= 0xF
		for track: int in range(4, 20):
			if progress.b_count() < progress.UNLOCK[number - 4][1]:
				progress.tracks_done |= 1 << track
	progress._note_opened(range(5))
