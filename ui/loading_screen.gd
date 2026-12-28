# Original loading picture over a scene change: covers the old scene, stays up
# while the new one builds itself and goes away once that scene is ready.
#   LoadingScreen.change(get_tree(, scene_path)
# The picture belongs to the world of the race config (or story film); it is
# stored in four quarters (01 02 above 03 04, FUN_00437430). [A] place and
# size of the player name. Scenes that open at once change without it.
# Bar, word and equaliser stand where 0x433C50 puts them (parts of the picture).
# The builders call tick(while they work, it draws in the middle of the frame.
# shortcut: the bar runs by the time the same scene took last, count the
# builders' work if it is far off.
extends CanvasLayer

const Assets = preload("res://ui/original_menu_assets.gd")
const WorldCatalog = preload("res://worlds/world_catalog.gd")
const RACE_CONFIG_META: StringName = &"lr2_race_config"
const DIR: String = "GAME DATA/FRONTEND/FRONTEND BITS/LOADING SCREENS/"
const SANDY: String = DIR + "BACKGROUNDS/PC/LOADING SANDY BAY 0%d.MIP"
const WORD: String = DIR + "LOADING LANGUAGES/LOADING WORD %s.MIP"
const SLOW: Array = ["res://gameplay/original_track_race.tscn", "res://gameplay/world_track_race.tscn",
	"res://gameplay/world_foyer.tscn", "res://ui/sandy_adventure_hub.tscn", STORY_SCENE]
const STORY_SCENE: String = "res://gameplay/story/story_scene.tscn"
const STORY_META: StringName = &"lr2_story_config"

const BAR := Vector2(0.029297, 0.848958)
const CAP := Vector2(0.044922, 0.125)
const BAR_LONG: float = 0.68
const WORD_SIZE := Vector2(0.25, 0.041667)
const COLUMN_AT := Vector2(0.605469, 0.677083)
const COLUMN := Vector2(0.0625, 0.065104)
const COLUMN_GAP: float = 0.011719
const COLUMN_TIP: float = 0.015625
const BAR_CUTS := [Rect2(0.0077, 0.0077, 0.4535, 0.969), Rect2(0.4919, 0.0077, 0.0005, 0.969), Rect2(0.5233, 0.0077, 0.4534, 0.969)]
const TIP_CUT := Rect2(0.0077, 0.1014, 0.969, 0.1722)
const COLUMN_CUT := Rect2(0.0077, 0.2889, 0.969, 0.0159)
const BLINK: int = 100 # ms between two pictures
const USUAL: float = 6.0 # s, before a scene was opened once

static var _now: Node = null
static var _took: Dictionary = {}
var _scene: String
var _world: String


static func change(tree: SceneTree, scene: String) -> Error:
	if not ResourceLoader.exists(scene):
		return ERR_FILE_NOT_FOUND
	if not SLOW.has(scene):
		return tree.change_scene_to_file(scene)
	var layer = new()
	layer._scene = scene
	layer._world = story_world(str(tree.root.get_meta(STORY_META, {}).get("folder", ""))) if scene == STORY_SCENE else str(tree.root.get_meta(RACE_CONFIG_META, {}).get("world", "sandy"))
	tree.root.add_child.call_deferred(layer)
	return OK


static func story_world(folder: String) -> String:
	return str(preload("res://gameplay/story/film_stage.gd").WORLDS.get(folder, "sandy"))


# The four quarters of a world's picture: top left, top right, bottom left, bottom right.
static func quarters(world: String) -> Array:
	var pattern: String = str(WorldCatalog.info(world).loading) if WorldCatalog.has_world(world) else SANDY
	return range(1, 5).map(func(n): return pattern % n)


static func word_path() -> String:
	var Language = preload("res://shared/language.gd")
	return WORD % Language.ALL[Language.current()][2]


# The whole picture, filling its parent.
static func picture(world: String, assets) -> Control:
	return whole(quarters(world), assets)


static func whole(parts: Array, assets) -> Control:
	var out := Control.new()
	out.set_anchors_preset(Control.PRESET_FULL_RECT)
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i: int in range(4):
		var part := TextureRect.new()
		part.texture = assets.texture(parts[i])
		part.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		part.stretch_mode = TextureRect.STRETCH_SCALE
		part.anchor_left = (i % 2) * 0.5
		part.anchor_top = (i / 2) * 0.5
		part.anchor_right = part.anchor_left + 0.5
		part.anchor_bottom = part.anchor_top + 0.5
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		out.add_child(part)
	return out


# From a builder at work: shows how far it is. Free when nothing loads.
static func tick() -> void:
	if is_instance_valid(_now) and Time.get_ticks_msec() - _now._drawn >= BLINK:
		_now._draw_now()


var _began: int = 0
var _drawn: int = 0
var _bar := Control.new()
var _bar_picture: Texture2D
var _tone_picture: Texture2D
var _tones: Array = [0.0, 0.0, 0.0, 0.0, 0.0]


func part() -> float:
	return minf((Time.get_ticks_msec() - _began) / 1000.0 / float(_took.get(_scene + _world, USUAL)), 1.0)


func _draw_now() -> void:
	_drawn = Time.get_ticks_msec()
	_paint(part())
	if DisplayServer.get_name() != "headless":
		DisplayServer.process_events() # or Windows calls the game hung
		RenderingServer.force_draw()


# Straight to the server: a waiting frame would not come while a builder works.
func _paint(done: float) -> void:
	var item: RID = _bar.get_canvas_item()
	RenderingServer.canvas_item_clear(item)
	var x: float = BAR.x
	for i: int in range(3):
		var wide: float = BAR_LONG * done if i == 1 else CAP.x
		_piece(item, _bar_picture, Rect2(x, BAR.y, wide, CAP.y), BAR_CUTS[i])
		x += wide
	for i: int in range(5):
		_tones[i] = clampf(_tones[i] + randf_range(0.05, 0.2) * (1.0 if randf() < 0.5 else -1.0), 0.0, 1.0)
		var high: float = _tones[i] * (COLUMN.y - COLUMN_TIP)
		var at := Vector2(COLUMN_AT.x + i * (COLUMN.x + COLUMN_GAP), COLUMN_AT.y - high)
		_piece(item, _tone_picture, Rect2(at, Vector2(COLUMN.x, high)), COLUMN_CUT)
		_piece(item, _tone_picture, Rect2(at - Vector2(0, COLUMN_TIP), Vector2(COLUMN.x, COLUMN_TIP)), TIP_CUT)


func _piece(item: RID, texture: Texture2D, place: Rect2, cut: Rect2) -> void:
	var area: Vector2 = _bar.size
	if texture != null and place.has_area():
		RenderingServer.canvas_item_add_texture_rect_region(item, Rect2(place.position * area, place.size * area), texture.get_rid(),
			Rect2(cut.position * texture.get_size(), cut.size * texture.get_size()))


func _exit_tree() -> void:
	if _now == self:
		_now = null
		get_tree().root.set_disable_input(false)
		get_tree().root.disable_3d = false


func _ready() -> void:
	name = "LoadingScreen"
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	var assets = Assets.new()
	var back := ColorRect.new()
	back.color = Color.BLACK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	add_child(picture(_world, assets))
	var word := TextureRect.new()
	word.texture = assets.texture(word_path())
	word.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	word.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var middle: Vector2 = BAR + Vector2(CAP.x + BAR_LONG * 0.5, CAP.y * 0.5)
	word.anchor_left = middle.x - WORD_SIZE.x * 0.5
	word.anchor_right = middle.x + WORD_SIZE.x * 0.5
	word.anchor_top = middle.y - WORD_SIZE.y * 0.5
	word.anchor_bottom = middle.y + WORD_SIZE.y * 0.5
	var land: String = quarters(_world)[0].get_file().trim_prefix("LOADING ").trim_suffix(" 01.MIP")
	_bar_picture = assets.texture(DIR + "LOADING BAR %s.MIP" % land)
	_tone_picture = assets.texture(DIR + "EQUALISER %s.MIP" % land)
	_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_bar)
	add_child(word)
	var player := Label.new()
	player.name = "PlayerName"
	player.text = preload("res://shared/player_settings.gd").own(0).name
	player.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	player.anchor_right = 1.0
	player.anchor_top = 0.40
	player.anchor_bottom = 0.50
	player.add_theme_font_override("font", preload("res://ui/original_font.gd").small())
	player.add_theme_font_size_override("font_size", 45)
	add_child(player)
	_began = Time.get_ticks_msec()
	_now = self
	get_tree().root.set_disable_input(true) # nobody shall hear a key half built
	# Two frames, so the picture is on screen before the new scene blocks.
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().root.disable_3d = true
	var old: Node = get_tree().current_scene
	if get_tree().change_scene_to_file(_scene) != OK:
		queue_free()
		return
	while get_tree().current_scene == null or get_tree().current_scene == old:
		await get_tree().process_frame
	var scene: Node = get_tree().current_scene
	get_tree().root.disable_3d = false
	while is_instance_valid(scene) and "ready_for_race" in scene and not scene.ready_for_race and str(scene.startup_error).is_empty():
		tick()
		await get_tree().process_frame
	_took[_scene + _world] = maxf((Time.get_ticks_msec() - _began) / 1000.0, 0.5)
	queue_free()
