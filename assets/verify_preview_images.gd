extends SceneTree
const Bank = preload("res://assets/preview_image_bank.gd")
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
 var bank = Bank.new()
 var loaded: Dictionary = bank.load_bank()
 check(loaded.ok,"Image bank load: " + loaded.error)
 if not loaded.ok: return
 var catalog: Array[Dictionary] = bank.get_preview_catalog()
 check(catalog.size() == 2,"Exactly the two Type2 original atlases")
 var manifest = JSON.parse_string(FileAccess.get_file_as_string(Bank.BASE + "manifest.json"))
 for description in catalog:
  var entry: Dictionary = {}
  for source in manifest.images:
   if source.id == description.id: entry = source
  check(description.source_kind == "ORIGINAL_TGA" and description.source_filename.ends_with(".TGA"),"Source identity and label remain explicit")
  var image: Image = bank.get_preview_image(description.id)
  check(image.get_width() == int(description.width) and image.get_height() == int(description.height) and image.get_format() == Image.FORMAT_RGBA8,"Exact atlas dimensions and RGBA8 format")
  var rgba := FileAccess.get_file_as_bytes(Bank.BASE + entry.rgba_file)
  check(image.get_data() == rgba,"Native PNG decode matches every RGBA byte")
  var png_roundtrip := Image.new()
  check(png_roundtrip.load_png_from_buffer(image.save_png_to_buffer()) == OK,"Native PNG re-encode and decode succeeds")
  png_roundtrip.convert(Image.FORMAT_RGBA8)
  check(png_roundtrip.get_data() == rgba,"PNG roundtrip preserves all alpha and color bytes")
  var original := Image.new()
  check(original.load("res://work/extracted/" + entry.source.path) == OK,"Independent Godot original TGA decode")
  original.convert(Image.FORMAT_RGBA8)
  check(original.get_data() == rgba,"Independent native TGA decode equals importer including source origin")
  var texture: Texture2D = bank.get_preview_texture(description.id)
  check(texture is ImageTexture and texture.get_width() == image.get_width() and texture.get_height() == image.get_height(),"Actual ImageTexture source resource")
  var restored: Image = texture.get_image()
  check(restored != null,"Texture readback available")
  if restored != null:
   restored.convert(Image.FORMAT_RGBA8)
   check(restored.get_data() == rgba,"ImageTexture upload/readback preserves exact pixels")
  image.fill(Color.RED)
  check(bank.get_preview_image(description.id).get_data() == rgba,"Returned image cannot mutate bank source")
 check(bank.get_preview_image("missing") == null and bank.get_preview_texture("missing") == null,"Unknown IDs have no fake image fallback")
 catalog[0].label = "caller edit"
 check(bank.get_preview_catalog()[0].label != "caller edit","Catalog descriptions are detached")
 bank = null
 await process_frame
 if failed: return
 print("PREVIEW_IMAGE_TESTS_OK checks="+str(checks)+" original_renderer_parity=false")
 quit(0)
