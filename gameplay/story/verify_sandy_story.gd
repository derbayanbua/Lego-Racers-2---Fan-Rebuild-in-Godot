# Verification for the Sandy Island story and adventure layer.
#
# Strict on what is original: each script's $story token, every subtitle key
# resolving in the original German string table, the unlock order of the
# original stage table. Saves only to an isolated work/ path, never to a
# user profile.
extends SceneTree

const CutsceneScript = preload("res://gameplay/story/cutscene_script.gd")
const ScriptSource = preload("res://gameplay/story/script_source.gd")
const LegoStrings = preload("res://gameplay/story/lego_strings.gd")
const Adventure = preload("res://progression/sandy_adventure.gd")

const TEST_SAVE: String = "res://work/check-adventure-test.json"
const HUB_SCENE: String = "res://ui/sandy_adventure_hub.tscn"
const STORY_SCENE: String = "res://gameplay/story/story_scene.tscn"

var checks := 0
var failed := false


func _initialize() -> void: call_deferred("run")


func check(value: bool, message: String) -> void:
	if not value:
		failed = true
		push_error(message)
		quit(1)
		return
	checks += 1


func run() -> void:
	var strings = LegoStrings.new()
	var loaded: Dictionary = strings.load_language("ger")
	check(loaded.get("ok", false), "German string table loads: " + str(loaded.get("error", "")))
	if failed: return
	_check_scripts(strings)
	if failed: return
	_check_adventure()
	if failed: return
	await _check_story_scene()
	if failed: return
	await _check_hub()
	if failed: return
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	print("SANDY_STORY_TESTS_OK checks=%d" % checks)
	quit(0)


func _parse(file: String) -> Variant:
	var source: Dictionary = ScriptSource.read_script("SANDY ISLAND", file)
	check(source.get("ok", false), "Script %s is readable" % file)
	if not source.get("ok", false): return null
	var script = CutsceneScript.new()
	var parsed: Dictionary = script.parse(source.text)
	check(parsed.get("ok", false), "Script %s parses: %s" % [file, str(parsed.get("error", ""))])
	return script


func _check_scripts(strings) -> void:
	var expected: Dictionary = {
		"INTRO1.TXT": ["INTRO", 5], "INTRO2.TXT": ["PRE_TOWN_HALL", 1], "INTRO3.TXT": ["TOWN_HALL", 12],
		"WORKMAN2CHALLENGE.TXT": ["WORKMAN_CHALLENGE", 2], "POSTMANCHALLENGE.TXT": ["POSTMAN_CHALLENGE", 2],
		"FIREMANCHALLENGE.TXT": ["FIREMAN_CHALLENGE", 3], "POLICEMANCHALLENGE.TXT": ["POLICEMAN_CHALLENGE", 3],
	}
	for file: String in expected.keys():
		var script = _parse(file)
		if script == null: return
		check(script.story == expected[file][0], "%s carries story %s" % [file, expected[file][0]])
		check(script.subtitles.size() == expected[file][1], "%s has %d subtitles" % [file, expected[file][1]])
		check(script.length > 0.0, "%s has a running time" % file)
	# Every subtitle of every adventure script resolves in the original table.
	var files: Array = Adventure.INTRO_SCRIPTS.duplicate()
	for info: Dictionary in Adventure.CHALLENGES:
		files.append_array([info.challenge, info.win, info.lose])
	var total: int = 0
	for file: Variant in files:
		var script = _parse(str(file))
		if script == null: return
		for line: Dictionary in script.subtitles:
			check(strings.has(str(line.key)), "%s: subtitle key %s exists in LEGO STRINGS.GER" % [file, line.key])
			total += 1
	# Exact count from the scripts' own $subtitle lines: intro 5 + 1 + 12,
	# challenges 2 + 2 + 3 + 3, wins 5 + 6 + 2 + 14, losses 4 x 1.
	check(total == 59, "The adventure scripts carry their full dialogue: 59 lines (got %d)" % total)
	# Story values match the challenge table the race uses.
	for info: Dictionary in Adventure.CHALLENGES:
		var script = _parse(str(info.challenge))
		check(script.story == info.story, "%s belongs to %s" % [info.challenge, info.story])
	# The XXX placeholder is the player's name.
	check(strings.text("CHA_FIRE0") == "Ich komm gleich runter!", "CHA_FIRE0 is the original German line")
	check(not strings.text("CHA_FIRE1", "Lena").contains("XXX"), "XXX is replaced by the player's name")
	check(strings.text("CHA_FIRE1", "Lena").contains("Lena"), "The player's name appears in the line")
	check(strings.text("NO_SUCH_KEY") == "[NO_SUCH_KEY]", "Unknown keys stay visible")
	# Timeline lookup.
	var fire = _parse("FIREMANCHALLENGE.TXT")
	var first: Dictionary = fire.subtitles[0]
	check(fire.subtitle_at(float(first.time) + 0.1).get("key", "") == first.key, "The first line shows at its own time")
	check(fire.subtitle_at(float(first.time) - 0.1).is_empty(), "Nothing shows before it")


func _check_adventure() -> void:
	var a = Adventure.new()
	a.save_path = TEST_SAVE
	check(a.stage == 0 and not a.intro_done(), "A new adventure starts before the intro")
	for i: int in range(4):
		check(not a.is_enabled(i), "No challenger is open before the intro")
	a.finish_intro()
	check(a.stage == 3 and a.is_enabled(0) and not a.is_enabled(1), "After the town hall only the Workman is open")
	check(a.current_challenge() == 0, "The Workman is the current challenge")
	check(not a.record_result(1, 1).get("valid", true), "A locked challenger cannot be raced")
	var lost: Dictionary = a.record_result(0, 3)
	check(lost.valid and not lost.won and not lost.advanced and a.stage == 3, "Third place does not advance")
	check(int(a.best_places.workman) == 3, "The best place is remembered")
	var expected_track: Array[int] = [1, 2, 3, 4]
	for i: int in range(4):
		check(int(Adventure.CHALLENGES[i].track) == expected_track[i], "Challenger %d races Track %d" % [i, expected_track[i]])
		var won: Dictionary = a.record_result(i, 1)
		check(won.valid and won.won and won.advanced, "Winning challenger %d advances" % i)
		check(a.stage == 4 + i, "Stage %d reached" % (4 + i))
		if i < 3:
			check(a.is_enabled(i + 1), "Challenger %d opens next" % (i + 1))
	check(a.island_done(), "Beating the Policeman finishes the island")
	var again: Dictionary = a.record_result(0, 1)
	check(again.valid and not again.advanced and a.stage == 7, "Re-racing an earlier challenger never moves the stage")
	check(a.save().valid, "The adventure saves to the isolated test path")
	var b = Adventure.new()
	b.save_path = TEST_SAVE
	var reloaded: Dictionary = b.load_saved()
	check(reloaded.valid and not reloaded.fresh and b.stage == 7, "The adventure reloads")
	check(int(b.best_places.workman) == 1, "Best places survive a reload")
	check(not b.from_dictionary({"version": 1, "stage": 99}).valid, "An out-of-range stage is rejected")
	check(not b.from_dictionary({"version": 2, "stage": 3}).valid, "A foreign save version is rejected")


func _check_story_scene() -> void:
	root.set_meta(&"lr2_story_config", {"scripts": ["FIREMANCHALLENGE.TXT"], "folder": "SANDY ISLAND",
		"player_name": "Lena", "next_scene": STORY_SCENE})
	var scene = load(STORY_SCENE).instantiate()
	root.add_child(scene)
	await process_frame
	check(scene.load_errors.is_empty(), "The story scene loads its script: " + str(scene.load_errors))
	check(scene.current != null and scene.current.story == "FIREMAN_CHALLENGE", "The fireman scene is playing")
	var first: Dictionary = scene.current.subtitles[0]
	scene.clock = float(first.time) + 0.2
	scene._process(0.0)
	check(scene.box.text == "Ich komm gleich runter!", "The original German line is on screen")
	check(scene._with_keys(scene.strings.text("SP_INTRO3")).contains("Space"), "The text names the brake key")
	check(scene._wind(0.2, true) == 1.0 and not scene._bars[0].visible, "A tap does not wind the film")
	check(absf(scene._wind(0.675, true) - 2.0) < 0.001 and scene._bars[0].visible and absf(scene.box.player.pitch_scale - 2.0) < 0.001, "A held key winds it, picture and sound")
	check(scene._wind(5.0, true) == 3.0 and scene._wind(0.1, false) == 1.0 and not scene._bars[0].visible, "Three times at most, until the key is up")
	check(scene.box.speaker == "Gavin" and scene.box.face == 62, "The speaker carries the original's name (0x543728)")
	scene.queue_free()
	await process_frame


func _check_hub() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	root.set_meta(&"lr2_adventure_save_path", TEST_SAVE)
	var hub = load(HUB_SCENE).instantiate()
	root.add_child(hub)
	await process_frame
	check(not hub.adventure.intro_done(), "A fresh hub starts before the intro")
	for info: Dictionary in Adventure.CHALLENGES:
		var row: Button = hub.find_child("Challenge_%s" % info.id, true, false)
		check(row != null and row.disabled, "%s is locked on a fresh island" % info.npc)
	hub.queue_free()
	await process_frame
	root.set_meta(&"lr2_adventure_save_path", TEST_SAVE)
	root.set_meta(&"lr2_adventure_intro_done", true)
	hub = load(HUB_SCENE).instantiate()
	root.add_child(hub)
	await process_frame
	check(hub.adventure.stage == 3, "Finishing the intro opens stage 3")
	var workman: Button = hub.find_child("Challenge_workman", true, false)
	var postman: Button = hub.find_child("Challenge_postman", true, false)
	check(not workman.disabled and postman.disabled, "Only the Workman is open after the intro")
	hub.queue_free()
	await process_frame
	root.set_meta(&"lr2_adventure_save_path", TEST_SAVE)
	root.set_meta(&"lr2_adventure_result", {"challenge": 0, "place": 1})
	hub = load(HUB_SCENE).instantiate()
	root.add_child(hub)
	await process_frame
	check(hub.adventure.stage == 4, "A won Workman race opens the Postman")
	postman = hub.find_child("Challenge_postman", true, false)
	check(not postman.disabled, "The Postman button is open")
	hub.queue_free()
	await process_frame
	root.remove_meta(&"lr2_adventure_save_path")
