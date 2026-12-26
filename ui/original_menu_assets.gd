# Runtime loader for the original front-end graphics and strings used by
# ui/original_menu.gd. Nothing is copied into res:// : the private bundles are
# resolved through the WorldCache pattern (assets/world_cache_root.gd), i.e.
# res://assets/imported_private/<bundle>/ in the editor, LEGO_RACERS2_WORLD_CACHE
# or orig_cache/ next to the exe in an export.
#
# Graphics come from original-textures-upscaled-v1 (project standard 4x);
# if that bundle is missing, the 1x corpus original-textures-v1 is used.
extends RefCounted

const WorldCache = preload("res://assets/world_cache_root.gd")
const TEXTURE_CORPUS = preload("res://assets/original_texture_corpus.gd")
const UPSCALED_BUNDLE: String = "frontend-textures-v1" # FRONTEND subset of the 4x corpus; png paths point into original-textures-upscaled-v1
const STRINGS_BUNDLE: String = "lego-strings-v1"

var _level0: Dictionary = {}
var _upscaled_root: String = ""
var _upscaled_checked: bool = false
var _textures: Dictionary = {}
var _strings: Dictionary = {}
var texture_report: Dictionary = {}
var strings_language: String = ""


func load_strings(language: String = "ger") -> bool:
	var resolved: Dictionary = WorldCache._resolve_bundle(STRINGS_BUNDLE)
	if not resolved.get("ok", false):
		return false
	var path: String = str(resolved.root) + "strings.%s.json" % language
	if not FileAccess.file_exists(path):
		return false
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		return false
	_strings = data
	strings_language = language
	return true


func has_strings() -> bool:
	return not _strings.is_empty()


# Original string by key; a missing key comes back bracketed, never invented.
func text(key: String) -> String:
	if not _strings.has(key):
		return "[%s]" % key
	return str(_strings[key]).strip_edges()


func texture(source_path: String) -> Texture2D:
	if _textures.has(source_path):
		return _textures[source_path]
	var result: Texture2D = _load_upscaled(source_path)
	if result == null:
		result = _load_corpus(source_path)
	_textures[source_path] = result
	return result


func _ensure_upscaled_manifest() -> bool:
	if _upscaled_checked:
		return not _level0.is_empty()
	_upscaled_checked = true
	var resolved: Dictionary = WorldCache._resolve_bundle(UPSCALED_BUNDLE)
	if not resolved.get("ok", false):
		return false
	_upscaled_root = str(resolved.root)
	# frontend-textures-v1 is small (FRONTEND entries only), so it is parsed.
	var data = JSON.parse_string(FileAccess.get_file_as_string(str(resolved.manifest_path)))
	if not data is Dictionary:
		return false
	for entry in data.get("entries", []):
		for level in entry.get("levels", []):
			if int(level.get("level", -1)) == 0:
				_level0[str(entry.source.path)] = str(level.png.file)
	return not _level0.is_empty()


# Level-0 PNG of the entry with this exact source path.
func _load_upscaled(source_path: String) -> Texture2D:
	if not _ensure_upscaled_manifest() or not _level0.has(source_path):
		return null
	var relative: String = _level0[source_path]
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(_upscaled_root + relative)
	if bytes.is_empty():
		return null
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK:
		return null
	texture_report[source_path] = {"bundle": UPSCALED_BUNDLE, "file": relative, "size": image.get_size()}
	return ImageTexture.create_from_image(image)


func _load_corpus(source_path: String) -> Texture2D:
	for candidate in TEXTURE_CORPUS.search_sources(source_path):
		if str(candidate.get("source", {}).get("path", "")) != source_path:
			continue
		var decoded: Dictionary = TEXTURE_CORPUS.load_mip_png(str(candidate.get("id", "")), 0)
		if not decoded.get("ok", false):
			return null
		texture_report[source_path] = {"bundle": "original-textures-v1", "size": decoded.image.get_size()}
		return ImageTexture.create_from_image(decoded.image)
	return null
