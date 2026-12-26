extends Control
class_name RebuildMainMenu

signal action_requested(action: Dictionary)
signal rebuild_preview_requested(action: Dictionary)
signal exit_requested

const MAIN_MENU_STATE: int = 2
const MODE_MENU_STATE: int = 19
const PREVIEW_SCENE: PackedScene = preload("res://gameplay/drive_preview.tscn")
const SPLITSCREEN_SCENE: PackedScene = preload("res://gameplay/splitscreen_race.tscn")
const SPLITSCREEN_PLAYER_COUNT_META: StringName = &"lr2_splitscreen_player_count"
const RACE_CONFIG_META: StringName = &"lr2_race_config"
const ORIGINAL_RACE_SCENE_PATH: String = "res://gameplay/original_track_race.tscn"
const SANDY_ADVENTURE_SCENE_PATH: String = "res://ui/sandy_adventure_hub.tscn"
const ORIGINAL_FRONTEND_SCENE: PackedScene = preload("res://ui/original_menu.tscn")
const SPLITSCREEN_MIN_PLAYERS: int = 2
const SPLITSCREEN_MAX_PLAYERS: int = 4
const TRACK2_PREVIEW = preload("res://gameplay/sandy_track2_preview.gd")
const TRACK2_MENU_START_PROBE = preload("res://ui/track2_menu_start_probe.gd")
const WORLD_CACHE_RESOLVER = preload("res://assets/world_cache_root.gd")
const PREVIEW_LAUNCH_CONTEXT_META: StringName = &"lr2_preview_launch_context"
const MENU_RETURN_STATE_META: StringName = &"lr2_menu_return_state"
const MENU_RETURN_SLOT_META: StringName = &"lr2_menu_return_slot"
const TEXTURE_CORPUS = preload("res://assets/original_texture_corpus.gd")
const MENU_TEXTURE_SOURCES: Dictionary = {
	"background": "GAME DATA/FRONTEND/BACKGROUND/PC/BACKBLUE1.MIP",
	"blue_button": "GAME DATA/FRONTEND/FRONTEND BITS/MENU BOXES/STANDARD/MENU BOX BLUE.MIP",
	"red_button": "GAME DATA/FRONTEND/FRONTEND BITS/MENU BOXES/STANDARD/MENU BOX RED.MIP",
	"one_player": "GAME DATA/FRONTEND/FRONTEND BITS/CIRCULAR THING/ONE PLAYER ICON.MIP",
	"two_player": "GAME DATA/FRONTEND/FRONTEND BITS/CIRCULAR THING/TWO PLAYER ICON.MIP",
}
const MAIN_ENTRIES: Array[Dictionary] = [
	{"slot": 0, "label": "Adventure", "id": "adventure", "mode": null},
	{"slot": 1, "label": "Arcade", "id": "arcade", "mode": 0},
	{"slot": 2, "label": "Best Times", "id": "best_times", "mode": -1},
	{"slot": 3, "label": "Time Attack", "id": "time_attack", "mode": 5},
	{"slot": 4, "label": "Bonus Game", "id": "bonus_game", "mode": 4},
	{"slot": 5, "label": "EXIT", "id": "exit", "mode": null},
]
const MODE_ENTRIES: Array[Dictionary] = [
	{"slot": 0, "label": "Arcade", "id": "arcade", "mode": 0},
	{"slot": 1, "label": "League", "id": "league", "mode": 2},
	{"slot": 2, "label": "Battle", "id": "battle", "mode": 3},
	{"slot": 5, "label": "EXIT", "id": "exit", "mode": null},
]

var menu_state: int = MAIN_MENU_STATE
var selected_slot: int = 0
var last_action: Dictionary = {}
@export var quit_on_exit: bool = true
@export var preview_persistence_enabled: bool = true
var _entry_buttons: Dictionary = {}
var _preview_button: Button
var _splitscreen_button: Button
var _original_race_button: Button
var _adventure_button: Button
var _original_humans: OptionButton
var _original_opponents: OptionButton
var _splitscreen_players: OptionButton
var splitscreen_player_count: int = 2
var _entry_list: VBoxContainer
var _status: Label
var _panel_title: Label
var original_texture_sources: Dictionary = {}
var _background_texture: Texture2D
var _blue_button_texture: Texture2D
var _red_button_texture: Texture2D
var _player_icon: TextureRect
var _original_texture_cache: Dictionary = {}
var _selected_slots_by_state: Dictionary = {}


func _ready() -> void:
	if OS.get_cmdline_user_args().has("--verify-track2-world-cache"):
		_run_track2_world_cache_diagnostic()
		return
	focus_mode = Control.FOCUS_ALL
	_build_layout()
	var return_context: Dictionary = _consume_preview_return_context()
	if return_context.get("valid", false):
		var return_state: int = int(return_context.state)
		_selected_slots_by_state[return_state] = int(return_context.slot)
		set_menu_state(return_state, false)
		_status.text = "Rebuild-Fahrpreview beendet. Menüauswahl wiederhergestellt."
	else:
		set_menu_state(MAIN_MENU_STATE)
	var tree_root: Window = get_tree().root
	# Original-style front end on top, only when this menu is the running main
	# scene (test suites instantiate the menu themselves and keep the old
	# surface). --rebuild-menu or a preview return skips it.
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	var verify_run: bool = false
	for argument: String in user_args:
		if argument.begins_with("--verify"):
			verify_run = true
	if get_tree().current_scene == self and not return_context.get("valid", false) and not verify_run and not user_args.has("--rebuild-menu"):
		if not preload("res://assets/world_cache_root.gd")._resolve_bundle("lego-strings-v1").ok:
			OS.alert("Die Spieldaten fehlen noch. Bitte START.bat öffnen und \"Alles exportieren\" wählen.\n\nThe game data is missing. Please open START.bat and choose \"Export everything\".", "LEGO Racers 2 - Fan Rebuild")
			get_tree().quit(1)
			return
		open_original_frontend()
	if OS.get_cmdline_user_args().has("--verify-original-race") and not tree_root.has_meta(&"lr2_original_smoke_ran"):
		tree_root.set_meta(&"lr2_original_smoke_ran", true)
		call_deferred("open_original_race", 2)
		return
	if OS.get_cmdline_user_args().has("--verify-splitscreen") and not tree_root.has_meta(&"lr2_splitscreen_smoke_ran"):
		tree_root.set_meta(&"lr2_splitscreen_smoke_ran", true)
		call_deferred("open_splitscreen_race")
		return
	if OS.get_cmdline_user_args().has("--verify-track2-menu-start") and not tree_root.has_meta(&"lr2_track2_menu_start_probe_ran"):
		tree_root.set_meta(&"lr2_track2_menu_start_probe_ran", true)
		call_deferred("_start_track2_menu_start_probe")


func _start_track2_menu_start_probe() -> void:
	var probe: Node = TRACK2_MENU_START_PROBE.new()
	probe.name = "ExportedTrack2MenuStartProbe"
	get_tree().root.add_child(probe)
	probe.call_deferred("run", self)


func _run_track2_world_cache_diagnostic() -> void:
	var cache_root := OS.get_environment("LEGO_RACERS2_WORLD_CACHE")
	if cache_root.is_empty():
		_finish_track2_world_cache_diagnostic(false, {"error": "LEGO_RACERS2_WORLD_CACHE must point to the external private cache"})
		return
	var normalized_root := cache_root.replace("\\", "/").trim_suffix("/") + "/"
	for bundle_id: String in WORLD_CACHE_RESOLVER.BUNDLE_IDS:
		var resolved: Dictionary = WORLD_CACHE_RESOLVER.resolve_bundle(bundle_id)
		if not resolved.get("ok", false) or not resolved.get("external", false) or str(resolved.get("root", "")) != normalized_root + bundle_id + "/":
			_finish_track2_world_cache_diagnostic(false, {"error": "External world-cache bundle did not resolve", "bundle": bundle_id, "detail": resolved})
			return
	var preview: Node = TRACK2_PREVIEW.new()
	preview.name = "ExportedTrack2WorldCacheDiagnostic"
	get_tree().root.add_child.call_deferred(preview)
	await get_tree().process_frame
	var loaded: Dictionary = preview.load_view()
	if not loaded.get("ok", false):
		_finish_track2_world_cache_diagnostic(false, {"error": "Track 2 preview failed to load", "detail": loaded})
		return
	var report: Dictionary = preview.report
	if int(report.get("vertices", 0)) != 54225 or int(report.get("triangles", 0)) != 107520 or int(report.get("level_gate_count", 0)) != 9 or int(report.get("checkpoint_sources", 0)) != 9 or int(report.get("terrain_collider_count", 0)) != 1 or bool(report.get("original_course_runnable", true)):
		_finish_track2_world_cache_diagnostic(false, {"error": "Loaded Track 2 report did not match the supported rebuild scope", "report": report})
		return
	_finish_track2_world_cache_diagnostic(true, {
		"scene": "sandy_track2_preview",
		"world_cache_root": normalized_root,
		"external_cache": true,
		"terrain_vertices": int(report.vertices),
		"terrain_triangles": int(report.triangles),
		"source_gate_count": int(report.level_gate_count),
		"checkpoint_landmark_count": int(report.checkpoint_sources),
		"terrain_collider_count": int(report.terrain_collider_count),
		"terrain_manifest_sha256": str(report.terrain_manifest_sha256),
		"checkpoint_catalog_sha256": str(report.checkpoint_catalog_sha256),
		"original_course_runnable": false,
		"visual_acceptance": false
	})


func _finish_track2_world_cache_diagnostic(ok: bool, details: Dictionary) -> void:
	var marker := "EXPORTED_TRACK2_WORLD_CACHE_OK " if ok else "EXPORTED_TRACK2_WORLD_CACHE_FAIL "
	var output := marker + JSON.stringify(details)
	print(output)
	var current_directory := DirAccess.open(".")
	if current_directory == null:
		push_error("Could not resolve current directory for diagnostic report")
		get_tree().quit(2)
		return
	var report_directory := current_directory.get_current_dir()
	if not DirAccess.dir_exists_absolute(report_directory.path_join("work")):
		report_directory = OS.get_executable_path().get_base_dir().get_base_dir()
	var report_path := report_directory.path_join("work/run96-exported-track2-cache-result.json").simplify_path()
	var report := FileAccess.open(report_path, FileAccess.WRITE)
	if report == null:
		push_error("Could not write diagnostic report: %s" % report_path)
		get_tree().quit(2)
		return
	report.store_line(output)
	report.close()
	get_tree().quit(0 if ok else 2)


func set_menu_state(next_state: int, remember_current: bool = true) -> bool:
	if next_state != MAIN_MENU_STATE and next_state != MODE_MENU_STATE:
		return false
	if remember_current and (menu_state == MAIN_MENU_STATE or menu_state == MODE_MENU_STATE):
		_remember_selected_slot()
	menu_state = next_state
	var entries: Array[Dictionary] = _entries_for_state(menu_state)
	selected_slot = _remembered_slot_for_state(menu_state, entries)
	last_action = {}
	_status.text = ""
	_panel_title.text = "1 Player" if menu_state == MAIN_MENU_STATE else "Splitscreen"
	_player_icon.texture = _load_original_mip("one_player" if menu_state == MAIN_MENU_STATE else "two_player")
	_rebuild_entries(entries)
	return true


func move_selection(direction: int) -> int:
	if direction == 0:
		return selected_slot
	var entries: Array[Dictionary] = _entries_for_state(menu_state)
	var current_index: int = 0
	for index in range(entries.size()):
		if int(entries[index].slot) == selected_slot:
			current_index = index
			break
	current_index = posmod(current_index + signi(direction), entries.size())
	selected_slot = int(entries[current_index].slot)
	_remember_selected_slot()
	_focus_selected()
	return selected_slot


func confirm_selection() -> Dictionary:
	var entry: Dictionary = {}
	for candidate in _entries_for_state(menu_state):
		if int(candidate.slot) == selected_slot:
			entry = candidate.duplicate(true)
			break
	if entry.is_empty():
		return {}
	_remember_selected_slot()
	if str(entry.id) == "exit":
		last_action = {"kind": "exit", "source_state": menu_state, "source_slot": selected_slot}
		exit_requested.emit()
		if quit_on_exit:
			get_tree().quit()
		return last_action.duplicate(true)
	# The source binding maps Adventure slot 0 to state 19 via a separate
	# configuration write. Arcade slot 1 is a mode-0 selection, not a transition.
	if menu_state == MAIN_MENU_STATE and str(entry.id) == "adventure":
		var dispatched: Dictionary = {
			"kind": "menu_transition",
			"from_state": MAIN_MENU_STATE,
			"to_state": MODE_MENU_STATE,
			"source_slot": selected_slot,
			"configuration_offset": 4,
			"configuration_value": 1,
			"original_reachability_verified": false,
		}
		set_menu_state(MODE_MENU_STATE)
		last_action = dispatched
		_status.text = "Adventure routes to the source-bound state 19; original runtime behavior is not verified."
		return dispatched.duplicate(true)
	entry["kind"] = "mode_selection"
	entry["source_state"] = menu_state
	entry["source_slot"] = selected_slot
	entry["implemented"] = false
	last_action = entry.duplicate(true)
	action_requested.emit(last_action.duplicate(true))
	_status.text = "%s is mapped from source evidence; its game mode is not implemented in this Rebuild." % str(entry.label)
	return last_action.duplicate(true)


func go_back() -> int:
	if menu_state == MODE_MENU_STATE:
		set_menu_state(MAIN_MENU_STATE)
		last_action = {
			"kind": "menu_transition",
			"from_state": MODE_MENU_STATE,
			"to_state": MAIN_MENU_STATE,
			"trigger": "back",
			"rebuild_convenience": true,
			"original_reachability_verified": false,
		}
	else:
		_status.text = "Choose EXIT to close the game."
	return menu_state


func visible_slots() -> Array[int]:
	var result: Array[int] = []
	for entry in _entries_for_state(menu_state):
		result.append(int(entry.slot))
	return result


func visible_labels() -> Array[String]:
	var result: Array[String] = []
	for entry in _entries_for_state(menu_state):
		result.append(str(entry.label))
	return result


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_down"):
		move_selection(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_up"):
		move_selection(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept"):
		confirm_selection()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		go_back()
		get_viewport().set_input_as_handled()


func _entries_for_state(state: int) -> Array[Dictionary]:
	return MAIN_ENTRIES if state == MAIN_MENU_STATE else MODE_ENTRIES


func _remembered_slot_for_state(state: int, entries: Array[Dictionary]) -> int:
	var first_slot: int = int(entries[0].slot)
	var remembered_slot: int = int(_selected_slots_by_state.get(state, first_slot))
	for entry in entries:
		if int(entry.slot) == remembered_slot:
			return remembered_slot
	return first_slot


func _remember_selected_slot() -> void:
	_selected_slots_by_state[menu_state] = selected_slot


func _build_layout() -> void:
	var background := ColorRect.new()
	background.name = "Background"
	background.color = Color("111b2a")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	_background_texture = _load_original_mip("background")
	_blue_button_texture = _load_original_mip("blue_button")
	_red_button_texture = _load_original_mip("red_button")
	if _background_texture != null:
		var source_background := TextureRect.new()
		source_background.name = "OriginalBackgroundMIP"
		source_background.texture = _background_texture
		source_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		source_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		source_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		source_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(source_background)

	var accent := ColorRect.new()
	accent.name = "AccentBar"
	accent.color = Color("e88a30")
	accent.anchor_right = 1.0
	accent.offset_bottom = 9.0
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(accent)

	var margin := MarginContainer.new()
	margin.name = "SafeArea"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 96)
	margin.add_theme_constant_override("margin_top", 74)
	margin.add_theme_constant_override("margin_right", 96)
	margin.add_theme_constant_override("margin_bottom", 58)
	add_child(margin)

	var columns := VBoxContainer.new()
	columns.name = "MainLayout"
	columns.add_theme_constant_override("separation", 22)
	margin.add_child(columns)

	var caption := Label.new()
	caption.name = "RebuildCaption"
	caption.text = "REBUILD  •  MENU PROTOTYPE"
	caption.add_theme_font_size_override("font_size", 16)
	caption.add_theme_color_override("font_color", Color("94a7bf"))
	columns.add_child(caption)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_child(spacer)

	var card := PanelContainer.new()
	card.name = "MenuCard"
	card.custom_minimum_size = Vector2(630, 0)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color("1b2a3d")
	panel_style.border_color = Color("536b82")
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(4)
	panel_style.content_margin_left = 28
	panel_style.content_margin_right = 28
	panel_style.content_margin_top = 22
	panel_style.content_margin_bottom = 24
	card.add_theme_stylebox_override("panel", panel_style)
	columns.add_child(card)

	var card_content := VBoxContainer.new()
	card_content.add_theme_constant_override("separation", 12)
	card.add_child(card_content)
	var state_header := HBoxContainer.new()
	state_header.name = "StateHeader"
	state_header.add_theme_constant_override("separation", 14)
	_player_icon = TextureRect.new()
	_player_icon.name = "PlayerCountIcon"
	_player_icon.custom_minimum_size = Vector2(48, 48)
	_player_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_player_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_player_icon.texture = _load_original_mip("one_player")
	state_header.add_child(_player_icon)
	_panel_title = Label.new()
	_panel_title.name = "StateHeaderLabel"
	_panel_title.add_theme_font_size_override("font_size", 22)
	_panel_title.add_theme_color_override("font_color", Color("f2ad56"))
	state_header.add_child(_panel_title)
	card_content.add_child(state_header)
	_entry_list = VBoxContainer.new()
	_entry_list.add_theme_constant_override("separation", 5)
	card_content.add_child(_entry_list)
	_status = Label.new()
	_status.name = "MenuStatus"
	_status.custom_minimum_size.y = 44
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", 15)
	_status.add_theme_color_override("font_color", Color("c6d4e3"))
	card_content.add_child(_status)

	var footer := Label.new()
	footer.text = "↑ / ↓ or D-pad: select     Enter / A: confirm     Tab / Shift+Tab: Rebuild-Fahrpreview"
	footer.add_theme_color_override("font_color", Color("94a7bf"))
	footer.add_theme_font_size_override("font_size", 15)
	columns.add_child(footer)

	_preview_button = Button.new()
	_preview_button.name = "RebuildPreviewButton"
	_preview_button.text = "Sandy Track 2 – Rebuild-Fahrt starten (experimentell)"
	_preview_button.tooltip_text = "Startet den quellengebundenen Track-2-Rebuild-Fahrversuch; kein Originalmodus."
	_preview_button.custom_minimum_size = Vector2(0, 48)
	_preview_button.focus_mode = Control.FOCUS_ALL
	_preview_button.add_theme_font_size_override("font_size", 17)
	_preview_button.add_theme_stylebox_override("normal", _button_style(Color("23364a"), false))
	_preview_button.add_theme_stylebox_override("hover", _button_style(Color("304a62"), true))
	_preview_button.add_theme_stylebox_override("focus", _button_style(Color("304a62"), true))
	_preview_button.pressed.connect(open_rebuild_preview)
	card_content.add_child(_preview_button)

	# Local splitscreen is an explicit REBUILD feature on the synthetic preview
	# course. It is deliberately a separate control and does not join the
	# original-derived MAIN_ENTRIES/MODE_ENTRIES slots.
	var splitscreen_row := HBoxContainer.new()
	splitscreen_row.name = "SplitscreenRow"
	splitscreen_row.add_theme_constant_override("separation", 8)
	card_content.add_child(splitscreen_row)

	_splitscreen_button = Button.new()
	_splitscreen_button.name = "SplitscreenButton"
	_splitscreen_button.text = "Splitscreen-Rennen starten (Rebuild)"
	_splitscreen_button.tooltip_text = "Lokales Splitscreen-Rennen auf dem synthetischen Rebuild-Kurs; kein Originalmodus."
	_splitscreen_button.custom_minimum_size = Vector2(0, 48)
	_splitscreen_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_splitscreen_button.focus_mode = Control.FOCUS_ALL
	_splitscreen_button.add_theme_font_size_override("font_size", 17)
	_splitscreen_button.add_theme_stylebox_override("normal", _button_style(Color("23364a"), false))
	_splitscreen_button.add_theme_stylebox_override("hover", _button_style(Color("304a62"), true))
	_splitscreen_button.add_theme_stylebox_override("focus", _button_style(Color("304a62"), true))
	_splitscreen_button.pressed.connect(open_splitscreen_race)
	splitscreen_row.add_child(_splitscreen_button)

	_splitscreen_players = OptionButton.new()
	_splitscreen_players.name = "SplitscreenPlayerCount"
	_splitscreen_players.tooltip_text = "Anzahl der lokalen Spieler"
	_splitscreen_players.custom_minimum_size = Vector2(132, 48)
	_splitscreen_players.focus_mode = Control.FOCUS_ALL
	_splitscreen_players.add_theme_font_size_override("font_size", 17)
	for count: int in range(SPLITSCREEN_MIN_PLAYERS, SPLITSCREEN_MAX_PLAYERS + 1):
		_splitscreen_players.add_item("%d Spieler" % count, count)
	_splitscreen_players.select(0)
	_splitscreen_players.item_selected.connect(_on_splitscreen_player_count_selected)
	splitscreen_row.add_child(_splitscreen_players)

	# Original Sandy Island race. Track 2 is the Postman's challenge (REA:
	# own notes). Loaded lazily by path,
	# never preloaded: a standalone export without the private world cache
	# must still start its main menu (lesson of Run106).
	_adventure_button = Button.new()
	_adventure_button.name = "SandyAdventureButton"
	_adventure_button.text = "Sandy Island - Abenteuer (Original)"
	_adventure_button.tooltip_text = "Geschichte und die vier Herausforderer in Originalreihenfolge auf den Originalstrecken."
	_adventure_button.custom_minimum_size = Vector2(0, 52)
	_adventure_button.focus_mode = Control.FOCUS_ALL
	_adventure_button.add_theme_font_size_override("font_size", 19)
	_adventure_button.add_theme_stylebox_override("normal", _button_style(Color("8a5a1c"), false))
	_adventure_button.add_theme_stylebox_override("hover", _button_style(Color("a06c26"), true))
	_adventure_button.add_theme_stylebox_override("focus", _button_style(Color("a06c26"), true))
	_adventure_button.pressed.connect(open_sandy_adventure)
	card_content.add_child(_adventure_button)

	var original_row := HBoxContainer.new()
	original_row.name = "OriginalRaceRow"
	original_row.add_theme_constant_override("separation", 8)
	card_content.add_child(original_row)

	_original_race_button = Button.new()
	_original_race_button.name = "OriginalRaceButton"
	_original_race_button.text = "Sandy Island: Rennen gegen den Postboten (Original Track 2)"
	_original_race_button.tooltip_text = "Originalstrecke, Originalstartplaetze und Original-Torlogik. Rundenzahl ist noch eine Rebuild-Festlegung."
	_original_race_button.custom_minimum_size = Vector2(0, 48)
	_original_race_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_original_race_button.focus_mode = Control.FOCUS_ALL
	_original_race_button.add_theme_font_size_override("font_size", 17)
	_original_race_button.add_theme_stylebox_override("normal", _button_style(Color("2c4a2f"), false))
	_original_race_button.add_theme_stylebox_override("hover", _button_style(Color("3a6340"), true))
	_original_race_button.add_theme_stylebox_override("focus", _button_style(Color("3a6340"), true))
	_original_race_button.pressed.connect(open_original_race)
	original_row.add_child(_original_race_button)

	_original_humans = OptionButton.new()
	_original_humans.name = "OriginalRaceHumans"
	_original_humans.tooltip_text = "Anzahl der lokalen Spieler"
	_original_humans.custom_minimum_size = Vector2(132, 48)
	_original_humans.add_theme_font_size_override("font_size", 17)
	for count: int in range(1, SPLITSCREEN_MAX_PLAYERS + 1):
		_original_humans.add_item("%d Spieler" % count, count)
	_original_humans.select(0)
	original_row.add_child(_original_humans)

	_original_opponents = OptionButton.new()
	_original_opponents.name = "OriginalRaceOpponents"
	_original_opponents.tooltip_text = "Computergegner auf den freien Originalstartplaetzen"
	_original_opponents.custom_minimum_size = Vector2(150, 48)
	_original_opponents.add_theme_font_size_override("font_size", 17)
	for count: int in [0, 1, 2, 3, 4]:
		_original_opponents.add_item("%d Gegner" % count, count)
	_original_opponents.select(1)
	original_row.add_child(_original_opponents)


func open_original_frontend() -> Control:
	var frontend: Control = ORIGINAL_FRONTEND_SCENE.instantiate()
	frontend.name = "OriginalFrontend"
	frontend.quit_on_exit = quit_on_exit
	add_child(frontend)
	frontend.rebuild_menu_requested.connect(func() -> void:
		frontend.queue_free()
		_focus_selected())
	return frontend


func open_sandy_adventure() -> Dictionary:
	if not ResourceLoader.exists(SANDY_ADVENTURE_SCENE_PATH):
		_status.text = "Das Abenteuer ist in diesem Build nicht enthalten."
		return {"kind": "sandy_adventure_launch_failed", "error": "scene missing"}
	var error: Error = get_tree().change_scene_to_file(SANDY_ADVENTURE_SCENE_PATH)
	if error != OK:
		_status.text = "Das Abenteuer konnte nicht geoeffnet werden."
		return {"kind": "sandy_adventure_launch_failed", "error": error}
	last_action = {"kind": "sandy_adventure_launch", "implemented": true, "original_mode": true}
	return last_action.duplicate(true)


func open_original_race(track: int = 2) -> Dictionary:
	if not ResourceLoader.exists(ORIGINAL_RACE_SCENE_PATH):
		_status.text = "Originalrennen ist in diesem Build nicht enthalten."
		return {"kind": "original_race_launch_failed", "error": "scene missing"}
	var humans: int = _original_humans.get_selected_id() if _original_humans != null else 1
	var opponents: int = _original_opponents.get_selected_id() if _original_opponents != null else 1
	get_tree().root.set_meta(RACE_CONFIG_META, {"humans": humans, "ai": opponents, "track": track})
	var error: Error = get_tree().change_scene_to_file(ORIGINAL_RACE_SCENE_PATH)
	if error != OK:
		get_tree().root.remove_meta(RACE_CONFIG_META)
		last_action = {"kind": "original_race_launch_failed", "error": error}
		_status.text = "Originalrennen konnte nicht geoeffnet werden."
		return last_action.duplicate(true)
	last_action = {"kind": "original_race_launch", "track": track, "local_players": humans, "opponents": opponents,
		"implemented": true, "original_mode": true, "lap_count_original": false}
	rebuild_preview_requested.emit(last_action.duplicate(true))
	return last_action.duplicate(true)


func _on_splitscreen_player_count_selected(index: int) -> void:
	set_splitscreen_player_count(_splitscreen_players.get_item_id(index))


func set_splitscreen_player_count(count: int) -> int:
	splitscreen_player_count = clampi(count, SPLITSCREEN_MIN_PLAYERS, SPLITSCREEN_MAX_PLAYERS)
	if _splitscreen_players != null:
		var target: int = _splitscreen_players.get_item_index(splitscreen_player_count)
		if target >= 0 and _splitscreen_players.selected != target:
			_splitscreen_players.select(target)
	return splitscreen_player_count


func open_splitscreen_race() -> Dictionary:
	get_tree().root.set_meta(SPLITSCREEN_PLAYER_COUNT_META, splitscreen_player_count)
	var action := {
		"kind": "splitscreen_launch",
		"local_players": splitscreen_player_count,
		"course_id": "synthetic_preview_course",
		"implemented": true,
		"original_mode": false,
		"original_reachability_verified": false,
		"source_state": menu_state,
		"source_slot": selected_slot,
	}
	var error: Error = get_tree().change_scene_to_packed(SPLITSCREEN_SCENE)
	if error != OK:
		get_tree().root.remove_meta(SPLITSCREEN_PLAYER_COUNT_META)
		last_action = {"kind": "splitscreen_launch_failed", "error": error}
		_status.text = "Splitscreen-Rennen konnte nicht geöffnet werden."
		return last_action.duplicate(true)
	last_action = action
	rebuild_preview_requested.emit(action.duplicate(true))
	return action.duplicate(true)


func _rebuild_entries(entries: Array[Dictionary]) -> void:
	for child in _entry_list.get_children():
		child.queue_free()
	_entry_buttons.clear()
	for entry in entries:
		var button := Button.new()
		button.name = "MenuSlot%d" % int(entry.slot)
		button.text = str(entry.label)
		button.custom_minimum_size = Vector2(0, 54)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.focus_mode = Control.FOCUS_ALL
		button.add_theme_font_size_override("font_size", 21)
		button.add_theme_color_override("font_color", Color("f3f6fa"))
		button.add_theme_color_override("font_hover_color", Color("ffffff"))
		button.add_theme_color_override("font_focus_color", Color("ffffff"))
		button.add_theme_stylebox_override("normal", _button_style(Color("23364a"), false))
		button.add_theme_stylebox_override("hover", _button_style(Color("304a62"), true))
		button.add_theme_stylebox_override("focus", _button_style(Color("304a62"), true))
		button.add_theme_stylebox_override("pressed", _button_style(Color("7a4b25"), true))
		var slot: int = int(entry.slot)
		button.pressed.connect(_on_entry_pressed.bind(slot))
		button.focus_entered.connect(_on_entry_focus.bind(slot))
		_entry_list.add_child(button)
		_entry_buttons[slot] = button
	_focus_selected()


func _button_style(fill: Color, highlighted: bool) -> StyleBox:
	var texture: Texture2D = _red_button_texture if highlighted else _blue_button_texture
	if texture == null:
		var fallback := StyleBoxFlat.new()
		fallback.bg_color = fill
		fallback.border_color = Color("f2ad56") if highlighted else Color("536b82")
		fallback.set_border_width_all(2)
		fallback.set_corner_radius_all(3)
		fallback.content_margin_left = 18
		return fallback
	var style := StyleBoxTexture.new()
	style.texture = texture
	style.texture_margin_left = 34.0
	style.texture_margin_top = 34.0
	style.texture_margin_right = 34.0
	style.texture_margin_bottom = 34.0
	style.content_margin_left = 18.0
	style.content_margin_right = 12.0
	style.content_margin_top = 5.0
	style.content_margin_bottom = 5.0
	return style


func _load_original_mip(source_key: String) -> Texture2D:
	if _original_texture_cache.has(source_key):
		return _original_texture_cache[source_key] as Texture2D
	var source_path := str(MENU_TEXTURE_SOURCES.get(source_key, ""))
	if source_path.is_empty():
		return null
	var matching_sources: Array = TEXTURE_CORPUS.search_sources(source_path)
	for candidate in matching_sources:
		var actual_path := str(candidate.get("source", {}).get("path", ""))
		if actual_path != source_path:
			continue
		var identity := str(candidate.get("id", ""))
		var decoded: Dictionary = TEXTURE_CORPUS.load_mip_png(identity, 0)
		if not bool(decoded.get("ok", false)):
			push_warning("Main menu original texture unavailable (%s): %s" % [source_key, decoded.get("error", "unknown error")])
			return null
		original_texture_sources[source_key] = {
			"source_identity": identity,
			"source_path": actual_path,
			"source_sha256": str(decoded.get("source_sha256", "")),
			"level": int(decoded.get("level", -1)),
			"material_binding_verified": false,
		}
		var texture := ImageTexture.create_from_image(decoded.image)
		_original_texture_cache[source_key] = texture
		return texture
	push_warning("Main menu original texture source is absent: %s" % source_path)
	return null


func _focus_selected() -> void:
	if _entry_buttons.has(selected_slot):
		var button: Button = _entry_buttons[selected_slot]
		button.grab_focus()


func open_rebuild_preview() -> Dictionary:
	var launch_context := {
		"return_state": menu_state,
		"return_slot": selected_slot,
		"persistence_enabled": preview_persistence_enabled,
		"start_source_track2": true,
	}
	get_tree().root.set_meta(PREVIEW_LAUNCH_CONTEXT_META, launch_context)
	var action := {
		"kind": "rebuild_track2_launch",
		"world_id": "sandy_track2",
		"implemented": true,
		"original_mode": false,
		"original_reachability_verified": false,
		"source_state": menu_state,
		"source_slot": selected_slot,
	}
	var error: Error = get_tree().change_scene_to_packed(PREVIEW_SCENE)
	if error != OK:
		get_tree().root.remove_meta(PREVIEW_LAUNCH_CONTEXT_META)
		last_action = {"kind": "rebuild_preview_launch_failed", "error": error}
		_status.text = "Rebuild-Fahrpreview konnte nicht geöffnet werden."
		return last_action.duplicate(true)
	last_action = action
	rebuild_preview_requested.emit(action.duplicate(true))
	return action.duplicate(true)


func _consume_preview_return_context() -> Dictionary:
	var tree_root: Window = get_tree().root
	if not tree_root.has_meta(MENU_RETURN_STATE_META):
		return {}
	var state: int = int(tree_root.get_meta(MENU_RETURN_STATE_META, MAIN_MENU_STATE))
	var slot: int = int(tree_root.get_meta(MENU_RETURN_SLOT_META, 0))
	tree_root.remove_meta(MENU_RETURN_STATE_META)
	tree_root.remove_meta(MENU_RETURN_SLOT_META)
	# A menu return can only restore the two supported source-bound UI states.
	if state != MAIN_MENU_STATE and state != MODE_MENU_STATE:
		return {}
	var entries: Array[Dictionary] = _entries_for_state(state)
	for entry in entries:
		if int(entry.slot) == slot:
			return {"valid": true, "state": state, "slot": slot}
	return {"valid": true, "state": state, "slot": int(entries[0].slot)}


func _on_entry_pressed(slot: int) -> void:
	selected_slot = slot
	confirm_selection()


func _on_entry_focus(slot: int) -> void:
	selected_slot = slot
	_remember_selected_slot()
