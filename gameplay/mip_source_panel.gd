# Lossless source MIP inspection only; no terrain material or original renderer binding.
extends CanvasLayer
const Bank = preload("res://assets/mip_preview_bank.gd")
var bank = Bank.new()
var catalog: Array = []
var source_index: int = -1
var mip_level: int = 0
var panel: PanelContainer
var label: Label
var image: TextureRect
var load_error: String = ""

func _ready() -> void:
 layer = 3
 panel = PanelContainer.new()
 panel.position = Vector2(24,310)
 panel.custom_minimum_size = Vector2(600,380)
 add_child(panel)
 var column := VBoxContainer.new()
 panel.add_child(column)
 label = Label.new()
 label.add_theme_font_size_override("font_size",18)
 column.add_child(label)
 image = TextureRect.new()
 image.custom_minimum_size = Vector2(576,288)
 image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
 image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
 image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
 column.add_child(image)
 panel.hide()
 var result: Dictionary = bank.load_bank()
 if result.get("ok",false): catalog = result.catalog
 else: load_error = result.get("error","MIP source images unavailable")

func cycle_source() -> Dictionary:
 if catalog.is_empty(): return {"ok":false,"error":load_error}
 source_index += 1
 mip_level = 0
 if source_index >= catalog.size():
  close_panel()
  return {"ok":true,"visible":false}
 return _show_source()

func next_mip() -> Dictionary:
 if source_index < 0: return {"ok":false,"error":"No source selected"}
 mip_level = (mip_level + 1) % int(catalog[source_index].mip_count)
 return _show_source()

func close_panel() -> void:
 source_index = -1
 mip_level = 0
 panel.hide()

func _show_source() -> Dictionary:
 var entry: Dictionary = catalog[source_index]
 var texture: Texture2D = bank.get_preview_texture(entry.id,mip_level)
 if texture == null: return {"ok":false,"error":"MIP image unavailable"}
 image.texture = texture
 label.text = "Originaltexturquelle: %s\nMip %d / %d - %d x %d Pixel\nB: Quelle weiter / schließen   J: nächste Mipstufe   Esc: schließen\nPalettenbildprobe; keine Terrain-Materialbindung" % [entry.source_filename,mip_level+1,int(entry.mip_count),texture.get_width(),texture.get_height()]
 panel.show()
 return {"ok":true,"visible":true,"source_id":entry.id,"level":mip_level,"width":texture.get_width(),"height":texture.get_height(),"material_binding":"UNASSIGNED_PREVIEW_ONLY"}
