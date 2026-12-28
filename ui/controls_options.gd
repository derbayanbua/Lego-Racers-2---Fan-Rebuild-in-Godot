# Controls per player (original menus 0x10..0x12: Choose Buttons, Vibration)
# plus the player's name. Rows and key exchange are rebuild; the texts are the
# original strings. Every change is stored at once.
extends Control

const PlayerSettings = preload("res://shared/player_settings.gd")
const NameEntry = preload("res://ui/name_entry.gd")
const Assets = preload("res://ui/original_menu_assets.gd")
const GraphicsOptions = preload("res://ui/graphics_options.gd")
const RETURN_SCENE: String = "res://ui/original_menu.tscn"
const ACTION_KEYS := {"forward": "ACCELERATE", "back": "REVERSE", "left": "LEFT", "right": "RIGHT", "brake": "BRAKE",
	"turbo": "BRICK_BOOST", "fire": "FIRE_WEAPON", "drop": "LOOK_BEHIND"}

@export var leave_on_back: bool = true

var player: int = 0
var selected: int = 0
var rows: Array = [] # {kind, action}
var waiting: bool = false
var name_entry: Control
var _labels: Array[Label] = []
var _status: Label
var _assets = Assets.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GraphicsOptions._bind_pad_buttons()
	_assets.load_strings("ger")
	rows = [{"kind": "player"}, {"kind": "name"}]
	for action: String in PlayerSettings.ACTIONS:
		rows.append({"kind": "key", "action": action})
	for action: String in PlayerSettings.PAD_ACTIONS:
		rows.append({"kind": "button", "action": action})
	rows.append_array([{"kind": "vibration"}, {"kind": "reset"}, {"kind": "back"}])
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.08, 0.16)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(900, 0)
	center.add_child(box)
	_label(box, _assets.text("CONTROLS"), 48)
	for i: int in range(rows.size()):
		var label: Label = _label(box, "", 28)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.mouse_filter = Control.MOUSE_FILTER_STOP
		label.gui_input.connect(_on_row_input.bind(i))
		_labels.append(label)
	_status = _label(box, "", 24)
	_label(box, "↑/↓ Auswahl   ←/→ ändern   Enter/A neu belegen   Esc/B zurück", 22)
	_render()


func _label(box: Control, text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	box.add_child(label)
	return label


func row_text(index: int) -> String:
	var row: Dictionary = rows[index]
	var p: Dictionary = PlayerSettings.of(player)
	match row.kind:
		"player":
			return "Spieler:  ◀ %d ▶" % (player + 1)
		"name":
			return "Name:  %s" % p.name
		"key", "button":
			var title: String = _assets.text(ACTION_KEYS[row.action])
			var value: String = PlayerSettings.key_name(p.keys[row.action]) if row.kind == "key" else PlayerSettings.button_name(p.pad[row.action])
			return "%s – %s:  %s" % [_assets.text("KEYBOARD" if row.kind == "key" else "CONTROLLER"), title, "..." if waiting and index == selected else value]
		"vibration":
			return "%s:  ◀ %d ▶" % [_assets.text("RUMBLE"), p.vibration]
		"reset":
			return "Standard wiederherstellen"
	return _assets.text("EXIT")


func _render() -> void:
	for i: int in range(_labels.size()):
		_labels[i].text = ("▶ " if i == selected else "   ") + row_text(i)
		_labels[i].modulate = Color(1, 0.85, 0.2) if i == selected else Color.WHITE


func move(step: int) -> void:
	selected = posmod(selected + step, rows.size())
	_status.text = ""
	_render()


func change(step: int) -> void:
	if rows[selected].kind == "player":
		player = posmod(player + step, PlayerSettings.DEFAULT_KEYS.size())
	elif rows[selected].kind == "vibration":
		var p: Dictionary = PlayerSettings.of(player)
		p.vibration = clampi(p.vibration + step, 0, PlayerSettings.VIBRATION_STEPS)
		_store()
	_render()


func confirm() -> void:
	match rows[selected].kind:
		"player":
			change(1)
		"name":
			name_entry = NameEntry.open(self, _assets.text("ENTERNAME"), PlayerSettings.of(player).name)
			name_entry.done.connect(func(text: String):
				PlayerSettings.of(player).name = PlayerSettings.clean_name(text, player)
				_store()
				_render())
		"key", "button":
			waiting = true
			_status.text = "Neue Taste drücken (Esc bricht ab)"
			_render()
		"reset":
			PlayerSettings.reset_controls(player)
			_store()
			_render()
		"back":
			back()


func back() -> void:
	if leave_on_back:
		get_tree().change_scene_to_file.call_deferred(RETURN_SCENE)


func _store() -> void:
	_status.text = "" if PlayerSettings.save() == OK else "Speichern fehlgeschlagen."


# While waiting, the next key or button becomes the new one.
func _input(event: InputEvent) -> void:
	if not waiting or not (event is InputEventKey or event is InputEventJoypadButton):
		return
	get_viewport().set_input_as_handled()
	if not event.pressed or event.is_echo():
		return
	var row: Dictionary = rows[selected]
	var bound: bool = false
	if event is InputEventKey and event.physical_keycode == KEY_ESCAPE:
		_status.text = ""
		waiting = false
	elif row.kind == "key" and event is InputEventKey:
		bound = PlayerSettings.bind_key(player, row.action, event.physical_keycode)
	elif row.kind == "button" and event is InputEventJoypadButton:
		bound = PlayerSettings.bind_button(player, row.action, event.button_index)
	else:
		return
	if bound:
		waiting = false
		_store()
	elif waiting:
		_status.text = "Diese Taste ist fest vergeben. Bitte eine andere drücken."
	_render()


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
	if event is InputEventMouseMotion and index != selected and not waiting:
		selected = index
		_render()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not waiting:
		selected = index
		_render()
		confirm()