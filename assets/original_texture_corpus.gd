extends RefCounted
class_name OriginalTextureCorpus

"""Read-only browser for the privately migrated original texture corpus.

This exposes source identity, stored PNG levels, and provenance metadata. It does
not generate mipmaps or infer renderer/material bindings.
"""

const EMBEDDED_MANIFEST_PATH := "res://assets/imported_private/original-textures-v1/manifest.json"
const EMBEDDED_BUNDLE_ROOT := "res://assets/imported_private/original-textures-v1/"
const EXTERNAL_ROOT_ENV := "LEGO_RACERS2_TEXTURE_CORPUS"

static var _entries: Array = []
static var _manifest_counts: Dictionary = {}
static var _manifest_loaded := false
static var _manifest_error := ""
static var _bundle_root := ""
static var _external_root := false


static func enumerate_sources() -> Array:
	if not _ensure_manifest():
		return []
	var result: Array = []
	for entry in _entries:
		result.append(entry.duplicate(true))
	return result


static func search_sources(path_query: String) -> Array:
	if not _ensure_manifest():
		return []
	var needle := path_query.strip_edges().to_lower()
	if needle.is_empty():
		return enumerate_sources()
	var result: Array = []
	for entry in _entries:
		var source_path: String = str(entry.get("source", {}).get("path", ""))
		if source_path.to_lower().contains(needle):
			result.append(entry.duplicate(true))
	return result


static func find_source(source_identity: String) -> Dictionary:
	if not _ensure_manifest():
		return {}
	for entry in _entries:
		if str(entry.get("id", "")) == source_identity:
			return entry.duplicate(true)
	return {}


static func load_mip_png(source_identity: String, mip_level: int) -> Dictionary:
	var entry := find_source(source_identity)
	if entry.is_empty():
		return {"ok": false, "error": "unknown_source_identity"}
	if str(entry.get("kind", "")) != "MIP":
		return {"ok": false, "error": "source_is_not_mip"}
	var result := load_stored_png(source_identity, mip_level)
	if str(result.get("error", "")) == "stored_level_out_of_bounds":
		result["error"] = "mip_level_out_of_bounds"
	return result


static func load_stored_png(source_identity: String, level_index: int) -> Dictionary:
	"""Load an exact stored raster PNG level for a MIP or TGA corpus source."""
	var entry := find_source(source_identity)
	if entry.is_empty():
		return {"ok": false, "error": "unknown_source_identity"}
	var source_kind := str(entry.get("kind", ""))
	if source_kind != "MIP" and source_kind != "TGA":
		return {"ok": false, "error": "unsupported_source_kind"}
	var levels: Array = entry.get("levels", [])
	if level_index < 0 or level_index >= levels.size():
		return {"ok": false, "error": "stored_level_out_of_bounds", "level_count": levels.size()}
	var level: Dictionary = levels[level_index]
	var png: Dictionary = level.get("png", {})
	var relative_file := str(png.get("file", ""))
	if not relative_file.begins_with("pixels/") or relative_file.contains("..") or relative_file.contains("\\"):
		return {"ok": false, "error": "invalid_manifest_png_path"}
	var png_path := _bundle_root + relative_file
	if not _external_root:
		png_path = ProjectSettings.globalize_path(png_path)
	var absolute_path := png_path
	var file := FileAccess.open(absolute_path, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "png_load_failed", "path": relative_file}
	var png_bytes := file.get_buffer(file.get_length())
	file.close()
	var integrity_error := _png_payload_error(png_bytes, png.get("bytes", null), png.get("sha256", null))
	if not integrity_error.is_empty():
		return {"ok": false, "error": integrity_error, "path": relative_file}
	var image := Image.new()
	if image.load_png_from_buffer(png_bytes) != OK or image.is_empty():
		return {"ok": false, "error": "png_decode_failed", "path": relative_file}
	if image.get_width() != int(level.get("width", -1)) or image.get_height() != int(level.get("height", -1)):
		return {"ok": false, "error": "png_dimensions_mismatch", "path": relative_file}
	return {
		"ok": true,
		"image": image,
		"source_identity": source_identity,
		"source": entry.get("source", {}).duplicate(true),
		"source_path": str(entry.get("source", {}).get("path", "")),
		"source_sha256": str(entry.get("source", {}).get("sha256", "")),
		"source_kind": source_kind,
		"level": level_index,
		"width": image.get_width(),
		"height": image.get_height(),
		"png": png.duplicate(true),
		"metadata": entry.get("metadata", {}).duplicate(true),
		"source_origin": str(entry.get("metadata", {}).get("source_origin", "UNKNOWN")),
		"generated_mips": false,
		"material_binding_verified": false,
	}


static func _png_payload_error(bytes: PackedByteArray, expected_size: Variant, expected_sha256: Variant) -> String:
	if (typeof(expected_size) != TYPE_INT and typeof(expected_size) != TYPE_FLOAT) or not is_finite(float(expected_size)) or float(expected_size) < 1.0 or floorf(float(expected_size)) != float(expected_size):
		return "invalid_manifest_png_size"
	if typeof(expected_sha256) != TYPE_STRING or not _is_sha256(str(expected_sha256)):
		return "invalid_manifest_png_sha256"
	if bytes.is_empty():
		return "png_payload_empty"
	if bytes.size() != int(expected_size):
		return "png_byte_count_mismatch"
	if _sha256_text(bytes).to_lower() != str(expected_sha256).to_lower():
		return "png_sha256_mismatch"
	return ""


static func _sha256_text(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	if context.start(HashingContext.HASH_SHA256) != OK or context.update(bytes) != OK:
		return ""
	return context.finish().hex_encode()


static func _is_sha256(value: String) -> bool:
	if value.length() != 64:
		return false
	for character in value.to_lower():
		if "0123456789abcdef".find(character) < 0:
			return false
	return true


static func manifest_counts() -> Dictionary:
	if not _ensure_manifest():
		return {"error": _manifest_error}
	return _manifest_counts.duplicate(true)


static func manifest_error() -> String:
	_ensure_manifest()
	return _manifest_error


static func status() -> Dictionary:
	var available := _ensure_manifest()
	return {"available": available, "source_count": _entries.size(), "error": _manifest_error, "external_root": _external_root}


static func _ensure_manifest() -> bool:
	if _manifest_loaded:
		return _manifest_error.is_empty()
	_manifest_loaded = true
	var env_root := OS.get_environment(EXTERNAL_ROOT_ENV).strip_edges()
	var manifest_path := EMBEDDED_MANIFEST_PATH
	if env_root.is_empty():
		_bundle_root = EMBEDDED_BUNDLE_ROOT
		_external_root = false
	else:
		if env_root.contains("://"):
			_manifest_error = "external_root_must_be_absolute_filesystem_path"
			push_error("OriginalTextureCorpus: " + _manifest_error)
			return false
		var normalized_root := env_root.replace("\\", "/").simplify_path()
		if not normalized_root.is_absolute_path():
			_manifest_error = "external_root_must_be_absolute_filesystem_path"
			push_error("OriginalTextureCorpus: " + _manifest_error)
			return false
		if not DirAccess.dir_exists_absolute(normalized_root):
			_manifest_error = "external_root_not_found"
			push_error("OriginalTextureCorpus: " + _manifest_error)
			return false
		_bundle_root = normalized_root.trim_suffix("/") + "/"
		manifest_path = _bundle_root + "manifest.json"
		_external_root = true
	var file := FileAccess.open(manifest_path, FileAccess.READ)
	if file == null:
		_manifest_error = "manifest_open_failed:%s" % FileAccess.get_open_error()
		if _external_root:
			push_error("OriginalTextureCorpus: " + _manifest_error)
		else:
			# The original-pixel corpus is optional and intentionally excluded from release PCKs.
			push_warning("OriginalTextureCorpus: optional private corpus unavailable (" + _manifest_error + ")")
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	_manifest_error = _manifest_envelope_error(parsed)
	if _manifest_error.is_empty():
		_manifest_error = _manifest_entry_shapes_error(parsed["entries"])
	if not _manifest_error.is_empty():
		push_error("OriginalTextureCorpus: " + _manifest_error)
		return false
	_entries = parsed["entries"]
	_manifest_counts = parsed["counts"].duplicate(true)
	return true


static func _manifest_envelope_error(parsed: Variant) -> String:
	if not parsed is Dictionary:
		return "manifest_json_invalid"
	var entries: Variant = parsed.get("entries", null)
	if not entries is Array:
		return "manifest_entries_invalid"
	var counts: Variant = parsed.get("counts", null)
	if not counts is Dictionary:
		return "manifest_counts_invalid"
	var discovered: Variant = counts.get("discovered", null)
	var discovered_type := typeof(discovered)
	if (discovered_type != TYPE_INT and discovered_type != TYPE_FLOAT) or not is_finite(float(discovered)) or float(discovered) < 0.0 or floorf(float(discovered)) != float(discovered):
		return "manifest_count_invalid"
	if entries.size() != int(discovered):
		return "manifest_count_mismatch"
	return ""


static func _manifest_entry_shapes_error(entries: Array) -> String:
	for entry in entries:
		if not entry is Dictionary:
			return "manifest_entry_invalid"
		var source: Variant = entry.get("source", null)
		if not source is Dictionary:
			return "manifest_source_invalid"
		var metadata: Variant = entry.get("metadata", {})
		if not metadata is Dictionary:
			return "manifest_metadata_invalid"
		var levels: Variant = entry.get("levels", null)
		if not levels is Array:
			return "manifest_levels_invalid"
		for level in levels:
			if not level is Dictionary:
				return "manifest_level_invalid"
			var png: Variant = level.get("png", null)
			if not png is Dictionary:
				return "manifest_level_png_invalid"
	return ""
