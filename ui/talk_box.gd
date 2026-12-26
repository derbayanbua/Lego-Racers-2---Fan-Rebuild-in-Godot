# The box somebody speaks from (0x437DC0): frame, portrait, name and two lines of
# text that write themselves while the speaker babbles. Films, the taxi, the
# hint of the balloon game, the way to the jump points, figure builder, garage.
#
# Values only: a tenth of a second per letter; the third line pushes the first
# one out; more to come = the arrow blinks (0x437B00 ff.). Portraits 50..99 lie
# four to a picture, 100..163 are the player's own: head piece x face (0x4359A0).
extends Control

const Assets = preload("res://ui/original_menu_assets.gd")
const OriginalFont = preload("res://ui/original_font.gd")
const Script_ = preload("res://gameplay/story/cutscene_script.gd")
const PlayerFigure = preload("res://shared/player_figure.gd")
const PlayerSettings = preload("res://shared/player_settings.gd")
const FOLDER: String = "GAME DATA/HUD/"
# In parts of the picture (HUD POSITIONS.TXT, POSTextBox / SIZETextBox, 0x532618, 0x45FC0C).
const PLACE := Rect2(0.2275, 0.8120, 0.5137, 0.0)
const GARAGE := Rect2(0.35, 0.8275, 0.6, 0.0) # [A] beside the help column, 0.15 and 0.7 wide in the original
const FIGURE := Rect2(0.45, 0.8, 0.5, 0.0)
const LINE: float = 30.0 * 0.7 / 480.0 # letters 0.7 of their picture on 640 x 480
const CORNER := Vector2(0.0225, 0.0299)
const FACE := Rect2(0.0146, 0.0182, 0.1104, 0.1224)
const ARROW := Vector2(0.0186, 0.0221)
const GAP := Vector2(0.01, 0.02)
const NAME_COLOUR := Color8(255, 106, 98)
const LINES: int = 2
const SHEET_12 := [94, 81, 95, 96]
const CLIP_GAP: float = 0.05 # 0x52FAE0

var place: Rect2 = PLACE
var speaker: String = "" # shown name
var text: String = ""
var voice: int = -1
var face: int = -1
var age: float = 0.0
var left: float = INF # seconds until it closes by itself
var player := AudioStreamPlayer.new()
var _clip: int = -1
var _pause: float = 0.0
var _pictures = Assets.new()


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(player)
	visible = false


# `who` is a name of the film scripts, PLAYER with the number of the player.
func say(who: String, words: String, seconds: float = INF, tongue: int = -2, number: int = 0) -> void:
	var about: Array = Script_.SPEAKERS.get(who.to_upper(), ["", -1, -1])
	var settings: Dictionary = PlayerSettings.of(number)
	if who == "PLAYER":
		var figure: Array = settings.figure
		about = ["", Script_.WOMAN if figure[1] >= 5 else Script_.MAN, own_face(figure)]
	speaker = settings.name if who == "PLAYER" else _names().text(about[0]) if about[0] != "" else who
	text = words
	voice = about[1] if tongue < -1 else tongue
	face = about[2]
	left = seconds
	age = 0.0
	_pause = 0.0
	player.stop()
	visible = text != ""
	queue_redraw()


func hush() -> void:
	text = ""
	visible = false
	player.stop()


func _process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	if not visible:
		return
	age += delta
	left -= delta
	if left <= 0.0:
		hush()
		return
	queue_redraw()
	_babble(delta)


# Clip after clip, never the same twice, until the text is written (0x438CB0).
func _babble(delta: float) -> void:
	_pause -= delta
	if voice < 0 or player.playing or _pause > 0.0 or age >= text.length() * Script_.SECONDS_PER_LETTER:
		return
	var count: int = Script_.VOICE_CLIPS[voice]
	_clip = (_clip + randi_range(1, count - 1)) % count if _clip >= 0 else randi() % count
	player.stream = load("res://gameplay/story/film_stage.gd").sound_file("VOICES/%s%02d" % [Script_.VOICES[voice], _clip + 1])
	player.play()
	_pause = CLIP_GAP


static var _strings = null

static func _names():
	if _strings == null:
		_strings = preload("res://gameplay/story/lego_strings.gd").new()
		_strings.load_language()
	return _strings


static func own_face(figure: Array) -> int:
	return 92 + 8 * int(PlayerFigure.HATS[figure[0]][1].trim_prefix("PLAYER")) + int(figure[1])


# [picture, quarter of it] of a portrait.
static func portrait(number: int) -> Array:
	if number >= 100:
		return ["TEXT BOX FACES/PLAYER FACES %d" % ((number - 100) / 4 + 1), number % 4]
	if number in SHEET_12: # 0x435712
		return ["TEXT BOX FACES/FACE FRAME 12", SHEET_12.find(number)]
	if number >= 97:
		return ["TEXT BOX FACES/FACE FRAME 13", number - 97]
	return ["TEXT BOX FACES/FACE FRAME %02d" % ((number - 50) / 4 + 1), (number - 50) % 4]


# The text in lines of at most `wide`; "_" and line breaks of the string table are blanks.
static func rows(words: String, font: Font, px: int, wide: float) -> PackedStringArray:
	var found := PackedStringArray()
	for part: String in words.replace("\\n", "\n").split("\n"):
		var line: String = ""
		for word: String in part.split(" ", false):
			var longer: String = word if line == "" else line + " " + word
			if line != "" and font.get_string_size(longer, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > wide:
				found.append(line)
				longer = word
			line = longer
		if line != "":
			found.append(line)
	return found


# What stands in the box after `seconds`: the lines and whether more follow.
static func written(all: PackedStringArray, seconds: float) -> Dictionary:
	var letters: int = int(seconds / Script_.SECONDS_PER_LETTER) + 1
	for i: int in range(all.size()):
		if letters <= all[i].length() or i == all.size() - 1:
			var shown := all.slice(maxi(i - LINES + 1, 0), i)
			shown.append(all[i].left(letters))
			return {"lines": shown, "more": i < all.size() - 1}
		letters -= all[i].length()
	return {"lines": PackedStringArray(), "more": false}


func _picture(path: String) -> Texture2D:
	return _pictures.texture(FOLDER + path + ".MIP")


func _draw() -> void:
	var font: Font = OriginalFont.small()
	var px: int = maxi(int(round(LINE * size.y)), 1)
	var line: float = LINE * size.y
	var at: Vector2 = place.position * size
	var box := Vector2(place.size.x, maxf(LINE * (LINES + 1) + GAP.y + 0.01 + ARROW.y, FACE.size.y + 2.0 * FACE.position.y)) * size
	_frame(Rect2(at, box))
	if face >= 0:
		var cut: Array = portrait(face)
		var sheet: Texture2D = _picture(cut[0])
		if sheet != null:
			var half: Vector2 = sheet.get_size() * 0.5
			draw_texture_rect_region(sheet, Rect2(at + FACE.position * size, FACE.size * size), Rect2(Vector2(cut[1] % 2, cut[1] / 2) * half, half).grow(-0.5))
	var ink: Vector2 = at + Vector2(FACE.end.x + GAP.x, GAP.y) * size + Vector2(0, font.get_ascent(px))
	var wide: float = box.x - (FACE.end.x + 2.0 * GAP.x) * size.x
	draw_string(font, ink, speaker, HORIZONTAL_ALIGNMENT_LEFT, wide, px, NAME_COLOUR)
	var now: Dictionary = written(rows(text, font, px, wide), age)
	for i: int in range(now.lines.size()):
		draw_string(font, ink + Vector2(0, line * (i + 1)), now.lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	var arrow: Texture2D = _picture("TEXT BOX/TEXT BOX ARROW")
	if now.more and int(age * 100.0) % 128 < 64 and arrow != null:
		draw_texture_rect(arrow, Rect2(at + Vector2((box.x - ARROW.x * size.x) * 0.5, box.y - (ARROW.y + 0.01) * size.y), ARROW * size), false)


# Corners as they are, sides and middle stretched (picture elements 40 to 48).
func _frame(to: Rect2) -> void:
	var sheet: Texture2D = _picture("TEXT BOX/TEXT BOX")
	if sheet == null:
		draw_rect(to, Color8(24, 48, 184))
		return
	var unit: Vector2 = sheet.get_size() / 64.0
	var corner: Vector2 = CORNER * size
	var from := [5.5, 30.5, 36.5]
	var long := [21.0, 2.0, 21.0]
	var x := [0.0, corner.x, to.size.x - corner.x, to.size.x]
	var y := [0.0, corner.y, to.size.y - corner.y, to.size.y]
	for i: int in range(3):
		for k: int in range(3):
			draw_texture_rect_region(sheet, Rect2(to.position + Vector2(x[i], y[k]), Vector2(x[i + 1] - x[i], y[k + 1] - y[k])),
				Rect2(Vector2(from[i], from[k]) * unit, Vector2(long[i], long[k]) * unit))
