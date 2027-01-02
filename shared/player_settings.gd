# Name, figure, keys, pad buttons and vibration of each player, stored in
# user://settings/players.cfg (original: GameSave +0xA8 vibration, +0xB4 key
# table per player; menus 0x1f, 0x11, 0x12; figure +0x7F6C, four values
# head piece, face, torso, legs of 0..7, see shared/player_figure.gd).
# Rebuild: default keys and buttons (the original has the arrows for player 1 and
# the number pad for player 2, 0x40A000), name length, four players instead of two, the figure before the first choice
# (set ONE to FOUR of the original).
extends RefCounted

const PATH := "user://settings/players.cfg"
const ACTIONS := ["forward", "back", "left", "right", "brake", "turbo", "fire", "drop"]
# "drop" is the original's look-behind key; the name stays for stored settings.
const PAD_ACTIONS := ["forward", "back", "turbo", "fire", "drop"] # triggers, stick and D-pad are fixed
const DEFAULT_KEYS: Array[Dictionary] = [
	{"forward": KEY_W, "back": KEY_S, "left": KEY_A, "right": KEY_D, "brake": KEY_SPACE, "turbo": KEY_SHIFT, "fire": KEY_E, "drop": KEY_Q},
	{"forward": KEY_UP, "back": KEY_DOWN, "left": KEY_LEFT, "right": KEY_RIGHT, "brake": KEY_KP_0, "turbo": KEY_KP_ENTER, "fire": KEY_KP_1, "drop": KEY_KP_2},
	{"forward": KEY_I, "back": KEY_K, "left": KEY_J, "right": KEY_L, "brake": KEY_N, "turbo": KEY_M, "fire": KEY_U, "drop": KEY_O},
	{"forward": KEY_KP_8, "back": KEY_KP_5, "left": KEY_KP_4, "right": KEY_KP_6, "brake": KEY_KP_ADD, "turbo": KEY_KP_SUBTRACT, "fire": KEY_KP_7, "drop": KEY_KP_9},
]
const DEFAULT_PAD := {"forward": JOY_BUTTON_A, "back": JOY_BUTTON_X, "turbo": JOY_BUTTON_LEFT_SHOULDER, "fire": JOY_BUTTON_B, "drop": JOY_BUTTON_Y}
# Used by the race itself: menu, restart, view, reset keys; steering on the pad.
const RESERVED_KEYS := [KEY_ESCAPE, KEY_F2, KEY_F5, KEY_1, KEY_2, KEY_3, KEY_4]
const RESERVED_BUTTONS := [JOY_BUTTON_START, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]
const BUTTON_NAMES := {JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y", JOY_BUTTON_BACK: "Back",
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3", JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB"}
const DEFAULT_FIGURES := [[6, 0, 2, 3], [4, 1, 6, 7], [3, 2, 4, 4], [2, 3, 5, 0]]
const MAX_NAME := 10
const VIBRATION_STEPS := 10

static var _players: Array = []
static var lan: Array = [] # everybody in the running network race (network/lan_race.gd)


# {name, figure, keys, pad, vibration} of a player (0..3) in the running race.
static func of(index: int) -> Dictionary:
	return lan[index] if index < lan.size() else own(index)


# The same of a player at this computer, read from disk once.
static func own(index: int) -> Dictionary:
	if _players.is_empty():
		reload()
	return _players[index]


static func reload() -> void:
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	_players = []
	for i: int in range(DEFAULT_KEYS.size()):
		var section: String = "player%d" % (i + 1)
		var p: Dictionary = defaults(i)
		p.name = clean_name(str(cfg.get_value(section, "name", "")), i)
		var figure: Variant = cfg.get_value(section, "figure", [])
		if figure is Array and figure.size() == 4:
			p.figure = figure.map(func(v): return v if v is int and v >= 0 and v < 8 else 0)
		p.vibration = clampi(int(cfg.get_value(section, "vibration", VIBRATION_STEPS)), 0, VIBRATION_STEPS)
		for action: String in ACTIONS:
			p.keys[action] = int(cfg.get_value(section, "key_" + action, p.keys[action]))
		for action: String in PAD_ACTIONS:
			p.pad[action] = int(cfg.get_value(section, "pad_" + action, p.pad[action]))
		_players.append(p)


static func defaults(index: int) -> Dictionary:
	return {"name": clean_name("", index), "figure": DEFAULT_FIGURES[index].duplicate(), "keys": DEFAULT_KEYS[index].duplicate(), "pad": DEFAULT_PAD.duplicate(), "vibration": VIBRATION_STEPS}


static func save() -> Error:
	own(0)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PATH.get_base_dir()))
	var cfg := ConfigFile.new()
	for i: int in range(_players.size()):
		var section: String = "player%d" % (i + 1)
		cfg.set_value(section, "name", _players[i].name)
		cfg.set_value(section, "figure", _players[i].figure)
		cfg.set_value(section, "vibration", _players[i].vibration)
		for action: String in ACTIONS:
			cfg.set_value(section, "key_" + action, _players[i].keys[action])
		for action: String in PAD_ACTIONS:
			cfg.set_value(section, "pad_" + action, _players[i].pad[action])
	return cfg.save(PATH)


static func clean_name(text: String, index: int) -> String:
	var out: String = text.strip_edges().left(MAX_NAME)
	return out if not out.is_empty() else "Spieler %d" % (index + 1)


# Sets a key; whoever held it gets the old key, so no key ever does two things.
static func bind_key(index: int, action: String, key: int) -> bool:
	if key == KEY_NONE or RESERVED_KEYS.has(key):
		return false
	var old: int = of(index).keys[action]
	for p: Dictionary in _players:
		for other: String in ACTIONS:
			if p.keys[other] == key:
				p.keys[other] = old
	_players[index].keys[action] = key
	return true


static func bind_button(index: int, action: String, button: int) -> bool:
	if RESERVED_BUTTONS.has(button):
		return false
	var pad: Dictionary = of(index).pad
	for other: String in PAD_ACTIONS:
		if pad[other] == button:
			pad[other] = pad[action]
	pad[action] = button
	return true


static func reset_controls(index: int) -> void:
	# Default keys may meanwhile belong to someone else: bind them one by one.
	for action: String in ACTIONS:
		bind_key(index, action, DEFAULT_KEYS[index][action])
	of(index).pad = DEFAULT_PAD.duplicate()
	of(index).vibration = VIBRATION_STEPS


static func key_down(index: int, action: String) -> bool:
	return Input.is_physical_key_pressed(of(index).keys[action])


# The race HUD asks every frame, so each name is looked up once.
static var _key_names: Dictionary = {}


static func key_name(key: int) -> String:
	if not _key_names.has(key):
		var label: int = KEY_NONE if DisplayServer.get_name() == "headless" else DisplayServer.keyboard_get_label_from_physical(key)
		_key_names[key] = OS.get_keycode_string(label if label != KEY_NONE else key)
	return _key_names[key]


static func button_name(button: int) -> String:
	return str(BUTTON_NAMES.get(button, "Taste %d" % button))


static func drive_label(index: int) -> String:
	var k: Dictionary = of(index).keys
	return "%s %s %s %s + %s" % [key_name(k.forward), key_name(k.left), key_name(k.back), key_name(k.right), key_name(k.brake)]