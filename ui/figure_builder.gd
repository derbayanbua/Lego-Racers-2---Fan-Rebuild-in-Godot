# Figure builder (original: opened by 0x429730, class at 0x4644D0/0x464240).
#
# Decoded: stages face, head piece, torso, legs, confirm (0x544B98) with eight
# choices each and tick/cross at the end (0x544BF4); left/right choose, X takes
# the choice, T goes one stage back (0x4615A0); a part appears when its stage is
# reached, until then the figure wears DEFAULT / DEFAULT GREY; the cursor starts
# on the stored choice; animations CB_* after each choice, legs at speed 0.66
# (0x465240); the cross starts over; after the tick it closes in 5 s or on a key;
# camera (-0.8, 1.3, 2.4) towards (0, 0.5, 0) (0x464CCE).
# [A] layout, cursor running round at the ends, 47.5 (0x464D1B) as vertical view
# angle, light, mouse (click picks, second click takes), one player after the
# other, leaving with T on the first stage.
extends Control

signal done

const Assets = preload("res://ui/original_menu_assets.gd")
const PlayerFigure = preload("res://shared/player_figure.gd")
const PlayerSettings = preload("res://shared/player_settings.gd")
const FE := "GAME DATA/FRONTEND/"
# [text, hint, place in the stored figure, animation, its speed]
const STAGES := [["NPC_PV_FACE", "CHB_SM_FACE", 1, "cb_head", 1.0], ["NPC_PV_HAT", "CHB_SM_HAT", 0, "cb_hat", 1.0],
	["NPC_PV_BODY", "CHB_SM_BODY", 2, "cb_torso", 1.0], ["NPC_PV_LEGS", "CHB_SM_LEGS", 3, "cb_legs", 0.66]]
const CONFIRM := 4
const FINISHED := 5
const UNDRESSED := ["DEFAULT", "GENERIC MALE", "DEFAULT GREY", "DEFAULT GREY"]
const CLOSE_AFTER := 5.0 # 0x530930

var player: int = 0
var players: int = 1
var stage: int = 0
var cursor: int = 0
var figure: Array = []
var actor
var icons: Array = []
var assets = Assets.new()
var _strip: HBoxContainer
var box := preload("res://ui/talk_box.gd").new()
var _hint: Label
var _reached: int = 0
var _close: float = 0.0


# Players first .. count - 1, one after the other.
static func open(parent: Control, first: int, count: int) -> Control:
	var builder = new()
	builder.player = first
	builder.players = count
	parent.add_child(builder)
	return builder


func _ready() -> void:
	name = "FigureBuilder"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	assets.load_strings("ger")
	figure = PlayerSettings.of(player).figure.duplicate()
	var back := TextureRect.new()
	back.texture = assets.texture(FE + "BACKGROUND/PC/BACKBLUE1.MIP")
	back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_top = 130 # the background carries the logo
	column.offset_left = 120
	column.offset_right = -120
	column.anchor_bottom = box.FIGURE.position.y # below it Sparky speaks
	column.offset_bottom = -10
	column.add_theme_constant_override("separation", 14)
	add_child(column)
	column.add_child(_label(40, Color.WHITE))
	column.get_child(0).text = "%s  -  %s" % [assets.text("BDR_TTL_CH1"), PlayerSettings.of(player).name]
	column.add_child(_preview())
	_strip = HBoxContainer.new()
	_strip.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(_strip)
	_hint = _label(24, Color.WHITE)
	column.add_child(_hint)
	box.place = box.FIGURE
	add_child(box)
	_enter(0)


func _exit_tree() -> void:
	PlayerFigure.FilmActor.release()


func _label(font_size: int, colour: Color) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", colour)
	label.add_theme_color_override("font_outline_color", Color("101010"))
	label.add_theme_constant_override("outline_size", 6)
	return label


func _preview() -> Control:
	var frame := SubViewportContainer.new()
	frame.stretch = true
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var view := SubViewport.new()
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	frame.add_child(view)
	var camera := Camera3D.new()
	camera.fov = 47.5
	var eye := Vector3(-0.8, 1.3, -2.4)
	camera.transform = Transform3D(Basis.looking_at(Vector3(0.0, 0.5, 0.0) - eye), eye)
	view.add_child(camera)
	var sun := DirectionalLight3D.new()
	sun.basis = Basis.looking_at(Vector3(2.0, -4.0, 3.0))
	view.add_child(sun)
	preload("res://shared/world_light.gd").set_menu()
	var surroundings := WorldEnvironment.new()
	surroundings.environment = Environment.new()
	surroundings.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	surroundings.environment.ambient_light_color = Color.WHITE
	surroundings.environment.ambient_light_energy = 0.6
	view.add_child(surroundings)
	preload("res://shared/world_look.gd").dress(surroundings.environment, sun, Color.WHITE, Color.WHITE)
	surroundings.environment.fog_enabled = false
	actor = PlayerFigure.FilmActor.new()
	view.add_child(actor)
	actor.build("PLAYER", "PLAYER", "cb_idle", UNDRESSED)
	return frame


func _enter(next: int) -> void:
	stage = next
	_reached = maxi(_reached, stage)
	for icon: Button in icons:
		icon.queue_free()
	icons = []
	var pictures: Array = []
	if stage < CONFIRM:
		pictures = PlayerFigure.PARTS[STAGES[stage][2]].map(func(p): return "BODY PARTS/" + p[0])
		box.say("SPARKY", _say(STAGES[stage][0]))
		_hint.text = _say(STAGES[stage][1])
	elif stage == CONFIRM:
		pictures = ["CH BUILDER BITS/TICK", "CH BUILDER BITS/CROSS2"]
		box.say("SPARKY", _say("NPC_PV_CNF"))
	else:
		box.say("SPARKY", _say("NPC_PV_FIN"))
		_hint.text = ""
	for i: int in range(pictures.size()):
		var icon := Button.new()
		icon.icon = assets.texture(FE + pictures[i] + ".MIP")
		icon.expand_icon = true
		icon.custom_minimum_size = Vector2(110, 110)
		icon.focus_mode = Control.FOCUS_NONE
		icon.pressed.connect(func():
			if i == cursor:
				confirm()
			else:
				move(i - cursor))
		_strip.add_child(icon)
		icons.append(icon)
	cursor = figure[STAGES[stage][2]] if stage < CONFIRM else 0
	move(0)


# Original texts: XXX is the player's name, ~~X and ~~T the buttons.
func _say(key: String) -> String:
	return assets.text(key).replace("XXX", PlayerSettings.of(player).name).replace("~~X", assets.text("BUTT_SELECT")).replace("~~T", assets.text("BUTT_CANCEL"))


func move(step: int) -> void:
	if stage == FINISHED:
		return
	cursor = posmod(cursor + step, icons.size())
	for i: int in range(icons.size()):
		icons[i].modulate = Color.WHITE if i == cursor else Color(0.55, 0.55, 0.6)
		var style := StyleBoxFlat.new()
		style.bg_color = Color("c8261e") if i == cursor else Color("1d4fb4")
		style.set_corner_radius_all(12)
		for state: String in ["normal", "hover", "pressed"]:
			icons[i].add_theme_stylebox_override(state, style)
	if stage == CONFIRM:
		_hint.text = _say("CHB_SM_FIN" if cursor == 0 else "CHB_SM_CHNG")
		return
	figure[STAGES[stage][2]] = cursor
	var clothes: Array = PlayerFigure.clothes(figure)
	for i: int in range(_reached + 1, STAGES.size()):
		clothes[STAGES[i][2]] = UNDRESSED[STAGES[i][2]]
	actor.dress(clothes)


func confirm() -> void:
	if stage < CONFIRM:
		actor.animate(STAGES[stage][3], 0.0, STAGES[stage][4])
		_enter(stage + 1)
	elif stage == FINISHED:
		close()
	elif cursor == 1:
		_enter(0)
	else:
		PlayerSettings.of(player).figure = figure
		PlayerSettings.save()
		actor.animate("cb_finished", 0.0, 1.0)
		_close = CLOSE_AFTER
		_enter(FINISHED)


func back() -> void:
	if stage == 0:
		queue_free()
		done.emit()
	elif stage == FINISHED:
		close()
	else:
		_enter(stage - 1)


func close() -> void:
	if is_queued_for_deletion():
		return
	queue_free()
	if player + 1 < players:
		open(get_parent(), player + 1, players)
	else:
		done.emit()


func _process(delta: float) -> void:
	actor.advance(delta)
	if stage == FINISHED:
		_close -= delta
		if _close <= 0.0:
			close()


func _input(event: InputEvent) -> void:
	if event is InputEventMouse or event is InputEventJoypadMotion or is_queued_for_deletion():
		return
	get_viewport().set_input_as_handled()
	if event.is_action_pressed("ui_accept"):
		confirm()
	elif event.is_action_pressed("ui_cancel"):
		back()
	elif event.is_action_pressed("ui_left", true):
		move(-1)
	elif event.is_action_pressed("ui_right", true):
		move(1)
