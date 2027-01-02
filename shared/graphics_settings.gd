# Graphics options for Full HD / 4K play (Rebuild feature, no original
# counterpart: the original PC options are not reconstructed here).
#
# Stored as a ConfigFile under user://settings/graphics.cfg. Tests must set
# settings_path to an isolated work/ path before load/save so the user profile
# is never touched.
#
# Renderer is Forward+; cards without Vulkan/Direct3D 12 fall back to GL
# Compatibility, where 3D scaling is bilinear and SMAA does not exist.
extends RefCounted

const DEFAULT_PATH: String = "user://settings/graphics.cfg"
const SECTION: String = "graphics"

const QUALITY_NAMES: Array[String] = ["Niedrig", "Mittel", "Hoch", "Ultra"]
const QUALITY_LOW: int = 0
const QUALITY_MEDIUM: int = 1
const QUALITY_HIGH: int = 2
const QUALITY_ULTRA: int = 3

# Classic = as close to the original as it gets; Modified = with the improvements
# of this rebuild: look (shared/world_look.gd), parts, weight, drivetrains and
# more bricks for own cars, computer opponents in splitscreen.
const STYLE_NAMES: Array[String] = ["Classic", "Modified"]

const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(2560, 1440), Vector2i(3200, 1800), Vector2i(3840, 2160),
]
const RENDER_SCALES: Array[float] = [0.5, 0.67, 0.75, 0.85, 1.0]

# Per tier. view_distance scales camera far planes that opt in; scenery_range
# is the visibility_range_end of the scenery chunks (0 = unlimited, i.e. the
# unchanged look). "Hoch" is the reference look the game had before.
const PROFILES: Array[Dictionary] = [
	{"msaa": Viewport.MSAA_DISABLED, "fxaa": true, "anisotropy": 1, "shadow_atlas": 1024, "shadows": false, "view_distance": 0.7, "scenery_range": 450.0, "lod_threshold": 4.0},
	{"msaa": Viewport.MSAA_2X, "fxaa": true, "anisotropy": 2, "shadow_atlas": 2048, "shadows": true, "view_distance": 0.85, "scenery_range": 750.0, "lod_threshold": 2.0},
	{"msaa": Viewport.MSAA_4X, "fxaa": false, "anisotropy": 3, "shadow_atlas": 4096, "shadows": true, "view_distance": 1.0, "scenery_range": 0.0, "lod_threshold": 1.0},
	{"msaa": Viewport.MSAA_8X, "fxaa": false, "anisotropy": 4, "shadow_atlas": 8192, "shadows": true, "view_distance": 1.25, "scenery_range": 0.0, "lod_threshold": 0.5},
]

static var settings_path: String = DEFAULT_PATH
static var _cached: Dictionary = {}


static func defaults() -> Dictionary:
	return {"fullscreen": false, "resolution": Vector2i(1920, 1080), "render_scale": 1.0,
		"quality": QUALITY_HIGH, "vsync": true, "style": 1, "language": "", "catch_up": true}


static func sanitize(raw: Dictionary) -> Dictionary:
	var s: Dictionary = defaults()
	s.fullscreen = bool(raw.get("fullscreen", s.fullscreen))
	s.vsync = bool(raw.get("vsync", s.vsync))
	s.catch_up = bool(raw.get("catch_up", s.catch_up)) # a game option of the original (profile +0xA4)
	s.quality = clampi(int(raw.get("quality", s.quality)), QUALITY_LOW, QUALITY_ULTRA)
	s.style = clampi(int(raw.get("style", s.style)), 0, 1)
	s.language = str(raw.get("language", "")) if load("res://shared/language.gd").ALL.has(raw.get("language", "")) else "" # "" = the computer's
	var scale: float = float(raw.get("render_scale", s.render_scale))
	s.render_scale = clampf(scale, 0.5, 1.0) if is_finite(scale) else 1.0
	var res: Variant = raw.get("resolution", s.resolution)
	if res is Vector2i and res.x >= 640 and res.y >= 360 and res.x <= 7680 and res.y <= 4320:
		s.resolution = res
	return s


static func load_settings(path: String = "") -> Dictionary:
	var file_path: String = path if not path.is_empty() else settings_path
	var cfg := ConfigFile.new()
	var raw: Dictionary = {}
	if cfg.load(file_path) == OK:
		for key: String in defaults().keys():
			if cfg.has_section_key(SECTION, key):
				raw[key] = cfg.get_value(SECTION, key)
	return sanitize(raw)


static func save_settings(s: Dictionary, path: String = "") -> Error:
	var file_path: String = path if not path.is_empty() else settings_path
	var dir: String = file_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		var made: Error = DirAccess.make_dir_recursive_absolute(dir)
		if made != OK:
			return made
	var clean: Dictionary = sanitize(s)
	var cfg := ConfigFile.new()
	for key: String in clean.keys():
		cfg.set_value(SECTION, key, clean[key])
	var err: Error = cfg.save(file_path)
	if err == OK:
		_cached = clean
	return err


# Settings of this session (loaded once, updated by save/apply).
static func current() -> Dictionary:
	if _cached.is_empty():
		_cached = load_settings()
	return _cached


static func profile(s: Dictionary = {}) -> Dictionary:
	var source: Dictionary = s if not s.is_empty() else current()
	return PROFILES[clampi(int(source.get("quality", QUALITY_HIGH)), 0, PROFILES.size() - 1)]


# Takes effect with the next world that is loaded.
static func improved() -> bool:
	return int(current().get("style", 1)) == 1


static func full_renderer() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"


static func is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


# Window mode/size/vsync plus the root viewport. Returns what was applied.
static func apply_to_window(win: Window, s: Dictionary) -> Dictionary:
	var clean: Dictionary = sanitize(s)
	_cached = clean
	var report: Dictionary = {"window": false}
	if win != null and not is_headless():
		if clean.fullscreen:
			win.mode = Window.MODE_FULLSCREEN
		else:
			if win.mode == Window.MODE_FULLSCREEN or win.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
				win.mode = Window.MODE_WINDOWED
			var screen_size: Vector2i = DisplayServer.screen_get_size(win.current_screen)
			var size: Vector2i = clean.resolution
			if screen_size.x > 0 and screen_size.y > 0:
				size = Vector2i(mini(size.x, screen_size.x), mini(size.y, screen_size.y))
			win.size = size
			win.move_to_center()
		DisplayServer.window_set_vsync_mode(
			DisplayServer.VSYNC_ENABLED if clean.vsync else DisplayServer.VSYNC_DISABLED)
		report.window = true
	if win != null:
		report.merge(apply_to_viewport(win, clean))
	RenderingServer.directional_shadow_atlas_set_size(int(profile(clean).shadow_atlas), true)
	return report


# Per viewport (root window or a splitscreen SubViewport). Each view gets its
# own anti-aliasing and 3D scale, so splitscreen costs scale with view size.
# No TAA or FSR 2: measured against a picture of four times the pixels both are
# three times further off while driving than MSAA with SMAA, and TAA is blurred.
static func apply_to_viewport(vp: Viewport, s: Dictionary) -> Dictionary:
	var clean: Dictionary = sanitize(s)
	var p: Dictionary = profile(clean)
	vp.msaa_3d = int(p.msaa)
	if vp.msaa_3d == Viewport.MSAA_8X and _lines(clean) > 1440.0:
		vp.msaa_3d = Viewport.MSAA_4X # 8 samples at 4K need more than 1 GB on the card
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if bool(p.fxaa) else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	if full_renderer():
		vp.use_debanding = true
		if int(clean.quality) >= QUALITY_MEDIUM:
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
		if float(clean.render_scale) < 1.0:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
	vp.scaling_3d_scale = float(clean.render_scale)
	vp.anisotropic_filtering_level = int(p.anisotropy)
	vp.mesh_lod_threshold = float(p.lod_threshold)
	vp.positional_shadow_atlas_size = int(p.shadow_atlas) / 2
	return {"msaa": vp.msaa_3d, "fxaa": vp.screen_space_aa, "scale": vp.scaling_3d_scale, "anisotropy": vp.anisotropic_filtering_level}


# Height of the picture that is drawn.
static func _lines(s: Dictionary) -> float:
	var height: int = DisplayServer.screen_get_size().y if bool(s.fullscreen) and not is_headless() else int(s.resolution.y)
	return height * float(s.render_scale)


# Terrain shaders (world_terrain.gd, island_terrain_material.gd): Niedrig keeps
# the plain top projection (cheapest); Mittel and up use triplanar slopes. override_terrain_enhanced (-1 = by tier)
# lets screenshot/probe runs compare both looks.
static var override_terrain_enhanced: int = -1


static func apply_to_terrain_material(material: ShaderMaterial, s: Dictionary = {}) -> void:
	var on: bool = int((s if not s.is_empty() else current()).get("quality", QUALITY_HIGH)) >= QUALITY_MEDIUM
	if override_terrain_enhanced >= 0:
		on = override_terrain_enhanced == 1
	material.set_shader_parameter("enhanced", on)


# Shadows of a DirectionalLight3D follow the tier (light energy unchanged).
static func apply_to_light(light: Light3D, s: Dictionary = {}) -> void:
	var p: Dictionary = profile(s)
	light.shadow_enabled = light.shadow_enabled and bool(p.shadows)


static func describe(s: Dictionary) -> Dictionary:
	var clean: Dictionary = sanitize(s)
	return {
		"resolution": "%dx%d" % [clean.resolution.x, clean.resolution.y],
		"fullscreen": "An" if clean.fullscreen else "Aus",
		"render_scale": "%d %%" % roundi(clean.render_scale * 100.0),
		"quality": QUALITY_NAMES[clean.quality],
		"style": STYLE_NAMES[clean.style],
		"vsync": "An" if clean.vsync else "Aus",
	}
