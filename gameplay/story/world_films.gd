# The story films of the worlds behind Sandy Bay, chosen by the original film
# name inside the scripts ($name): foyer_intro, standard_intro (one per
# track), boss_intro, boss_win, boss_lose, world_completed, bonus_intro_1/2,
# bonus_win, bonus_lose (own notes 4.5.3).
# Played by gameplay/story/story_scene.gd, which then opens the next scene.
extends RefCounted

const LoadingScreen = preload("res://ui/loading_screen.gd")
const ScriptSource = preload("res://gameplay/story/script_source.gd")
const GameProgress = preload("res://progression/game_progress.gd")
const STORY_SCENE: String = "res://gameplay/story/story_scene.tscn"
const FOYER_SCENE: String = "res://gameplay/world_foyer.tscn"
const HUB := {"scene": "res://ui/sandy_adventure_hub.tscn", "race": {}} # see enter_world(
const RACE_CONFIG_META: StringName = &"lr2_race_config"
const FOLDERS := {"sandy": "SANDY ISLAND", "arctic": "ARCTIC", "dino": "ADVENTURERS", "mars": "MARS", "carcraze": "CARCRAZE"}
# Flight from Sandy Bay to the world, a film of the island.
const JUMPS := {"arctic": "ARCTIC", "dino": "DINO", "mars": "LOM", "carcraze": "CC"}


# Script file of a film, "" when the world has none with spoken lines.
static func find(world: String, film: String, track: int = 0) -> String:
	var folder: String = str(FOLDERS.get(world, ""))
	var named := RegEx.create_from_string("\\$name\\s+%s\\s" % film)
	for file: String in ScriptSource.list_files(folder):
		if film == "standard_intro" and not file.replace(" ", "").begins_with("TRACK%d" % track):
			continue
		var text: String = str(ScriptSource.read_script(folder, file).get("text", ""))
		if text.contains("$subtitle") and named.search(text) != null:
			return file
	return ""


# Plays the films one after the other, then next_scene (at once without film).
static func play(tree: SceneTree, world: String, films: Array, next_scene: String, track: int = 0) -> Error:
	var files: Array = films.map(func(film): return find(world, film, track)).filter(func(file): return file != "")
	if files.is_empty():
		return LoadingScreen.change(tree, next_scene)
	tree.root.set_meta(&"lr2_story_config", {"scripts": files, "folder": FOLDERS[world],
		"player_name": preload("res://shared/player_settings.gd").of(0).name, "next_scene": next_scene})
	return LoadingScreen.change(tree, STORY_SCENE)


# Jump film of Sandy Bay by the original order (0x411CB0): races won there,
# golden bricks, bosses, then the long flight before the first visit and the
# short one after it. [allowed, script name].
static func jump_film(progress, world: String) -> Array:
	var number: int = ["sandy", "arctic", "dino", "mars", "carcraze"].find(world)
	var need: Array = GameProgress.UNLOCK[number]
	var film: String = "JUMP SHORT" if progress.visited.has(world) else "JUMP FULL"
	if progress.a_count() < need[0]:
		film = "GO AWAY"
	elif progress.b_count() < need[1]:
		film = "NO JUMP"
	elif progress.c_count() < need[2]:
		film = "DEFEAT BOSSES"
	return [film.begins_with("JUMP"), "jump point/SANDY ISLAND/%s %s.TXT" % [JUMPS[world], film]]


# Into a world's foyer, or Sparky's refusal. back = {scene, race} is where a
# refusal or a "no" leads; without it (menu) and without a stored adventure
# the way is free.
static func enter_world(tree: SceneTree, world: String, humans: int, back: Dictionary = {}) -> Error:
	var race: Dictionary = {"humans": humans, "ai": 0, "world": world}
	var progress = GameProgress.new()
	if not progress.load_file() and back.is_empty():
		tree.root.set_meta(RACE_CONFIG_META, race)
		return LoadingScreen.change(tree, FOYER_SCENE)
	if back.is_empty():
		back = HUB
	var film: Array = jump_film(progress, world)
	var story: Dictionary = {"scripts": [film[1]], "folder": "SANDY ISLAND",
		"player_name": preload("res://shared/player_settings.gd").of(0).name, "no": back,
		"next_scene": FOYER_SCENE, "next_meta": {"name": RACE_CONFIG_META, "value": race}}
	if not film[0]:
		story.merge({"next_scene": back.scene, "next_meta": {"name": RACE_CONFIG_META, "value": back.race}}, true)
	elif not progress.visited.has(world):
		# The world's own film follows; the foyer notes the visit.
		var intro: Dictionary = {"scripts": [find(world, "foyer_intro")], "folder": FOLDERS[world],
			"player_name": story.player_name, "next_scene": FOYER_SCENE, "next_meta": story.next_meta}
		story.merge({"next_scene": STORY_SCENE, "next_meta": {"name": "lr2_story_config", "value": intro}}, true)
	tree.root.set_meta(&"lr2_story_config", story)
	return LoadingScreen.change(tree, STORY_SCENE)


# Way back from a foyer: Sparky asks; "no" stays at the gate.
static func leave_world(tree: SceneTree, world: String, humans: int, next_scene: String) -> Error:
	var bundled: bool = world == "dino" # its scripts lie flat beside Sandy Bay's
	tree.root.set_meta(&"lr2_story_config", {"folder": FOLDERS[world], "next_scene": next_scene,
		"scripts": ["jump point/ADVENTURERS/SANDY JUMP SHORT.TXT" if bundled else "JUMP POINT/SANDY JUMP SHORT.TXT"],
		"player_name": preload("res://shared/player_settings.gd").of(0).name,
		"no": {"scene": FOYER_SCENE, "race": {"humans": humans, "ai": 0, "world": world, "return_track": 0}}})
	return LoadingScreen.change(tree, STORY_SCENE)
