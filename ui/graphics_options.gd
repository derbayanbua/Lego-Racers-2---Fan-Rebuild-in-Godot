# Graphics options screen (Rebuild feature, reached via OPTIONEN > Grafik).
# Keyboard: up/down choose a row, left/right change the value, Enter applies,
# Esc goes back. Xbox pad: D-pad/left stick the same, A = confirm, B = back.
# Layout is authored for 1920x1080; project stretch mode canvas_items scales
# it 1:1 to 4K.
extends Control

const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const RETURN_SCENE: String = "res://ui/original_menu.tscn"
const ROWS: Array[String] = ["resolution", "fullscreen", "render_scale", "quality", "style", "vsync", "master_volume", "music_volume", "realistic_drive", "apply", "back"]
const Drivetrain = preload("res://progression/drivetrain.gd")
const Audio = preload("res://shared/audio_settings.gd")
const ROW_TITLES: Dictionary = {
	"resolution": "Auflösung", "fullscreen": "Vollbild", "render_scale": "Renderskala (3D)",
	"quality": "Qualität", "style": "Spielversion", "vsync": "VSync", "master_volume": "Lautstärke", "music_volume": "Musik", "realistic_drive": "Realistische Antriebe", "apply": "Übernehmen", "back": "Zurück",
}

# Tests switch these off: no window changes, no scene change.
@export var apply_to_window: bool = true
@export var leave_on_back: bool = true

var settings: Dictionary = {}
var selected: int = 0
var last_action: Dictionary = {}
var _labels: Array[Label] = []
var _status: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	focus_mode = Control.FOCUS_ALL
	_bind_pad_buttons()
	settings = GraphicsSettings.current().duplicate()
	settings.realistic_drive = Drivetrain.enabled()
	var audio: Dictionary = Audio.load_settings()
	settings.master_volume = audio.master
	settings.music_volume = audio.music
	_build()
	_render()
	grab_focus.call_deferred()


static func _bind_pad_buttons() -> void:
	for pair in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var has: bool = false
		for ev in InputMap.action_get_events(pair[0]):
			if ev is InputEventJoypadButton and ev.button_index == pair[1]:
				has = true
		if not has:
			var ev := InputEventJoypadButton.new()
			ev.device = -1
			ev.button_index = pair[1]
			InputMap.action_add_event(pair[0], ev)


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.08, 0.16)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.custom_minimum_size = Vector2(900, 0)
	box.position = Vector2(-450, -330)
	box.add_theme_constant_override("separation", 14)
	add_child(box)
	var title := Label.new()
	title.text = "Optionen"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 56)
	box.add_child(title)
	for row: String in ROWS:
		var label := Label.new()
		label.add_theme_font_size_override("font_size", 36)
		label.mouse_filter = Control.MOUSE_FILTER_STOP
		label.gui_input.connect(_on_row_input.bind(_labels.size()))
		box.add_child(label)
		_labels.append(label)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 26)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_status)
	var hint := Label.new()
	hint.text = "↑/↓ Auswahl   ←/→ ändern   Enter/A übernehmen   Esc/B zurück"
	hint.add_theme_font_size_override("font_size", 24)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)


func row_text(index: int) -> String:
	var row: String = ROWS[index]
	var d: Dictionary = GraphicsSettings.describe(settings)
	d["master_volume"] = Audio.describe(int(settings.get("master_volume", 8)))
	d["music_volume"] = Audio.describe(int(settings.get("music_volume", 8)))
	d["realistic_drive"] = "An" if settings.get("realistic_drive", false) else "Aus"
	if d.has(row):
		return "%s:  ◀ %s ▶" % [ROW_TITLES[row], d[row]]
	return ROW_TITLES[row]


func visible_labels() -> Array[String]:
	var out: Array[String] = []
	for i: int in range(ROWS.size()):
		out.append(row_text(i))
	return out


func _render() -> void:
	for i: int in range(_labels.size()):
		_labels[i].text = ("▶ " if i == selected else "   ") + row_text(i)
		_labels[i].modulate = Color(1, 0.85, 0.2) if i == selected else Color.WHITE


func move(direction: int) -> int:
	selected = posmod(selected + signi(direction), ROWS.size())
	_render()
	return selected


func change(direction: int) -> Dictionary:
	var step: int = signi(direction)
	match ROWS[selected]:
		"resolution":
			var idx: int = GraphicsSettings.RESOLUTIONS.find(settings.resolution)
			idx = posmod((idx if idx >= 0 else 2) + step, GraphicsSettings.RESOLUTIONS.size())
			settings.resolution = GraphicsSettings.RESOLUTIONS[idx]
		"fullscreen":
			settings.fullscreen = not settings.fullscreen
		"render_scale":
			var scales: Array[float] = GraphicsSettings.RENDER_SCALES
			var cur: int = scales.size() - 1
			for i: int in range(scales.size()):
				if absf(scales[i] - float(settings.render_scale)) < 0.01:
					cur = i
			settings.render_scale = scales[clampi(cur + step, 0, scales.size() - 1)]
		"quality":
			settings.quality = clampi(int(settings.quality) + step, 0, GraphicsSettings.QUALITY_NAMES.size() - 1)
		"style":
			settings.style = posmod(int(settings.style) + step, GraphicsSettings.STYLE_NAMES.size())
		"vsync":
			settings.vsync = not settings.vsync
		"master_volume", "music_volume":
			var key: String = ROWS[selected]
			settings[key] = clampi(int(settings.get(key, 8)) + step, 0, Audio.STEPS)
			Audio.apply({"master": settings.get("master_volume", 8), "music": settings.get("music_volume", 8)})
		"realistic_drive":
			settings.realistic_drive = not bool(settings.get("realistic_drive", false))
	_render()
	return settings


func confirm() -> Dictionary:
	match ROWS[selected]:
		"apply":
			return apply()
		"back":
			return back()
		_:
			change(1)
			last_action = {"kind": "change", "row": ROWS[selected]}
	return last_action


func apply() -> Dictionary:
	var err: Error = GraphicsSettings.save_settings(settings)
	if err == OK:
		err = Drivetrain.set_enabled(bool(settings.get("realistic_drive", false)))
	if err == OK:
		var audio := {"master": settings.get("master_volume", 8), "music": settings.get("music_volume", 8)}
		err = Audio.save_settings(audio)
		Audio.apply(audio)
	var report: Dictionary = {}
	if apply_to_window:
		report = GraphicsSettings.apply_to_window(get_tree().root, settings)
	_status.text = "Gespeichert." if err == OK else "Speichern fehlgeschlagen (%d)." % err
	last_action = {"kind": "apply", "saved": err == OK, "report": report}
	return last_action


func back() -> Dictionary:
	last_action = {"kind": "back"}
	if leave_on_back:
		_leave.call_deferred()
	return last_action


func _leave() -> void:
	get_tree().change_scene_to_file(RETURN_SCENE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_up"):
		move(-1)
	elif event.is_action_pressed("ui_down"):
		move(1)
	elif event.is_action_pressed("ui_left"):
		change(-1)
	elif event.is_action_pressed("ui_right"):
		change(1)
	elif event.is_action_pressed("ui_accept"):
		confirm()
	elif event.is_action_pressed("ui_cancel"):
		back()
	else:
		return
	get_viewport().set_input_as_handled()


func _on_row_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseMotion and index != selected:
		selected = index
		_render()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		selected = index
		_render()
		confirm()
