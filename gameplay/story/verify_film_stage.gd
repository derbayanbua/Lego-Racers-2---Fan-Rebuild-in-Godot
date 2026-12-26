# Story films on their stage: every used film finds its world, figures, places,
# paths, animations and sounds; spline and camera formulas; skipping ahead.
# With "-- <folder>" only that world's films run.
extends SceneTree

const Source = preload("res://gameplay/story/script_source.gd")
const Script_ = preload("res://gameplay/story/cutscene_script.gd")
const Stage = preload("res://gameplay/story/film_stage.gd")
const Spline = preload("res://gameplay/story/film_spline.gd")

var checks: int = 0
var failures: Array[String] = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	create_timer(170.0, true, false, true).timeout.connect(func(): print("FILM_STAGE FAILED: timeout"); quit(1))
	run.call_deferred()


func run() -> void:
	_check_spline()
	_check_lines()
	var only: PackedStringArray = OS.get_cmdline_user_args()
	for folder: String in Stage.WORLDS if only.is_empty() else [" ".join(only)]:
		await _check_world(folder)
	print("FILM_STAGE_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), "\n".join(failures)])
	quit(0 if failures.is_empty() else 1)


func _check_spline() -> void:
	var points: Array = [Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(10, 0, 10)].map(
		func(p): return {"position": [p.x, p.y, p.z], "up": [0, 1, 0], "word_u32": 1})
	var straight = Spline.new({"flag_u32_34": 0, "param_f32_40": 1.2, "points": points})
	_check(is_equal_approx(straight.length, 20.0) and straight.position_at(15.0).is_equal_approx(Vector3(10, 0, 5)), "straight path")
	_check(straight.position_at(99.0).is_equal_approx(Vector3(10, 0, 10)), "open path stops")
	_check((-straight.pose(5.0).basis.z).is_equal_approx(Vector3.RIGHT), "front along the path")
	for p: Dictionary in points: p.word_u32 = 0
	var curved = Spline.new({"flag_u32_34": 1, "param_f32_40": 2.0, "points": points})
	_check(curved.length > 34.0 and curved.position_at(curved.length + 1.0).distance_to(curved.position_at(1.0)) < 0.001, "closed path wraps")


# A long line pushes the rest back and slows what runs meanwhile; who has which voice.
func _check_lines() -> void:
	var script = Script_.new()
	script.parse("$global\n$length 10\n$nocancel\n$end\n$time 1\n$jibber ANGRY\n$subtitle BERG A 2\n$actor 0\n$animation WALK 2 1\n$end\n$time 2\n$effect SHAKE\n$time 3.5\n$jibber DEFAULT\n$subtitle BERG B 9\n")
	script.stretch(func(_key): return 45)
	var lines: Array = script.subtitles
	_check(is_equal_approx(lines[0].duration, 5.5) and is_equal_approx(lines[1].time, 7.0) and lines[1].duration == 9.0 and is_equal_approx(script.length, 13.5), "long line stretches")
	_check(is_equal_approx(script.events[2].time, 3.75) and is_equal_approx(float(script.events[1].args[1]), 5.5) and absf(float(script.events[1].args[2]) - 1.0 / 2.75) < 0.001, "the animation runs slower")
	_check(script.voice_of(lines[0], false) == Script_.ANGRY and script.voice_of(lines[1], false) == Script_.BERG, "angry voice only while told")
	_check(script.voice_of({"time": 9.0, "speaker": "PLAYER", "after": 9}, true) == Script_.WOMAN and not script.can_skip and script.fades, "player's voice, no skipping")
	for voice: int in range(Script_.VOICES.size()):
		for clip: int in range(Script_.VOICE_CLIPS[voice]):
			_check(Stage.sound_file("VOICES/%s%02d" % [Script_.VOICES[voice], clip + 1]) != null, "voice %d clip %d" % [voice, clip + 1])


func _check_world(folder: String) -> void:
	var stage = Stage.new()
	root.add_child(stage)
	var opened: Dictionary = stage.open(folder)
	_check(opened.ok, "%s opens: %s" % [folder, opened.error])
	if not opened.ok:
		stage.queue_free()
		return
	var films: int = 0
	for file: String in _files(folder):
		var script = Script_.new()
		var parsed: Dictionary = script.parse(str(Source.read_script(folder, file).get("text", "")))
		if not parsed.ok or not parsed.staged or script.subtitles.is_empty():
			continue
		stage.problems.clear()
		stage.begin(script)
		if _is_leftover(stage, script):
			continue
		films += 1
		for line: Dictionary in script.subtitles:
			_check(line.speaker == "PLAYER" or Script_.SPEAKERS.has(str(line.speaker).to_upper()), "%s: speaker %s" % [file, line.speaker])
		stage.skip_to(script.length)
		for actor in stage.actors:
			stage.problems.append_array(actor.problems)
		# Misspelt in the original script (TALK_ARG_LEFT); it stays without effect.
		stage.problems.erase("animation ARG_TALK_LEFT of pippin")
		_check(stage.problems.is_empty(), "%s/%s: %s" % [folder, file, ", ".join(stage.problems)])
		_check(stage.camera.global_position.is_finite() and stage.camera.fov >= 20.0 and stage.camera.fov <= 100.0, "%s camera" % file)
	if folder == "SANDY ISLAND":
		_check(stage._effects().steam.rocket1.on and stage._effects().steam.rocket2.on, "the jump to Mars starts both rockets")
	_check(films > 0, "%s has films" % folder)
	print("%s films=%d" % [folder, films])
	if folder == "ARCTIC":
		_check_camera(stage)
	stage.queue_free()
	await process_frame


# Old scripts for figures and places the shipped world does not have.
func _is_leftover(stage, script) -> bool:
	var missing: Array = script.actors.filter(func(a): return not stage._places.has(str(a.name).to_lower()) and not stage.FilmActor.NAMED.has(str(a.name).to_upper()))
	return not missing.is_empty()


func _files(folder: String) -> Array:
	var files: Array = Source.list_files(folder)
	if folder == "SANDY ISLAND":
		files.append_array(["ARCTIC", "DINO", "LOM", "CC"].map(func(w): return "jump point/SANDY ISLAND/%s JUMP FULL.TXT" % w))
	return files


# One shot by hand: start offset, exponential run, look point, walking.
func _check_camera(stage) -> void:
	var script = Script_.new()
	script.parse("$global\n$length 10\n$setactor crystal CB_IDLE\n$end\n$time 0\n$cinematic\n$shot OBJECT_STATIC crystal\n$startrelative 1 2 3\n$endrelative 5 2 3\n$targetoffset 0 1 0\n$end\n$time 5 $actor 0\n$expression SAD1 1\n$animation WALK_LOOP 2 1\n$end\n")
	stage.begin(script)
	var figure = stage.actors[0]
	var front: Vector3 = -figure.basis.z
	var side: Vector3 = Vector3(-front.z, 0, front.x)
	_check(stage.camera.position.distance_to(figure.position + side + Vector3.UP * 2.0 + front * 3.0) < 0.001, "camera starts at the offset")
	_check((-stage.camera.basis.z).dot((figure.position + Vector3.UP - stage.camera.position).normalized()) > 0.9999 and stage.camera.fov == 100.0, "camera looks at the target offset")
	stage.skip_to(4.0)
	_check(absf((stage.camera.position - figure.position).dot(side) - (5.0 - 4.0 * exp(-1.0))) < 0.03, "offset runs exponentially")
	stage.skip_to(5.1)
	_check(figure.face == 2 and figure.player.current_animation == "walk_loop" and absf(figure.walk_speed() - 1.86) < 0.01, "face and walk")
	stage.skip_to(7.5)
	_check(figure.face == 0 and figure.player.current_animation == "cb_idle", "back to idle")