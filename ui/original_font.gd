# Original HUD font GAME DATA/FONTS/NORMAL_FONT: one strip of 86 cells of 60 x 80
# pixels, characters in the order below, cut to their inked width (0x4C3540).
# Advance = width + 1 (small) or - 1 (0x53FA74), space = a quarter of a cell. Small letters show as
# capitals. Everything the strip lacks comes from the engine's font. SMALL_FONT
# is the same in cells of 30 x 30 with eleven letters more.
extends RefCounted

const Assets = preload("res://ui/original_menu_assets.gd")
const CELL := Vector2i(60, 80)
const EM: int = 80 # font size at which one strip pixel is one screen pixel
const BASE: int = 62 # row of the strip the letters stand on
const ORDER: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890!\"?,.+=()[]#*\\'`;-/:ÀÁÂÄÅÆßÇÈÉÊËÌÍÎÏÑÒÓÔÖØŒÙÚÛÜ¡¿°"

const SMALL_EM: int = 30
const SMALL_MORE: String = "\u00bd\u00b4\u00a8^<$&\u00b2_@\u00a7"

static var _font: Font = null
static var _small: Font = null
static var _tried: bool = false
static var _small_tried: bool = false


# The engine's font when the private graphics are missing.
static func font() -> Font:
	if not _tried:
		_tried = true
		var strip: Texture2D = Assets.new().texture("GAME DATA/FONTS/NORMAL_FONT.MIP")
		if strip != null:
			_font = _build(strip.get_image(), ORDER, CELL, BASE, -1)
	return _font if _font != null else ThemeDB.fallback_font


# Letters of the talk box, SMALL_EM is its size of one to one.
static func small() -> Font:
	if not _small_tried:
		_small_tried = true
		var strip: Texture2D = Assets.new().texture("GAME DATA/FONTS/SMALL_FONT.MIP")
		if strip != null:
			var letter: Image = strip.get_image().get_region(Rect2i(0, 0, SMALL_EM, SMALL_EM))
			_small = _build(strip.get_image(), ORDER + SMALL_MORE, Vector2i(SMALL_EM, SMALL_EM), letter.get_used_rect().end.y)
	return _small if _small != null else ThemeDB.fallback_font


static func _build(strip: Image, order: String, cells: Vector2i, base: int, gap: int = 1) -> Font:
	strip.convert(Image.FORMAT_RGBA8)
	var made := FontFile.new()
	var em: int = cells.y
	var size := Vector2i(em, 0)
	made.fixed_size = em
	made.fixed_size_scale_mode = TextServer.FIXED_SIZE_SCALE_ENABLED
	made.generate_mipmaps = true
	made.set_texture_image(0, size, 0, strip)
	made.set_cache_ascent(0, em, base)
	made.set_cache_descent(0, em, em - base)
	for i: int in range(order.length()):
		var cell := Rect2i(i * cells.x, 0, cells.x, cells.y)
		var ink: Rect2i = strip.get_region(cell).get_used_rect()
		for letter: String in [order[i], order[i].to_lower()]:
			var code: int = letter.unicode_at(0)
			made.set_glyph_advance(0, em, code, Vector2(ink.size.x + gap, 0))
			made.set_glyph_offset(0, size, code, Vector2(0, ink.position.y - base))
			made.set_glyph_size(0, size, code, ink.size)
			made.set_glyph_uv_rect(0, size, code, Rect2(cell.position + ink.position, ink.size))
			made.set_glyph_texture_idx(0, size, code, 0)
	made.set_glyph_advance(0, em, 32, Vector2(cells.x * 0.25, 0))
	made.set_glyph_size(0, size, 32, Vector2.ZERO)
	made.fallbacks = [ThemeDB.fallback_font]
	return made
