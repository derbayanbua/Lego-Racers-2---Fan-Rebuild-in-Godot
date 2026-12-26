# Checks the talk box: portraits, typing, two visible lines, closing by itself.
extends SceneTree

const Box = preload("res://ui/talk_box.gd")
const Assets = preload("res://ui/original_menu_assets.gd")
const Font_ = preload("res://ui/original_font.gd")
var failed: int = 0
var passed: int = 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	passed += int(ok)
	failed += int(not ok)
	print(("ok   " if ok else "FAIL ") + what)


func _run() -> void:
	var assets = Assets.new()
	var numbers: Array = range(100, 164)
	for about: Array in Box.Script_.SPEAKERS.values():
		if about[2] >= 0:
			numbers.append(about[2])
	for number: int in numbers:
		if assets.texture(Box.FOLDER + Box.portrait(number)[0] + ".MIP") == null:
			_check(false, "portrait %d" % number)
	_check(Box.portrait(81) == ["TEXT BOX FACES/FACE FRAME 12", 1] and Box.portrait(52) == ["TEXT BOX FACES/FACE FRAME 01", 2], "sheet and quarter")
	_check(Box.own_face([6, 0]) == 100 and Box.own_face([7, 7]) == 163, "own portraits 100..163")
	var all := PackedStringArray(["abc", "defg", "hi"])
	_check(Box.written(all, 0.0) == {"lines": PackedStringArray(["a"]), "more": true}, "one letter at once")
	_check(Box.written(all, 0.45) == {"lines": PackedStringArray(["abc", "de"]), "more": true}, "second line")
	_check(Box.written(all, 9.0) == {"lines": PackedStringArray(["defg", "hi"]), "more": false}, "first line pushed out")
	var font: Font = Font_.small()
	_check(font != ThemeDB.fallback_font and font.has_char("a".unicode_at(0)), "small letters of the original")
	var lines: PackedStringArray = Box.rows("eins zwei\\ndrei", font, 21, 5000.0)
	_check(lines == PackedStringArray(["eins zwei", "drei"]), "line breaks of the string table")
	for line: String in Box.rows("Schnell zum Strand und dann zum Leuchtturm am Hafen", font, 21, 200.0):
		_check(font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x <= 200.0, "fits: " + line)
	var box = Box.new()
	root.add_child(box)
	box.set_process(false)
	box.say("SPARKY", "Hallo", 2.0)
	_check(box.visible and box.speaker == "Sparky" and box.face == 81 and box.voice == Box.Script_.MAN, "Sparky speaks (%s)" % box.speaker)
	box.tick(1.0)
	_check(box.visible, "still there")
	box.tick(1.1)
	_check(not box.visible, "closes after its time")
	print("TALK_BOX passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)
