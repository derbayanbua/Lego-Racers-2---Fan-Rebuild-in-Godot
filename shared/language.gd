# Language of the game: the original's own texts come from its string table of
# that language, the texts this rebuild adds are written in German and turned
# into English here for every other language. Controls ask the TranslationServer
# by themselves; texts drawn by hand go through say(. The voices exist in one
# language only.
extends Translation

const Settings = preload("res://shared/graphics_settings.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
const BUNDLES := ["lego-strings-v1", "lego-strings-v2"]
# code of the original -> [locale, own name, loading word]
const ALL := {"ger": ["de", "Deutsch", "GERMAN"], "bri": ["en", "English", "ENGLISH"], "ame": ["en_US", "English (US)", "ENGLISH"],
	"fre": ["fr", "Français", "FRENCH"], "ita": ["it", "Italiano", "ITALIAN"], "spa": ["es", "Español", "SPANISH"],
	"dut": ["nl", "Nederlands", "DUTCH"], "dan": ["da", "Dansk", "DANISH"], "swe": ["sv", "Svenska", "SWEDISH"]}

static var _shown: Translation = null
var _patterns: Array = [] # [RegEx, English], the most precise first


# The string table of a language, "" when it was not extracted.
static func table(code: String) -> String:
	for bundle: String in BUNDLES:
		var path: String = str(WorldCache._resolve_bundle(bundle).get("root", "")) + "strings.%s.json" % code
		if FileAccess.file_exists(path):
			return path
	return ""


static func available() -> Array:
	return ALL.keys().filter(func(code: String) -> bool: return not table(code).is_empty())


# The chosen language, at first the one of the computer, else English.
static func current() -> String:
	var chosen: String = str(Settings.current().get("language", ""))
	if chosen.is_empty():
		for code: String in ALL:
			if ALL[code][0] == OS.get_locale_language() and not table(code).is_empty():
				return code
		return "bri"
	return chosen


static func apply() -> void:
	release()
	var code: String = current()
	if code != "ger":
		_shown = new()
		_shown.locale = ALL[code][0]
		TranslationServer.add_translation(_shown)
	TranslationServer.set_locale(ALL[code][0])


# Before the scripts go: the server must not hold one of them at the end.
static func release() -> void:
	if _shown != null:
		TranslationServer.remove_translation(_shown)
		_shown = null


static func say(text: String) -> String:
	return _shown._get_message(text, &"") if _shown != null else text


func _init() -> void:
	var sorted: Array = ENGLISH.keys().filter(func(k: String) -> bool: return k.contains("%"))
	sorted.sort_custom(func(a: String, b: String) -> bool: return _plain(a) > _plain(b))
	var holder := RegEx.create_from_string("%(\\.\\d)?[dsf]")
	for german: String in sorted:
		var pattern: String = ""
		var at: int = 0
		for hit: RegExMatch in holder.search_all(german):
			pattern += _escape(german.substr(at, hit.get_start() - at)) + ("(.*)" if hit.get_string() == "%s" else "([-\\d.]+)")
			at = hit.get_end()
		_patterns.append([RegEx.create_from_string("^" + pattern + _escape(german.substr(at)) + "$"), ENGLISH[german]])


static func _plain(text: String) -> int:
	return RegEx.create_from_string("%(\\.\\d)?[dsf]").sub(text, "", true).length()


static func _escape(text: String) -> String:
	return RegEx.create_from_string("([\\\\^$.|?*+()\\[\\]{}])").sub(text.replace("%%", "%"), "\\$1", true)


func _get_message(text: StringName, _context: StringName) -> StringName:
	return StringName("\n".join(Array(str(text).split("\n")).map(_line)))


func _line(text: String) -> String:
	var bare: String = text.strip_edges()
	if bare.is_empty():
		return text
	if ENGLISH.has(bare):
		return text.replace(bare, ENGLISH[bare])
	for entry: Array in _patterns:
		var hit: RegExMatch = entry[0].search(bare)
		if hit != null:
			var parts: Array = Array(hit.strings).slice(1).map(_line)
			return text.replace(bare, RegEx.create_from_string("%\\.\\df|%d").sub(entry[1], "%s", true) % parts)
	return text


const ENGLISH := {
	# menus
	"Grafik": "Graphics", "Ohne Computergegner": "No computer opponents", "1 Computergegner": "1 computer opponent",
	"%d Computergegner": "%d computer opponents", "%d Spieler": "%d players", "Eigene Strecke": "Own track", "Rebuild-Menü": "Rebuild menu",
	"Spielversion: %s": "Game version: %s", "Sprache: %s": "Language: %s", "Rennen: < %s >": "Race: < %s >",
	"Aktueller Spielstand  %s": "Current saved game  %s", "Sicherung %d  %s": "Backup %d  %s", "Kein Spielstand vorhanden": "No saved game",
	"%s: im Rebuild noch nicht umgesetzt.": "%s: not built yet.", "Diese Welt ist noch nicht freigeschaltet.": "This world is still locked.",
	"Sicherung konnte nicht geladen werden.": "The backup could not be loaded.", "Szene konnte nicht geöffnet werden.": "The scene could not be opened.",
	"Originalrennen ist in diesem Build nicht enthalten.": "This build has no original races.", "Das Abenteuer ist in diesem Build nicht enthalten.": "This build has no adventure.",
	"Dieses Bonus-Spiel ist noch nicht gefunden.": "This bonus game has not been found yet.",
	"Erst eine Strecke hinzufügen.": "Add a track first.", "Liga: %d/%d Rennen": "League: %d/%d races", "%s – Bestzeiten:   %s": "%s – best times:   %s",
	# network game
	"Adresse eingeben": "Enter address", "Adresse des Gastgebers": "Address of the host", "%s  andere Version": "%s  other version", "%s  belegt": "%s  busy",
	"Der Anschluss %d ist schon belegt.": "Port %d is already in use.", "Diese Adresse geht nicht.": "This address does not work.", "Verbinde mit %s ...": "Connecting to %s ...",
	"Suche Spiele im Netzwerk ...": "Looking for games in the network ...", "%s (noch nicht bereit)%s": "%s (not ready yet)%s", "Deine Adresse:  %s  oder  %s": "Your address:  %s  or  %s", "Deine Adresse:  %s": "Your address:  %s", "%s  oder  %s": "%s  or  %s",
	"Der Gastgeber wählt das Rennen.": "The host chooses the race.", "Der Gastgeber entscheidet, wie es weitergeht.": "The host decides what comes next.",
	"Verbindung zum Gastgeber verloren.": "Connection to the host lost.", "Der Gastgeber antwortet nicht.": "The host does not answer.", "Abgelehnt.": "Refused.",
	"Der Gastgeber hat eine andere Spielversion.": "The host has another version of the game.", "Dort läuft gerade ein Rennen.": "A race is running there.",
	"Das Spiel ist voll.": "The game is full.", "Es fehlt noch ein Mitspieler.": "Another player is needed.", "%s ist noch nicht bereit.": "%s is not ready yet.",
	"Warte auf die Mitspieler ...": "Waiting for the other players ...",
	# race
	"Spieler %d": "Player %d", "Gegner %d": "Opponent %d", "Bauarbeiter": "Builder", "Postbote": "Postman", "Feuerwehrmann": "Fireman", "Polizist": "Policeman",
	"%s wird geladen ...": "Loading %s ...", "%s konnte nicht starten:": "%s could not start:", "Tor %d": "Gate %d", "Start in %.1f": "Start in %.1f",
	"Platz %d / %d   Runde %d / %d": "Place %d / %d   Lap %d / %d", "Zeit %s   Tempo %.0f": "Time %s   Speed %.0f", "Platz %d   %s": "Place %d   %s", "Platz %d": "Place %d", "PLATZ %d": "PLACE %d", "LOS!": "GO!",
	"F5 Neustart   F2 Ansicht wechseln   1-%d Auto freisetzen   Esc Menue": "F5 restart   F2 change view   1-%d free the car   Esc menu", "1 Auto freisetzen   Esc Menue": "1 free the car   Esc menu",
	"Nur Platz 1 schaltet weiter": "Only first place moves on", "Der nächste Herausforderer wartet": "The next challenger is waiting",
	"Power-Up: %s   [%s]": "Power-up: %s   [%s]", "Power-Up: %s": "Power-up: %s", "[%s]": "[%s]", "%s (bereit in %d s)%s": "%s (ready in %d s)%s", "kein Power-Up": "no power-up", "%s einsetzen, %s Blick zurück": "%s use, %s look back", "keine Taste": "no key", "Taste %d": "Button %d",
	"Enter halten: vorspulen   Esc: überspringen": "Hold Enter: fast forward   Esc: skip", "Enter halten: vorspulen": "Hold Enter: fast forward",
	# options
	"↑/↓ Auswahl   ←/→ ändern   Enter/A neu belegen   Esc/B zurück": "↑/↓ choose   ←/→ change   Enter/A set   Esc/B back", "↑/↓ Auswahl   ←/→ ändern   Enter/A übernehmen   Esc/B zurück": "↑/↓ choose   ←/→ change   Enter/A apply   Esc/B back",
	"Optionen": "Options", "%s:  ◀ %s ▶": "%s:  ◀ %s ▶", "▶ %s": "▶ %s", "Auflösung": "Resolution", "Vollbild": "Full screen", "Renderskala (3D)": "Render scale (3D)", "Qualität": "Quality", "Spielversion": "Game version",
	"Geräusche": "Sound effects", "Musik": "Music", "Realistische Antriebe": "Realistic drivetrains", "Übernehmen": "Apply", "Zurück": "Back", "Niedrig": "Low", "Mittel": "Medium", "Hoch": "High", "Ultra": "Ultra", "An": "On", "Aus": "Off",
	"Gespeichert.": "Saved.", "Speichern fehlgeschlagen (%d).": "Saving failed (%d).", "Speichern fehlgeschlagen.": "Saving failed.",
	"Spieler": "Player", "Standard wiederherstellen": "Restore defaults", "Neue Taste drücken (Esc bricht ab)": "Press the new key (Esc cancels)", "Diese Taste ist fest vergeben. Bitte eine andere drücken.": "This key is taken. Please press another one.",
	# car builder
	"Steinkatalog oder Modelle fehlen (privater Cache).": "Brick catalogue or models are missing (private cache).", "Neu": "New", "Neues Auto": "New car", "Auto": "Car", "Chassis: < %s >": "Chassis: < %s >", "Vorlage: %s": "Template: %s", "Gesetzt: %s": "Placed: %s",
	"Kein Stein an dieser Stelle": "No brick at this place", "Entfernt: %s": "Removed: %s", "In der Hand: %s": "In hand: %s", "Spiegeln: beide Seiten gleichzeitig bauen": "Mirror: build both sides at once", "Spiegeln aus": "Mirror off",
	"Nichts zu wiederholen": "Nothing to redo", "Wiederholt": "Redone", "Nichts rückgängig zu machen": "Nothing to undo", "Rückgängig": "Undone",
	"%s gelöscht, liegt aber noch hier": "%s deleted, but still here", "Dieses Auto ist nicht gespeichert": "This car is not saved", "Spieler %d: vorgebaute Autos": "Player %d: ready-made cars", "Spieler %d fährt %s": "Player %d drives %s",
	"%s Stufe %d": "%s level %d", "%s (Mehrspieler): < Stufe %d >   frei: %d": "%s (multiplayer): < level %d >   free: %d", "Motor": "Engine", "Reifen": "Tyres", "Schild": "Shield", "Beschleunigung & Tempo": "Acceleration & speed", "Traktion & Handling": "Traction & handling",
	"%s: Stufe für den Mehrspieler": "%s: level for multiplayer", "Gewicht %.1f": "Weight %.1f", "Robustheit %d %%": "Toughness %d %%", "Beschleunigung %d %%": "Acceleration %d %%", "Tempo %d %%": "Speed %d %%",
	"Motor %d   Reifen %d   Schild %d": "Engine %d   Tyres %d   Shield %d", "Punkte %d von %d": "Points %d of %d", "%s fehlt (mindestens Stufe %d)": "%s is missing (level %d at least)", "%s über Stufe %d": "%s above level %d", "Zusammen %d Punkte, erlaubt sind %d": "%d points together, %d are allowed",
	"Frontantrieb": "Front-wheel drive", "Hinterradantrieb": "Rear-wheel drive", "Allrad": "All-wheel drive",
	"Weiterbauen": "Go on building", "Steinart: < %s >": "Kind of brick: < %s >", "Laden: < %s >": "Load: < %s >", "Gespeichertes Auto löschen": "Delete the saved car", "Probefahrt": "Test drive",
	"Für Spieler %d %s": "Player %d: %s", "verwenden": "use it", "abwählen": "don't use it", "Zurück zum Hauptmenü": "Back to the main menu",
	"Alle": "All", "Gerade": "Straight", "Schräg": "Angled", "Anbauteile": "Add-ons", "Besondere": "Special", "Scheiben": "Windows", "ALLE": "ALL", "GERADE": "STRAIGHT", "SCHRÄG": "ANGLED", "ANBAUTEILE": "ADD-ONS", "BESONDERE": "SPECIAL", "SCHEIBEN": "WINDOWS",
	"A: setzen    X: entfernen    LB RB: drehen    LT RT: Höhe    Y: nächster Stein    Back: rückgängig    rechter Stick: Kamera    Start: Menü": "A: place    X: remove    LB RB: turn    LT RT: height    Y: next brick    Back: undo    right stick: camera    Start: menu",
	"Links: setzen / aufnehmen    Rechts: Hand leeren, ziehen: Kamera    Rad: Zoom    R: drehen    Bild↑↓: Höhe    P: gleicher Stein    M: spiegeln    Entf: entfernen    Esc: Menü": "Left: place / pick up    Right: empty hand, drag: camera    Wheel: zoom    R: turn    Page ↑↓: height    P: same brick    M: mirror    Del: remove    Esc: menu",
	"Name des Autos": "Name of the car", "Leeres Fahrgestell": "Empty chassis", "Laden": "Load", "Speichern": "Save", "Strg+S": "Ctrl+S", "Löschen": "Delete", "Rückgängig (Strg+Z)": "Undo (Ctrl+Z)", "Wiederholen (Strg+Y)": "Redo (Ctrl+Y)",
	"Spiegeln": "Mirror", "Auf beiden Seiten gleichzeitig bauen (M)": "Build on both sides at once (M)", "Vorn": "Front", "Seite": "Side", "Hinten": "Back", "Oben": "Top", "Ansicht": "View",
	"Allein auf der ersten Strecke, danach zurück in den Baukasten": "Alone on the first track, then back to the builder", "Speichern und mit diesem Auto fahren": "Save and drive this car", "Zum Hauptmenü": "To the main menu",
	"Ohne Speichern?": "Without saving?", "Das Auto ist noch nicht gespeichert": "The car is not saved yet", "Steine": "Bricks", "Fahrgestelle": "Chassis", "Fertige Autos": "Ready-made cars", "Suchen, z. B. 2X2 RED": "Search, e.g. 2X2 RED",
	"Fahrgestell: %s": "Chassis: %s", "Steine: %d von %d": "Bricks: %d of %d", "Hand: %s": "In hand: %s", "Hand leer: Stein anklicken und versetzen": "Hand empty: click a brick to move it",
	"Unbekannter Stein": "Unknown brick", "Maximal %d Steine": "At most %d bricks", "Außerhalb des Baubereichs": "Outside the building area", "Kollision mit %s": "Collides with %s",
	# Sandy Bay
	"Gewonnen!": "You won!", "Platz %d. Erst ein Sieg (Platz 1) bringt den nächsten Herausforderer.": "Place %d. Only a win (first place) brings the next challenger.", "Der nächste Herausforderer wartet.": "The next challenger is waiting.",
	"Gewonnen!  Der nächste Herausforderer wartet.": "You won!  The next challenger is waiting.", "Spieler am Bildschirm:": "Players at the screen:", "Geschichte beginnen": "Start the story", "Geschichte fortsetzen": "Continue the story", "Geschichte nochmal ansehen": "Watch the story again",
	"Fahrer wechseln": "Change driver", "Zurueck zum Menue": "Back to the menu",
	"Strecken, Startplaetze, Gegnerlinien, Freischaltreihenfolge und Texte aus dem Original. Rundenzahl und Siegbedingung (1. Platz) sind Rebuild-Festlegungen.": "Tracks, starting places, opponents' lines, order of unlocking and texts come from the original. Number of laps and the condition to win (first place) belong to the rebuild.",
	"Willkommen! Starte die Geschichte, um die Herausforderer zu treffen.": "Welcome! Start the story to meet the challengers.", "Alle vier Herausforderer geschlagen - Sandy Island ist gewonnen!": "All four challengers beaten - Sandy Island is won!",
	"Naechste Herausforderung: %s": "Next challenge: %s", "%s  -  Track %d  -  %s": "%s  -  Track %d  -  %s", "bester Platz %d": "best place %d", "gewonnen": "won",
}