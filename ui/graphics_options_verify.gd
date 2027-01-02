# Verify suite for shared/graphics_settings.gd + ui/graphics_options.gd.
# Run: godot --path . -s res://ui/graphics_options_verify.gd
# Writes only to work/graphics-options-test/ (never the user profile).
# Marker: GRAPHICS_OPTIONS_CHECKS=<n> FAILURES=0
extends SceneTree

const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const OptionsScene: PackedScene = preload("res://ui/graphics_options.tscn")
const ViewScaler = preload("res://worlds/render_view_scaler.gd")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var dir: String = ProjectSettings.globalize_path("res://").path_join("work/graphics-options-test")
	DirAccess.make_dir_recursive_absolute(dir)
	var path: String = dir.path_join("graphics.cfg")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	GraphicsSettings.settings_path = path
	GraphicsSettings._cached = {}

	# --- model -----------------------------------------------------------------
	var d: Dictionary = GraphicsSettings.defaults()
	check(d.resolution == Vector2i(1920, 1080) and d.quality == GraphicsSettings.QUALITY_HIGH and d.render_scale == 1.0, "defaults: 1080p, Hoch, 100 %")
	check(GraphicsSettings.RESOLUTIONS.has(Vector2i(1920, 1080)) and GraphicsSettings.RESOLUTIONS.has(Vector2i(3840, 2160)), "Full HD and 4K offered")
	check(GraphicsSettings.QUALITY_NAMES == ["Niedrig", "Mittel", "Hoch", "Ultra"], "four quality tiers")
	check(GraphicsSettings.load_settings() == d, "missing file falls back to defaults")
	var bad: Dictionary = GraphicsSettings.sanitize({"quality": 99, "render_scale": 7.0, "resolution": Vector2i(10, 10), "vsync": false})
	check(bad.quality == 3 and bad.render_scale == 1.0 and bad.resolution == Vector2i(1920, 1080) and bad.vsync == false, "sanitize clamps invalid values")
	check(GraphicsSettings.profile({"quality": 2}).view_distance == 1.0 and GraphicsSettings.profile({"quality": 2}).scenery_range == 0.0, "Hoch keeps the reference view distance and unlimited scenery")
	check(GraphicsSettings.profile({"quality": 0}).msaa == Viewport.MSAA_DISABLED and range(4).map(func(q): return int(GraphicsSettings.profile({"quality": q}).msaa)) == [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X], "MSAA scales with tier")

	# --- persistence (isolated path) ---------------------------------------------
	var s: Dictionary = {"fullscreen": true, "resolution": Vector2i(3840, 2160), "render_scale": 0.75, "quality": 3, "vsync": false}
	check(GraphicsSettings.save_settings(s) == OK, "save to isolated path")
	check(FileAccess.file_exists(path), "settings file written in work/")
	check(GraphicsSettings.load_settings() == GraphicsSettings.sanitize(s), "round trip keeps every value")
	check(GraphicsSettings.settings_path.begins_with(dir) and not GraphicsSettings.settings_path.begins_with("user://"), "user profile untouched")

	# --- viewport application ------------------------------------------------------
	var vp := SubViewport.new()
	root.add_child(vp)
	GraphicsSettings.apply_to_viewport(vp, {"quality": 3, "render_scale": 0.5})
	check(vp.msaa_3d == Viewport.MSAA_8X and is_equal_approx(vp.scaling_3d_scale, 0.5) and not vp.use_taa, "Ultra + 50 %: MSAA 8x, 3D scale 0.5")
	GraphicsSettings.apply_to_viewport(vp, {"quality": 3, "resolution": Vector2i(3840, 2160)})
	check(vp.msaa_3d == Viewport.MSAA_4X, "Ultra in 4K: MSAA 4x, the memory of the card is limited")
	GraphicsSettings.apply_to_viewport(vp, {"quality": 3, "resolution": Vector2i(2560, 1440)})
	check(vp.msaa_3d == Viewport.MSAA_8X, "Ultra in 1440p: MSAA 8x")
	check(vp.anisotropic_filtering_level == Viewport.ANISOTROPY_16X, "Ultra: 16x anisotropy")
	GraphicsSettings.apply_to_viewport(vp, {"quality": 0})
	check(vp.msaa_3d == Viewport.MSAA_DISABLED and vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA, "Niedrig: FXAA instead of MSAA")
	var report: Dictionary = GraphicsSettings.apply_to_window(root, s)
	check(report.has("msaa"), "apply_to_window works (headless skips the window itself)")

	# --- native-resolution splitscreen views -------------------------------------
	var container := SubViewportContainer.new()
	var view := SubViewport.new()
	root.add_child(container)
	container.add_child(view)
	ViewScaler.fit(container, view, Rect2(0, 540, 1920, 540), 2.0)
	check(view.size == Vector2i(3840, 1080), "4K window: half view renders 3840x1080 pixels")
	check(view.size_2d_override == Vector2i(1920, 540), "HUD keeps the 1080p layout")
	check(container.get_global_rect().size.is_equal_approx(Vector2(1920, 540)) and container.position == Vector2(0, 540), "container covers its logical rectangle")
	ViewScaler.fit(container, view, Rect2(0, 0, 1920, 540), 1.0)
	check(container.stretch and container.scale == Vector2.ONE, "1080p window: original stretch path")
	container.queue_free()

	# --- options screen: keyboard and pad --------------------------------------
	GraphicsSettings.save_settings(GraphicsSettings.defaults())
	var ui: Control = OptionsScene.instantiate()
	ui.apply_to_window = false
	ui.leave_on_back = false
	root.add_child(ui)
	await process_frame
	check(ui.visible_labels().size() == 11 and ui.visible_labels()[0].begins_with("Auflösung"), "eleven rows (Spielversion since 26.12., Realistische Antriebe since 18.11., Lautstärke/Musik since 22.11.2026), first is Auflösung")
	_key(ui, KEY_RIGHT)
	check(ui.settings.resolution == Vector2i(2560, 1440), "keyboard right: next resolution")
	_pad(ui, JOY_BUTTON_DPAD_DOWN)
	_pad(ui, JOY_BUTTON_A)
	check(ui.settings.fullscreen == true, "pad D-pad down + A toggles fullscreen")
	_pad(ui, JOY_BUTTON_DPAD_DOWN)
	_pad(ui, JOY_BUTTON_DPAD_LEFT)
	check(is_equal_approx(ui.settings.render_scale, 0.85), "pad left lowers render scale")
	_key(ui, KEY_DOWN)
	_key(ui, KEY_RIGHT)
	check(ui.settings.quality == 3, "quality up to Ultra")
	_key(ui, KEY_DOWN)
	_key(ui, KEY_RIGHT)
	check(ui.settings.style == 0 and ui.row_text(ui.selected).contains("Classic"), "the version switches to Classic")
	_key(ui, KEY_DOWN)
	_key(ui, KEY_ENTER)
	check(ui.settings.vsync == false, "Enter toggles VSync")
	_key(ui, KEY_DOWN)
	_key(ui, KEY_LEFT)
	check(ui.settings.master_volume == 7 and AudioServer.get_bus_volume_db(0) < -2.0, "left lowers the master volume and the Master bus")
	_key(ui, KEY_DOWN)
	_key(ui, KEY_LEFT)
	_key(ui, KEY_LEFT)
	var music_bus: int = AudioServer.get_bus_index("Music")
	check(ui.settings.music_volume == 6 and music_bus >= 0 and absf(AudioServer.get_bus_volume_db(music_bus) + AudioServer.get_bus_volume_db(0) - linear_to_db(0.6)) < 0.01, "music row sets the music alone, whatever the effects stand at")
	_key(ui, KEY_DOWN)
	_key(ui, KEY_ENTER)
	check(ui.settings.realistic_drive == true, "Enter toggles Realistische Antriebe")
	_key(ui, KEY_DOWN)
	_pad(ui, JOY_BUTTON_A)
	check(ui.last_action.get("kind") == "apply" and ui.last_action.get("saved") == true, "Übernehmen saves")
	var stored: Dictionary = GraphicsSettings.load_settings()
	check(stored.resolution == Vector2i(2560, 1440) and stored.fullscreen and stored.quality == 3 and stored.style == 0 and not stored.vsync, "stored values match the screen")
	_pad(ui, JOY_BUTTON_B)
	check(ui.last_action.get("kind") == "back", "pad B goes back")
	_key(ui, KEY_UP)
	check(ui.selected == 8, "keyboard up moves the selection (one row more since 26.12.2026)")
	var audio: Dictionary = load("res://shared/audio_settings.gd").load_settings()
	check(audio.master == 7 and audio.music == 6, "Übernehmen stores the volumes")
	load("res://shared/audio_settings.gd").save_settings({"master": 8, "music": 8})
	check(load("res://progression/drivetrain.gd").enabled(), "Übernehmen stores Realistische Antriebe")
	load("res://progression/drivetrain.gd").set_enabled(false)
	ui.queue_free()

	DirAccess.remove_absolute(path)
	print("GRAPHICS_OPTIONS_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _key(ui: Control, key: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = key
		ev.physical_keycode = key
		ev.pressed = pressed
		ui._unhandled_input(ev)


func _pad(ui: Control, button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = 0
		ev.button_index = button
		ev.pressed = pressed
		ui._unhandled_input(ev)


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + label)
		print("FAIL: " + label)
