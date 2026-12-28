# Sandy Island adventure hub: story start, the four original challengers in
# their original unlock order, and splitscreen setup for each race.
#
# Flow (all transitions through root metas, no global singletons):
#   hub --intro--> story(INTRO1-3) --INTRO_DONE--> hub
#   hub --challenge i--> story(<NPC>CHALLENGE) --> original race (track of i)
#       --> story(<NPC>WIN or <NPC>LOSE) --ADVENTURE_RESULT--> hub
extends Control

const Adventure = preload("res://progression/sandy_adventure.gd")

const STORY_SCENE: String = "res://gameplay/story/story_scene.tscn"
const RACE_SCENE: String = "res://gameplay/original_track_race.tscn"
const HUB_SCENE: String = "res://ui/sandy_adventure_hub.tscn"
const MAIN_MENU: String = "res://ui/main_menu.tscn"
const STORY_META: StringName = &"lr2_story_config"
const RACE_CONFIG_META: StringName = &"lr2_race_config"
const INTRO_DONE_META: StringName = &"lr2_adventure_intro_done"
const RESULT_META: StringName = &"lr2_adventure_result"
const SAVE_PATH_META: StringName = &"lr2_adventure_save_path"

var adventure
var humans: int = 1
var _humans_option: OptionButton
var _status: Label
var _list: VBoxContainer


func _ready() -> void:
	adventure = Adventure.new()
	var tree_root: Window = get_tree().root
	if tree_root.has_meta(SAVE_PATH_META):
		adventure.save_path = str(tree_root.get_meta(SAVE_PATH_META))
	adventure.load_saved()
	var changed: bool = false
	var progress = preload("res://progression/game_progress.gd").new()
	if not tree_root.has_meta(SAVE_PATH_META) and progress.load_file():
		var reached: int = Adventure.stage_from_progress(progress)
		changed = reached > adventure.stage # won races count, whatever way led here
		adventure.stage = maxi(reached, adventure.stage)
	if tree_root.has_meta(INTRO_DONE_META):
		tree_root.remove_meta(INTRO_DONE_META)
		adventure.finish_intro()
		changed = true
	var result_text: String = ""
	if tree_root.has_meta(RESULT_META):
		var result: Variant = tree_root.get_meta(RESULT_META)
		tree_root.remove_meta(RESULT_META)
		if typeof(result) == TYPE_DICTIONARY:
			# The race has noted it already and says what came of it.
			var recorded: Dictionary = result.recorded if result.has("recorded") else adventure.record_result(int(result.get("challenge", -1)), int(result.get("place", 0)))
			if recorded.get("valid", false):
				changed = true
				result_text = "Gewonnen!" if recorded.won else "Platz %d. Erst ein Sieg (Platz 1) bringt den nächsten Herausforderer." % int(result.get("place", 0))
				if recorded.advanced:
					result_text += "  Der nächste Herausforderer wartet."
	if changed:
		adventure.save()
	_build_ui(result_text)


func _build_ui(result_text: String) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.12, 0.30, 0.48)
	add_child(backdrop)
	var column := VBoxContainer.new()
	column.anchor_left = 0.2
	column.anchor_right = 0.8
	column.anchor_top = 0.06
	column.anchor_bottom = 0.96
	column.add_theme_constant_override("separation", 12)
	add_child(column)
	var title := Label.new()
	title.text = "Sandy Island"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 44)
	title.add_theme_color_override("font_color", Color(1, 0.88, 0.45))
	column.add_child(title)
	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_size_override("font_size", 20)
	_status.text = result_text if not result_text.is_empty() else _stage_text()
	column.add_child(_status)
	var setup := HBoxContainer.new()
	setup.alignment = BoxContainer.ALIGNMENT_CENTER
	setup.add_theme_constant_override("separation", 10)
	column.add_child(setup)
	var label := Label.new()
	label.text = "Spieler am Bildschirm:"
	label.add_theme_font_size_override("font_size", 18)
	setup.add_child(label)
	_humans_option = OptionButton.new()
	for count: int in range(1, 5):
		_humans_option.add_item("%d" % count, count)
	_humans_option.select(0)
	_humans_option.item_selected.connect(func(index: int): humans = _humans_option.get_item_id(index))
	setup.add_child(_humans_option)
	if not adventure.intro_done():
		column.add_child(_button("Geschichte beginnen" if adventure.stage == 0 else "Geschichte fortsetzen", Color("8a5a1c"), start_intro))
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	column.add_child(_list)
	for index: int in range(Adventure.CHALLENGES.size()):
		_list.add_child(_challenge_row(index))
	column.add_child(_world_row())
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 10)
	column.add_child(footer)
	if adventure.intro_done():
		footer.add_child(_button("Geschichte nochmal ansehen", Color("4a4a4a"), start_intro))
	var figure := _button("Fahrer wechseln", Color("4a4a4a"), func(): preload("res://ui/figure_builder.gd").open(self, 0, humans))
	figure.name = "Figure"
	footer.add_child(figure)
	footer.add_child(_button("Zurueck zum Menue", Color("4a4a4a"), func(): get_tree().change_scene_to_file(MAIN_MENU)))
	var note := Label.new()
	note.text = "Strecken, Startplaetze, Gegnerlinien, Freischaltreihenfolge und Texte aus dem Original. Rundenzahl und Siegbedingung (1. Platz) sind Rebuild-Festlegungen."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", 14)
	note.add_theme_color_override("font_color", Color(0.8, 0.85, 0.9))
	column.add_child(note)


# Ways to the other worlds (order of the original jump point menu 0x2f), open
# by the original unlock table.
const WORLDS := [["dino", "WRLD_DINO", 2], ["mars", "WRLD_MARS", 3], ["arctic", "WRLD_ARCTIC", 1], ["carcraze", "WRLD_XALAX", 4]]


func _world_row() -> Control:
	var progress = preload("res://progression/game_progress.gd").new()
	progress.load_file()
	var assets = preload("res://ui/original_menu_assets.gd").new()
	assets.load_strings("ger")
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	var explore := _button(assets.text("EXPLORE"), Color("2f6b3a"), func():
		get_tree().root.set_meta(RACE_CONFIG_META, load("res://gameplay/original_track_race.gd").explore_config(mini(humans, 2)))
		preload("res://ui/loading_screen.gd").change(get_tree(), RACE_SCENE))
	explore.name = "Explore"
	explore.disabled = not adventure.intro_done()
	row.add_child(explore)
	for world: Array in WORLDS:
		# A closed world stays selectable: Sparky says what is missing.
		var open: bool = progress.world_unlocked(world[2])
		var button := _button(assets.text(world[1]), Color("2c4a6a") if open else Color("3a3a3a"), func():
			var films = preload("res://gameplay/story/world_films.gd")
			films.enter_world(get_tree(), world[0], mini(humans, 2), films.HUB))
		button.disabled = not adventure.intro_done()
		button.name = "World_%s" % world[0]
		row.add_child(button)
	return row


func _stage_text() -> String:
	if not adventure.intro_done():
		return "Willkommen! Starte die Geschichte, um die Herausforderer zu treffen."
	if adventure.island_done():
		return "Alle vier Herausforderer geschlagen - Sandy Island ist gewonnen!"
	var current: Dictionary = adventure.challenge(adventure.current_challenge())
	return "Naechste Herausforderung: %s" % current.get("npc", "?")


func _challenge_row(index: int) -> Control:
	var info: Dictionary = adventure.challenge(index)
	var enabled: bool = adventure.is_enabled(index)
	var best: Variant = adventure.best_places.get(info.id, null)
	var state: String = "gesperrt"
	if enabled:
		state = "frei"
		if best != null:
			state = "gewonnen" if int(best) == 1 else "bester Platz %d" % int(best)
	var text: String = "%s  -  Track %d  -  %s" % [info.npc, int(info.track), state]
	var button := _button(text, Color("2c5a33") if enabled else Color("3a3a3a"), func(): start_challenge(index))
	button.disabled = not enabled
	button.name = "Challenge_%s" % info.id
	return button


func _button(text: String, colour: Color, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 52)
	button.add_theme_font_size_override("font_size", 20)
	var style := StyleBoxFlat.new()
	style.bg_color = colour
	style.set_corner_radius_all(8)
	button.add_theme_stylebox_override("normal", style)
	var hover := style.duplicate()
	hover.bg_color = colour.lightened(0.15)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("focus", hover)
	button.pressed.connect(action)
	return button


func start_intro() -> Dictionary:
	if adventure.stage in [1, 2]: # on the way between two films
		get_tree().root.set_meta(RACE_CONFIG_META, Adventure.drive_config(mini(humans, 2), Adventure.INTRO_CARS[adventure.stage]))
		return _go(RACE_SCENE)
	get_tree().root.set_meta(STORY_META, Adventure.intro_film(mini(humans, 2)) if adventure.stage == 0 else {
		"scripts": Adventure.INTRO_SCRIPTS.duplicate(),
		"folder": "SANDY ISLAND",
		"player_name": preload("res://shared/player_settings.gd").of(0).name,
		"next_scene": HUB_SCENE,
		"next_meta": {"name": str(INTRO_DONE_META), "value": true},
	})
	return _go(STORY_SCENE)


func start_challenge(index: int) -> Dictionary:
	if not adventure.is_enabled(index):
		return {"ok": false, "error": "challenge locked"}
	get_tree().root.set_meta(STORY_META, Adventure.challenge_film(index, humans))
	return _go(STORY_SCENE)


func _go(scene: String) -> Dictionary:
	if not ResourceLoader.exists(scene):
		_status.text = "Szene fehlt: " + scene
		return {"ok": false, "error": "scene missing"}
	preload("res://ui/loading_screen.gd").change.call_deferred(get_tree(), scene)
	return {"ok": true, "error": ""}
