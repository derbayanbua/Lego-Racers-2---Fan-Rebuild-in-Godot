# Original in-game text (TEXT/LEGO STRINGS.GER), decoded by the asset side
# into assets/imported_private/lego-strings-v1/strings.ger.json: key -> text.
# 964 keys; the English variant matches the shipped LEGO STRINGS.TXT 964/964.
#
# The literal placeholder "XXX" in the original strings is the player's name
# (e.g. CHA_FIRE1). It is substituted here, never in the data.
extends RefCounted

const Language = preload("res://shared/language.gd")
const PLAYER_PLACEHOLDER: String = "XXX"

var _table: Dictionary = {}
var _loaded: bool = false
var error: String = ""


# Without a code: the language of the game.
func load_language(language: String = "") -> Dictionary:
	if language.is_empty():
		language = Language.current()
	var path: String = Language.table(language)
	if path.is_empty():
		error = "no strings of " + language
		return {"ok": false, "error": error}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY or data.is_empty():
		error = "strings table unreadable"
		return {"ok": false, "error": error}
	_table = data
	_loaded = true
	return {"ok": true, "error": "", "entries": _table.size()}


func has(key: String) -> bool:
	return _table.has(key)


# Text for a key with the player placeholder filled in. Unknown keys come
# back visibly bracketed so a missing string is never silently empty.
func text(key: String, player_name: String = "") -> String:
	if not _table.has(key):
		return "[%s]" % key
	var value: String = str(_table[key]).strip_edges()
	if not player_name.is_empty():
		value = value.replace(PLAYER_PLACEHOLDER, player_name)
	return value


func is_loaded() -> bool:
	return _loaded
