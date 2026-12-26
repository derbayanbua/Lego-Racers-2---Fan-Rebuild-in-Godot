extends RefCounted
## Private original source-image probes, no glyph metrics or game material binding.
const BASE := "res://assets/imported_private/preview-images-v1/"
var _catalog: Array[Dictionary] = []
var _images: Dictionary = {}
var _textures: Dictionary = {}
func load_bank() -> Dictionary:
 if not _catalog.is_empty(): return {"ok":true,"error":"","catalog":get_preview_catalog()}
 var manifest_path := BASE + "manifest.json"
 if not FileAccess.file_exists(manifest_path):
  return _error("Optional private preview image manifest is missing; preview image data may be excluded from the export")
 var manifest = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
 if not manifest is Dictionary or manifest.get("schema_version") != 1 or manifest.get("status") != "LOSSLESS_ORIGINAL_TGA_PREVIEW_IMAGES" or not manifest.get("images") is Array or manifest.images.size() != 2: return _error("Unsupported original image manifest")
 var loaded := {}
 var descriptions: Array[Dictionary] = []
 for entry in manifest.images:
  if not entry is Dictionary or not entry.get("id") is String or not entry.get("png_file") is String or not entry.get("rgba_file") is String or not entry.get("png") is Dictionary or not entry.get("rgba8") is Dictionary or entry.get("source_kind") != "ORIGINAL_TGA" or entry.get("usage_binding") != "UNASSIGNED_PREVIEW_ONLY": return _error("Invalid original image entry")
  if not _safe_file(entry.png_file) or not _safe_file(entry.rgba_file) or loaded.has(entry.id): return _error("Unsafe or duplicate image reference")
  var png_path: String = BASE + entry.png_file
  var rgba_path: String = BASE + entry.rgba_file
  var png_bytes := FileAccess.get_file_as_bytes(png_path)
  var rgba_bytes := FileAccess.get_file_as_bytes(rgba_path)
  if png_bytes.size() != int(entry.png.get("bytes",0)) or rgba_bytes.size() != int(entry.rgba8.get("bytes",0)) or FileAccess.get_sha256(png_path) != entry.png.get("sha256") or FileAccess.get_sha256(rgba_path) != entry.rgba8.get("sha256"): return _error("Image source hash mismatch")
  var image := Image.new()
  if image.load_png_from_buffer(png_bytes) != OK: return _error("Invalid original PNG")
  image.convert(Image.FORMAT_RGBA8)
  if image.get_width() != int(entry.get("width",0)) or image.get_height() != int(entry.get("height",0)) or image.get_data() != rgba_bytes: return _error("PNG pixels differ from lossless RGBA fixture")
  loaded[entry.id] = image
  descriptions.append({"id":entry.id,"label":entry.label,"source_filename":entry.source_filename,"source_kind":"ORIGINAL_TGA","width":image.get_width(),"height":image.get_height(),"png_path":png_path,"usage_binding":"UNASSIGNED_PREVIEW_ONLY"})
 descriptions.sort_custom(func(a,b): return a.id < b.id)
 _catalog = descriptions
 _images = loaded
 return {"ok":true,"error":"","catalog":get_preview_catalog()}
func get_preview_catalog() -> Array[Dictionary]:
 var copy: Array[Dictionary] = []
 for entry in _catalog: copy.append(entry.duplicate(true))
 return copy
func get_preview_image(id: String) -> Image:
 if not _images.has(id): return null
 return _images[id].duplicate()
func get_preview_texture(id: String) -> Texture2D:
 if not _images.has(id): return null
 if not _textures.has(id): _textures[id] = ImageTexture.create_from_image(_images[id])
 return _textures[id]
func _safe_file(filename: String) -> bool:
 return not filename.is_empty() and not filename.contains("/") and not filename.contains("\\") and not filename.contains(":") and not filename.contains("..")
func _error(message: String) -> Dictionary: return {"ok":false,"error":message}
