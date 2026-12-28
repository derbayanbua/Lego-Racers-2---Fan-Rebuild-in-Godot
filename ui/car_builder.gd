# Car builder: build an own car from the original bricks, save it under
# user://custom_cars/ and pick it for player 1 / 2 in the race.
#
# Evidence for the controls (original help strings, lego-strings-v1):
#  NPC_PV_BRK3/BRK4 - move the brick with the D-pad (~~UDLR), turn it with
#  L1/R1, confirm with X (PC: Enter = A here), back with T (Esc = B here);
#  L2/R2 step through placed bricks. NPC_PV_CH1 / NPC_PV_FLC1: start from a
#  chassis or from one of the prebuilt cars.
# REBUILD-ANNAHMEN: the whole screen. Mouse: take a brick from the palette (click
# or drag), it snaps to the face under the pointer; an empty hand picks placed
# bricks up. Pad and keys move the same cursor: L2/R2 height (the original picks
# placed bricks with them), X removes, Y = next brick, Back = undo, right stick =
# camera, B / Esc = menu.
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
# Rebuild assumption: lowest resting height for a brick bottom on an empty chassis.
const DECK_HEIGHT := 0.8

@export var store_dir: String = CustomCars.DEFAULT_DIR
@export var return_enabled: bool = true
@export var language: String = "" # of the game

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
var search: String = ""
var tab: int = 0 # palette: bricks, chassis, prebuilt cars
var mirror: bool = false # build on both sides at once
var hand: bool = true # a brick is held; without one the mouse picks placed ones
var hover: int = -1 # placed brick under the mouse
var _undo: Array = []
var _redo: Array = []
var _dirty: bool = false
var _moving: bool = false # the brick in the hand was taken off the car
var _carry: bool = false # mouse button held since it was taken: letting go places it
var _carry_from: Vector3
var _mouse: Vector2 = Vector2.INF
var _drag_way: float = 0.0
var _cam_now: Vector3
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
var _hover_mat: StandardMaterial3D
var _view: SubViewportContainer
var _panels: Array[Control] = []
var _sheet: SubViewport
var _list: ItemList
var _shown_list: Array = []
var _tabs: Array[Button] = []
var _chips: Array[Button] = []
var _chip_row: Control
var _swatches: HFlowContainer
var _search_box: LineEdit
var _name_box: LineEdit
var _buttons: Dictionary = {} # name -> Button of the bar on top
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
	var driven: Dictionary = get_tree().root.get_meta(TEST_META, {})
	if not driven.is_empty():
		get_tree().root.remove_meta(TEST_META)
		car = driven.car
		chassis_index = maxi(0, chassis_list().find(int(car.chassis_id)))
		_rebuild_preview()
	elif not templates.is_empty():
		load_template(0)
	else:
		new_car()
	_undo.clear()
	_redo.clear()
	_dirty = driven.get("dirty", false)
	_render()
	if driven.is_empty():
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
	var list: Array = CustomModel.bricks_in(current_category())
	if search.strip_edges().is_empty():
		return list
	return list.filter(func(b: Dictionary) -> bool:
		var label: String = _words(int(b.id))
		return Array(search.strip_edges().to_upper().split(" ", false)).all(func(word: String) -> bool: return label.contains(word)))


func current_category() -> String:
	var cats: Array = CustomModel.categories()
	return str(cats[posmod(category, cats.size())])


func current_brick_id() -> int:
	var list := bricks()
	return -1 if list.is_empty() else int(list[posmod(brick_index, list.size())].id)


# Puts a certain brick into the hand; the filters give way if they hide it.
func take_brick(id: int, turns: int = quarter_turns) -> void:
	hand = true
	quarter_turns = turns
	var ids: Array = bricks().map(func(b: Dictionary) -> int: return int(b.id))
	if not ids.has(id):
		category = 0
		search = ""
		ids = bricks().map(func(b: Dictionary) -> int: return int(b.id))
	brick_index = maxi(ids.find(id), 0)
	_update_ghost()
	_render()


# The catalogue has every colour as a brick of its own, named by it.
const COLOURS := {"BLACK": Color("1b1b1b"), "DKGREY": Color("565a5e"), "GREY": Color("9ba19d"), "WHITE": Color("f2f3f2"),
	"RED": Color("c4281b"), "ORANGE": Color("da8540"), "YELLOW": Color("f5cd2f"), "GREEN": Color("287f46"),
	"BLUE": Color("0d69ab"), "LIGHTBLUE": Color("7dbfdd"), "BEIGE": Color("d7c59a"), "BROWN": Color("694027")}


static func _words(id: int) -> String:
	return CustomModel.brick_label(id).replace("_", " ")


# Colour -> brick of the same shape.
func colours_of(id: int) -> Dictionary:
	var out := {}
	var words: PackedStringArray = _words(id).split(" ")
	for i: int in range(words.size()):
		if not COLOURS.has(words[i]):
			continue
		for brick: Dictionary in CustomModel.bricks_in(str(CustomModel.brick(id).category)):
			var other: PackedStringArray = _words(int(brick.id)).split(" ")
			if other.size() == words.size() and COLOURS.has(other[i]):
				var colour: String = other[i]
				other[i] = words[i]
				if other == words:
					out[colour] = int(brick.id)
		break
	return out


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
	hand = true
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
func resting_height(from: float = DECK_HEIGHT) -> float:
	var id := current_brick_id()
	var box: AABB = CustomModel.placed_bounds(id, Vector3.ZERO, quarter_turns)
	var y: float = ceilf((from - box.position.y) / CustomModel.GRID_Y) * CustomModel.GRID_Y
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
	if not _moving: # taking it off was the step to undo
		_push_undo()
	car.bricks.append({"id": id, "position": [cursor.x, cursor.y, cursor.z], "field16": quarter_turns})
	if mirror:
		var twin: Dictionary = mirrored(car.bricks[-1])
		if CustomModel.placement_problem(car, id, _at(twin), twin.field16).is_empty():
			car.bricks.append(twin)
	hand = not _moving
	_moving = false
	last_action = {"kind": "placed", "id": id}
	_after_change("Gesetzt: " + CustomModel.brick_label(id))
	return last_action


func remove_at_cursor() -> Dictionary:
	# Topmost brick in the cursor column (the original only lets you pick
	# bricks with nothing on top, NPC_PV_BRK3).
	var best := hover if not hand else -1
	var best_y := -INF
	for i in car.bricks.size() if best < 0 else 0:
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
	var removed: Dictionary = _take_off(best)
	last_action = {"kind": "removed", "id": int(removed.id)}
	_after_change("Entfernt: " + CustomModel.brick_label(int(removed.id)))
	return last_action


func _at(brick: Dictionary) -> Vector3:
	return Vector3(brick.position[0], brick.position[1], brick.position[2])


func _bounds(brick: Dictionary) -> AABB:
	return CustomModel.placed_bounds(int(brick.id), _at(brick), int(brick.get("field16", 0)))


# The same brick on the other side of the car.
func mirrored(brick: Dictionary) -> Dictionary:
	var turns: int = posmod(-int(brick.get("field16", 0)), 4)
	var middle: Vector3 = _bounds(brick).get_center()
	var off: Vector3 = CustomModel.placed_bounds(int(brick.id), Vector3.ZERO, turns).get_center()
	var to: Vector3 = CustomModel.snap(Vector3(-middle.x - off.x, brick.position[1], middle.z - off.z))
	return {"id": int(brick.id), "position": [to.x, to.y, to.z], "field16": turns}


func _take_off(index: int) -> Dictionary:
	_push_undo()
	var brick: Dictionary = car.bricks[index]
	car.bricks.remove_at(index)
	if mirror:
		var twin: Dictionary = mirrored(brick)
		for i: int in range(car.bricks.size()):
			if int(car.bricks[i].id) == twin.id and _at(car.bricks[i]).distance_to(_at(twin)) < 0.05:
				car.bricks.remove_at(i)
				break
	hover = -1
	return brick


# Takes a placed brick into the hand; copy = leave it where it is.
func pick_up(index: int, copy: bool = false) -> void:
	var brick: Dictionary = car.bricks[index]
	if not copy:
		brick = _take_off(index)
		cursor = _at(brick)
	_moving = not copy
	take_brick(int(brick.id), int(brick.get("field16", 0)))
	last_action = {"kind": "copied" if copy else "picked", "id": int(brick.id)}
	_after_change("In der Hand: " + CustomModel.brick_label(int(brick.id)))


# A brick that was on the car goes back to its place.
func empty_hand() -> void:
	if _moving:
		undo()
		_redo.pop_back()
	hand = false
	_update_ghost()
	_render()


func set_mirror(on: bool) -> void:
	mirror = on
	status_text = "Spiegeln: beide Seiten gleichzeitig bauen" if on else "Spiegeln aus"
	_render()


func redo() -> bool:
	if _redo.is_empty():
		status_text = "Nichts zu wiederholen"
		_render()
		return false
	_undo.append(car)
	_restore(_redo.pop_back(), "Wiederholt")
	return true


func _restore(state: Dictionary, message: String) -> void:
	car = state
	chassis_index = maxi(0, chassis_list().find(int(car.chassis_id)))
	hover = -1
	_moving = false
	_dirty = true
	_after_change(message)


func undo() -> bool:
	if _undo.is_empty():
		status_text = "Nichts rückgängig zu machen"
		_render()
		return false
	_redo.append(car)
	_restore(_undo.pop_back(), "Rückgängig")
	return true


func save() -> Error:
	var err: Error = store.save_car(car)
	status_text = assets.text("GAME_SAVED") if err == OK else assets.text("SAVE_FAIL")
	_dirty = _dirty and err != OK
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
	_dirty = false
	_after_change(assets.text("GAME_LOADED"))
	return true


# Removes the saved file of this car. It stays on the stage and can be saved again.
func delete_saved() -> Error:
	var err: Error = store.delete_car(str(car.name)) if store.list_cars().has(str(car.name)) else ERR_FILE_NOT_FOUND
	if err == OK:
		for player: int in [1, 2]:
			if store.selected_name(player) == str(car.name):
				store.set_selected(player, "")
		_dirty = true
	status_text = "%s gelöscht, liegt aber noch hier" % car.name if err == OK else "Dieses Auto ist nicht gespeichert"
	last_action = {"kind": "deleted", "error": err, "name": car.name}
	_render()
	return err


# Drives the car as it stands, saved or not; the race comes back here
# (splitscreen_race.gd _to_main_menu).
const TEST_META: StringName = &"lr2_builder_car"
const TEST_SCENE: String = "res://gameplay/original_track_race.tscn"


func test_drive() -> void:
	empty_hand()
	var config: Dictionary = {"humans": 1, "ai": 0, "track": 1, "laps": 3, "test_car": {"car": car.duplicate(true), "dirty": _dirty}}
	last_action = {"kind": "test_drive", "config": config}
	if not return_enabled:
		return
	get_tree().root.set_meta(&"lr2_race_config", config)
	await get_tree().process_frame
	get_tree().change_scene_to_file(TEST_SCENE)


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
	for row in BAR_ROWS:
		var line := VBoxContainer.new()
		line.name = "Bar_%s" % row[0]
		parent.add_child(line)
		var top := HBoxContainer.new()
		line.add_child(top)
		var name_label := Label.new()
		name_label.text = row[1]
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style(name_label, 20, Color.WHITE)
		top.add_child(name_label)
		if GraphicsSettings.improved(): # Classic has no parts
			for step: int in [-1, 1]:
				var button := _button("−" if step < 0 else "+", set_upgrade.bind(row[0], step), "%s: Stufe für den Mehrspieler" % UpgradeRules.LABELS[row[0]])
				button.custom_minimum_size = Vector2(40, 34)
				top.add_child(button)
		var segments := HBoxContainer.new()
		segments.add_theme_constant_override("separation", 4)
		line.add_child(segments)
		var segs: Array = []
		for i in range(CarRating.SEGMENTS):
			var seg := ColorRect.new()
			seg.custom_minimum_size = Vector2(0, 12)
			seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			seg.color = BAR_OFF
			segments.add_child(seg)
			segs.append(seg)
		_bars[row[0]] = segs
	_bars_free = Label.new()
	_style(_bars_free, 18, Color("dfe8ff"))
	parent.add_child(_bars_free)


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
	var f: Dictionary = CarRating.factors(car)
	_bars_free.text = "Gewicht %.1f\nRobustheit %d %%\nBeschleunigung %d %%\nTempo %d %%\nHandling %d %%" % [CarWeight.total_weight(car), roundi(f.tough * 100.0), roundi(f.accel * 100.0), roundi(f.speed * 100.0), roundi(f.steer * 100.0)]
	if GraphicsSettings.improved():
		_bars_free.text = "Motor %d   Reifen %d   Schild %d\nPunkte %d von %d\n\n" % [int(u.engine), int(u.tyres), int(u.shield), UpgradeRules.total(u), UpgradeRules.MAX_TOTAL] + _bars_free.text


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
		{"id": "delete", "label": "Gespeichertes Auto löschen"},
		{"id": "drive", "label": "Probefahrt"},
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
		"delete":
			delete_saved()
		"drive":
			test_drive()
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
	if event is InputEventKey and get_viewport().gui_get_focus_owner() is LineEdit:
		return false # somebody types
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
			KEY_E, KEY_R: rotate_brick(1)
			KEY_M: set_mirror(not mirror)
			KEY_P:
				if hover >= 0: pick_up(hover, true)
			KEY_Y:
				if event.ctrl_pressed: redo()
				else: return false
			KEY_PAGEUP: move_cursor(Vector3i(0, 1, 0))
			KEY_PAGEDOWN: move_cursor(Vector3i(0, -1, 0))
			KEY_BACKSPACE: undo()
			KEY_Z:
				if event.ctrl_pressed and event.shift_pressed: redo()
				elif event.ctrl_pressed: undo()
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
			if event.pressed:
				_drag_way = 0.0
			elif _dragging and _drag_way < 6.0: # a click, no turn of the camera
				empty_hand()
			_dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_press()
		elif event.button_index == MOUSE_BUTTON_MIDDLE and event.pressed:
			if hover >= 0: pick_up(hover, true)
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_cam_dist = maxf(4.0, _cam_dist - 0.5)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_cam_dist = minf(20.0, _cam_dist + 0.5)
		else:
			return false
		_update_camera()
		return true
	if event is InputEventMouseMotion and _dragging:
		_drag_way += event.relative.length()
		_cam_yaw -= event.relative.x * 0.01
		_cam_pitch = clampf(_cam_pitch - event.relative.y * 0.01, -1.4, 0.2)
		_update_camera()
		return true
	return _handle_actions(event)


func _press() -> void:
	if hand:
		place()
	elif hover >= 0:
		pick_up(hover)
		_carry = true
		_carry_from = cursor


# Letting go after a drag, from the palette or from another place on the car.
func _input(event: InputEvent) -> void:
	if _carry and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_carry = false
		if hand and over_view(event.position) and cursor != _carry_from:
			place()


func over_view(at: Vector2) -> bool:
	return not menu_open and not _panels.any(func(p: Control) -> bool: return p.visible and p.get_global_rect().has_point(at))


# Brick in the hand to the face under the mouse: on top of a brick, beside it at
# the same height, or on the deck.
func aim(at: Vector2) -> void:
	var body: Node3D = _car_node.get_node_or_null("Body") if _car_node != null else null
	if body == null:
		return
	var to_car: Transform3D = body.global_transform.affine_inverse()
	var from: Vector3 = CustomModel.OriginalCar.LH.pos(to_car * _camera.project_ray_origin(at))
	var way: Vector3 = CustomModel.OriginalCar.LH.pos(to_car.basis * _camera.project_ray_normal(at))
	var before: int = hover
	hover = -1
	var hit: Vector3 = from + way * (DECK_HEIGHT - from.y) / way.y if way.y < -0.01 else Vector3.INF
	for i: int in range(car.bricks.size()):
		var point: Variant = _bounds(car.bricks[i]).intersects_ray(from, way)
		if point != null and (hit == Vector3.INF or from.distance_squared_to(point) < from.distance_squared_to(hit)):
			hit = point
			hover = i
	if not hand:
		if hover != before:
			if hover >= 0:
				status_text = CustomModel.brick_label(int(car.bricks[hover].id))
			_update_ghost()
			_render()
		return
	if hit == Vector3.INF:
		return
	var own: AABB = CustomModel.placed_bounds(current_brick_id(), Vector3.ZERO, quarter_turns)
	var bottom: float = DECK_HEIGHT
	if hover >= 0:
		var box: AABB = _bounds(car.bricks[hover])
		var out: Vector3 = (hit - box.get_center()) / box.size.max(Vector3.ONE * 0.01) # 0.5 on the faces
		var side: int = out.abs().max_axis_index()
		bottom = box.end.y if side == Vector3.AXIS_Y and out.y > 0.0 else box.position.y
		if side != Vector3.AXIS_Y:
			hit[side] += signf(out[side]) * own.size[side] * 0.5
	var place_at: Vector3 = hit - own.get_center()
	var volume: AABB = CustomModel.build_volume(int(car.chassis_id))
	for axis: int in [0, 2]:
		place_at[axis] = clampf(place_at[axis], volume.position[axis] - own.position[axis], maxf(volume.end[axis] - own.end[axis], volume.position[axis] - own.position[axis]))
	place_at = CustomModel.snap(place_at)
	var old: Vector3 = cursor
	cursor = Vector3(place_at.x, old.y, place_at.z)
	cursor.y = snappedf(resting_height(bottom - 0.02), CustomModel.GRID_Y)
	if cursor != old:
		_update_ghost()
		_render()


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
	if not _cam_now.is_equal_approx(Vector3(_cam_yaw, _cam_pitch, _cam_dist)):
		var share: float = 1.0 - exp(-14.0 * delta)
		_cam_now = Vector3(lerp_angle(_cam_now.x, _cam_yaw, share), lerpf(_cam_now.y, _cam_pitch, share), lerpf(_cam_now.z, _cam_dist, share))
		_place_camera()
	var mouse: Vector2 = get_global_mouse_position()
	if mouse != _mouse:
		var first: bool = _mouse == Vector2.INF
		_mouse = mouse
		if not first and not _dragging and not car.is_empty() and over_view(mouse):
			aim(mouse)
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
		_redo.clear()
		_dirty = true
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
	var body: Node3D = _car_node.get_node_or_null("Body") if _car_node != null else null
	if body == null:
		return
	for i: int in range(mini(car.bricks.size(), body.get_child_count())):
		_apply_overlay(body.get_child(i), _hover_mat if i == hover and not hand else null)
	var id: int = current_brick_id()
	if _ghost != null and (not hand or _ghost.get_meta(&"id") != id):
		_ghost.queue_free()
		_ghost = null
	if not hand:
		return
	if _ghost == null:
		_ghost = CustomModel.brick_node(id)
		if _ghost == null:
			return
		_ghost.set_meta(&"id", id)
		body.add_child(_ghost)
	# Cursor is raw CCD space; the Body node has Godot axes (lh_to_godot.gd).
	CustomModel.OriginalCar.place_brick(_ghost, [cursor.x, cursor.y, cursor.z], quarter_turns)
	var ok: bool = CustomModel.placement_problem(car, id, cursor, quarter_turns).is_empty()
	_apply_overlay(_ghost, _ghost_ok_mat if ok else _ghost_bad_mat)


func _apply_overlay(node: Node, material: Material) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).material_overlay = material
	for child in node.get_children():
		_apply_overlay(child, material)


# The camera glides to the angles set here (_process).
func _update_camera() -> void:
	_cam_pitch = clampf(_cam_pitch, -1.5, 0.2)


func look_from(yaw: float, pitch: float) -> void:
	_cam_yaw = yaw
	_cam_pitch = pitch
	_update_camera()


func _place_camera() -> void:
	var target := Vector3(0, 1.0, 0)
	_camera.position = target + Vector3(0, 0, _cam_now.z).rotated(Vector3.RIGHT, _cam_now.y).rotated(Vector3.UP, _cam_now.x)
	_camera.look_at(target, Vector3.UP)


const CATEGORY_NAMES := {"alle": "Alle", "square": "Gerade", "sloped": "Schräg", "trim": "Anbauteile", "weird": "Besondere", "window": "Scheiben"}
const PAPER := Color(0.05, 0.08, 0.16, 0.86)
const ACCENT := Color("ffd21f")


static func _box(colour: Color, margin: int, border: Color = Color.TRANSPARENT) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = colour
	style.set_corner_radius_all(10)
	style.set_content_margin_all(margin)
	if border.a > 0.0:
		style.set_border_width_all(2)
		style.border_color = border
	return style


static func _look() -> Theme:
	var look := Theme.new()
	look.default_font_size = 20
	look.set_stylebox("panel", "PanelContainer", _box(PAPER, 14))
	look.set_stylebox("panel", "TooltipPanel", _box(Color(0.02, 0.03, 0.08, 0.97), 8))
	look.set_stylebox("panel", "PopupMenu", _box(Color(0.07, 0.11, 0.22, 0.98), 10))
	look.set_stylebox("panel", "ItemList", _box(Color(0, 0, 0, 0.25), 6))
	look.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	look.set_stylebox("hovered", "ItemList", _box(Color(1, 1, 1, 0.14), 2))
	for state: String in ["selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
		look.set_stylebox(state, "ItemList", _box(Color(1.0, 0.82, 0.12, 0.25), 2, ACCENT))
	for state: String in ["cursor", "cursor_unfocused"]:
		look.set_stylebox(state, "ItemList", StyleBoxEmpty.new())
	look.set_stylebox("normal", "LineEdit", _box(Color(0, 0, 0, 0.35), 8, Color(1, 1, 1, 0.2)))
	look.set_stylebox("focus", "LineEdit", _box(Color(0, 0, 0, 0.0), 8, ACCENT))
	for type: String in ["Button", "MenuButton"]:
		look.set_stylebox("normal", type, _box(Color(1, 1, 1, 0.09), 8))
		look.set_stylebox("hover", type, _box(Color(1, 1, 1, 0.22), 8))
		look.set_stylebox("pressed", type, _box(ACCENT, 8))
		look.set_stylebox("hover_pressed", type, _box(ACCENT.lightened(0.3), 8))
		look.set_stylebox("disabled", type, _box(Color(1, 1, 1, 0.03), 8))
		look.set_color("font_pressed_color", type, Color("101010"))
		look.set_color("font_hover_pressed_color", type, Color("101010"))
	return look


# Never takes the focus: keys and pad keep building.
func _button(text: String, action: Callable, tip: String = "", toggles: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	button.toggle_mode = toggles
	if action.is_valid():
		button.pressed.connect(action)
	return button


func _line_edit(hint: String, changed: Callable) -> LineEdit:
	var line := LineEdit.new()
	line.placeholder_text = hint
	line.focus_mode = Control.FOCUS_CLICK
	line.text_changed.connect(changed)
	line.text_submitted.connect(func(_text: String): grab_focus())
	return line


func _panel(preset: Control.LayoutPreset) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(preset)
	add_child(panel)
	_panels.append(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)
	return column


func _build_ui() -> void:
	theme = _look()
	var background := TextureRect.new()
	background.name = "Background"
	var fade := GradientTexture2D.new()
	fade.gradient = Gradient.new()
	fade.gradient.colors = PackedColorArray([Color("3f7fc4"), Color("0b1c3d")])
	fade.fill = GradientTexture2D.FILL_RADIAL
	fade.fill_from = Vector2(0.5, 0.5)
	fade.fill_to = Vector2(0.5, 1.2)
	background.texture = fade
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	_build_stage()
	_build_top()
	_build_palette()
	_build_values()

	_help = Label.new()
	_help.name = "Help"
	_help.text = "Links: setzen / aufnehmen    Rechts: Hand leeren, ziehen: Kamera    Rad: Zoom    R: drehen    Bild↑↓: Höhe    P: gleicher Stein    M: spiegeln    Entf: entfernen    Esc: Menü"
	if not Input.get_connected_joypads().is_empty():
		_help.text = "A: setzen    X: entfernen    LB RB: drehen    LT RT: Höhe    Y: nächster Stein    Back: rückgängig    rechter Stick: Kamera    Start: Menü"
	_style(_help, 18, Color("dfe8ff"))
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_help.offset_top = -44
	add_child(_help)
	_status = Label.new()
	_status.name = "Status"
	_style(_status, 26, ACCENT)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_status.offset_top = -90
	add_child(_status)

	_menu_panel = PanelContainer.new()
	_menu_panel.name = "Menu"
	_menu_panel.add_theme_stylebox_override("panel", _box(Color(0.05, 0.08, 0.18, 0.97), 22, Color(1, 1, 1, 0.5)))
	_menu_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_menu_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_menu_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_menu_panel.custom_minimum_size = Vector2(560, 0)
	_menu_panel.visible = false
	add_child(_menu_panel)
	_menu_list = VBoxContainer.new()
	_menu_list.add_theme_constant_override("separation", 6)
	_menu_panel.add_child(_menu_list)
	box.place = Rect2(0.24, 0.72, 0.5, 0.0)
	add_child(box)


# The car fills the whole screen, the panels lie on top of it.
func _build_stage() -> void:
	_view = SubViewportContainer.new()
	_view.name = "Preview"
	_view.stretch = true
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			grab_focus()
			box.hush() # Sparky has been heard
		handle(event))
	add_child(_view)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_view.add_child(_viewport)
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
	# Turntable
	var disc := CylinderMesh.new()
	disc.top_radius = 4.2
	disc.bottom_radius = 4.4
	disc.height = 0.2
	disc.radial_segments = 96
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = disc
	floor_mesh.position.y = -0.1
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.16, 0.2, 0.3)
	floor_mat.roughness = 0.6
	floor_mesh.material_override = floor_mat
	_viewport.add_child(floor_mesh)
	_camera = Camera3D.new()
	_camera.fov = 45
	_viewport.add_child(_camera)
	_cam_now = Vector3(_cam_yaw, _cam_pitch, _cam_dist)
	_place_camera()
	_ghost_ok_mat = _overlay_material(Color(0.3, 1.0, 0.4, 0.45))
	_ghost_bad_mat = _overlay_material(Color(1.0, 0.15, 0.1, 0.55))
	_hover_mat = _overlay_material(Color(1.0, 0.85, 0.2, 0.4))
	_hover_mat.no_depth_test = false


func _build_top() -> void:
	var column: VBoxContainer = _panel(Control.PRESET_TOP_WIDE)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	column.add_child(bar)
	var title := Label.new()
	title.name = "Title"
	title.text = assets.text("BUILDER")
	_style(title, 28, Color.WHITE)
	bar.add_child(title)
	_name_box = _line_edit("Name des Autos", func(text: String):
		if not text.strip_edges().is_empty():
			car.name = text.strip_edges()
			_dirty = true)
	_name_box.max_length = 24
	_name_box.custom_minimum_size = Vector2(230, 0)
	_name_box.focus_exited.connect(_render)
	bar.add_child(_name_box)
	bar.add_child(_button("Neu", new_car, "Leeres Fahrgestell"))
	var open := MenuButton.new()
	open.text = "Laden"
	open.flat = false
	open.focus_mode = Control.FOCUS_NONE
	open.about_to_popup.connect(func():
		open.get_popup().clear()
		for saved: String in store.list_cars():
			open.get_popup().add_item(saved))
	open.get_popup().index_pressed.connect(func(index: int): load_saved(open.get_popup().get_item_text(index)))
	bar.add_child(open)
	bar.add_child(_button("Speichern", save, "Strg+S"))
	bar.add_child(_button("Löschen", delete_saved, "Gespeichertes Auto löschen"))
	bar.add_child(VSeparator.new())
	_buttons.undo = _button("↶", undo, "Rückgängig (Strg+Z)")
	_buttons.redo = _button("↷", redo, "Wiederholen (Strg+Y)")
	_buttons.mirror = _button("Spiegeln", func(): set_mirror(not mirror), "Auf beiden Seiten gleichzeitig bauen (M)", true)
	for key: String in ["undo", "redo", "mirror"]:
		bar.add_child(_buttons[key])
	for key: String in ["undo", "redo"]:
		_buttons[key].custom_minimum_size.x = 48
		_buttons[key].add_theme_font_size_override("font_size", 28)
	bar.add_child(VSeparator.new())
	for angle: Array in [["Schräg", 0.7, -0.45], ["Vorn", PI, -0.15], ["Seite", PI * 0.5, -0.15], ["Hinten", 0.0, -0.15], ["Oben", 0.0, -1.5]]:
		bar.add_child(_button(angle[0], look_from.bind(angle[1], angle[2]), "Ansicht"))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(gap)
	bar.add_child(_button("Probefahrt", test_drive, "Allein auf der ersten Strecke, danach zurück in den Baukasten"))
	for player: int in [1, 2]:
		_buttons["p%d" % player] = _button("Spieler %d" % player, use_for_player.bind(player), "Speichern und mit diesem Auto fahren", true)
		bar.add_child(_buttons["p%d" % player])
	_buttons.back = _button("Zurück", _leave, "Zum Hauptmenü")
	bar.add_child(_buttons.back)


# Unsaved work needs a second click.
func _leave() -> void:
	if _dirty and _buttons.back.text == "Zurück":
		_buttons.back.text = "Ohne Speichern?"
		status_text = "Das Auto ist noch nicht gespeichert"
		_status.text = status_text
	else:
		back_to_menu()


func _build_palette() -> void:
	var column: VBoxContainer = _panel(Control.PRESET_LEFT_WIDE)
	var panel: Control = _panels.back()
	panel.offset_top = 96
	panel.offset_bottom = -100
	panel.offset_left = 16
	panel.offset_right = 436
	var row := HBoxContainer.new()
	column.add_child(row)
	for i: int in range(3):
		var button := _button(["Steine", "Fahrgestelle", "Fertige Autos"][i], show_tab.bind(i), "", true)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
		_tabs.append(button)
	_chip_row = VBoxContainer.new()
	_chip_row.add_theme_constant_override("separation", 10)
	column.add_child(_chip_row)
	_search_box = _line_edit("Suchen, z. B. 2X2 RED", func(text: String):
		search = text
		brick_index = 0
		hand = true
		_update_ghost()
		_render())
	_search_box.clear_button_enabled = true
	_chip_row.add_child(_search_box)
	var chips := HFlowContainer.new()
	_chip_row.add_child(chips)
	for i: int in range(CustomModel.categories().size()):
		var key: String = CustomModel.categories()[i]
		var chip := _button(CATEGORY_NAMES.get(key, key.capitalize()), func(): select_category(i - category), "", true)
		chips.add_child(chip)
		_chips.append(chip)
	_swatches = HFlowContainer.new()
	_swatches.custom_minimum_size = Vector2(0, 36)
	_chip_row.add_child(_swatches)
	_list = ItemList.new()
	_list.name = "Palette"
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.focus_mode = Control.FOCUS_NONE
	_list.max_columns = 0
	_list.icon_mode = ItemList.ICON_MODE_TOP
	_list.fixed_icon_size = Vector2i(84, 84)
	_list.same_column_width = true
	_list.item_selected.connect(_choose)
	column.add_child(_list)
	_sheet = preload("res://ui/brick_sheet.gd").new()
	add_child(_sheet)


func show_tab(index: int) -> void:
	tab = index
	_render()


# A tile was pressed; the mouse may drag the brick straight onto the car.
func _choose(index: int) -> void:
	match tab:
		0:
			if _moving:
				_moving = false
			take_brick(int(bricks()[index].id))
			_carry = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
			_carry_from = Vector3.INF
		1: set_chassis(index)
		2: load_template(index)


func _build_values() -> void:
	var column: VBoxContainer = _panel(Control.PRESET_RIGHT_WIDE)
	var panel: Control = _panels.back()
	panel.anchor_bottom = 0.0
	panel.offset_top = 96
	panel.offset_left = -376
	panel.offset_right = -16
	_info = Label.new()
	_info.name = "Info"
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style(_info, 20, Color.WHITE)
	column.add_child(_info)
	column.add_child(HSeparator.new())
	_build_bars(column)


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


# Tiles of the palette, only when the choice changed.
func _fill_list() -> void:
	var wanted: Array = [tab, category, search]
	if wanted != _shown_list:
		_shown_list = wanted
		_list.clear()
		var keys: Array = [bricks().map(func(b: Dictionary) -> int: return int(b.id)), chassis_list(),
			range(CustomModel.templates().size()).map(func(i: int) -> String: return "car%d" % i)][tab]
		_sheet.hurry(keys)
		for key: Variant in keys:
			var at: int = _list.add_icon_item(_sheet.icon(key))
			_list.set_item_tooltip(at, CustomModel.brick_label(key) if key is int else str(CustomModel.templates()[at].name))
	var chosen: int = [brick_index, chassis_index, template_index][tab]
	if chosen < _list.item_count and not _list.is_selected(chosen):
		_list.select(chosen)
		_list.ensure_current_is_visible()
	for i: int in range(3):
		_tabs[i].set_pressed_no_signal(i == tab)
	for i: int in range(_chips.size()):
		_chips[i].set_pressed_no_signal(i == category)
	_chip_row.visible = tab == 0
	if _search_box.text != search:
		_search_box.text = search
	var id: int = current_brick_id()
	if tab != 0 or _swatches.get_meta(&"id", -2) == id:
		return
	_swatches.set_meta(&"id", id)
	for old: Node in _swatches.get_children():
		old.queue_free()
	var found: Dictionary = colours_of(id) if id >= 0 else {}
	for colour: String in COLOURS:
		if found.has(colour):
			var swatch := _button("", func(): take_brick(found[colour]), colour.capitalize())
			swatch.custom_minimum_size = Vector2(34, 34)
			for state: String in ["normal", "hover"]:
				swatch.add_theme_stylebox_override(state, _box(COLOURS[colour], 4, ACCENT if found[colour] == id else Color.WHITE if state == "hover" else Color(1, 1, 1, 0.3)))
			_swatches.add_child(swatch)


func _render() -> void:
	if _info == null:
		return
	if car.is_empty():
		_info.text = ""
	else:
		var problem: String = CustomModel.placement_problem(car, current_brick_id(), cursor, quarter_turns) if hand else ""
		_info.text = "Fahrgestell: %s\nSteine: %d von %d\n%s%s" % [CustomModel.brick_label(int(car.chassis_id)), car.bricks.size(), CustomModel.max_bricks(),
			"Hand: " + CustomModel.brick_label(current_brick_id()) if hand else "Hand leer: Stein anklicken und versetzen", "" if problem.is_empty() else "\n" + problem]
		_fill_list()
		if not _name_box.has_focus():
			_name_box.text = str(car.get("name", ""))
		_buttons.undo.disabled = _undo.is_empty()
		_buttons.redo.disabled = _redo.is_empty()
		_buttons.mirror.set_pressed_no_signal(mirror)
		_buttons.back.text = "Zurück"
		for player: int in [1, 2]:
			_buttons["p%d" % player].set_pressed_no_signal(store.selected_name(player) == str(car.name))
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
