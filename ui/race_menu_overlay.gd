# Pause menu (original menu 0x23/0x24) and result menu (0x29) of a race.
#
# Original (own notes, values only): a menu has a heading and
# up to six places, the cursor runs cyclically and skips locked places;
# confirm = A / Enter, back = B / Escape. Pause 0x23: RESUME, RESTART,
# MUSIC VOL, SFX VOL, quit entry by mode (Quit Race / Battle / Bonus / League /
# Adventure). Result 0x29: Continue, Next Race, Play again, Action replay
# (Explore sits in the foyer's pause menu). Texts come from the original LEGO strings by key.
# Look (0x41DEC0, 0x418BB0, 0x419CB0), in parts of a 640 x 480 picture: anchor
# 0.5/0.45, heading 0.18 above it, a row every 0.06; the box reaches 0.1 beyond
# the text, its corners keep their size, its shadow lies 0.015 of the box off.
# The volumes open a menu of their own with the dial (0x26/0x27).
# RESTART and the quit entry ask "ARE YOU SURE?" first (menus 0x25/0x28). Both
# volumes are the settings of the options screen; SAVE GAME is missing because
# the rebuild saves by itself after every race.
extends CanvasLayer

const LegoStrings = preload("res://gameplay/story/lego_strings.gd")
const Audio = preload("res://shared/audio_settings.gd")
const KeyCodes = preload("res://ui/key_codes.gd")
const Pictures = preload("res://ui/original_menu_assets.gd")
const OriginalFont = preload("res://ui/original_font.gd")

const ANCHOR := Vector2(0.5, 0.45)
const HEADING: float = -0.18
const ROW: float = 0.06
const FADE: float = 0.25
const HEADING_SCALE: float = 0.7 * 0.5
const HINT_SCALE: float = 0.7
const HEADING_COLOUR := Color8(20, 120, 210) # 0x561748, bytes blue first; the main menus write it white, the letters are pale yellow themselves
const CHOSEN_COLOUR := Color8(255, 106, 98) # 0x561714
const SHADOW: float = 0.015
const PAUSE_BOX := [Vector2(1.0 / 8.0, 1.0 / 6.0), 0.1] # corner, edge around the text
const PLAIN_BOX := [Vector2(1.0 / 16.0, 1.0 / 12.0), 0.04]
const PIECES := ["TOP LEFT", "TOP", "TOP RIGHT", "LEFT", "MIDDLE", "RIGHT", "BOTTOM LEFT", "BOTTOM", "BOTTOM RIGHT"]
const DIAL := Vector2(0.25, 1.0 / 3.0)
# [picture, place from the middle of the dial, size]
const DIAL_PARTS := [["PA DIAL LOW", Vector2(-0.08594, -0.1149), Vector2(0.0625, 1.0 / 12.0)],
	["PA DIAL HIGH", Vector2(0.08594, -0.1149), Vector2(0.0625, 1.0 / 12.0)]]
const POINTER := Vector2(0.03125, 1.0 / 24.0)
const POINTER_WAY: float = 0.0651042
const ARROW := Vector2(0.029297, 0.049479)

signal chosen(action: String)

const QUIT_KEY := {"race": "QUIT_RACE", "battle": "QUIT_BATTLE", "bonus": "QUIT_BONUS",
	"league": "QUIT_LEAGUE", "adventure": "QUIT_ADVENT", "explore": "QUIT_EXPLOR"}
const FALLBACK := {"PAUSED": "PAUSE", "RESUME": "WEITER", "RESTART": "NEUSTART", "MUSIC_VOL": "MUSIK",
	"SFX_VOL": "SOUND", "QUIT_RACE": "Rennen beenden", "QUIT_BATTLE": "Kampf beenden",
	"QUIT_BONUS": "Bonus-Spiel beenden", "QUIT_LEAGUE": "Liga beenden", "QUIT_ADVENT": "Abenteuer beenden",
	"EXPLORE": "Erforschen", "QUIT_EXPLOR": "Erforschung beenden",
	"END_OF_RACE": "Ende des Rennens", "CONTINUE": "Weiter", "NEXT_RACE": "Nächstes Rennen",
	"RACE_AGAIN": "Noch mal fahren", "REPLAY": "Wiederholung", "QUIT": "ENDE", "HUD_PRESS": "~~X", "R_U_SURE": "BIST DU SICHER?", "YES": "JA", "NO": "NEIN",
	"END_OF_BTLE": "Ende Kampf", "CURRSCORE": "Zwischenstand", "FINALSCORE": "Endstand",
	"WINNER": "Gewinner!", "LOSER": "Verlierer!", "END_OF_BNUS": "Ende Bonus-Spiel",
	"CHOOSEAWARD": "Pokal wählen", "GRIP": "Grip", "SHIELD": "Schild", "POWER": "Power",
	"ADJUST": "ANPASSEN", "SELECT_BACK": "AUSWAHL: ~~X  ZURÜCK: ~~T", "BUTT_SELECT": "Enter", "BUTT_CANCEL": "Esc",
	"CHOOSE_JMPT": "Transporter wählen", "WRLD_DINO": "Dino Island", "WRLD_MARS": "Mars", "WRLD_ARCTIC": "Arctic", "WRLD_XALAX": "Xalax"}

var strings: LegoStrings = LegoStrings.new()
var entries: Array = []   # [{key, action, slider?}]
var cursor: int = 0
var kind: String = ""     # "pause", "confirm", "volume", "result", "award"
var _audio: Dictionary = {}
var _mode: String = "race"
var _restartable: bool = true
var _explorable: bool = false
var _title: String = ""
var _asked: String = "" # what the yes/no question is about
var _paper := Control.new()
var _pictures = Pictures.new()
var _places: Array = [] # of the entries, for the mouse
var _age: float = 0.0
var _held: Dictionary = {}
var _fading = null # the menu that goes
var _frame := Control.new() # the box behind the texts
var _old_box := Rect2()
var _box_age: float = 0.0
var _codes := KeyCodes.new()
var _sfx := AudioStreamPlayer.new()
var talk_box := preload("res://ui/talk_box.gd").new()


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not strings.is_loaded():
		strings.load_language()
	_audio = Audio.load_settings()
	_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_frame.draw.connect(_draw_frame)
	add_child(_frame)
	_paper.set_anchors_preset(Control.PRESET_FULL_RECT)
	_paper.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_paper.draw.connect(_draw_lines.bind(true))
	_paper.gui_input.connect(_on_mouse)
	add_child(_paper)
	add_child(_sfx)
	add_child(talk_box)
	visible = false


func t(key: String) -> String:
	if strings.is_loaded() and strings.has(key):
		return strings.text(key)
	return str(FALLBACK.get(key, key))


# restartable false = menu 0x24, the same list without RESTART (foyer).
# [A] EXPLORE sits here; the original offers it in the result menu 0x29.
func open_pause(mode: String, restartable: bool = true, explorable: bool = false) -> void:
	kind = "pause"
	_mode = mode
	_restartable = restartable
	_explorable = explorable
	entries = [{"key": "RESUME", "action": "resume"}]
	if restartable:
		entries.append({"key": "RESTART", "action": "restart_ask"})
	if explorable:
		entries.append({"key": "EXPLORE", "action": "explore"})
	entries.append_array([{"key": "MUSIC_VOL", "action": "music"}, {"key": "SFX_VOL", "action": "master"},
		{"key": QUIT_KEY.get(mode, "QUIT_RACE"), "action": "quit_ask"}])
	_show("PAUSED")


# League: "Next Race" replaces "Play again" while races remain (own notes
# §2.4); heading CURRSCORE/FINALSCORE with the two win counts as lines.
# Entries and order 0x4205AC: Continue and the way out of the adventure only there,
# elsewhere the last entry is the way back to the menu.
func open_result(has_next_race: bool, heading: String = "END_OF_RACE", lines: Array = [], replay: bool = false, adventure: bool = false, explorable: bool = false) -> void:
	kind = "result"
	entries = [{"key": "CONTINUE", "action": "continue"}] if adventure else []
	if has_next_race:
		entries.append({"key": "NEXT_RACE", "action": "next_race"})
	elif heading != "FINALSCORE" and heading != "CURRSCORE":
		entries.append({"key": "RACE_AGAIN", "action": "play_again"})
	if replay:
		entries.append({"key": "REPLAY", "action": "replay"})
	if explorable:
		entries.append({"key": "EXPLORE", "action": "explore"})
	entries.append({"key": "QUIT_ADVENT", "action": "leave"} if adventure
		else {"key": "QUIT_BONUS" if heading == "END_OF_BNUS" else "QUIT", "action": "continue"})
	info_lines = lines
	_show(heading)


var info_lines: Array = []


# Award choice, menu 0x30: CHOOSEAWARD with GRIP / SHIELD / POWER (fixed texts
# 474..477); no way back, one award must be taken.
func open_award() -> void:
	kind = "award"
	entries = [{"key": "GRIP", "action": "award_grip"}, {"key": "SHIELD", "action": "award_shield"},
		{"key": "POWER", "action": "award_power"}]
	_show("CHOOSEAWARD")


# Menu 0x2F in Sandy Bay: which jump point shall the arrow show?
func open_jump_points() -> void:
	kind = "pause" # back = go on
	entries = []
	for world: Array in [["WRLD_DINO", 2], ["WRLD_MARS", 3], ["WRLD_ARCTIC", 1], ["WRLD_XALAX", 4]]:
		entries.append({"key": world[0], "action": "guide_%d" % world[1]})
	entries.append({"key": "RESUME", "action": "resume"})
	_show("CHOOSE_JMPT")
	talk_box.say("SPARKY", t("NPC_SP_JMPT"))


# YES/NO in one line, chosen with left and right, NO first (0x41B0D0, 0x41B550).
# [A] the lines above it stand one row apart.
func _open_confirm(action: String) -> void:
	_leave()
	_asked = str(entries[cursor].key)
	kind = "confirm"
	entries = [{"key": "YES", "action": action}, {"key": "NO", "action": "back"}]
	_show("PAUSED")
	cursor = 1


func _open_volume(entry: Dictionary) -> void:
	_leave()
	kind = "volume"
	entries = [entry]
	_show("PAUSED")


func close() -> void:
	visible = false
	talk_box.hush()
	kind = ""


func _show(title_key: String) -> void:
	talk_box.hush()
	cursor = 0
	_title = t(title_key)
	visible = true
	_box_age = 0.0 if is_instance_valid(_fading) else FADE # the first box only opens
	fade_in(_paper, FADE if is_instance_valid(_fading) else 0.0)
	_fading = null


# One menu takes the place of another: a quarter of a second out, then a quarter in
# (0x41D100). The old one lives on as a picture of itself, keys go to the new one.
func _leave() -> void:
	if not visible or not is_inside_tree():
		return
	_old_box = _draw_lines(false)
	var old = new_like()
	add_child(old)
	old._frame.visible = false
	old.set_process(false)
	old.visible = true
	old._paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	old._paper.modulate.a = _paper.modulate.a
	fade_out(old._paper).tween_callback(old.queue_free)
	_fading = old


func new_like() -> CanvasLayer:
	var old = get_script().new()
	for what: String in ["strings", "entries", "cursor", "kind", "_title", "_asked", "info_lines", "_age"]:
		old.set(what, get(what))
	return old


static func fade_out(menu: Control) -> Tween:
	var tween: Tween = menu.create_tween()
	tween.tween_property(menu, "modulate:a", 0.0, FADE)
	return tween


static func fade_in(menu: Control, after: float = 0.0) -> void:
	if menu.is_inside_tree():
		menu.modulate.a = 0.0
		if menu.has_meta("fade"): # the last change was quicker than its fade
			menu.get_meta("fade").kill()
		menu.set_meta("fade", menu.create_tween())
		menu.get_meta("fade").tween_property(menu, "modulate:a", 1.0, FADE).set_delay(after)


# Where the knob of the dial sits, from its middle: 0 = lower end at the left.
static func pointer_at(part: float) -> Vector2:
	var turn: float = PI / 4.0 * (1.0 - 2.0 * part)
	return Vector2(-sin(turn) * 0.75, -cos(turn)) * POINTER_WAY


static func chosen_colour(age: float) -> Color:
	return Color(CHOSEN_COLOUR, (160.0 + 95.0 * sin(3.0 * PI * age)) / 255.0)


static func unit(area: Vector2) -> Vector2:
	return Vector2(area.y * 4.0 / 3.0, area.y)


func _unit() -> Vector2:
	return unit(_paper.size)


# Text in the middle of `place` (parts of the picture, from its centre line).
func _line(text: String, y: float, font: Font, letters: float, colour: Color = Color.WHITE, paint: bool = true) -> Rect2:
	text = preload("res://shared/language.gd").say(text)
	var px: int = maxi(int(round(letters * _paper.size.y / 480.0)), 1)
	var wide: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var box := Rect2(_paper.size.x * 0.5 - wide * 0.5, y * _paper.size.y - px * 0.5, wide, px)
	if paint:
		_paper.draw_string(font, box.position + Vector2(0, font.get_ascent(px)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, colour)
	return box


func _picture(path: String, place: Vector2, part: Vector2) -> void:
	var texture: Texture2D = _pictures.texture("GAME DATA/HUD/PAUSE MENU SYSTEM/%s.MIP" % path)
	if texture != null:
		_paper.draw_texture_rect(texture, Rect2(place - part * _unit() * 0.5, part * _unit()), false)


func _draw_frame() -> void:
	var look: Array = PLAIN_BOX if kind == "award" or _title == t("CHOOSE_JMPT") else PAUSE_BOX
	draw_boxes(_frame, _pictures, _old_box if _box_age < FADE else _draw_lines(false), look, box_open(_box_age))


# The box closes to its middle line and opens where the next menu stands
# (0x418A10, 0x417FD0: 0.175 s each), its texts fade meanwhile.
static func box_open(age: float) -> float:
	return clampf(absf(age - FADE) / 0.175, 0.0, 1.0)


func _draw_lines(paint: bool) -> Rect2:
	var small: Font = OriginalFont.small()
	var y: float = ANCHOR.y + HEADING
	var box: Rect2 = _line(_title, y, OriginalFont.font(), OriginalFont.EM * HEADING_SCALE, HEADING_COLOUR, paint)
	if kind == "result":
		for line: String in info_lines:
			y += ROW
			box = box.merge(_line(line, y, small, OriginalFont.SMALL_EM, Color.WHITE, paint))
	_places = []
	if kind == "confirm":
		for line: String in [_asked, "R_U_SURE"]:
			y += ROW
			box = box.merge(_line(t(line), y, small, OriginalFont.SMALL_EM, Color.WHITE, paint))
		y += 0.05
		var whole: Rect2 = _line(t("YES") + "/" + t("NO"), y, small, OriginalFont.SMALL_EM, Color.WHITE, false)
		var x: float = whole.position.x
		for i: int in range(3):
			var word: String = [t("YES"), "/", t("NO")][i]
			var wide: float = _line(word, y, small, OriginalFont.SMALL_EM, Color.WHITE, false).size.x
			if i != 1:
				_places.append(Rect2(x, whole.position.y, wide, whole.size.y))
			if paint:
				var px: int = maxi(int(round(OriginalFont.SMALL_EM * _paper.size.y / 480.0)), 1)
				_paper.draw_string(small, Vector2(x, whole.position.y + small.get_ascent(px)), word, HORIZONTAL_ALIGNMENT_LEFT, -1, px, chosen_colour(_age) if i == cursor * 2 else Color.WHITE)
			x += wide
		return box.merge(whole).merge(_hint(y + 0.08, paint))
	for i: int in range(entries.size()):
		y += ROW
		var colour: Color = Color.WHITE
		if i == cursor:
			colour = Color(CHOSEN_COLOUR, 1.0) if entries.size() < 2 else chosen_colour(_age)
		_places.append(_line(t(str(entries[i].key)), y, small, OriginalFont.SMALL_EM, colour, paint))
		box = box.merge(_places[i])
	if kind == "volume":
		y += ROW
		var middle := Vector2(_paper.size.x * 0.5, (y + DIAL.y * 0.5) * _paper.size.y)
		box = box.merge(Rect2(middle - DIAL * _unit() * 0.5, DIAL * _unit()))
		var word: Rect2 = _line(t("ADJUST"), y + DIAL.y * 0.5 + 0.127, small, OriginalFont.SMALL_EM, Color.WHITE, false)
		if paint:
			_picture("PA DIAL", middle, DIAL)
			_picture("PA DIAL POINTER", middle + pointer_at(float(_audio[entries[0].action]) / Audio.STEPS) * _unit(), POINTER)
			for part: Array in DIAL_PARTS:
				_picture(part[0], middle + part[1] * _unit(), part[2])
			_line(t("ADJUST"), y + DIAL.y * 0.5 + 0.127, small, OriginalFont.SMALL_EM)
			var beside := Vector2(word.size.x * 0.5 + 0.03 * _unit().x, 0)
			_picture("PA ADJUST ARROW LEFT", middle + Vector2(0, 0.145 * _unit().y) - beside, ARROW)
			_picture("PA ADJUST ARROW RIGHT", middle + Vector2(0, 0.145 * _unit().y) + beside, ARROW)
		box = box.merge(_hint(y + DIAL.y + 0.03, paint))
	return box


func _hint(y: float, paint: bool) -> Rect2:
	var hint: String = t("SELECT_BACK").replace("~~X", t("BUTT_SELECT")).replace("~~T", t("BUTT_CANCEL"))
	return _line(hint, y, OriginalFont.small(), OriginalFont.SMALL_EM * HINT_SCALE, Color.WHITE, paint)


# The box around `inside` with its shadow; for the main menu too.
static func draw_boxes(on: Control, pictures, inside: Rect2, look: Array, open: float = 1.0) -> void:
	var edge: Vector2 = look[1] * unit(on.size)
	var box: Rect2 = inside.grow_individual(edge.x, edge.y, edge.x, edge.y)
	box = Rect2(box.position.x, box.get_center().y - box.size.y * 0.5 * open, box.size.x, box.size.y * open)
	_draw_box(on, pictures, Rect2(box.position + box.size * SHADOW, box.size), look, Color(0, 0, 0, 0.5))
	_draw_box(on, pictures, box, look, Color.WHITE)


# Nine pieces: corners as they are, sides and middle stretched.
static func _draw_box(on: Control, pictures, to: Rect2, look: Array, colour: Color) -> void:
	var corner: Vector2 = (look[0] * unit(on.size)).min(to.size * 0.5)
	var x := [0.0, corner.x, to.size.x - corner.x, to.size.x]
	var y := [0.0, corner.y, to.size.y - corner.y, to.size.y]
	var sheet: Texture2D = pictures.texture("GAME DATA/FRONTEND/FRONTEND BITS/MENU BOXES/STANDARD/MENU BOX BLUE.MIP") if look == PLAIN_BOX else null
	for i: int in range(9):
		var column: int = i % 3
		var row: int = i / 3
		var place := Rect2(to.position + Vector2(x[column], y[row]), Vector2(x[column + 1] - x[column], y[row + 1] - y[row]))
		if sheet != null: # one picture, its corners are its quarters (0x436102)
			var cut := [0.0038, 0.4883, 0.5115, 0.9961]
			var from := Vector2(cut[column], cut[row])
			on.draw_texture_rect_region(sheet, place, Rect2(from * sheet.get_size(), (Vector2(cut[column + 1], cut[row + 1]) - from) * sheet.get_size()), colour)
			continue
		var piece: Texture2D = pictures.texture("GAME DATA/FRONTEND/FRONTEND BITS/MENU BOXES/PAUSE/%s.MIP" % PIECES[i]) if look == PAUSE_BOX else null
		if piece != null:
			on.draw_texture_rect(piece, place, false, colour)
		else:
			on.draw_rect(place, Color8(24, 48, 184) * colour)


func _on_mouse(event: InputEvent) -> void:
	if not event is InputEventMouse:
		return
	for i: int in range(_places.size()):
		if _places[i].has_point(event.position):
			cursor = i
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				_click("SELECT")
				confirm()
			return


# Navigation; returns the chosen action or "".
func move(step: int) -> void:
	if entries.is_empty() or kind == "confirm":
		return
	_click("HORIZONT") # the list plays this one (0x41CF4C)
	cursor = posmod(cursor + step, entries.size())


func adjust(step: int) -> void:
	var key: String = str(entries[cursor].action)
	if kind == "confirm" and cursor != (0 if step < 0 else 1):
		cursor = 0 if step < 0 else 1
		_click("HORIZONT")
	if kind != "volume":
		return
	_audio[key] = clampi(_audio[key] + step, 0, Audio.STEPS)
	Audio.apply(_audio)
	Audio.save_settings(_audio)
	_click("HORIZONT")


func confirm() -> String:
	var action: String = str(entries[cursor].action)
	match action:
		"restart_ask", "quit_ask":
			_open_confirm(action.trim_suffix("_ask"))
			return ""
		"back":
			return back()
		"music", "master":
			if kind == "volume":
				return back()
			_open_volume(entries[cursor])
			return ""
	chosen.emit(action)
	return action


func back() -> String:
	if kind == "confirm" or kind == "volume":
		var from: String = str(entries[0].action)
		_leave()
		open_pause(_mode, _restartable, _explorable)
		cursor = maxi(entries.find_custom(func(e): return e.action.trim_suffix("_ask") == from), 0)
		return ""
	if kind == "pause":
		chosen.emit("resume")
		return "resume"
	return ""


func _process(delta: float) -> void:
	if not visible:
		return
	_age += delta
	_box_age += delta
	_frame.queue_redraw()
	_paper.queue_redraw()
	_edge("up", Input.is_physical_key_pressed(KEY_UP) or _pad(JOY_BUTTON_DPAD_UP), func(): _turn("U", move.bind(-1)))
	_edge("down", Input.is_physical_key_pressed(KEY_DOWN) or _pad(JOY_BUTTON_DPAD_DOWN), func(): _turn("D", move.bind(1)))
	_edge("left", Input.is_physical_key_pressed(KEY_LEFT) or _pad(JOY_BUTTON_DPAD_LEFT), func(): _turn("L", adjust.bind(-1)))
	_edge("right", Input.is_physical_key_pressed(KEY_RIGHT) or _pad(JOY_BUTTON_DPAD_RIGHT), func(): _turn("R", adjust.bind(1)))
	_edge("ok", Input.is_physical_key_pressed(KEY_ENTER) or _pad(JOY_BUTTON_A), func(): _click("SELECT"); confirm())
	_edge("back", Input.is_physical_key_pressed(KEY_BACKSPACE) or Input.is_physical_key_pressed(KEY_ESCAPE) or _pad(JOY_BUTTON_B) or _pad(JOY_BUTTON_START), func(): _click("CANCEL"); back())


# The original's menu sounds, in the race too (0x40A1A1).
func _click(sound: String) -> void:
	_sfx.stream = load("res://gameplay/story/film_stage.gd").sound_file("FRONT END/" + sound)
	if _sfx.stream != null:
		_sfx.play()


# A direction; it may also end a hidden key sequence.
func _turn(letter: String, action: Callable) -> void:
	action.call()
	var number: int = _codes.press(letter)
	if number < 0:
		return
	var progress = preload("res://progression/game_progress.gd").new()
	if _mode in ["adventure", "explore"] and progress.load_file():
		KeyCodes.use_in_adventure(number, progress)
		progress.save()
	else:
		KeyCodes.use(number)


func _pad(button: int) -> bool:
	for d: int in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(d, button):
			return true
	return false


func _edge(name: String, down: bool, action: Callable) -> void:
	if down and not _held.get(name, true):
		action.call()
	_held[name] = down
