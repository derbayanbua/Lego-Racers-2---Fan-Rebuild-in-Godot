# Original loading picture over a scene change: covers the old scene, stays up
# while the new one builds itself and goes away once that scene is ready.
#   LoadingScreen.change(get_tree(, scene_path)
# The picture belongs to the world of the race config (or story film); it is
# stored in four quarters (01 02 above 03 04, FUN_00437430). [A] place and
# size of the "loading" word and of the player name. Scenes that open at once change without it.
# shortcut: no loading bar, add it when the builders report progress.
extends CanvasLayer

const Assets = preload("res://ui/original_menu_assets.gd")
const WorldCatalog = preload("res://worlds/world_catalog.gd")
const RACE_CONFIG_META: StringName = &"lr2_race_config"
const DIR: String = "GAME DATA/FRONTEND/FRONTEND BITS/LOADING SCREENS/"
const SANDY: String = DIR + "BACKGROUNDS/PC/LOADING SANDY BAY 0%d.MIP"
const WORD: String = DIR + "LOADING LANGUAGES/LOADING WORD GERMAN.MIP"
const SLOW: Array = ["res://gameplay/original_track_race.tscn", "res://gameplay/world_track_race.tscn",
	"res://gameplay/world_foyer.tscn", "res://ui/sandy_adventure_hub.tscn", STORY_SCENE]
const STORY_SCENE: String = "res://gameplay/story/story_scene.tscn"
const STORY_META: StringName = &"lr2_story_config"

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


# The whole picture, filling its parent.
static func picture(world: String, assets) -> Control:
	var whole := Control.new()
	whole.set_anchors_preset(Control.PRESET_FULL_RECT)
	var parts: Array = quarters(world)
	for i: int in range(4):
		var part := TextureRect.new()
		part.texture = assets.texture(parts[i])
		part.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		part.stretch_mode = TextureRect.STRETCH_SCALE
		part.anchor_left = (i % 2) * 0.5
		part.anchor_top = (i / 2) * 0.5
		part.anchor_right = part.anchor_left + 0.5
		part.anchor_bottom = part.anchor_top + 0.5
		whole.add_child(part)
	return whole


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
	word.texture = assets.texture(WORD)
	word.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	word.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	word.anchor_left = 0.10
	word.anchor_right = 0.70
	word.anchor_top = 0.86
	word.anchor_bottom = 0.96
	add_child(word)
	var player := Label.new()
	player.name = "PlayerName"
	player.text = preload("res://shared/player_settings.gd").own(0).name
	player.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	player.anchor_right = 1.0
	player.anchor_top = 0.40
	player.anchor_bottom = 0.50
	player.add_theme_font_size_override("font_size", 40)
	player.add_theme_color_override("font_outline_color", Color.BLACK)
	player.add_theme_constant_override("outline_size", 10)
	add_child(player)
	# Two frames, so the picture is on screen before the new scene blocks.
	await get_tree().process_frame
	await get_tree().process_frame
	var old: Node = get_tree().current_scene
	if get_tree().change_scene_to_file(_scene) != OK:
		queue_free()
		return
	while get_tree().current_scene == null or get_tree().current_scene == old:
		await get_tree().process_frame
	var scene: Node = get_tree().current_scene
	while is_instance_valid(scene) and "ready_for_race" in scene and not scene.ready_for_race and str(scene.startup_error).is_empty():
		await get_tree().process_frame
	queue_free()
