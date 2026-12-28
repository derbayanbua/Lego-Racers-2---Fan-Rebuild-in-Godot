# Autoload: applies the saved graphics options (shared/graphics_settings.gd)
# to the main window at game start, so resolution, fullscreen and VSync take
# effect without opening the options menu. Does nothing headless (tests).
# Also the original's mouse pointer (0x437380) and F10 = photo (0x4C3213).
extends Node

const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const POINTER := Rect2(0.5664, 0.0077, 0.3829, 0.969) # part of its picture
const POINTER_SIZE := Vector2(0.0488, 1.0 / 12.0)    # of a 4:3 picture
const PHOTOS: String = "user://photos"


func _ready() -> void:
	load("res://shared/language.gd").apply()
	if GraphicsSettings.is_headless():
		return
	GraphicsSettings.apply_to_window(get_window(), GraphicsSettings.current())
	process_mode = Node.PROCESS_MODE_ALWAYS
	var picture: Texture2D = preload("res://ui/original_menu_assets.gd").new().texture("GAME DATA/FRONTEND/FRONTEND BITS/MISC/CURSORS.MIP")
	if picture == null:
		return
	var tall: float = DisplayServer.window_get_size().y
	var pointer: Image = picture.get_image().get_region(Rect2i(Rect2(POINTER.position * picture.get_size(), POINTER.size * picture.get_size())))
	var size := Vector2i((POINTER_SIZE * Vector2(tall * 4.0 / 3.0, tall)).min(Vector2(128, 128)))
	pointer.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	Input.set_custom_mouse_cursor(pointer, Input.CURSOR_ARROW, Vector2(size) * Vector2(0.12, 0.06))


# Loaded models that wait outside the scene have to go before the renderer does,
# else the finished game crashes on leaving it.
func _exit_tree() -> void:
	load("res://shared/language.gd").release()
	load("res://worlds/original_car_model.gd").release()
	load("res://gameplay/story/film_actor.gd").release()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.physical_keycode != KEY_F10 or not event.pressed or event.echo or GraphicsSettings.is_headless():
		return
	DirAccess.make_dir_recursive_absolute(PHOTOS)
	for number: int in range(1000):
		var path: String = PHOTOS + "/photo%03d.png" % number
		if not FileAccess.file_exists(path):
			get_viewport().get_texture().get_image().save_png(path)
			return
