# Plays one or more original cinematic scripts: subtitles here, world,
# figures, camera and sounds on the stage (gameplay/story/film_stage.gd).
#
# Text, speakers and timing come from the original scripts and the original
# German string table. Scripts without a camera (track intros) and worlds that
# cannot be built show the text over the world's loading picture.
#
# Config via root meta STORY_META:
#   {"scripts": ["INTRO1.TXT", ...], "folder": "SANDY ISLAND",
#    "player_name": "Spieler 1",
#    "next_scene": "res://...tscn", "next_meta": {"name": StringName, "value": ...},
#    "no": {"scene", "race"}}  where a "no" to the script's question leads
# gameplay/world_talk.gd sets the fields itself and waits for `done`.
# Enter / Space / pad A held: fast forward (0x47FE60, 0x47E680): after 0.25 s the
# film runs faster, three times as fast 1.25 s later, sounds higher by as much,
# under a whirr and three pale bars drifting down.
# Esc / pad B: skip the whole sequence, unless the script forbids it
# ("$nocancel", 0x47F795).
extends Control

signal done

const CutsceneScript = preload("res://gameplay/story/cutscene_script.gd")
const ScriptSource = preload("res://gameplay/story/script_source.gd")
const FilmStage = preload("res://gameplay/story/film_stage.gd")
const LoadingScreen = preload("res://ui/loading_screen.gd")
const PlayerSettings = preload("res://shared/player_settings.gd")
const LegoStrings = preload("res://gameplay/story/lego_strings.gd")

const STORY_META: StringName = &"lr2_story_config"
const MAIN_MENU: String = "res://ui/main_menu.tscn"
const LINE_GAP: float = 0.35
const KEY_MARKS := {"~~ACC": "forward", "~~BRK": "brake", "~~REV": "back", "~~O": "turbo", "~~L1": "fire", "~~R1": "drop"}

var scripts: Array = []
var folder: String = "SANDY ISLAND"
var player_name: String = "Spieler 1"
var next_scene: String = MAIN_MENU
var next_meta: Dictionary = {}
var no: Dictionary = {}
var running_world: Dictionary = {} # plays inside this world, see film_stage.gd
var strings
var current
var script_index: int = -1
var clock: float = 0.0
var finished: bool = false
var cut: bool = false # ended early by the player
var played_lines: int = 0
var load_errors: Array[String] = []
var stage = null # film_stage.gd, built for the first script with a camera
var ready_for_race: bool = false # read by the loading picture
var startup_error: String = ""

var box := preload("res://ui/talk_box.gd").new()
var _backdrop: Control
var _black: ColorRect
var _line: Dictionary = {}
var speed: float = 1.0
var _held: float = 0.0
var _whirr := AudioStreamPlayer.new()
var _bars: Array[ColorRect] = []
var _bars_at: float = 0.0
var _advance_down: bool = true
var _skip_down: bool = true
var _question: Label
var _hint: Label
var _yes: bool = true       # marked answer
var _answered: bool = false # "yes" to the running script's question


func _ready() -> void:
	var tree_root: Window = get_tree().root
	if running_world.is_empty() and tree_root.has_meta(STORY_META):
		var config: Variant = tree_root.get_meta(STORY_META)
		tree_root.remove_meta(STORY_META)
		if typeof(config) == TYPE_DICTIONARY:
			scripts = config.get("scripts", [])
			folder = str(config.get("folder", folder))
			player_name = str(config.get("player_name", player_name))
			next_scene = str(config.get("next_scene", next_scene))
			next_meta = config.get("next_meta", {})
			no = config.get("no", {})
	_build_ui()
	_whirr.stream = FilmStage.sound_file("COMMON/LOOPED/FASTFWRD")
	if _whirr.stream != null:
		_whirr.stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		_whirr.stream.loop_end = int(_whirr.stream.get_length() * _whirr.stream.mix_rate)
	_whirr.volume_db = linear_to_db(0.25)
	add_child(_whirr)
	strings = LegoStrings.new()
	var loaded: Dictionary = strings.load_language("ger")
	if not loaded.get("ok", false):
		load_errors.append("Texttabelle: " + str(loaded.get("error", "")))
	_start_next_script()
	ready_for_race = true


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop = LoadingScreen.picture(LoadingScreen.story_world(folder), preload("res://ui/original_menu_assets.gd").new())
	add_child(_backdrop)
	_black = ColorRect.new()
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.color = Color(0, 0, 0, 0)
	add_child(_black)
	add_child(box)
	box.set_process(false) # runs with the film, also fast forward
	_question = Label.new()
	_question.set_anchors_preset(Control.PRESET_FULL_RECT)
	_question.anchor_top = 0.6
	_question.anchor_bottom = 0.7
	_question.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_question.add_theme_font_size_override("font_size", 40)
	_question.add_theme_color_override("font_color", Color(1.0, 0.75, 0.2))
	_question.add_theme_color_override("font_outline_color", Color.BLACK)
	_question.add_theme_constant_override("outline_size", 10)
	_question.visible = false
	add_child(_question)
	var hint := Label.new()
	hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -34
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", Color.WHITE)
	hint.add_theme_color_override("font_outline_color", Color.BLACK)
	hint.add_theme_constant_override("outline_size", 5)
	add_child(hint)
	_hint = hint
	for _i: int in range(3):
		var bar := ColorRect.new()
		bar.color = Color8(255, 255, 255, 32)
		bar.anchor_right = 1.0
		bar.visible = false
		add_child(bar)
		_bars.append(bar)


func _start_next_script() -> void:
	script_index += 1
	clock = 0.0
	_answered = false
	if script_index >= scripts.size():
		_finish()
		return
	var file: String = str(scripts[script_index])
	var source: Dictionary = ScriptSource.read_script(folder, file)
	if not source.get("ok", false):
		load_errors.append(str(source.get("error", file)))
		_start_next_script()
		return
	current = CutsceneScript.new()
	var parsed: Dictionary = current.parse(source.text)
	if not parsed.get("ok", false):
		load_errors.append("%s: %s" % [file, str(parsed.get("error", ""))])
		_start_next_script()
		return
	current.stretch(func(key): return strings.text(key, player_name).length())
	var staged: bool = parsed.staged and _open_stage()
	if staged:
		stage.begin(current)
	_backdrop.visible = not staged
	_black.color.a = 0.0
	_hint.text = "Enter halten: vorspulen" + ("   Esc: überspringen" if current.can_skip else "")


func _open_stage() -> bool:
	if stage == null:
		stage = FilmStage.new()
		add_child(stage)
		if not running_world.is_empty():
			stage.open_running(running_world)
			return true
		var opened: Dictionary = stage.open(folder)
		if not opened.ok:
			load_errors.append("Bühne: " + str(opened.error))
	return stage.camera != null


func _process(delta: float) -> void:
	if finished:
		return
	delta = minf(delta, 0.1) # the frame after loading must not swallow the start
	var advance: bool = Input.is_physical_key_pressed(KEY_ENTER) or Input.is_physical_key_pressed(KEY_SPACE) \
		or Input.is_joy_button_pressed(0, JOY_BUTTON_A)
	var skip: bool = Input.is_physical_key_pressed(KEY_ESCAPE) or Input.is_joy_button_pressed(0, JOY_BUTTON_B)
	if skip and not _skip_down and (current == null or current.can_skip):
		cut = true
		_finish(current != null and current.yesno >= 0.0 and not _answered)
		return
	if current == null:
		return
	if _question.visible:
		_ask(delta, advance and not _advance_down)
		_advance_down = advance
		_skip_down = skip
		return
	_advance_down = advance
	_skip_down = skip
	delta *= _wind(delta, advance)
	if _question_ahead() and clock + delta >= current.yesno:
		_wind(0.0, false)
		_yes = true
		_question.visible = true
		return
	clock += delta
	if not _backdrop.visible:
		stage.advance(delta)
		_black.color.a = stage.fade
	var line: Dictionary = current.subtitle_at(clock)
	if not is_same(line, _line):
		_line = line
		box.hush()
		if not line.is_empty():
			played_lines += 1
			var number: int = int(running_world.get("player", 0))
			box.say(str(line.speaker), _with_keys(strings.text(str(line.key), player_name)), INF, current.voice_of(line, PlayerSettings.of(number).figure[1] >= 5), number)
			box.age = clock - line.time
	else:
		box.tick(delta)
	if clock >= current.length + LINE_GAP:
		_start_next_script()


# How fast the film runs while the key is held or not.
func _wind(delta: float, held: bool) -> float:
	_held = _held + delta if held else 0.0
	speed = 1.0 + 2.0 * clampf((_held - 0.25) / 1.25, 0.0, 1.0)
	var fast: bool = _held > 0.25
	if _whirr.stream != null and fast != _whirr.playing:
		_whirr.playing = fast
	_whirr.pitch_scale = speed
	box.player.pitch_scale = speed
	if stage != null:
		for sound: AudioStreamPlayer3D in stage._sounds.values():
			sound.pitch_scale = speed
	_bars_at = fposmod(_bars_at + absf(sin(_held * PI * 0.25)) * 0.05 * 60.0 * delta, 1.0)
	for i: int in range(3):
		_bars[i].visible = fast
		_bars[i].anchor_top = fposmod(_bars_at + i / 3.0, 1.0)
		_bars[i].anchor_bottom = _bars[i].anchor_top + 0.1
	return speed


func _question_ahead() -> bool:
	return current != null and current.yesno >= 0.0 and not _answered


# $yesno: the script waits for the answer, only the figures keep moving.
# [A] look and keys. "No" ends the film (0x47F66A).
func _ask(delta: float, chosen: bool) -> void:
	if Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A) or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_LEFT):
		_yes = true
	elif Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D) or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_RIGHT):
		_yes = false
	_question.text = ("[ %s ]     %s" if _yes else "%s     [ %s ]") % [strings.text("YES"), strings.text("NO")]
	if not _backdrop.visible:
		for actor in stage.actors:
			actor.advance(delta)
	if chosen:
		answer(_yes)


func answer(yes: bool) -> void:
	_question.visible = false
	_answered = yes
	if not yes:
		_finish(true)


# Names of the figures the running script moves.
func current_cast() -> Array:
	return [] if current == null else current.actors.map(func(a): return str(a.name).to_lower())


# Button marks of the original texts -> what player 1 really presses.
func _with_keys(text: String) -> String:
	var controls: Dictionary = PlayerSettings.of(0)
	for mark: String in KEY_MARKS:
		var name: String = PlayerSettings.key_name(controls.keys[KEY_MARKS[mark]])
		text = text.replace(mark, name)
	return text


func _finish(refused: bool = false) -> void:
	if finished:
		return
	finished = true
	box.hush()
	_whirr.stop()
	if not running_world.is_empty():
		done.emit()
		return
	if refused and not no.is_empty():
		next_scene = no.scene
		next_meta = {"name": "lr2_race_config", "value": no.race}
	if not next_meta.is_empty() and next_meta.has("name"):
		get_tree().root.set_meta(StringName(str(next_meta.name)), next_meta.get("value"))
	var target: String = next_scene if ResourceLoader.exists(next_scene) else MAIN_MENU
	preload("res://ui/loading_screen.gd").change.call_deferred(get_tree(), target)
