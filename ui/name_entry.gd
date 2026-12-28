# Name entry (original menu 0x1f ENTERNAME). Keyboard: type, Backspace, Enter,
# Esc. Pad and arrow keys: up/down change the last letter, right adds one, left
# deletes one, A/B confirm/cancel. Rebuild layout.
extends Control

signal done(text: String)
signal cancelled

const PlayerSettings = preload("res://shared/player_settings.gd")
const LETTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÜ0123456789-"

var text: String = ""
var letters: String = LETTERS # what up and down offer
var longest: int = PlayerSettings.MAX_NAME
var _label: Label


static func open(parent: Control, heading: String, start: String, offered: String = LETTERS, length: int = PlayerSettings.MAX_NAME) -> Control:
	var entry = new()
	entry.letters = offered
	entry.longest = length
	entry.text = start
	entry.name = "NameEntry"
	entry.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var back := ColorRect.new()
	back.color = Color(0.03, 0.06, 0.15, 0.95)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	entry.add_child(back)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 30)
	entry.add_child(box)
	for row: Array in [[heading, 48], ["", 64], ["Tippen oder ↑/↓ Buchstabe, → weiter, ← löschen     Enter/A fertig     Esc/B zurück", 24]]:
		var label := Label.new()
		label.text = row[0]
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", row[1])
		box.add_child(label)
	entry._label = box.get_child(1)
	entry._label.modulate = Color(1, 0.85, 0.2)
	entry._show()
	parent.add_child(entry)
	return entry


func _show() -> void:
	_label.text = text + "_"


func confirm() -> void:
	queue_free()
	done.emit(text)


func cancel() -> void:
	queue_free()
	cancelled.emit()


func add(letter: String) -> void:
	if text.length() < longest:
		text += letter
	_show()


func remove() -> void:
	text = text.left(-1)
	_show()


func change(step: int) -> void:
	var at: int = letters.find(text.right(1).to_upper()) if not text.is_empty() else -step
	text = text.left(-1) + letters[posmod(at + step, letters.length())]
	_show()


func _input(event: InputEvent) -> void:
	if event is InputEventMouse or event is InputEventJoypadMotion or is_queued_for_deletion():
		return
	get_viewport().set_input_as_handled()
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_BACKSPACE:
			remove()
			return
		if event.unicode >= 32:
			add(char(event.unicode))
			return
	if event.is_action_pressed("ui_accept"):
		confirm()
	elif event.is_action_pressed("ui_cancel"):
		cancel()
	elif event.is_action_pressed("ui_up", true):
		change(1)
	elif event.is_action_pressed("ui_down", true):
		change(-1)
	elif event.is_action_pressed("ui_right"):
		add(letters[0])
	elif event.is_action_pressed("ui_left"):
		remove()