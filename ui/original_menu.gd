# Original-style front end (LEGO Racers 2 main menu) for the Rebuild.
#
# Evidence per screen (see also docs/MENU_LABEL_EVIDENCE.json, Run14):
#  - "one_player"  = source menu state 2. Text call order 100,103,104,105,106,
#    321,6,168 -> ONEPLAYER (header), ADVENTURE, ARCADE, BESTTIMES, TIMEATTACK,
#    BONUSGAME, EXIT, UDS_XC_TB (footer). BELEGT (static, Ghidra).
#  - "two_player"  = source menu state 19. Order 117,104,120,121,6,168 ->
#    SPLITSCREEN (header), ARCADE, LEAGUE, BATTLE, EXIT, UDS_XC_TB. BELEGT.
#  - "title", "adventure", "world", "track": entries use original strings
#    (ONEPLAYER/MULTIPLAYER/OPTIONS/EXIT, NEWADVGAME/LOADADVGAME, CHOOSEWORLD/
#    WRLD_*, CHOOSETRACK/TRK_NM_SAN1-4), but the screen order/flow itself is a
#    REBUILD-ANNAHME: the binary trace for these screens is not done yet.
#  - Graphics: GAME DATA/FRONTEND (background, MENU BOXES/STANDARD, CIRCULAR
#    THING icons, LOADING SCREENS). Placement/size on screen is REBUILD-ANNAHME.
extends Control

signal rebuild_menu_requested
signal exit_requested
signal launch_requested(action: Dictionary)

const Overlay = preload("res://ui/race_menu_overlay.gd")
const Assets = preload("res://ui/original_menu_assets.gd")
const RACE_CONFIG_META: StringName = &"lr2_race_config"
const ORIGINAL_RACE_SCENE_PATH: String = "res://gameplay/original_track_race.tscn"
const SANDY_ADVENTURE_SCENE_PATH: String = "res://ui/sandy_adventure_hub.tscn"
const CAR_BUILDER_SCENE_PATH: String = "res://ui/car_builder.tscn"
# Set before opening the car builder; the builder's way back lands on the
# world choice again (Rebuild flow, see ui/car_builder.gd).
const MENU_RETURN_META: StringName = &"lr2_menu_return"
# REBUILD-ANNAHME: lap count and opponents for the arcade race are not traced
# from the original; 3 = DEFAULT_LAPS of gameplay/original_track_race.gd.
const Rivals = preload("res://gameplay/rivals.gd")

const FE: String = "GAME DATA/FRONTEND/"
const TEX: Dictionary = {
	"background": FE + "BACKGROUND/PC/BACKBLUE1.MIP", # top left of four quarters
	"box": FE + "FRONTEND BITS/MENU BOXES/STANDARD/MENU BOX BLUE.MIP",
	"wheel": FE + "FRONTEND BITS/CIRCULAR THING/CIRCULAR THING.MIP",
	"builder": FE + "FRONTEND BITS/CIRCULAR THING/BUILDER ICON.MIP",
	"one_player": FE + "FRONTEND BITS/CIRCULAR THING/ONE PLAYER ICON.MIP",
	"two_player": FE + "FRONTEND BITS/CIRCULAR THING/TWO PLAYER ICON.MIP",
	"options": FE + "FRONTEND BITS/CIRCULAR THING/OPTIONS LOGO.MIP",
	"exit": FE + "FRONTEND BITS/CIRCULAR THING/EXIT ICON.MIP",
	"load_save": FE + "FRONTEND BITS/CIRCULAR THING/LOAD AND SAVE ICON.MIP",
	"adventure": FE + "FRONTEND BITS/CIRCULAR THING/MODE ICON ADVENTURE.MIP",
	"arcade": FE + "FRONTEND BITS/CIRCULAR THING/MODE ICON ARCADE.MIP",
	"best_times": FE + "FRONTEND BITS/CIRCULAR THING/MODE ICON BEST TIMES.MIP",
	"time_attack": FE + "FRONTEND BITS/CIRCULAR THING/MODE ICON TIME ATTACK.MIP",
	"bonus_game": FE + "FRONTEND BITS/CIRCULAR THING/MODE ICON BONUS GAMES.MIP",
	"league": FE + "FRONTEND BITS/CIRCULAR THING/MODE ICON LEAGUE.MIP",
	"battle": FE + "FRONTEND BITS/CIRCULAR THING/MODE ICON BATTLE.MIP",
	"world_sandy": FE + "FRONTEND BITS/CIRCULAR THING/WORLD ICON SANDY BAY.MIP",
	"world_dino": FE + "FRONTEND BITS/CIRCULAR THING/WORLD ICON ADVENTURERS.MIP",
	"world_arctic": FE + "FRONTEND BITS/CIRCULAR THING/WORLD ICON ARCTIC.MIP",
	"world_mars": FE + "FRONTEND BITS/CIRCULAR THING/WORLD ICON LOM.MIP",
	"world_carcraze": FE + "FRONTEND BITS/CIRCULAR THING/WORLD ICON XALAX.MIP",
}
const LoadingScreen = preload("res://ui/loading_screen.gd")
const OriginalFont = preload("res://ui/original_font.gd")
const Language = preload("res://shared/language.gd")

# Each entry: key = original string key, id = action, icon = TEX key,
# enabled = implemented in this Rebuild (disabled entries stay visible like
# in the source menu, but only report that the mode is not built yet).
const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const SCREENS: Dictionary = {
	"title": {"header": "LEGORACERS2", "icon": "", "evidence": "REBUILD_ANNAHME", "entries": [
		{"key": "ONEPLAYER", "id": "goto:one_player", "icon": "one_player", "enabled": true},
		{"key": "MULTIPLAYER", "id": "goto:two_player", "icon": "two_player", "enabled": true},
		{"key": "BUILDER", "id": "goto:builder", "icon": "builder", "enabled": true},
		{"key": "OPTIONS", "id": "goto:options", "icon": "options", "enabled": true},
		{"key": "EXIT", "id": "exit", "icon": "exit", "enabled": true},
	]},
	# 0x420EA0: the question before the game ends, NO first.
	"quit": {"header": "R_U_SURE", "icon": "", "evidence": "SOURCE_0x423640", "entries": [
		{"key": "YES", "id": "quit_now", "icon": "", "enabled": true},
		{"key": "NO", "id": "back", "icon": "", "enabled": true},
	]},
	# Menu 0x04.
	"builder": {"header": "BUILDER", "icon": "", "evidence": "SOURCE_MENU_0x04", "entries": [
		{"key": "CHARACTER", "id": "figure_builder", "icon": "", "enabled": true},
		{"key": "CAR", "id": "car_builder", "icon": "", "enabled": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	# Rebuild-only: graphics options (ui/graphics_options.tscn); the original
	# options screen itself is not rebuilt.
	"options": {"header": "OPTIONS", "icon": "options", "evidence": "REBUILD_ANNAHME", "entries": [
		{"key": "", "label": "Grafik", "id": "graphics", "icon": "", "enabled": true, "rebuild_extra": true},
		{"key": "CONTROLS", "id": "controls", "icon": "", "enabled": true}, # ui/controls_options.gd
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	"one_player": {"header": "ONEPLAYER", "icon": "one_player", "evidence": "SOURCE_STATE_2", "entries": [
		{"key": "ADVENTURE", "id": "goto:adventure", "icon": "adventure", "enabled": true},
		{"key": "ARCADE", "id": "arcade:1", "icon": "arcade", "enabled": true},
		{"key": "BESTTIMES", "id": "best_times", "icon": "best_times", "enabled": true},
		{"key": "TIMEATTACK", "id": "time_attack", "icon": "time_attack", "enabled": true},
		{"key": "BONUSGAME", "id": "bonus_game", "icon": "bonus_game", "enabled": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	"two_player": {"header": "SPLITSCREEN", "icon": "two_player", "evidence": "SOURCE_STATE_19", "entries": [
		{"key": "ARCADE", "id": "arcade:2", "icon": "arcade", "enabled": true},
		{"key": "LEAGUE", "id": "league", "icon": "league", "enabled": true},
		{"key": "BATTLE", "id": "battle", "icon": "battle", "enabled": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	# League menu 0x1a (own notes §2.2): START_GAME, ADDTRACK, REMOVETRACK,
	# CHANGETRACK, RANDOMTRACK, EXIT. Remove/Change act on the marked race; [A]
	# the marker is an entry of its own (entries(), laps = arcade laps.
	"league": {"header": "LEAGUE", "icon": "league", "evidence": "SOURCE_MENU_0x1A", "entries": [
		{"key": "START_GAME", "id": "league_start", "icon": "", "enabled": true},
		{"key": "ADDTRACK", "id": "league_add", "icon": "", "enabled": true},
		{"key": "REMOVETRACK", "id": "league_remove", "icon": "", "enabled": true},
		{"key": "CHANGETRACK", "id": "league_change", "icon": "", "enabled": true},
		{"key": "RANDOMTRACK", "id": "league_random", "icon": "", "enabled": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	# Bonus menu 0x1e (own notes §2.1): Easy = variant 1, Hard = 2.
	"bonus": {"header": "CHOOSEBONUS", "icon": "bonus_game", "evidence": "SOURCE_MENU_0x1E", "entries": [
		{"key": "EASY", "id": "bonus:1", "icon": "", "enabled": true},
		{"key": "HARD", "id": "bonus:2", "icon": "", "enabled": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	# LAPS menu 0x1d (own notes §3.1): after the track choice in arcade and league
	# (not in time attack); rebuild shows the slider as entries 1..5.
	"laps": {"header": "LAPS", "icon": "", "evidence": "SOURCE_MENU_0x1D", "entries": [
		{"key": "", "label": "1", "id": "laps:1", "icon": "", "enabled": true},
		{"key": "", "label": "2", "id": "laps:2", "icon": "", "enabled": true},
		{"key": "", "label": "3", "id": "laps:3", "icon": "", "enabled": true},
		{"key": "", "label": "4", "id": "laps:4", "icon": "", "enabled": true},
		{"key": "", "label": "5", "id": "laps:5", "icon": "", "enabled": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	# Rebuild-only: computer opponents in a race of two players, up to the
	# eight places of the grid.
	"opponents": {"header": "RACERS", "icon": "two_player", "evidence": "REBUILD_ANNAHME", "entries": [
		{"key": "", "label": "Ohne Computergegner", "id": "ai:0", "icon": "", "enabled": true, "rebuild_extra": true},
		{"key": "", "label": "1 Computergegner", "id": "ai:1", "icon": "", "enabled": true, "rebuild_extra": true},
		{"key": "", "label": "2 Computergegner", "id": "ai:2", "icon": "", "enabled": true, "rebuild_extra": true},
		{"key": "", "label": "3 Computergegner", "id": "ai:3", "icon": "", "enabled": true, "rebuild_extra": true},
		{"key": "", "label": "4 Computergegner", "id": "ai:4", "icon": "", "enabled": true, "rebuild_extra": true},
		{"key": "", "label": "5 Computergegner", "id": "ai:5", "icon": "", "enabled": true, "rebuild_extra": true},
		{"key": "", "label": "6 Computergegner", "id": "ai:6", "icon": "", "enabled": true, "rebuild_extra": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	# Network menus 0x14 (Host, Join) and 0x15 (the modes); [A] the found games
	# stand in the first, the second is the lobby. Entries see _lan_entries(.
	"lan": {"header": "NETWORK", "icon": "two_player", "evidence": "SOURCE_MENU_0x14", "entries": []},
	"lan_lobby": {"header": "NETWORK", "icon": "two_player", "evidence": "SOURCE_MENU_0x15", "entries": []},
	"adventure": {"header": "ADVENTURE", "icon": "adventure", "evidence": "REBUILD_ANNAHME", "entries": [
		{"key": "NEWADVGAME", "id": "story_new", "icon": "adventure", "enabled": true},
		{"key": "LOADADVGAME", "id": "goto:load", "icon": "load_save", "enabled": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	# Rebuild: load the current adventure or one of the max. 3 backups that
	# "New Game" keeps (; entries built in entries(.
	"load": {"header": "LOADADVGAME", "icon": "load_save", "evidence": "REBUILD_ANNAHME", "entries": []},
	"world": {"header": "CHOOSEWORLD", "icon": "", "evidence": "REBUILD_ANNAHME", "entries": [
		{"key": "WRLD_SANDY", "id": "goto:track", "icon": "world_sandy", "enabled": true},
		{"key": "WRLD_DINO", "id": "goto:track_dino", "icon": "world_dino", "enabled": true},
		{"key": "WRLD_MARS", "id": "goto:track_mars", "icon": "world_mars", "enabled": true},
		{"key": "WRLD_ARCTIC", "id": "goto:track_arctic", "icon": "world_arctic", "enabled": true},
		{"key": "WRLD_XALAX", "id": "goto:track_carcraze", "icon": "world_carcraze", "enabled": true},
		# REBUILD-ANNAHME: figure builder beside the car builder (in the original
		# menu 0x04 BUILDER: CHARACTER, CAR).
		{"key": "CHANGERACER", "id": "figure_builder", "icon": "", "enabled": true},
		# REBUILD-ANNAHME: car choice/builder before the world choice; label is the
		# original string CHANGECAR ("Auto wechseln"), placement not traced.
		{"key": "CHANGECAR", "id": "car_builder", "icon": "", "enabled": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	# Rebuild-only: player count for the own splitscreen track.
	"own_track": {"header": "SPLITSCREEN", "icon": "two_player", "evidence": "REBUILD_ANNAHME", "entries": [
		{"key": "", "label": "2 Spieler", "id": "own:2", "icon": "", "enabled": true, "rebuild_extra": true},
		{"key": "", "label": "3 Spieler", "id": "own:3", "icon": "", "enabled": true, "rebuild_extra": true},
		{"key": "", "label": "4 Spieler", "id": "own:4", "icon": "", "enabled": true, "rebuild_extra": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	"track": {"header": "CHOOSETRACK", "icon": "world_sandy", "evidence": "REBUILD_ANNAHME", "entries": [
		{"key": "TRK_NM_SAN1", "id": "race:1", "icon": "", "enabled": true},
		{"key": "TRK_NM_SAN2", "id": "race:2", "icon": "", "enabled": true},
		{"key": "TRK_NM_SAN3", "id": "race:3", "icon": "", "enabled": true},
		{"key": "TRK_NM_SAN4", "id": "race:4", "icon": "", "enabled": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	# Further worlds (gameplay/world_track_race.gd): original track names
	# TRK_NM_<DIN|ARC|MAR|XAL>1-5; screen flow REBUILD_ANNAHME like Sandy.
	"track_dino": {"header": "CHOOSETRACK", "icon": "world_dino", "evidence": "REBUILD_ANNAHME", "entries": [
		{"key": "TRK_NM_DIN1", "id": "wrace:dino:1", "icon": "", "enabled": true},
		{"key": "TRK_NM_DIN2", "id": "wrace:dino:2", "icon": "", "enabled": true},
		{"key": "TRK_NM_DIN3", "id": "wrace:dino:3", "icon": "", "enabled": true},
		{"key": "TRK_NM_DIN4", "id": "wrace:dino:4", "icon": "", "enabled": true},
		{"key": "TRK_NM_DIN5", "id": "wrace:dino:5", "icon": "", "enabled": true},
		# Drivable foyer of the world (gameplay/world_foyer.gd); original string FOYER.
		{"key": "FOYER", "id": "foyer:dino", "icon": "", "enabled": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	"track_arctic": {"header": "CHOOSETRACK", "icon": "world_arctic", "evidence": "REBUILD_ANNAHME", "entries": [
		{"key": "TRK_NM_ARC1", "id": "wrace:arctic:1", "icon": "", "enabled": true},
		{"key": "TRK_NM_ARC2", "id": "wrace:arctic:2", "icon": "", "enabled": true},
		{"key": "TRK_NM_ARC3", "id": "wrace:arctic:3", "icon": "", "enabled": true},
		{"key": "TRK_NM_ARC4", "id": "wrace:arctic:4", "icon": "", "enabled": true},
		{"key": "TRK_NM_ARC5", "id": "wrace:arctic:5", "icon": "", "enabled": true},
		# Drivable foyer of the world (gameplay/world_foyer.gd); original string FOYER.
		{"key": "FOYER", "id": "foyer:arctic", "icon": "", "enabled": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	"track_mars": {"header": "CHOOSETRACK", "icon": "world_mars", "evidence": "REBUILD_ANNAHME", "entries": [
		{"key": "TRK_NM_MAR1", "id": "wrace:mars:1", "icon": "", "enabled": true},
		{"key": "TRK_NM_MAR2", "id": "wrace:mars:2", "icon": "", "enabled": true},
		{"key": "TRK_NM_MAR3", "id": "wrace:mars:3", "icon": "", "enabled": true},
		{"key": "TRK_NM_MAR4", "id": "wrace:mars:4", "icon": "", "enabled": true},
		{"key": "TRK_NM_MAR5", "id": "wrace:mars:5", "icon": "", "enabled": true},
		# Drivable foyer of the world (gameplay/world_foyer.gd); original string FOYER.
		{"key": "FOYER", "id": "foyer:mars", "icon": "", "enabled": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
	"track_carcraze": {"header": "CHOOSETRACK", "icon": "world_carcraze", "evidence": "REBUILD_ANNAHME", "entries": [
		{"key": "TRK_NM_XAL1", "id": "wrace:carcraze:1", "icon": "", "enabled": true},
		{"key": "TRK_NM_XAL2", "id": "wrace:carcraze:2", "icon": "", "enabled": true},
		{"key": "TRK_NM_XAL3", "id": "wrace:carcraze:3", "icon": "", "enabled": true},
		{"key": "TRK_NM_XAL4", "id": "wrace:carcraze:4", "icon": "", "enabled": true},
		{"key": "TRK_NM_XAL5", "id": "wrace:carcraze:5", "icon": "", "enabled": true},
		# Drivable foyer of the world (gameplay/world_foyer.gd); original string FOYER.
		{"key": "FOYER", "id": "foyer:carcraze", "icon": "", "enabled": true},
		{"key": "EXIT", "id": "back", "icon": "exit", "enabled": true},
	]},
}
const WORLD_RACE_SCENE_PATH: String = "res://gameplay/world_track_race.tscn"
const OWN_TRACK_ENTRY: Dictionary = {"key": "", "label": "Eigene Strecke", "id": "goto:own_track", "icon": "", "enabled": true, "rebuild_extra": true}
const SPLITSCREEN_SCENE_PATH: String = "res://gameplay/splitscreen_race.tscn"
# Rebuild-only escape hatch to the existing developer menu (ui/main_menu.gd).
const REBUILD_MENU_ENTRY: Dictionary = {"key": "", "label": "Rebuild-Menü", "id": "rebuild_menu", "icon": "", "enabled": true, "rebuild_extra": true}

@export var quit_on_exit: bool = true
@export var launch_enabled: bool = true
@export var language: String = "" # of the game

var assets = Assets.new()
var screen: String = "title"
var selected: int = 0
var humans: int = 1
var last_action: Dictionary = {}
var _stack: Array[String] = []
var _remembered: Dictionary = {}
var _rows: Array[Control] = []
var _header_label: Label
var _status: Label
var _footer: Label
var _leaving: bool = false
var _wheel := preload("res://ui/menu_wheel.gd").new()
var _paper := Control.new() # holds the entries
var _frame := Control.new() # box behind the entries
var _old_box := Rect2()
var _box_age: float = Overlay.FADE
var _colour: String = ""
var _background: Control
static var _last_choice: Dictionary = {} # world and track chosen before (0x41F5B0, 0x41F73E)
var _age: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	_bind_pad_buttons()
	if not assets.load_strings(language):
		assets.load_strings("bri")
	_build()
	var music: Node = get_node_or_null("/root/Music")
	if music != null:
		music.play_menu()
	show_screen("title", false)
	_restore_return_point()
	grab_focus.call_deferred()
	if OS.get_cmdline_user_args().has("--menu-flow-smoke"):
		_drive_menu_flow.call_deferred()


# Exported-build smoke: walks Zwei Spieler -> Action-Modus -> Sandy Bay ->
# Track 2 with gamepad events of device 0 only (D-Pad down / A through the
# default ui_* actions); the race scene then reports with the same flag.
func _drive_menu_flow() -> void:
	# ... -> track 2 -> laps menu 0x1d (cursor on 3 laps) -> race.
	var steps: Array = ["down", "a", "a", "a", "down", "a", "a"]
	for step: String in steps:
		for _i in range(6):
			await get_tree().process_frame
		for pressed: bool in [true, false]:
			var ev := InputEventJoypadButton.new()
			ev.device = 0
			ev.button_index = JOY_BUTTON_DPAD_DOWN if step == "down" else JOY_BUTTON_A
			ev.pressed = pressed
			Input.parse_input_event(ev)
			await get_tree().process_frame
		print("MENU_FLOW ", step, " screen=", screen, " selected=", selected)


# The project input map has no gamepad buttons on ui_accept/ui_cancel; bind
# A = confirm, B = back for every pad. [assumption] PC layout like a console.
static func _bind_pad_buttons() -> void:
	for pair in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var has: bool = false
		for ev in InputMap.action_get_events(pair[0]):
			if ev is InputEventJoypadButton and ev.button_index == pair[1]:
				has = true
		if not has:
			var ev := InputEventJoypadButton.new()
			ev.device = -1
			ev.button_index = pair[1]
			InputMap.action_add_event(pair[0], ev)


# --- public API (used by the verify suite) -----------------------------------

func entries() -> Array:
	var result: Array = (SCREENS[screen].entries as Array).duplicate(true)
	if screen == "title":
		if GraphicsSettings.improved():
			result.insert(2, {"key": "NETWORK", "id": "lan", "icon": "two_player", "enabled": true})
		result.append(REBUILD_MENU_ENTRY.duplicate())
	elif screen == "options": # rebuild: everything as in the original, or with the improvements
		result.push_front({"key": "", "label": "Spielversion: %s" % GraphicsSettings.describe(GraphicsSettings.current()).style, "id": "version", "icon": "", "enabled": true, "rebuild_extra": true})
		if Language.available().size() > 1: # menu 0x0b; [A] turns through the languages
			result.insert(result.size() - 1, {"key": "", "label": "Sprache: %s" % Language.ALL[Language.current()][1], "id": "language", "icon": "", "enabled": true, "rebuild_extra": true})
		result.insert(result.size() - 1, {"key": "", "label": "%s: %s" % [assets.text("CATCHUP"), assets.text("ON" if GraphicsSettings.current().catch_up else "OFF")], "id": "catch_up", "icon": "", "enabled": true})
	elif screen == "bonus":
		result[0].enabled = _bonus_open(1)
		result[1].enabled = _bonus_open(2)
	elif screen.begins_with("lan"):
		result = _lan_entries()
	elif _lan_hosting() and (screen == "world" or screen.begins_with("track")): # races only
		result = result.filter(func(e: Dictionary) -> bool: return e.id != "car_builder" and not str(e.id).begins_with("foyer:"))
	elif screen == "world" and mode == "arcade" and humans >= 2 and GraphicsSettings.improved():
		# Rebuild-only: own splitscreen track (gameplay/splitscreen_race.gd), 2-4 players.
		result.insert(5, OWN_TRACK_ENTRY.duplicate())
	elif screen == "league" and league != null and league.races.size() > 1:
		var marked: Dictionary = league.races[_marked()]
		result.insert(2, {"key": "", "label": "Rennen: < %d) %s %d >" % [_marked() + 1, LEAGUE_WORLD_NAMES[int(marked.world)], int(marked.track)], "id": "league_mark", "icon": "", "enabled": true, "rebuild_extra": true})
	elif screen == "load":
		result = load_entries()
	return result


func load_entries() -> Array:
	var p = _progress()
	var out: Array = []
	if FileAccess.file_exists(p.path):
		out.append({"key": "", "label": "Aktueller Spielstand  %s %s" % [_save_name(p.path), _save_date(p.path)], "id": "load:0", "icon": "", "enabled": true})
	for n: int in range(1, p.MAX_BACKUPS + 1):
		if FileAccess.file_exists(p.backup_path(n)):
			out.append({"key": "", "label": "Sicherung %d  %s %s" % [n, _save_name(p.backup_path(n)), _save_date(p.backup_path(n))], "id": "load:%d" % n, "icon": "", "enabled": true})
	if out.is_empty():
		out.append({"key": "", "label": "Kein Spielstand vorhanden", "id": "back", "icon": "", "enabled": true})
	out.append({"key": "EXIT", "id": "back", "icon": "exit", "enabled": true})
	return out


static func _save_name(file: String) -> String:
	var save = GameProgress.new()
	save.path = file
	save.load_file()
	return save.player_name


static func _save_date(file: String) -> String:
	var t: int = FileAccess.get_modified_time(file)
	if t <= 0:
		return ""
	var d: Dictionary = Time.get_datetime_dict_from_unix_time(t + int(Time.get_time_zone_from_system().get("bias", 0)) * 60)
	return "(%02d.%02d.%d %02d:%02d)" % [d.day, d.month, d.year, d.hour, d.minute]


func visible_labels() -> Array[String]:
	var labels: Array[String] = []
	for entry: Dictionary in entries():
		labels.append(_label(entry))
	return labels


func header_text() -> String:
	return assets.text(str(SCREENS[screen].header))


func show_screen(next: String, push: bool = true) -> void:
	if not SCREENS.has(next):
		return
	_remembered[screen] = selected
	if push and next != screen:
		_stack.append(screen)
	_leave()
	screen = next
	selected = clampi(int(_remembered.get(screen, _last_choice.get(screen, 0))), 0, entries().size() - 1)
	_status.text = ""
	_render()
	Overlay.fade_in(_status.get_parent(), Overlay.FADE)


func move(direction: int) -> int:
	var count: int = entries().size()
	selected = posmod(selected + signi(direction), count)
	_render_selection()
	return selected


func back() -> String:
	if _stack.is_empty():
		return screen
	if screen.begins_with("lan"):
		return _leave_lan()
	var previous: String = _stack.pop_back()
	_leave()
	_remembered[screen] = selected
	screen = previous
	selected = int(_remembered.get(screen, 0))
	_status.text = ""
	_render()
	if screen == "lan_lobby":
		_show_lan()
	Overlay.fade_in(_status.get_parent(), Overlay.FADE)
	last_action = {"kind": "back", "to": screen}
	return screen


func confirm() -> Dictionary:
	var entry: Dictionary = entries()[selected]
	var id: String = str(entry.id)
	if not bool(entry.enabled):
		last_action = {"kind": "not_implemented", "id": id, "key": entry.key}
		_status.text = "Dieses Bonus-Spiel ist noch nicht gefunden." if screen == "bonus" else "%s: im Rebuild noch nicht umgesetzt." % _label(entry)
		return last_action
	if (screen == "world" or screen.begins_with("track")) and selected < 5:
		_last_choice[screen] = selected
	if id == "lan" or id.begins_with("lan_"):
		return lan_action(id)
	if mode == "best_times" and screen == "world" and id.begins_with("goto:track"):
		return show_best_times("sandy" if id == "goto:track" else id.substr(11))
	if screen == "world" and id.begins_with("goto:track") and not world_open("sandy" if id == "goto:track" else id.substr(11)):
		_status.text = "Diese Welt ist noch nicht freigeschaltet."
		last_action = {"kind": "locked", "id": id}
		return last_action
	if mode == "bonus" and screen == "world" and id.begins_with("goto:track"):
		_bonus_world = "sandy" if id == "goto:track" else id.substr(11)
		show_screen("bonus")
		last_action = {"kind": "screen", "to": "bonus", "world": _bonus_world}
		return last_action
	if id.begins_with("bonus:"):
		return start_bonus(_bonus_world, int(id.substr(6)))
	if mode == "battle" and screen == "world" and id.begins_with("goto:track"):
		return start_battle("sandy" if id == "goto:track" else id.substr(11))
	if id.begins_with("goto:"):
		var target: String = id.substr(5)
		show_screen(target)
		last_action = {"kind": "screen", "to": target}
	elif (mode == "arcade" or mode == "league") and (id.begins_with("race:") or id.begins_with("wrace:")) and screen != "laps":
		_pending_race = id
		show_screen("laps")
		selected = clampi(int(_laps_of.get(id, _usual_laps(id))) - 1, 0, 4)
		_render()
		last_action = {"kind": "screen", "to": "laps"}
	elif id.begins_with("laps:"):
		chosen_laps = int(id.substr(5))
		_laps_of[_pending_race] = chosen_laps
		if mode == "arcade" and humans > 1 and GraphicsSettings.improved():
			show_screen("opponents")
			selected = chosen_opponents
			_render()
			last_action = {"kind": "screen", "to": "opponents"}
			return last_action
		return _start_pending()
	elif id.begins_with("ai:"):
		chosen_opponents = int(id.substr(3))
		_stack.pop_back() # the laps menu
		return _start_pending()
	elif id == "time_attack":
		mode = "time_attack"
		humans = 1
		show_screen("world")
		last_action = {"kind": "screen", "to": "world", "time_attack": true}
	elif id == "bonus_game":
		mode = "bonus"
		humans = 1
		show_screen("world")
		last_action = {"kind": "screen", "to": "world", "bonus": true}
	elif id == "best_times":
		mode = "best_times"
		show_screen("world")
		last_action = {"kind": "screen", "to": "world", "best_times": true}
	elif id == "league":
		humans = 2
		mode = "league"
		if league == null:
			league = LeagueState.new()
		show_screen("league")
		_show_league()
		last_action = {"kind": "screen", "to": "league"}
	elif id == "battle":
		humans = 2
		mode = "battle"
		show_screen("world")
		last_action = {"kind": "screen", "to": "world", "battle": true}
	elif id.begins_with("league_"):
		return league_action(id)
	elif id.begins_with("arcade:"):
		mode = "arcade"
		humans = int(id.substr(7))
		show_screen("world")
		last_action = {"kind": "screen", "to": "world", "humans": humans}
	elif id.begins_with("own:"):
		return start_own_track(int(id.substr(4)))
	elif id.begins_with("race:"):
		return start_race(int(id.substr(5)))
	elif id.begins_with("wrace:"):
		var parts: PackedStringArray = id.split(":")
		return start_world_race(parts[1], int(parts[2]))
	elif id.begins_with("foyer:"):
		return start_foyer(id.substr(6))
	elif id == "story_new":
		return enter_name()
	elif id.begins_with("load:"):
		var n: int = int(id.substr(5))
		if n > 0 and launch_enabled and not _progress().restore_backup(n):
			_status.text = "Sicherung konnte nicht geladen werden."
			last_action = {"kind": "load_failed", "backup": n}
			return last_action
		var loaded: Dictionary = start_story(false, n > 0)
		loaded["backup"] = n
		last_action = loaded
		return loaded
	elif id == "car_builder":
		return open_car_builder()
	elif id == "figure_builder":
		figure_builder = preload("res://ui/figure_builder.gd").open(self, 0, humans)
		last_action = {"kind": "figure_builder", "humans": humans}
	elif id == "controls":
		last_action = {"kind": "launch", "scene": "res://ui/controls_options.tscn"}
		if launch_enabled:
			_change_scene_after_frame("res://ui/controls_options.tscn")
		return last_action
	elif id == "version":
		var changed: Dictionary = GraphicsSettings.current().duplicate()
		changed.style = 1 - int(changed.style)
		GraphicsSettings.save_settings(changed)
		_render()
		last_action = {"kind": "version", "style": changed.style}
		return last_action
	elif id == "catch_up":
		var helped: Dictionary = GraphicsSettings.current().duplicate()
		helped.catch_up = not helped.catch_up
		GraphicsSettings.save_settings(helped)
		_render()
		last_action = {"kind": "catch_up", "on": helped.catch_up}
		return last_action
	elif id == "language":
		var spoken: Array = Language.available()
		var chosen: Dictionary = GraphicsSettings.current().duplicate()
		chosen.language = spoken[(spoken.find(Language.current()) + 1) % spoken.size()]
		GraphicsSettings.save_settings(chosen)
		Language.apply()
		assets.load_strings()
		_render()
		last_action = {"kind": "language", "language": chosen.language}
		return last_action
	elif id == "graphics":
		last_action = {"kind": "launch", "scene": "res://ui/graphics_options.tscn"}
		if launch_enabled:
			_change_scene_after_frame("res://ui/graphics_options.tscn")
		return last_action
	elif id == "back":
		back()
	elif id == "exit":
		show_screen("quit")
		selected = 1
		_render_selection()
		_status.text = assets.text("EXIT_WARN")
		last_action = {"kind": "screen", "to": "quit"}
	elif id == "quit_now":
		last_action = {"kind": "exit"}
		exit_requested.emit()
		if quit_on_exit:
			get_tree().quit()
	elif id == "rebuild_menu":
		last_action = {"kind": "rebuild_menu"}
		rebuild_menu_requested.emit()
	return last_action


func _start_pending() -> Dictionary:
	var pending: String = _pending_race
	_pending_race = ""
	# back to the track choice the laps menu was opened from
	screen = _stack.pop_back() if not _stack.is_empty() else "title"
	if mode == "league":
		return league_pick(pending)
	if pending.begins_with("race:"):
		return start_race(int(pending.substr(5)))
	var parts: PackedStringArray = pending.split(":")
	return start_world_race(parts[1], int(parts[2]))


# --- network game (network/lan_session.gd) ----------------------------------
const LanSession = preload("res://network/lan_session.gd")
const ADDRESS_LETTERS := "0123456789.-abcdefghijklmnopqrstuvwxyz"
static var _last_address: String = "192.168."


func _lan_hosting() -> bool:
	var session: Node = LanSession.current(get_tree()) if is_inside_tree() else null
	return session != null and session.hosting


func _lan_entries() -> Array:
	var session: Node = LanSession.current(get_tree())
	var out: Array = []
	if screen == "lan":
		out = [{"key": "HOST", "id": "lan_host"}, {"key": "", "label": "Adresse eingeben", "id": "lan_address", "rebuild_extra": true}]
		for one: Dictionary in session.found if session != null else []:
			out.append({"key": "", "label": "%s: %s  (%d/%d)%s" % [assets.text("JOIN"), one.name, one.players, LanSession.MAX_PLAYERS,
				"  andere Version" if not one.fits else "  belegt" if one.busy else ""], "id": "lan_join:%s:%d" % [one.address, one.port], "rebuild_extra": true})
	else:
		if session != null and session.hosting:
			out = [{"key": "ARCADE", "id": "lan_mode:arcade", "icon": "arcade"}, {"key": "LEAGUE", "id": "lan_mode:league", "icon": "league"},
				{"key": "BATTLE", "id": "lan_mode:battle", "icon": "battle"}]
		out.append({"key": "CHANGECAR", "id": "car_builder"})
	out.append({"key": "EXIT", "id": "back", "icon": "exit"})
	for entry: Dictionary in out:
		entry.merge({"icon": "", "enabled": true})
	return out


# Into the lobby when there is one, else looking for games.
func open_lan() -> void:
	var session: Node = LanSession.open(get_tree())
	if not session.changed.is_connected(_lan_changed):
		session.changed.connect(_lan_changed)
		session.lost.connect(_lan_lost)
	while not _stack.is_empty() and not screen.begins_with("lan"):
		back()
	if screen != "lan_lobby":
		show_screen("lan", screen != "lan")
	if session.joined:
		if screen != "lan_lobby":
			show_screen("lan_lobby")
		session.say_here(true)
	else:
		session.search()
	_show_lan()


func lan_action(id: String) -> Dictionary:
	last_action = {"kind": id.get_slice(":", 0)}
	if id == "lan":
		open_lan()
		return last_action
	var session: Node = LanSession.open(get_tree())
	if id == "lan_host":
		if session.host() == OK:
			show_screen("lan_lobby")
			_show_lan()
		else:
			session.search()
			_status.text = "Der Anschluss %d ist schon belegt." % LanSession.PORT
	elif id == "lan_address":
		name_entry = preload("res://ui/name_entry.gd").open(self, "Adresse des Gastgebers", _last_address, ADDRESS_LETTERS, 60)
		name_entry.done.connect(func(text: String) -> void:
			_last_address = text.strip_edges()
			_join_lan(_last_address, LanSession.PORT))
	elif id.begins_with("lan_join:"):
		_join_lan(id.get_slice(":", 1), int(id.get_slice(":", 2)))
	elif id.begins_with("lan_mode:"):
		if session.members.size() < 2:
			_status.text = session.why_not()
			return last_action
		mode = id.substr(9)
		humans = session.members.size()
		if mode == "league":
			if league == null:
				league = LeagueState.new()
			show_screen("league")
			_show_league()
		else:
			show_screen("world")
	return last_action


func _join_lan(address: String, port: int) -> void:
	var session: Node = LanSession.open(get_tree())
	if address.is_empty() or session.join(address, port) != OK:
		session.search()
		_status.text = "Diese Adresse geht nicht."
		return
	_render()
	_status.text = "Verbinde mit %s ..." % address


func _lan_changed() -> void:
	if not screen.begins_with("lan") or _leaving:
		return
	var session: Node = LanSession.current(get_tree())
	if session.joined and screen == "lan":
		show_screen("lan_lobby")
	selected = clampi(selected, 0, entries().size() - 1)
	_render()
	_show_lan()


func _lan_lost(_reason: String) -> void:
	if not _leaving and _stack.has("lan") or screen == "lan":
		while screen != "lan" and not _stack.is_empty():
			screen = _stack.pop_back()
		open_lan()


func _leave_lan() -> String:
	var session: Node = LanSession.current(get_tree())
	screen = _stack.pop_back()
	selected = 0
	if screen == "lan" and session != null: # out of the lobby: looking for games again
		session.search()
		_render()
		_show_lan()
	else:
		if session != null:
			session.leave()
		humans = 1
		_status.text = ""
		_render()
	last_action = {"kind": "back", "to": screen}
	return screen


func _show_lan() -> void:
	var session: Node = LanSession.current(get_tree())
	if screen == "lan":
		_status.text = session.why if not session.why.is_empty() else "Suche Spiele im Netzwerk ..." if session.found.is_empty() else ""
		return
	session.why = ""
	var names: Array = session.members.map(func(m: Dictionary) -> String: return m.name + ("" if m.here else " (noch nicht bereit)"))
	_status.text = "%d/%d:  %s" % [names.size(), LanSession.MAX_PLAYERS, ",  ".join(names)]
	if session.hosting:
		var own: Array = Array(IP.get_local_addresses()).filter(func(a: String) -> bool: return a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."))
		_status.text += "\nDeine Adresse:  " + "  oder  ".join(own)
	else:
		_status.text += "\nDer Gastgeber wählt das Rennen."


# --- league / battle (own notes, splitscreen modes 2 and 3) -----------------
const LeagueState = preload("res://progression/league_state.gd")
const LEAGUE_META: StringName = &"lr2_league"
const WORLD_NUMBERS := {"sandy": 0, "arctic": 1, "dino": 2, "mars": 3, "carcraze": 4}
const LEAGUE_WORLD_NAMES := ["Sandy Bay", "Arctic", "Dino Island", "Mars", "Xalax"]
var mode: String = "arcade"
var chosen_laps: int = 3
var chosen_opponents: int = Rivals.cars() - 2 # with two players
var _laps_of: Dictionary = {} # track entry -> last choice
var _pending_race: String = ""
var league = null
var _league_change: int = -1
var _league_mark: int = 0


func _marked() -> int:
	return clampi(_league_mark, 0, league.races.size() - 1)


func league_action(id: String) -> Dictionary:
	match id:
		"league_start":
			if league.races.is_empty():
				_status.text = "Erst eine Strecke hinzufügen."
				last_action = {"kind": "league_empty"}
				return last_action
			league.start()
			return start_league_race()
		"league_add":
			_league_change = -1
			if league.races.size() >= LeagueState.MAX_RACES:
				last_action = {"kind": "league_full"}
				return last_action
			show_screen("world")
		"league_change":
			_league_change = _marked()
			if _league_change >= 0:
				show_screen("world")
		"league_remove":
			league.remove(_marked())
		"league_mark":
			_league_mark = (_marked() + 1) % league.races.size()
		"league_random":
			var rng := RandomNumberGenerator.new()
			rng.randomize()
			# [A] all five worlds count as unlocked in the rebuild splitscreen
			league.add_random([0, 1, 2, 3, 4], rng)
			_league_mark = league.races.size() - 1
	last_action = {"kind": id, "races": league.races.size()}
	if screen == "league":
		selected = clampi(entries().map(func(e): return e.id).find(id), 0, entries().size() - 1)
		_render()
		_show_league()
	return last_action


# The original's own number of laps of a track (0x53EE64), "race:2" or "wrace:mars:3".
func _usual_laps(id: String) -> int:
	var parts: PackedStringArray = id.split(":")
	return preload("res://gameplay/rivals.gd").laps(0 if parts[0] == "race" else int(WORLD_NUMBERS.get(parts[1], 0)), int(parts[-1]))


# A track chosen while building the league goes into the list, then back to the
# league menu.
func league_pick(id: String) -> Dictionary:
	var parts: PackedStringArray = id.split(":")
	var world: int = 0 if parts[0] == "race" else int(WORLD_NUMBERS.get(parts[1], 0))
	var track: int = int(parts[1]) if parts[0] == "race" else int(parts[2])
	if _league_change >= 0:
		league.change(_league_change, world, track, chosen_laps)
	else:
		league.add(world, track, chosen_laps)
		_league_mark = league.races.size() - 1
	while not _stack.is_empty() and screen != "league":
		back()
	_show_league()
	last_action = {"kind": "league_added", "races": league.races.size()}
	return last_action


func _show_league() -> void:
	_status.text = ""
	_paper.queue_redraw()


func start_league_race() -> Dictionary:
	var entry: Dictionary = league.current()
	var config: Dictionary = preload("res://gameplay/original_track_race.gd").league_race_config(entry, humans)
	var scene: String = ORIGINAL_RACE_SCENE_PATH if int(entry.world) == 0 else WORLD_RACE_SCENE_PATH
	last_action = {"kind": "race", "config": config, "scene": scene, "league": true}
	launch_requested.emit(last_action.duplicate(true))
	if not launch_enabled:
		return last_action
	get_tree().root.set_meta(LEAGUE_META, league)
	get_tree().root.set_meta(RACE_CONFIG_META, config)
	_change_scene_after_frame(scene)
	return last_action


# Battle: one arena per world, two players in splitscreen, no opponents
# (own notes §3.2), no track choice.
func start_battle(world: String) -> Dictionary:
	var config: Dictionary = {"humans": humans, "ai": 0, "laps": 1, "battle": true, "track": 2 if world == "sandy" else 1}
	if world != "sandy":
		config.world = world
	var scene: String = ORIGINAL_RACE_SCENE_PATH if world == "sandy" else WORLD_RACE_SCENE_PATH
	last_action = {"kind": "race", "config": config, "scene": scene, "battle": true}
	launch_requested.emit(last_action.duplicate(true))
	if not launch_enabled:
		return last_action
	get_tree().root.set_meta(RACE_CONFIG_META, config)
	_change_scene_after_frame(scene)
	return last_action


# --- time attack, best times, unlocks (own notes §3/§6, progression/game_progress.gd)
const GameProgress = preload("res://progression/game_progress.gd")
const KeyCodes = preload("res://ui/key_codes.gd")
const TIME_ATTACK_LAPS := 999 # 0x428789, until the player stops
var progress = null


func _progress():
	if progress == null:
		progress = GameProgress.new()
		progress.load_file()
	return progress


# World open per the original unlock table (A/B/C thresholds). Rebuild
# switch: without any stored progress the rebuild keeps every world open, so
# a fresh install is not limited to Sandy Bay; a stored progress (or the
# complete savegame) applies the original rule.
func world_open(world: String) -> bool:
	var p = _progress()
	if not FileAccess.file_exists(p.path) or KeyCodes.worlds & (1 << int(WORLD_NUMBERS.get(world, 0))) != 0:
		return true
	return p.world_unlocked(int(WORLD_NUMBERS.get(world, 0)))


func _opponents() -> int:
	return Rivals.cars() - 1 if humans < 2 else chosen_opponents if GraphicsSettings.improved() else Rivals.cars() - 2


func _mode_config(config: Dictionary) -> Dictionary:
	if mode == "time_attack":
		config.ai = 0
		config.humans = 1
		config.laps = TIME_ATTACK_LAPS
		config.time_attack = true
	return config


func show_best_times(world: String) -> Dictionary:
	var w: int = int(WORLD_NUMBERS.get(world, 0))
	var lines: Array = []
	for track: int in range(1, 6 if w != 0 else 5):
		var best: Dictionary = _progress().best_time(w, track, "time_attack")
		lines.append("%d) %s" % [track, ("%d:%05.2f  %s" % [int(best.time) / 60, fmod(float(best.time), 60.0), str(best.name)]) if not best.is_empty() else "--"])
	_status.text = "%s – Bestzeiten:   %s" % [LEAGUE_WORLD_NAMES[w], "   ".join(lines)]
	last_action = {"kind": "best_times", "world": world, "lines": lines}
	return last_action


var _bonus_world: String = "arctic"


# Easy and Hard once they were found in the world (0x41F8B9); without a stored
# progress everything is open, like the worlds.
func _bonus_open(variant: int) -> bool:
	var p = _progress()
	return not FileAccess.file_exists(p.path) or p.vortex_found(int(WORLD_NUMBERS[_bonus_world]), variant - 1)


# Bonus game outside the adventure (no award choice).
func start_bonus(world: String, variant: int) -> Dictionary:
	var scene: String = ORIGINAL_RACE_SCENE_PATH if world == "sandy" else WORLD_RACE_SCENE_PATH
	var config: Dictionary = {"humans": 1, "ai": preload("res://gameplay/bonus_game.gd").guards(world), "laps": 99, "track": 1, "world": world, "bonus": true, "variant": variant}
	last_action = {"kind": "race", "config": config, "scene": scene, "bonus": true}
	launch_requested.emit(last_action.duplicate(true))
	if not launch_enabled:
		return last_action
	get_tree().root.set_meta(RACE_CONFIG_META, config)
	_change_scene_after_frame(scene)
	return last_action


func start_race(track: int) -> Dictionary:
	var config: Dictionary = _mode_config({"humans": humans, "ai": _opponents(), "laps": chosen_laps, "track": track})
	last_action = {"kind": "race", "config": config, "scene": ORIGINAL_RACE_SCENE_PATH,
		"track_name_key": "TRK_NM_SAN%d" % track, "laps_original": false, "ai_original": false}
	launch_requested.emit(last_action.duplicate(true))
	if not launch_enabled:
		return last_action
	if not ResourceLoader.exists(ORIGINAL_RACE_SCENE_PATH):
		_status.text = "Originalrennen ist in diesem Build nicht enthalten."
		last_action = {"kind": "race_failed", "error": "scene missing"}
		return last_action
	get_tree().root.set_meta(RACE_CONFIG_META, config)
	_change_scene_after_frame(ORIGINAL_RACE_SCENE_PATH)
	return last_action


func start_own_track(players: int) -> Dictionary:
	var config: Dictionary = {"humans": players, "ai": 0}
	last_action = {"kind": "race", "config": config, "scene": SPLITSCREEN_SCENE_PATH}
	launch_requested.emit(last_action.duplicate(true))
	if not launch_enabled:
		return last_action
	get_tree().root.set_meta(RACE_CONFIG_META, config)
	_change_scene_after_frame(SPLITSCREEN_SCENE_PATH)
	return last_action


# Race on a further world (Dino/Arctic/Mars/Xalax), same config as Sandy plus "world".
func start_world_race(world: String, track: int) -> Dictionary:
	var config: Dictionary = _mode_config({"humans": humans, "ai": _opponents(), "laps": chosen_laps, "track": track, "world": world})
	var prefix: Dictionary = {"dino": "DIN", "arctic": "ARC", "mars": "MAR", "carcraze": "XAL"}
	last_action = {"kind": "race", "config": config, "scene": WORLD_RACE_SCENE_PATH,
		"track_name_key": "TRK_NM_%s%d" % [prefix.get(world, "?"), track], "laps_original": false, "ai_original": false}
	launch_requested.emit(last_action.duplicate(true))
	if not launch_enabled:
		return last_action
	if not ResourceLoader.exists(WORLD_RACE_SCENE_PATH):
		_status.text = "Originalrennen ist in diesem Build nicht enthalten."
		last_action = {"kind": "race_failed", "error": "scene missing"}
		return last_action
	get_tree().root.set_meta(RACE_CONFIG_META, config)
	_change_scene_after_frame(WORLD_RACE_SCENE_PATH)
	return last_action


# Drivable foyer of a further world: drive through a gate to race.
const WORLD_FOYER_SCENE_PATH: String = "res://gameplay/world_foyer.tscn"
func start_foyer(world: String) -> Dictionary:
	var config: Dictionary = {"humans": humans, "ai": 0, "world": world}
	last_action = {"kind": "foyer", "config": config, "scene": WORLD_FOYER_SCENE_PATH}
	launch_requested.emit(last_action.duplicate(true))
	if not launch_enabled:
		return last_action
	_leaving = true
	preload("res://gameplay/story/world_films.gd").enter_world(get_tree(), world, humans)
	return last_action


# The island keeps its own file: a new or restored game sets it to the state of
# that game, "current game" only ever moves it forward.
const Adventure = preload("res://progression/sandy_adventure.gd")
func _sync_island(replace: bool) -> void:
	var island = Adventure.new()
	island.load_saved()
	var stage: int = Adventure.stage_from_progress(_progress())
	if replace:
		island.best_places = {}
		island.stage = stage
	island.stage = maxi(island.stage, stage)
	island.save()


# Menu 0x1f before a new game: the name goes into the savegame and the films.
const PlayerSettings = preload("res://shared/player_settings.gd")
var name_entry: Control
var figure_builder: Control


func enter_name() -> Dictionary:
	name_entry = preload("res://ui/name_entry.gd").open(self, assets.text("ENTERNAME"), PlayerSettings.of(0).name)
	name_entry.done.connect(func(text: String):
		PlayerSettings.of(0).name = PlayerSettings.clean_name(text, 0)
		PlayerSettings.save()
		start_story())
	last_action = {"kind": "enter_name"}
	return last_action


func start_story(new_game: bool = true, restored: bool = false) -> Dictionary:
	var scene: String = preload("res://gameplay/story/world_films.gd").STORY_SCENE if new_game else SANDY_ADVENTURE_SCENE_PATH
	last_action = {"kind": "story", "scene": scene, "new_game": new_game}
	launch_requested.emit(last_action.duplicate(true))
	if not launch_enabled:
		return last_action
	# New Game (FUN_00411670): progress back to the start; an existing one is
	# kept as a backup first (max 3, ).
	if new_game:
		_progress().new_game()
		_progress().player_name = PlayerSettings.of(0).name
		_progress().save()
	elif not _progress().player_name.is_empty():
		PlayerSettings.of(0).name = _progress().player_name
		PlayerSettings.save()
	_sync_island(new_game or restored)
	if not ResourceLoader.exists(scene):
		_status.text = "Das Abenteuer ist in diesem Build nicht enthalten."
		last_action = {"kind": "story_failed", "error": "scene missing"}
		return last_action
	if new_game: # the first film, then the drive to Sparky
		get_tree().root.set_meta(&"lr2_story_config", Adventure.intro_film(1))
	_change_scene_after_frame(scene)
	return last_action


func open_car_builder() -> Dictionary:
	last_action = {"kind": "car_builder", "scene": CAR_BUILDER_SCENE_PATH, "humans": humans}
	launch_requested.emit(last_action.duplicate(true))
	if not launch_enabled:
		return last_action
	var session: Node = LanSession.current(get_tree())
	if session != null:
		session.say_here(false)
	get_tree().root.set_meta(MENU_RETURN_META, {"screen": "lan" if session != null else "builder" if screen == "builder" else "world", "humans": humans})
	_change_scene_after_frame(CAR_BUILDER_SCENE_PATH)
	return last_action


# Way back from the car builder: title -> 1/2 player -> world choice.
func _restore_return_point() -> void:
	var tree_root: Window = get_tree().root
	if not tree_root.has_meta(MENU_RETURN_META):
		return
	var point: Dictionary = tree_root.get_meta(MENU_RETURN_META)
	tree_root.remove_meta(MENU_RETURN_META)
	humans = clampi(int(point.get("humans", 1)), 1, 2)
	if str(point.get("screen", "")).begins_with("lan"):
		open_lan()
		return
	if point.get("screen") != "builder":
		show_screen("two_player" if humans == 2 else "one_player")
	show_screen(str(point.get("screen", "world")))


# --- input -----------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if _handle(event):
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if visible and _handle(event):
		get_viewport().set_input_as_handled()


# Demo run after 45 s without input (0x406B80): the first track of each world in
# turn, one lap, every car driven by the computer.
const DEMO_WAIT: float = 45.0
static var _demo_world: int = randi() % 5
var _idle: float = 0.0


func _process(delta: float) -> void:
	_age += delta
	if selected < _rows.size():
		_rows[selected].add_theme_color_override("font_color", Overlay.chosen_colour(_age))
	if _box_age < 2.0 * Overlay.FADE:
		_box_age += delta
		_frame.queue_redraw()
	_idle += delta
	if _idle > DEMO_WAIT and LanSession.current(get_tree()) == null and launch_enabled and visible and not _leaving:
		start_demo()


func start_demo() -> Dictionary:
	_idle = 0.0
	var world: String = ["sandy", "arctic", "dino", "mars", "carcraze"][_demo_world]
	_demo_world = (_demo_world + 1) % 5
	var config: Dictionary = {"humans": 1, "ai": Rivals.FULL - 1, "laps": 1, "track": 1, "demo": true}
	if world != "sandy":
		config.world = world
	var scene: String = ORIGINAL_RACE_SCENE_PATH if world == "sandy" else WORLD_RACE_SCENE_PATH
	last_action = {"kind": "demo", "config": config, "scene": scene}
	if launch_enabled and ResourceLoader.exists(scene):
		get_tree().root.set_meta(RACE_CONFIG_META, config)
		_change_scene_after_frame(scene)
	return last_action


func _handle(event: InputEvent) -> bool:
	_idle = 0.0
	if _leaving:
		return false
	_listen(event)
	if event.is_action_pressed("ui_down"):
		move(1)
		_click("HORIZONT") # the list plays this one (0x41CF4C)
	elif event.is_action_pressed("ui_up"):
		move(-1)
		_click("HORIZONT")
	elif event.is_action_pressed("ui_accept"):
		_click("SELECT" if bool(entries()[selected].enabled) else "INVALID")
		confirm()
	elif event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and event.keycode in [KEY_BACKSPACE, KEY_DELETE]): # the hint names that key
		if screen == "title": # straight to the question (0x41D020)
			_click("SELECT")
			selected = entries().find_custom(func(e: Dictionary) -> bool: return e.id == "exit")
			confirm()
		else:
			_click("CANCEL")
			back()
	else:
		return false
	return true


var _codes := KeyCodes.new()
var _heard: InputEvent


# Hidden key sequences; an event nobody takes comes by twice.
func _listen(event: InputEvent) -> void:
	if event == _heard or event is InputEventJoypadMotion:
		return
	_heard = event
	for step: Array in [["ui_left", "L"], ["ui_right", "R"], ["ui_up", "U"], ["ui_down", "D"]]:
		if event.is_action_pressed(step[0]):
			var number: int = _codes.press(step[1])
			if number >= 0:
				KeyCodes.use(number)
				_click("SELECT")


# Original frontend sounds (Game Data\sounds\front end, SecSoundUpDown/Select/
# Invalid/Cancel, own notes §5, VERIFIED) from sounds-v1.
var _sfx: AudioStreamPlayer


func _click(name: String) -> void:
	var Cache = preload("res://assets/world_cache_root.gd")
	var bundle: Dictionary = Cache._resolve_bundle("sounds-v1")
	var root: String = str(bundle.root) if bundle.get("ok", false) else ""
	if root.is_empty():
		# sounds-v1 has no manifest; it sits beside the other bundles (as in weapon_manager).
		var objects: Dictionary = Cache.resolve_world_objects_bundle()
		root = str(objects.get("root", "")).trim_suffix("sandy-world-objects-v1/") + "sounds-v1/"
	var path: String = root + "FRONT END/%s.wav" % name
	if not FileAccess.file_exists(path):
		return
	if _sfx == null:
		_sfx = AudioStreamPlayer.new()
		add_child(_sfx)
	_sfx.stream = AudioStreamWAV.load_from_file(path)
	_sfx.play()


# --- layout ----------------------------------------------------------------

func _label(entry: Dictionary) -> String:
	if entry.has("label"):
		return str(entry.label)
	return assets.text(str(entry.key))


# Places of the menus (0x41DEC0) in parts of a 640 x 480 picture; the other
# menus stand in the middle.
const ANCHORS := {"title": 0.7, "one_player": 0.7, "two_player": 0.7, "lan_lobby": 0.7, "world": 0.7, "league": 0.32, "track": 0.42}
const WHEEL_SCREENS := ["title", "one_player", "two_player", "lan_lobby", "world"] # 0x413188
const HINT_AT: float = 0.95
const LOWEST: float = 0.86 # [A] of the entries, longer menus of the rebuild start higher


func _build() -> void:
	var base := ColorRect.new()
	base.color = Color("0b2a6b")
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)
	_wheel.disc = assets.texture(TEX.wheel)
	add_child(_wheel)

	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_frame.draw.connect(func() -> void: Overlay.draw_boxes(_frame, assets, _old_box if _box_age < Overlay.FADE else _inside(), Overlay.PLAIN_BOX, Overlay.box_open(_box_age)))
	add_child(_frame)
	var column := Control.new()
	column.name = "MenuColumn"
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(column)
	_paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_paper.draw.connect(_draw_side)
	column.add_child(_paper)
	_header_label = _new_label("Header", OriginalFont.font(), Color.WHITE)
	column.add_child(_header_label)
	_status = _new_label("Status", OriginalFont.small(), Color("ffd21f"))
	column.add_child(_status)
	_footer = _new_label("Footer", OriginalFont.small(), Color.WHITE)
	column.add_child(_footer)
	resized.connect(_arrange)


# Colour of the picture behind the menus: two players red, else by menu and mode (0x426C00).
func background_colour() -> String:
	if screen in ["title", "one_player", "adventure", "load"]:
		return "BLUE"
	if screen == "options":
		return "ORANGE"
	if screen == "builder":
		return "YELLOW"
	if screen == "quit":
		return _colour
	if screen in ["two_player", "lan", "lan_lobby"] or humans > 1:
		return "RED"
	return {"best_times": "YELLOW", "time_attack": "YELLOW", "bonus": "ORANGE"}.get(mode, "BLUE")


# The next colour fades in over the last one within half a second (0x426820).
func _show_background() -> void:
	if background_colour() == _colour:
		return
	_colour = background_colour()
	var old: Control = _background
	_background = LoadingScreen.whole(range(1, 5).map(func(n: int) -> String: return TEX.background.replace("BLUE1", "%s%d" % [_colour, n])), assets)
	add_child(_background)
	move_child(_background, old.get_index() + 1 if is_instance_valid(old) else 1)
	if is_instance_valid(old):
		_background.modulate.a = 0.0
		var tween: Tween = _background.create_tween()
		tween.tween_property(_background, "modulate:a", 1.0, 0.5)
		tween.tween_callback(old.queue_free)


func _new_label(called: String, font: Font, colour: Color) -> Label:
	var label := Label.new()
	label.name = called
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", font)
	label.add_theme_color_override("font_color", colour)
	return label


# The menu that goes fades out first (0x41D100): its texts move to a sheet of their own.
func _leave() -> void:
	if not is_inside_tree() or _rows.is_empty():
		return
	var old := Control.new()
	old.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	old.mouse_filter = Control.MOUSE_FILTER_IGNORE
	old.modulate.a = _status.get_parent().modulate.a
	old.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_old_box = _inside()
	_box_age = 0.0
	add_child(old)
	old.add_child(_header_label.duplicate())
	for row: Control in _rows:
		row.reparent(old, false)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.clear()
	Overlay.fade_out(old).tween_callback(old.queue_free)


func _render() -> void:
	var definition: Dictionary = SCREENS[screen]
	_header_label.text = assets.text(str(definition.header)) if screen != "title" else assets.text("MAIN_MENU")
	_footer.text = _button_hint(assets.text("UDS_XC_TB"))
	for row in _rows:
		row.queue_free()
	_rows.clear()
	var index: int = 0
	for entry: Dictionary in entries():
		var row: Label = _new_label("Entry%d" % index, OriginalFont.small(), Color.WHITE)
		row.text = _label(entry)
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.gui_input.connect(_on_row_input.bind(index))
		_paper.add_child(row)
		_rows.append(row)
		index += 1
	_show_background()
	_arrange()
	_render_selection()


# Puts the texts where the original has them.
func _arrange() -> void:
	var unit: Vector2 = Overlay.unit(size)
	var middle: float = size.x * 0.5 + (float(ANCHORS.get("track" if screen.begins_with("track") else screen, 0.5)) - 0.5) * unit.x
	var top: float = minf(0.5 + Overlay.HEADING, LOWEST - Overlay.ROW * _rows.size())
	# A text wider than the picture has room for makes all of them smaller.
	var room: float = 2.0 * (minf(middle, size.x - middle) - Overlay.PLAIN_BOX[1] * unit.x) * 0.98
	var letters: float = OriginalFont.SMALL_EM
	for row: Label in _rows:
		letters = minf(letters, OriginalFont.SMALL_EM * room / maxf(_wide(row, OriginalFont.SMALL_EM), 1.0))
	_put(_header_label, Vector2(middle, top), OriginalFont.EM * Overlay.HEADING_SCALE)
	for i: int in range(_rows.size()):
		_put(_rows[i], Vector2(middle, top + Overlay.ROW * (i + 1)), letters)
	_put(_footer, Vector2(size.x * 0.5, HINT_AT), OriginalFont.SMALL_EM * Overlay.HINT_SCALE)
	_put(_status, Vector2(size.x * 0.5, HINT_AT - 0.02), OriginalFont.SMALL_EM * Overlay.HINT_SCALE)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_status.position = Vector2(size.x * 0.04, 0.0)
	_status.size = Vector2(size.x * 0.92, (HINT_AT - 0.03) * size.y)
	_frame.queue_redraw()


func _wide(label: Label, letters: float) -> float:
	return label.get_theme_font("font").get_string_size(Language.say(label.text), HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(roundi(letters * size.y / 480.0), 1)).x


func _put(label: Label, at: Vector2, letters: float) -> void:
	label.add_theme_font_size_override("font_size", maxi(roundi(letters * size.y / 480.0), 1))
	label.size = Vector2(_wide(label, letters), Overlay.ROW * size.y)
	label.position = Vector2(at.x, at.y * size.y) - label.size * 0.5


# The second box: the races of a league (0x416B90), the best time beside the
# chosen track or bonus game (0x41D360).
func side_lines() -> Array:
	if screen == "league" and league != null:
		var races: Array = []
		for i: int in range(LeagueState.MAX_RACES):
			races.append("%s   %d" % [assets.text("TRK_NM_%s%d" % [["SAN", "ARC", "DIN", "MAR", "XAL"][int(league.races[i].world)], int(league.races[i].track)]), int(league.races[i].laps)]
				if i < league.races.size() else "-------")
		return races
	var id: PackedStringArray = str(entries()[selected].id).split(":")
	var best: Dictionary = {}
	if screen == "bonus" and id[0] == "bonus":
		var world: int = int(WORLD_NUMBERS[_bonus_world])
		best = _progress().best_time(world, preload("res://gameplay/bonus_game.gd").best_time_index(world, int(id[1])), "bonus")
	elif mode == "time_attack" and id[0] in ["race", "wrace"]:
		best = _progress().best_time(0 if id[0] == "race" else int(WORLD_NUMBERS[id[1]]), int(id[-1]), "time_attack")
	else:
		return []
	return [assets.text("BEST_TIME" if screen == "bonus" else "BEST_LAP"), _clock(best), str(best.get("name", ""))]


static func _clock(best: Dictionary) -> String:
	return "%d:%05.2f" % [int(best.time) / 60, fmod(float(best.time), 60.0)] if not best.is_empty() else "--:--"


var _side_box := Rect2() # inside of it, for the check


func _draw_side() -> void:
	var lines: Array = side_lines()
	if lines.is_empty():
		return
	var font: Font = OriginalFont.small()
	var edge: float = Overlay.PLAIN_BOX[1] * Overlay.unit(size).x
	var left: float = _inside().end.x + 2.5 * edge
	var px: int = maxi(roundi(OriginalFont.SMALL_EM * size.y / 480.0), 1)
	var wide := func(letters: int) -> float: return lines.map(func(text: String) -> float: return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, letters).x).max()
	px = maxi(floori(px * minf((size.x - edge * 1.5 - left) / maxf(wide.call(px), 1.0), 1.0)), 1)
	var row: float = px * 1.25
	var box := Rect2(left, 0.0, wide.call(px), row * lines.size())
	box.position.y = clampf((0.5 * size.y if screen == "league" else _rows[selected].get_rect().get_center().y) - box.size.y * 0.5, 2.0 * edge, size.y * LOWEST - box.size.y)
	_side_box = box
	Overlay.draw_boxes(_paper, assets, box, Overlay.PLAIN_BOX)
	for i: int in range(lines.size()):
		var colour: Color = Color.WHITE
		if screen == "league":
			colour = Color("9aa6b8") if i >= league.races.size() else Overlay.CHOSEN_COLOUR if i == _marked() else colour
		_paper.draw_string(font, box.position + Vector2(0.0, row * i + font.get_ascent(px)), lines[i], HORIZONTAL_ALIGNMENT_CENTER, box.size.x, px, colour)


func _inside() -> Rect2:
	var inside: Rect2 = _header_label.get_rect()
	for row: Label in _rows:
		inside = inside.merge(row.get_rect())
	return inside


# The chosen entry breathes in its colour, its symbol comes to the front of the wheel.
func _render_selection() -> void:
	var list: Array = entries()
	for index in range(_rows.size()):
		_rows[index].add_theme_color_override("font_color", Overlay.chosen_colour(_age) if index == selected else Color.WHITE if bool(list[index].enabled) else Color("9aa6b8"))
	var icons: Array = []
	if screen in WHEEL_SCREENS:
		for entry: Dictionary in list:
			var icon: String = str(entry.get("icon", ""))
			if not icon.is_empty() and not icons.has(icon):
				icons.append(icon)
	var front: int = 0
	for step: int in range(list.size()): # an entry without symbol shows the next one
		var place: int = icons.find(str(list[(selected + step) % list.size()].get("icon", "")))
		if place >= 0:
			front = place
			break
	_paper.queue_redraw()
	_wheel.set_symbols(icons.map(func(icon: String) -> Texture2D: return assets.texture(TEX[icon])), front)


# Original footer glyph tokens. ~~X / ~~T resolve to the original PC button
# names BUTT_SELECT / BUTT_CANCEL; the arrow glyph for ~~UPDOWN is a Rebuild
# stand-in (the button-glyph font page is not decoded).
func _button_hint(raw: String) -> String:
	return raw.replace("~~UPDOWN", "↑/↓").replace("~~X", assets.text("BUTT_SELECT")).replace("~~T", assets.text("BUTT_CANCEL"))


func _on_row_input(event: InputEvent, index: int) -> void:
	_idle = 0.0
	if event is InputEventMouseMotion and index != selected: # the entry under the mouse is the active one
		selected = index
		_render_selection()
		_click("HORIZONT")
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_click("SELECT" if bool(entries()[index].enabled) else "INVALID")
		selected = index
		_render_selection()
		confirm()


func _change_scene_after_frame(path: String) -> void:
	if _lan_hosting() and LanSession.SCENES.has(path): # the same race for everybody
		var session: Node = LanSession.current(get_tree())
		if not session.why_not().is_empty():
			_status.text = session.why_not()
			return
		_leaving = true
		session.start(path, get_tree().root.get_meta(RACE_CONFIG_META))
		return
	_leaving = true
	await get_tree().process_frame
	var error: Error = LoadingScreen.change(get_tree(), path)
	if error != OK:
		get_tree().root.remove_meta(RACE_CONFIG_META)
		_leaving = false
		_status.text = "Szene konnte nicht geöffnet werden."
		last_action = {"kind": "launch_failed", "error": error}
