# Languages: every text the rebuild adds has its English form with the same
# places for numbers and names, composed texts are found again, and the menu
# changes the language on the spot.
extends SceneTree

const Language = preload("res://shared/language.gd")
const Settings = preload("res://shared/graphics_settings.gd")
const FOLDERS := ["ui", "gameplay", "gameplay/weapons", "gameplay/story", "network", "shared", "progression", "worlds"]
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Settings.settings_path = "res://work/test-language/graphics.cfg"
	var holder := RegEx.create_from_string("%(\\.\\d)?[dsf]")
	var places := func(text: String) -> Array: return holder.search_all(text).map(func(m: RegExMatch) -> String: return m.get_string())
	for german: String in Language.ENGLISH:
		_check(places.call(german) == places.call(Language.ENGLISH[german]), "same places: " + german)
	# No German word of the menus without its English: umlauts give them away.
	var words := RegEx.create_from_string("(?:text|_text|label\"?:?|hint) ?[=:]? ?\"([^\"]*[äöüßÄÖÜ][^\"]*)\"")
	for language: String in ["bri"]:
		_use(language)
		for folder: String in FOLDERS:
			for file: String in DirAccess.get_files_at("res://" + folder):
				if not file.ends_with(".gd") or file.begins_with("verify") or file in ["main_menu.gd", "drive_preview.gd", "language.gd", "source_model_view.gd", "mip_source_panel.gd"]:
					continue
				for hit: RegExMatch in words.search_all(FileAccess.get_file_as_string("res://%s/%s" % [folder, file])):
					var text: String = hit.get_string(1).c_unescape()
					_check(Language.say(text) != text, "%s: %s" % [file, text])
	for pair: Array in [["Sicherung 2  TOM (01.12.2026 10:00)", "Backup 2  TOM (01.12.2026 10:00)"], ["▶ Qualität:  ◀ Hoch ▶", "▶ Quality:  ◀ High ▶"],
			["Motor (Mehrspieler): < Stufe 3 >   frei: 2", "Engine (multiplayer): < level 3 >   free: 2"], ["Gewicht 3.5\nRobustheit 100 %", "Weight 3.5\nToughness 100 %"],
			["Power-Up: Drill (bereit in 4 s)   [E einsetzen, Q Blick zurück]", "Power-up: Drill (ready in 4 s)   [E use, Q look back]"], ["1. (A) TOM", "1. (A) TOM"], ["", ""],
			["1/8:  TOM (noch nicht bereit)", "1/8:  TOM (not ready yet)"], ["Deine Adresse:  10.0.0.1  oder  10.0.0.2", "Your address:  10.0.0.1  or  10.0.0.2"]]:
		_check(Language.say(pair[0]) == pair[1], "%s -> %s" % [pair[0], Language.say(pair[0])])
	_check(Language.available().has("ger") and Language.available().has("bri"), "both languages are there")
	_use("ger")
	_check(tr("Speichern") == "Speichern" and Language.say("Speichern") == "Speichern", "German stays")
	var menu: Control = load("res://ui/original_menu.tscn").instantiate()
	menu.launch_enabled = false
	root.add_child(menu)
	await process_frame
	menu.show_screen("options")
	_check(menu.visible_labels().has("Sprache: Deutsch") and menu.assets.strings_language == "ger", "menu starts in German")
	for _i: int in range(Language.available().size()):
		if menu.assets.strings_language == "bri":
			break
		menu.selected = menu.entries().map(func(e: Dictionary) -> String: return e.id).find("language")
		menu.confirm()
	_check(menu.assets.strings_language == "bri" and menu.visible_labels().has("Sprache: English"), "the menu turns to English")
	_check(str(Settings.load_settings().language) == "bri", "the choice is kept")
	menu.show_screen("title")
	_check(menu.visible_labels()[0] == "1 Player" and menu._rows[-1].atr(menu._rows[-1].text) == "Rebuild menu", "title in English: %s" % [menu.visible_labels()])
	_check(Language.available().all(func(code: String) -> bool: return menu.assets.texture(menu.LoadingScreen.WORD % Language.ALL[code][2]) != null), "loading word of every language")
	menu.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.settings_path))
	print("LANGUAGE_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)


func _use(code: String) -> void:
	Settings._cached = Settings.sanitize({"language": code})
	Language.apply()