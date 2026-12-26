# Car builder: build an own car from the original bricks, save it under
# user://custom_cars/ and pick it for player 1 / 2 in the race.
#
# Evidence for the controls (original help strings, lego-strings-v1):
#  NPC_PV_BRK3/BRK4 - move the brick with the D-pad (~~UDLR), turn it with
#  L1/R1, confirm with X (PC: Enter = A here), back with T (Esc = B here);
#  L2/R2 step through placed bricks. NPC_PV_CH1 / NPC_PV_FLC1: start from a
#  chassis or from one of the prebuilt cars.
# REBUILD-ANNAHMEN: screen layout, the menu overlay, height stepping on L2/R2
# (the original uses L2/R2 to pick placed bricks; here X removes the brick at
# the cursor instead), Y = next brick, Back = undo, right stick = camera.
# Grid, collision and build volume: see worlds/custom_car_model.gd.
extends Control

signal exit_requested

const Assets = preload("res://ui/original_menu_assets.gd")
const OriginalMenu = preload("res://ui/original_menu.gd")
const CustomModel = preload("res://worlds/custom_car_model.gd")
const CustomCars = preload("res://progression/custom_cars.gd")
const UpgradeRules = preload("res://progression/upgrade_rules.gd")
const UpgradeBlocks = preload("res://worlds/upgrade_blocks.gd")
const CarWeight = preload("res://progression/car_weight.gd")
const MENU_SCENE_PATH := "res://ui/original_menu.tscn"
const MENU_RETURN_META: StringName = &"lr2_menu_return"
const BACKGROUND := "GAME DATA/FRONTEND/BACKGROUND/PC/BACKBLUE1.MIP"
# Rebuild assumption: lowest resting height for a brick bottom on an empty chassis.
const DECK_HEIGHT := 0.8

@export var store_dir: String = CustomCars.DEFAULT_DIR
@export var return_enabled: bool = true
@export var language: String = "ger"

var assets = Assets.new()
var store
var car: Dictionary = {}
var cursor: Vector3 = Vector3(0, DECK_HEIGHT, 0)
var quarter_turns: int = 0
var category: int = 0
var brick_index: int = 0
var menu_open: bool = false
var menu_index: int = 0
var template_index: int = 0
var saved_index: int = 0
var chassis_index: int = 0
var status_text: String = ""
var last_action: Dictionary = {}
var _undo: Array = []
var _cam_yaw: float = 0.7
var _cam_pitch: float = -0.45
var _cam_dist: float = 9.0
var _dragging: bool = false
var _trigger_down: Dictionary = {}

var _viewport: SubViewport
var _camera: Camera3D
var _car_node: Node3D
var _ghost: Node3D
var _ghost_ok_mat: StandardMaterial3D
var _ghost_bad_mat: StandardMaterial3D
var _info: Label
var _status: Label
var box := preload("res://ui/talk_box.gd").new()
var _help: Label
var _bars: Dictionary = {} # kind -> Array[ColorRect] (5 segments)
var _bars_free: Label
var _menu_panel: PanelContainer
var _menu_list: VBoxContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	focus_mode = Control.FOCUS_ALL
	OriginalMenu._bind_pad_buttons()
	if not assets.load_strings(language):
		assets.load_strings("bri")
	store = CustomCars.new(store_dir)
	_build_ui()
	if not CustomModel.is_available():
		status_text = "Steinkatalog oder Modelle fehlen (privater Cache)."
		_render()
		return
	var templates: Array = CustomModel.templates()
	if not templates.is_empty():
		load_template(0)
	else:
		new_car()
	_undo.clear()
	_speak("NPC_PV_BEG", 25.0)
	grab_focus.call_deferred()


# [A] Sparky says what fits this one screen; the lines about the keys of the
# original's stages (0x45FC5A) stay out.
func _speak(key: String, seconds: float) -> void:
	box.say("SPARKY", assets.text(key).replace("XXX", preload("res://shared/player_settings.gd").of(0).name), seconds)


# --- public API (verify suite) ----------------------------------------------

func chassis_list() -> Array:
	return CustomModel.chassis_ids()


func bricks() -> Array:
	return CustomModel.bricks_in(current_category())


func current_category() -> String:
	var cats: Array = CustomModel.categories()
	return str(cats[posmod(category, cats.size())])


func current_brick_id() -> int:
	var list := bricks()
	return -1 if list.is_empty() else int(list[posmod(brick_index, list.size())].id)


func new_car() -> void:
	_push_undo()
	var ids := chassis_list()
	var chassis: int = int(ids[posmod(chassis_index, ids.size())]) if not ids.is_empty() else 0
	car = CustomCars.new_car(_free_name(), chassis)
	_after_change("Neues Auto")


func set_chassis(index: int) -> void:
	var ids := chassis_list()
	if ids.is_empty():
		return
	_push_undo()
	chassis_index = posmod(index, ids.size())
	car.chassis_id = int(ids[chassis_index])
	_after_change("Chassis: " + CustomModel.brick_label(int(car.chassis_id)))


func load_template(index: int) -> void:
	var templates: Array = CustomModel.templates()
	if templates.is_empty():
		return
	_push_undo()
	template_index = posmod(index, templates.size())
	car = (templates[template_index] as Dictionary).duplicate(true)
	car.name = _free_name(str(car.name))
	chassis_index = maxi(0, chassis_list().find(int(car.chassis_id)))
	_after_change("Vorlage: " + str(templates[template_index].name))


func move_cursor(step: Vector3i) -> void:
	cursor.x += step.x * CustomModel.GRID_XZ
	cursor.z += step.z * CustomModel.GRID_XZ
	var volume: AABB = CustomModel.build_volume(int(car.chassis_id))
	cursor.x = clampf(cursor.x, volume.position.x, volume.end.x)
	cursor.z = clampf(cursor.z, volume.position.z, volume.end.z)
	if step.y != 0:
		cursor.y = clampf(cursor.y + step.y * CustomModel.GRID_Y, 0.0, CustomModel.BUILD_TOP)
	else:
		cursor.y = resting_height()
	cursor = CustomModel.snap(cursor)
	_update_ghost()
	_render()


# Lowest grid height at the cursor column where the brick bottom is on or
# above the deck and nothing collides (Rebuild assumption, see DECK_HEIGHT).
func resting_height() -> float:
	var id := current_brick_id()
	var box: AABB = CustomModel.placed_bounds(id, Vector3.ZERO, quarter_turns)
	var y: float = ceilf((DECK_HEIGHT - box.position.y) / CustomModel.GRID_Y) * CustomModel.GRID_Y
	while y <= CustomModel.BUILD_TOP:
		if CustomModel.placement_problem(car, id, Vector3(cursor.x, y, cursor.z), quarter_turns).is_empty():
			return y
		y += CustomModel.GRID_Y
	return cursor.y


func rotate_brick(direction: int) -> void:
	quarter_turns = posmod(quarter_turns + signi(direction), 4)
	_update_ghost()
	_render()


func select_brick(direction: int) -> void:
	brick_index = posmod(brick_index + direction, maxi(1, bricks().size()))
	cursor.y = resting_height()
	_update_ghost()
	_render()


func select_category(direction: int) -> void:
	category = posmod(category + direction, CustomModel.categories().size())
	brick_index = 0
	cursor.y = resting_height()
	_update_ghost()
	_render()


func place() -> Dictionary:
	var id := current_brick_id()
	var problem: String = CustomModel.placement_problem(car, id, cursor, quarter_turns)
	if not problem.is_empty():
		status_text = problem
		last_action = {"kind": "place_blocked", "reason": problem}
		_render()
		return last_action
	_push_undo()
	car.bricks.append({"id": id, "position": [cursor.x, cursor.y, cursor.z], "field16": quarter_turns})
	last_action = {"kind": "placed", "id": id}
	_after_change("Gesetzt: " + CustomModel.brick_label(id))
	return last_action


func remove_at_cursor() -> Dictionary:
	# Topmost brick in the cursor column (the original only lets you pick
	# bricks with nothing on top, NPC_PV_BRK3).
	var best := -1
	var best_y := -INF
	for i in car.bricks.size():
		var b: Dictionary = car.bricks[i]
		var box: AABB = CustomModel.placed_bounds(int(b.id), Vector3(b.position[0], b.position[1], b.position[2]), int(b.get("field16", 0)))
		if cursor.x >= box.position.x - 0.01 and cursor.x <= box.end.x + 0.01 and cursor.z >= box.position.z - 0.01 and cursor.z <= box.end.z + 0.01 and box.end.y > best_y:
			best_y = box.end.y
			best = i
	if best < 0:
		status_text = "Kein Stein an dieser Stelle"
		last_action = {"kind": "remove_none"}
		_render()
		return last_action
	_push_undo()
	var removed: Dictionary = car.bricks[best]
	car.bricks.remove_at(best)
	last_action = {"kind": "removed", "id": int(removed.id)}
	_after_change("Entfernt: " + CustomModel.brick_label(int(removed.id)))
	return last_action


func undo() -> bool:
	if _undo.is_empty():
		status_text = "Nichts rückgängig zu machen"
		_render()
		return false
	car = _undo.pop_back()
	chassis_index = maxi(0, chassis_list().find(int(car.chassis_id)))
	_rebuild_preview()
	status_text = "Rückgängig"
	_render()
	return true


func save() -> Error:
	var err: Error = store.save_car(car)
	status_text = assets.text("GAME_SAVED") if err == OK else assets.text("SAVE_FAIL")
	last_action = {"kind": "saved", "error": err, "name": car.name}
	_render()
	return err


func load_saved(car_name: String) -> bool:
	var loaded: Dictionary = store.load_car(car_name)
	if loaded.is_empty():
		status_text = assets.text("LOAD_FAIL")
		_render()
		return false
	_push_undo()
	car = loaded
	chassis_index = maxi(0, chassis_list().find(int(car.chassis_id)))
	_after_change(assets.text("GAME_LOADED"))
	return true


# Saves the car and makes it player's race car; selecting it again clears it.
func use_for_player(player: int) -> String:
	if store.selected_name(player) == str(car.name):
		store.set_selected(player, "")
		status_text = "Spieler %d: vorgebaute Autos" % player
		_render()
		return ""
	if save() != OK:
		return ""
	store.set_selected(player, str(car.name))
	status_text = "Spieler %d fährt %s" % [player, car.name]
	_render()
	return str(car.name)


func back_to_menu() -> void:
	last_action = {"kind": "menu"}
	exit_requested.emit()
	if not return_enabled:
		return
	await get_tree().process_frame
	get_tree().change_scene_to_file(MENU_SCENE_PATH)


func ccd_bytes() -> PackedByteArray:
	return CustomCars.to_ccd(car)


# --- multiplayer upgrades (rebuild deviation, see progression/upgrade_rules.gd) ---

func upgrades() -> Dictionary:
	return UpgradeRules.of(car)


# Steps one kind; refused when it would break min 1 / max 5 / total 7.
func set_upgrade(kind: String, delta: int) -> bool:
	var before: Dictionary = upgrades()
	var after: Dictionary = UpgradeRules.step(before, kind, delta)
	if after == before:
		return false
	_push_undo()
	car["upgrades"] = after
	_after_change("%s Stufe %d" % [UpgradeRules.LABELS[kind], int(after[kind])])
	return true


func _upgrade_label(kind: String) -> String:
	var u: Dictionary = upgrades()
	return "%s (Mehrspieler): < Stufe %d >   frei: %d" % [UpgradeRules.LABELS[kind], int(u[kind]), UpgradeRules.remaining(u)]


# Three upgrade bars (: Schild, Beschleunigung & Tempo (engine,
# original label POWER), Traktion & Handling (tyres, original label GRIP).
const BAR_ROWS := [["shield", "Schild"], ["engine", "Beschleunigung & Tempo"], ["tyres", "Traktion & Handling"]]
const BAR_ON := Color(1.0, 0.80, 0.20)
const BAR_OFF := Color(1, 1, 1, 0.18)
const BAR_LOW := Color(1.0, 0.35, 0.25) # below the middle: worse than the reference car
const BAR_MID := Color(1, 1, 1, 0.45)
const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const CarRating = preload("res://progression/car_rating.gd")


func _build_bars(parent: Control) -> void:
	var box := VBoxContainer.new()
	box.name = "UpgradeBars"
	box.visible = GraphicsSettings.improved()
	parent.add_child(box)
	var head := Label.new()
	head.text = "Mehrspieler-Teile"
	_style(head, 18, Color("ffd34a"))
	box.add_child(head)
	for row in BAR_ROWS:
		var line := HBoxContainer.new()
		line.name = "Bar_%s" % row[0]
		var name_label := Label.new()
		name_label.text = row[1]
		name_label.custom_minimum_size = Vector2(230, 0)
		_style(name_label, 17, Color.WHITE)
		line.add_child(name_label)
		var segs: Array = []
		for i in range(CarRating.SEGMENTS):
			var seg := ColorRect.new()
			seg.custom_minimum_size = Vector2(16, 16)
			seg.color = BAR_OFF
			line.add_child(seg)
			segs.append(seg)
		_bars[row[0]] = segs
		box.add_child(line)
	_bars_free = Label.new()
	_style(_bars_free, 16, Color("dfe8ff"))
	box.add_child(_bars_free)


func _render_bars() -> void:
	if _bars.is_empty() or car.is_empty():
		return
	var u: Dictionary = upgrades()
	var rating: Dictionary = CarRating.bars(car)
	for kind in _bars:
		var segs: Array = _bars[kind]
		var filled: int = int(rating[kind])
		for i in range(segs.size()):
			var on: bool = i < filled
			var col: Color = (BAR_ON if filled >= CarRating.MIDDLE else BAR_LOW) if on else BAR_OFF
			# The middle mark stays visible so the start value is easy to see.
			if not on and i == CarRating.MIDDLE - 1:
				col = BAR_MID
			(segs[i] as ColorRect).color = col
	_bars_free.text = "Teile: Motor %d  Reifen %d  Schild %d   Punkte %d/%d" % [int(u.engine), int(u.tyres), int(u.shield), UpgradeRules.total(u), UpgradeRules.MAX_TOTAL]
	var f: Dictionary = CarRating.factors(car)
	_bars_free.text += "\nGewicht: %.1f  (Steine %.1f + Teile %.0f, Scheiben/Kleinteile 0,5)\nRobustheit %d%%  Beschleunigung %d%%  Tempo %d%%  Handling %d%%" % [CarWeight.total_weight(car), CarWeight.weight(car), CarWeight.part_weight(car), roundi(f.tough * 100.0), roundi(f.accel * 100.0), roundi(f.speed * 100.0), roundi(f.steer * 100.0)]


# For the verify suite: filled segments per kind.
func bar_levels() -> Dictionary:
	var out := {}
	for kind in _bars:
		out[kind] = (_bars[kind] as Array).filter(func(s): return s.color == BAR_ON or s.color == BAR_LOW).size()
	return out


# --- menu overlay -------------------------------------------------------------

func menu_entries() -> Array:
	var ids := chassis_list()
	var templates: Array = CustomModel.templates()
	var saved: Array = store.list_cars()
	var saved_name: String = str(saved[posmod(saved_index, saved.size())]) if not saved.is_empty() else "-"
	var p1: String = store.selected_name(1)
	var p2: String = store.selected_name(2)
	var out: Array = [
		{"id": "close", "label": "Weiterbauen"},
		{"id": "chassis", "label": "Chassis: < %s >" % (CustomModel.brick_label(int(ids[chassis_index])) if not ids.is_empty() else "-")},
		{"id": "category", "label": "Steinart: < %s >" % current_category().to_upper()},
		{"id": "template", "label": "%s: < %s >" % [assets.text("CRB_SM_PBLT").split(":")[0].strip_edges(), str(templates[posmod(template_index, templates.size())].name) if not templates.is_empty() else "-"]},
		{"id": "up_engine", "label": _upgrade_label("engine")},
		{"id": "up_tyres", "label": _upgrade_label("tyres")},
		{"id": "up_shield", "label": _upgrade_label("shield")},
		{"id": "new", "label": "Neues Auto"},
		{"id": "save", "label": "%s (%s)" % [assets.text("SAVE_GAME"), car.get("name", "")]},
		{"id": "load", "label": "Laden: < %s >" % saved_name},
		{"id": "p1", "label": "Für Spieler 1 %s" % ("abwählen" if p1 == str(car.get("name", "")) and not p1.is_empty() else "verwenden")},
		{"id": "p2", "label": "Für Spieler 2 %s" % ("abwählen" if p2 == str(car.get("name", "")) and not p2.is_empty() else "verwenden")},
		{"id": "menu", "label": "Zurück zum Hauptmenü"},
	]
	if not GraphicsSettings.improved(): # Classic has no parts
		out = out.filter(func(entry: Dictionary) -> bool: return not str(entry.id).begins_with("up_"))
	return out


func open_menu(open: bool = true) -> void:
	menu_open = open
	if open:
		menu_index = 0
	_render()


func menu_step(direction: int) -> void:
	var entry: Dictionary = menu_entries()[menu_index]
	match str(entry.id):
		"chassis":
			set_chassis(chassis_index + direction)
		"category":
			select_category(direction)
		"template":
			template_index = posmod(template_index + direction, maxi(1, CustomModel.templates().size()))
		"load":
			saved_index = posmod(saved_index + direction, maxi(1, store.list_cars().size()))
		"up_engine", "up_tyres", "up_shield":
			set_upgrade(str(entry.id).substr(3), direction)
	_render()


func menu_confirm() -> void:
	var entry: Dictionary = menu_entries()[menu_index]
	match str(entry.id):
		"close", "chassis", "category", "up_engine", "up_tyres", "up_shield":
			open_menu(false)
		"template":
			load_template(template_index)
			_speak("NPC_PV_FIN1", 5.0)
			open_menu(false)
		"new":
			new_car()
			open_menu(false)
		"save":
			if save() == OK:
				_speak("NPC_PV_FIN2", 8.0)
		"load":
			var saved: Array = store.list_cars()
			if not saved.is_empty() and load_saved(str(saved[posmod(saved_index, saved.size())])):
				open_menu(false)
		"p1":
			use_for_player(1)
		"p2":
			use_for_player(2)
		"menu":
			back_to_menu()
	_render()


# --- input ----------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if handle(event):
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if visible and handle(event):
		get_viewport().set_input_as_handled()


func handle(event: InputEvent) -> bool:
	if car.is_empty():
		if event.is_action_pressed("ui_cancel"):
			back_to_menu()
			return true
		return false
	if menu_open:
		return _handle_menu(event)
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_X: remove_at_cursor()
			JOY_BUTTON_Y: select_brick(1)
			JOY_BUTTON_LEFT_SHOULDER: rotate_brick(-1)
			JOY_BUTTON_RIGHT_SHOULDER: rotate_brick(1)
			JOY_BUTTON_BACK: undo()
			JOY_BUTTON_START: open_menu(true)
			_: return _handle_actions(event)
		return true
	if event is InputEventJoypadMotion and (event.axis == JOY_AXIS_TRIGGER_LEFT or event.axis == JOY_AXIS_TRIGGER_RIGHT):
		var key := "%d:%d" % [event.device, event.axis]
		var down: bool = event.axis_value > 0.6
		if down and not _trigger_down.get(key, false):
			move_cursor(Vector3i(0, 1 if event.axis == JOY_AXIS_TRIGGER_RIGHT else -1, 0))
		_trigger_down[key] = down
		return true
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_DELETE: remove_at_cursor()
			KEY_Q: rotate_brick(-1)
			KEY_E: rotate_brick(1)
			KEY_PAGEUP: move_cursor(Vector3i(0, 1, 0))
			KEY_PAGEDOWN: move_cursor(Vector3i(0, -1, 0))
			KEY_BACKSPACE: undo()
			KEY_Z:
				if event.ctrl_pressed: undo()
				else: select_category(-1)
			KEY_C: select_category(1)
			KEY_TAB: select_brick(-1 if event.shift_pressed else 1)
			KEY_S:
				if event.ctrl_pressed: save()
				else: return _handle_actions(event)
			_: return _handle_actions(event)
		return true
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_cam_dist = maxf(4.0, _cam_dist - 0.5)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_cam_dist = minf(20.0, _cam_dist + 0.5)
		else:
			return false
		_update_camera()
		return true
	if event is InputEventMouseMotion and _dragging:
		_cam_yaw -= event.relative.x * 0.01
		_cam_pitch = clampf(_cam_pitch - event.relative.y * 0.01, -1.4, 0.2)
		_update_camera()
		return true
	return _handle_actions(event)


# D-pad / arrows move relative to the camera direction so "up" goes away.
func _handle_actions(event: InputEvent) -> bool:
	var dir := Vector2.ZERO
	if event.is_action_pressed("ui_up", true): dir = Vector2(0, -1)
	elif event.is_action_pressed("ui_down", true): dir = Vector2(0, 1)
	elif event.is_action_pressed("ui_left", true): dir = Vector2(-1, 0)
	elif event.is_action_pressed("ui_right", true): dir = Vector2(1, 0)
	elif event.is_action_pressed("ui_accept"):
		place()
		return true
	elif event.is_action_pressed("ui_cancel"):
		open_menu(true)
		return true
	else:
		return false
	move_cursor(_screen_to_grid(dir))
	return true


func _screen_to_grid(dir: Vector2) -> Vector3i:
	# Car space is raw CCD (left-handed); the view shows it in Godot axes
	# (raw x = x, raw z = -z, shared/lh_to_godot.gd).
	var yaw := snappedf(_cam_yaw, PI / 2.0)
	var world := Vector3(dir.x, 0, dir.y).rotated(Vector3.UP, yaw)
	return Vector3i(roundi(world.x), 0, -roundi(world.z))


func _handle_menu(event: InputEvent) -> bool:
	var count: int = menu_entries().size()
	if event.is_action_pressed("ui_down", true):
		menu_index = posmod(menu_index + 1, count)
	elif event.is_action_pressed("ui_up", true):
		menu_index = posmod(menu_index - 1, count)
	elif event.is_action_pressed("ui_left", true):
		menu_step(-1)
	elif event.is_action_pressed("ui_right", true):
		menu_step(1)
	elif event.is_action_pressed("ui_accept"):
		menu_confirm()
	elif event.is_action_pressed("ui_cancel") or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START):
		open_menu(false)
	else:
		return false
	_render()
	return true


func _process(delta: float) -> void:
	if _camera == null:
		return
	var rx: float = 0.0
	var ry: float = 0.0
	for device in Input.get_connected_joypads():
		rx += Input.get_joy_axis(device, JOY_AXIS_RIGHT_X)
		ry += Input.get_joy_axis(device, JOY_AXIS_RIGHT_Y)
	if Input.is_key_pressed(KEY_J): rx -= 1.0
	if Input.is_key_pressed(KEY_L): rx += 1.0
	if Input.is_key_pressed(KEY_I): ry -= 1.0
	if Input.is_key_pressed(KEY_K): ry += 1.0
	if absf(rx) > 0.2 or absf(ry) > 0.2:
		_cam_yaw -= rx * 2.0 * delta
		_cam_pitch = clampf(_cam_pitch - ry * 1.5 * delta, -1.4, 0.2)
		_update_camera()


# --- internals -------------------------------------------------------------------

func _push_undo() -> void:
	if not car.is_empty():
		_undo.append(car.duplicate(true))
		if _undo.size() > 100:
			_undo.pop_front()


func _free_name(base: String = "EIGENES AUTO") -> String:
	var existing: Array = store.list_cars() if store != null else []
	var n := 1
	while existing.has("%s %d" % [base, n]):
		n += 1
	return "%s %d" % [base, n]


func _after_change(message: String) -> void:
	status_text = message
	_rebuild_preview()
	_render()


func _rebuild_preview() -> void:
	if _car_node != null:
		_car_node.queue_free()
		_car_node = null
		_ghost = null
	if _viewport == null:
		return
	_car_node = CustomModel.build(car)
	if _car_node == null:
		return
	_viewport.add_child(_car_node)
	var volume: AABB = CustomModel.build_volume(int(car.chassis_id))
	cursor.x = clampf(cursor.x, volume.position.x, volume.end.x)
	cursor.z = clampf(cursor.z, volume.position.z, volume.end.z)
	_update_ghost()


func _update_ghost() -> void:
	if _car_node == null:
		return
	var body: Node3D = _car_node.get_node_or_null("Body")
	if body == null:
		return
	if _ghost != null:
		_ghost.queue_free()
	_ghost = CustomModel.brick_node(current_brick_id())
	if _ghost == null:
		return
	_ghost.name = "Ghost"
	# Cursor is raw CCD space; the Body node has Godot axes (lh_to_godot.gd).
	CustomModel.OriginalCar.place_brick(_ghost, [cursor.x, cursor.y, cursor.z], quarter_turns)
	var ok: bool = CustomModel.placement_problem(car, current_brick_id(), cursor, quarter_turns).is_empty()
	_apply_overlay(_ghost, _ghost_ok_mat if ok else _ghost_bad_mat)
	body.add_child(_ghost)


func _apply_overlay(node: Node, material: Material) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).material_overlay = material
	for child in node.get_children():
		_apply_overlay(child, material)


func _update_camera() -> void:
	if _camera == null:
		return
	var target := Vector3(0, 1.0, 0)
	var offset := Vector3(0, 0, _cam_dist).rotated(Vector3.RIGHT, _cam_pitch).rotated(Vector3.UP, _cam_yaw)
	_camera.position = target + offset
	_camera.look_at(target, Vector3.UP)


func _build_ui() -> void:
	var base := ColorRect.new()
	base.color = Color("0b2a6b")
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)
	var background := TextureRect.new()
	background.name = "OriginalBackground"
	background.texture = assets.texture(BACKGROUND)
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_SCALE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.modulate = Color(1, 1, 1, 0.55)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 20
	row.offset_top = 20
	row.offset_right = -20
	row.offset_bottom = -20
	row.add_theme_constant_override("separation", 16)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)

	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(380, 0)
	side.add_theme_constant_override("separation", 10)
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(side)
	var title := Label.new()
	title.name = "Title"
	title.text = assets.text("BUILDER")
	_style(title, 40, Color.WHITE)
	side.add_child(title)
	_info = Label.new()
	_info.name = "Info"
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style(_info, 20, Color.WHITE)
	side.add_child(_info)
	_build_bars(side)
	_status = Label.new()
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style(_status, 20, Color("ffd21f"))
	side.add_child(_status)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side.add_child(spacer)
	_help = Label.new()
	_help.name = "Help"
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help.text = "Bewegen: Steuerkreuz / Pfeile\nSetzen: A / Enter   Entfernen: X / Entf\nDrehen: LB RB / Q E   Höhe: LT RT / Bild↑↓\nStein: Y / Tab   Steinart: Z C\nRückgängig: Back / Rücktaste\nKamera: rechter Stick / IJKL / rechte Maus\nMenü: B / Start / Esc"
	_style(_help, 16, Color("dfe8ff"))
	side.add_child(_help)

	var container := SubViewportContainer.new()
	container.name = "Preview"
	container.stretch = true
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(container)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	container.add_child(_viewport)
	preload("res://shared/world_light.gd").set_menu()
	var env := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_CLEAR_COLOR
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color(0.75, 0.78, 0.85)
	settings.ambient_light_energy = 0.8
	env.environment = settings
	_viewport.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	_viewport.add_child(sun)
	preload("res://shared/world_look.gd").dress(settings, sun, settings.ambient_light_color, settings.ambient_light_color)
	settings.fog_enabled = false
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(14, 14)
	floor_mesh.mesh = plane
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.2, 0.3, 0.55, 0.6)
	floor_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	floor_mesh.material_override = floor_mat
	_viewport.add_child(floor_mesh)
	_camera = Camera3D.new()
	_camera.fov = 45
	_viewport.add_child(_camera)
	_update_camera()

	_ghost_ok_mat = _overlay_material(Color(0.3, 1.0, 0.4, 0.45))
	_ghost_bad_mat = _overlay_material(Color(1.0, 0.15, 0.1, 0.55))

	_menu_panel = PanelContainer.new()
	_menu_panel.name = "Menu"
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.1, 0.3, 0.92)
	style.set_corner_radius_all(14)
	style.set_border_width_all(3)
	style.border_color = Color.WHITE
	style.set_content_margin_all(18)
	_menu_panel.add_theme_stylebox_override("panel", style)
	_menu_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_menu_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_menu_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_menu_panel.custom_minimum_size = Vector2(560, 0)
	_menu_panel.visible = false
	add_child(_menu_panel)
	_menu_list = VBoxContainer.new()
	_menu_list.add_theme_constant_override("separation", 6)
	_menu_panel.add_child(_menu_list)


func _overlay_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true
	return mat


func _style(label: Label, size: int, color: Color) -> void:
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color("101010"))
	label.add_theme_constant_override("outline_size", 6)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _render() -> void:
	if _info == null:
		return
	if car.is_empty():
		_info.text = ""
	else:
		var list := bricks()
		var problem: String = CustomModel.placement_problem(car, current_brick_id(), cursor, quarter_turns)
		_info.text = "%s: %s\nChassis: %s\nSteinart: %s\nStein %d/%d: %s\nDrehung: %d°\nPosition: %.1f / %.2f / %.1f\nSteine: %d/%d%s" % [
			assets.text("CAR"), car.get("name", ""), CustomModel.brick_label(int(car.chassis_id)),
			current_category().to_upper(), posmod(brick_index, maxi(1, list.size())) + 1, list.size(),
			CustomModel.brick_label(current_brick_id()), quarter_turns * 90, cursor.x, cursor.y, cursor.z,
			car.bricks.size(), CustomModel.max_bricks(), "" if problem.is_empty() else "\n(%s)" % problem]
	_status.text = status_text
	_render_bars()
	_menu_panel.visible = menu_open
	for child in _menu_list.get_children():
		child.queue_free()
	if menu_open:
		var entries := menu_entries()
		for i in entries.size():
			var label := Label.new()
			label.text = ("> " if i == menu_index else "   ") + str(entries[i].label)
			_style(label, 24, Color("ffd21f") if i == menu_index else Color.WHITE)
			_menu_list.add_child(label)
