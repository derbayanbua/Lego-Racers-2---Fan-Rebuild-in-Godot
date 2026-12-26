# Verification for the REBUILD local splitscreen race.
#
# Scope: structural and routing guarantees of the splitscreen feature only.
# This asserts no original parity of any kind - not layout, not camera, not
# HUD, not input mapping, not standings. It checks that one shared World3D
# and one physics simulation feed N independent per-player views, that the
# input router keeps slots exclusive, and that the per-player race sessions
# and layout partitioning behave.
extends SceneTree

const Splitscreen = preload("res://gameplay/splitscreen_race.gd")
const Track = preload("res://worlds/rebuild_splitscreen_track.gd")
const SCENE_PATH: String = "res://gameplay/splitscreen_race.tscn"

var checks := 0
var failed := false


func _initialize() -> void: call_deferred("run")


func check(value: bool, message: String) -> void:
	if not value:
		failed = true
		push_error(message)
		quit(1)
		return
	checks += 1


func _await_ready(node) -> bool:
	for _i: int in range(600):
		if node.ready_for_race or not node.startup_error.is_empty():
			return node.ready_for_race
		await process_frame
	return false


func run() -> void:
	await _check_track_geometry()
	await _check_pure_input_mapping()
	await _check_layout_partitioning()
	await _check_live_scene()
	await _check_menu_route()
	if failed:
		return
	print("SPLITSCREEN_TESTS_OK checks=%d" % checks)
	quit(0)


# Original menu: splitscreen arcade offers the own track for 2-4 players, and
# a splitscreen race returns to the splitscreen menu.
func _check_menu_route() -> void:
	var menu = load("res://ui/original_menu.tscn").instantiate()
	menu.launch_enabled = false
	menu.quit_on_exit = false
	root.add_child(menu)
	await process_frame
	menu.show_screen("two_player")
	menu.selected = 0
	menu.confirm() # ARCADE
	check(menu.screen == "world" and menu.humans == 2, "Splitscreen arcade opens the world choice")
	var labels: Array = menu.visible_labels()
	check(labels.has("Eigene Strecke"), "World choice offers the own splitscreen track")
	menu.selected = labels.find("Eigene Strecke")
	menu.confirm()
	check(menu.screen == "own_track", "Own track asks for the player count")
	for count: int in [2, 3, 4]:
		menu.selected = count - 2
		var action: Dictionary = menu.confirm()
		check(action.get("scene") == SCENE_PATH and int(action.config.humans) == count, "Own track starts with %d players" % count)
	menu.back()
	menu.mode = "battle"
	menu.show_screen("world")
	check(not menu.visible_labels().has("Eigene Strecke"), "Own track only in splitscreen arcade")
	menu.queue_free()
	menu = load("res://ui/original_menu.tscn").instantiate()
	menu.launch_enabled = false
	menu.quit_on_exit = false
	root.set_meta(&"lr2_menu_return", {"screen": "two_player", "humans": 2})
	root.add_child(menu)
	await process_frame
	check(menu.screen == "two_player" and menu.humans == 2, "Return point opens the splitscreen menu")
	menu.queue_free()
	await process_frame


# The generated circuit must be self-contained, closed, and free of the
# offset fold-over that would put stray collision geometry on the track.
func _check_track_geometry() -> void:
	var track = Track.new()
	root.add_child(track)
	var built: Dictionary = track.build()
	check(built.get("ok", false), "Track must generate: " + str(built.get("error", "")))
	if not built.get("ok", false):
		return
	check(built.synthetic and not built.original_derived, "Track must stay declared synthetic")
	check(float(built.min_offset_advance) > 0.0, "Track offsets must not fold over themselves")
	check(track.centerline.size() == Track.SEGMENTS, "One centreline point per segment")
	check(track.checkpoints.size() == Track.CHECKPOINT_COUNT, "Gate count matches the configuration")
	# Closed loop: the last point must lead back to the first.
	var closing: float = track.centerline[0].distance_to(track.centerline[Track.SEGMENTS - 1])
	check(closing > 0.0 and closing < 20.0, "Circuit must close back on itself")
	var ids: Dictionary = {}
	for gate: Dictionary in track.checkpoints:
		check(not ids.has(gate.id), "Gate IDs must be unique")
		ids[gate.id] = true
		check(gate.synthetic and not gate.original_derived, "Gates must stay declared synthetic")
		check(str(gate.id).begins_with("splitscreen_gate_"), "Gates must not reuse original IDs")
		check(gate.plane_normal.length() > 0.99, "Each gate needs a usable plane normal")
		check(gate.radius > 0.0 and gate.height > 0.0 and gate.width > 0.0, "Gate bodies must be non-degenerate")
	# The grid has to sit clear of gate one, or the first crossing is lost.
	var grid: Transform3D = track.spawn_transform_for(0, 2, 3.5)
	var gate0: Vector3 = track.checkpoints[0].ground_position
	check(grid.origin.distance_to(gate0) > float(track.checkpoints[0].radius) + 2.0,
		"Start grid must sit outside gate one's trigger radius")
	# A standalone export excludes assets/imported_private/**, so the track
	# may not reference any resource at all.
	var body := track.get_node_or_null("TrackCollision")
	check(body != null and body is StaticBody3D, "Track provides a static collision body")
	if body != null:
		var collision_shape: CollisionShape3D = body.get_child(0)
		check(collision_shape.shape is ConcavePolygonShape3D, "Track collision is a concave mesh")
		check(collision_shape.shape.backface_collision, "Track collision must be two-sided")
		check(collision_shape.shape.get_faces().size() % 3 == 0, "Collision faces come in triangles")
		check(collision_shape.shape.get_faces().size() > 0, "Collision mesh is not empty")
	track.queue_free()
	await process_frame


# The packed control word is the existing rebuild format: raw byte at bits
# 8..15 (bit0 reverse, bit1 brake, bit2 throttle) and signed steer at 16..23.
func _check_pure_input_mapping() -> void:
	var layouts: Array = Splitscreen.KEY_LAYOUTS
	check(layouts.size() == Splitscreen.MAX_PLAYERS, "A keyboard layout per supported slot")
	var seen: Dictionary = {}
	for layout: Dictionary in layouts:
		for role: String in Splitscreen.PlayerSettings.ACTIONS:
			check(layout.has(role), "Layout must define " + role)
			var key: int = int(layout[role])
			check(not seen.has(key), "Keyboard slots must stay exclusive: duplicate key %d" % key)
			seen[key] = true
	check(seen.size() == Splitscreen.MAX_PLAYERS * 8, "Every slot contributes eight distinct keys")
	# Colour and name tables must cover every supported slot.
	check(Splitscreen.PLAYER_COLORS.size() == Splitscreen.MAX_PLAYERS, "A colour per slot")
	check(Splitscreen.PLAYER_NAMES.size() == Splitscreen.MAX_PLAYERS, "A name per slot")
	var distinct_colours: Dictionary = {}
	for colour: Color in Splitscreen.PLAYER_COLORS:
		distinct_colours[colour] = true
	check(distinct_colours.size() == Splitscreen.MAX_PLAYERS, "Player colours must be distinguishable")
	check(Splitscreen.MIN_PLAYERS == 2 and Splitscreen.MAX_PLAYERS == 4, "Supported local player range 2..4")


# Views must tile the full surface: no gap, no overlap, nothing off screen.
func _check_layout_partitioning() -> void:
	var scene: PackedScene = load(SCENE_PATH)
	check(scene != null, "Splitscreen scene must load")
	if scene == null:
		return
	for count: int in [2, 3, 4]:
		root.set_meta(Splitscreen.PLAYER_COUNT_META, count)
		var node = scene.instantiate()
		root.add_child(node)
		var ok: bool = await _await_ready(node)
		check(ok, "Splitscreen must start with %d players: %s" % [count, node.startup_error])
		if not ok:
			node.queue_free()
			return
		check(node.players.size() == count, "Requested %d local players" % count)
		var total := Vector2(1920, 1080)
		var rects: Array[Rect2] = node._layout_rects(total)
		check(rects.size() == count, "One view rectangle per player")
		var area: float = 0.0
		for rect: Rect2 in rects:
			check(rect.size.x > 0.0 and rect.size.y > 0.0, "View rectangles must be non-degenerate")
			check(rect.position.x >= 0.0 and rect.position.y >= 0.0, "Views stay inside the surface")
			check(rect.end.x <= total.x + 0.001 and rect.end.y <= total.y + 0.001, "Views must not exceed the surface")
			area += rect.size.x * rect.size.y
		check(absf(area - total.x * total.y) < 1.0, "Views must tile the surface without gaps")
		for a: int in range(rects.size()):
			for b: int in range(a + 1, rects.size()):
				var overlap: Rect2 = rects[a].intersection(rects[b])
				check(overlap.size.x <= 0.001 or overlap.size.y <= 0.001, "View rectangles must not overlap")
		if count == 2:
			check(not node.vertical_split, "Two players default to a horizontal split")
			check(absf(rects[0].size.x - total.x) < 0.001, "Default two-player views span the full width")
			node.vertical_split = true
			var vertical: Array[Rect2] = node._layout_rects(total)
			check(absf(vertical[0].size.y - total.y) < 0.001, "Vertical split spans the full height")
			node.vertical_split = false
		node.queue_free()
		await process_frame


func _check_live_scene() -> void:
	var scene: PackedScene = load(SCENE_PATH)
	if scene == null:
		return
	root.set_meta(Splitscreen.PLAYER_COUNT_META, 2)
	var node = scene.instantiate()
	root.add_child(node)
	var ok: bool = await _await_ready(node)
	check(ok, "Live splitscreen must start: " + node.startup_error)
	if not ok:
		node.queue_free()
		return

	# One shared world and one simulation: no view may own a private World3D.
	# world_3d is the OPTIONAL private override and must stay unset; the world
	# actually rendered is find_world_3d(, which has to be the shared one.
	var shared_world: World3D = root.find_world_3d()
	var seen_viewports: Dictionary = {}
	var seen_cameras: Dictionary = {}
	for player: Dictionary in node.players:
		var viewport: SubViewport = player.viewport
		check(not viewport.own_world_3d, "SubViewports must inherit the shared World3D")
		check(viewport.world_3d == null, "No view may define a private World3D override")
		check(viewport.find_world_3d() == shared_world, "Every view renders the same World3D")
		check(player.camera.current, "Every view needs its own current camera")
		check(not seen_viewports.has(viewport.get_instance_id()), "Views must not be shared between players")
		check(not seen_cameras.has(player.camera.get_instance_id()), "Cameras must not be shared between players")
		seen_viewports[viewport.get_instance_id()] = true
		seen_cameras[player.camera.get_instance_id()] = true
		check(player.vehicle.configured, "Each player vehicle is configured")
		check(player.race.snapshot().configured, "Each player owns a configured race session")

	# Distinct, non-overlapping start positions on the shared grid.
	var first: Vector3 = node.players[0].spawn.origin
	var second: Vector3 = node.players[1].spawn.origin
	check(first.distance_to(second) >= Splitscreen.LATERAL_SPACING - 0.001, "Start positions must be clear of each other")
	check(node.players[0].vehicle.global_position.distance_to(first) < 0.001, "Player one spawns on its grid slot")
	check(node.players[1].vehicle.global_position.distance_to(second) < 0.001, "Player two spawns on its grid slot")

	# Countdown gate: nobody may drive before the race starts.
	var snapshot: Dictionary = node.players[0].race.snapshot()
	check(snapshot.phase == "countdown", "A race begins in countdown")
	for player: Dictionary in node.players:
		check(player.vehicle.is_race_frozen(), "Vehicles stay frozen during the countdown")

	# Checkpoint routing must stay per player, never leak into another slot.
	var gate_id: String = str(node.course_definition.checkpoints[0].id)
	node._checkpoint_entered(node.players[0].vehicle, gate_id)
	check(node.players[0].race.snapshot().occupied_ids.has(gate_id), "A gate registers for the player that entered it")
	check(not node.players[1].race.snapshot().occupied_ids.has(gate_id), "A gate must not register for another player")
	node._checkpoint_exited(node.players[0].vehicle, gate_id)
	check(not node.players[0].race.snapshot().occupied_ids.has(gate_id), "Leaving a gate clears it for that player")
	check(node._player_for_body(node) == -1, "Unknown bodies resolve to no player")

	# Finishing order is assigned once per player, in arrival order.
	check(node._next_place() == 1, "First finisher takes place one")
	node.players[0].finished = true
	node.players[0].place = node._next_place()
	check(node.players[0].place == 1, "First finisher recorded as place one")
	check(node._next_place() == 2, "Second finisher takes place two")

	# Restart returns every player to its own grid slot and race state.
	node.players[0].vehicle.set_race_frozen(false)
	node.players[0].vehicle.global_position = first + Vector3(12.0, 0.0, 12.0)
	var restarted: Dictionary = node.restart_race()
	check(restarted.get("valid", false), "Restart must succeed: " + str(restarted.get("error", "")))
	check(node.players[0].vehicle.global_position.distance_to(first) < 0.001, "Restart returns player one to its slot")
	check(not node.players[0].finished and node.players[0].place == 0, "Restart clears finishing state")
	check(node.players[0].race.snapshot().phase == "countdown", "Restart reopens the countdown")

	# Per-player reset only touches the requested slot.
	node.players[1].vehicle.set_race_frozen(false)
	var moved: Vector3 = second + Vector3(8.0, 0.0, 0.0)
	node.players[1].vehicle.global_position = moved
	node.players[0].vehicle.global_position = first + Vector3(5.0, 0.0, 0.0)
	var reset: Dictionary = node.reset_player(1)
	check(reset.get("valid", false), "Per-player reset must succeed")
	check(node.players[1].vehicle.global_position.distance_to(second) < 0.001, "Reset returns that player to its slot")
	check(node.players[0].vehicle.global_position.distance_to(first) > 1.0, "Reset must not move another player")
	check(not node.reset_player(7).get("valid", true), "Out-of-range resets are rejected")

	# Pad assignment is positional and exclusive; absent devices stay unbound.
	node._assign_pads()
	var pads: Array[int] = Input.get_connected_joypads()
	var bound: Dictionary = {}
	for player: Dictionary in node.players:
		var device: int = int(player.pad_device)
		check(device == -1 or pads.has(device), "A bound pad must be a connected device")
		if device != -1:
			check(not bound.has(device), "One pad may serve only one player")
			bound[device] = true
	if pads.is_empty():
		for player: Dictionary in node.players:
			check(int(player.pad_device) == -1, "Without devices every slot stays on its keyboard")
		for index: int in range(node.players.size()):
			check(node._player_input(index) == 0, "Idle keyboard and no pad yield neutral input")

	await _check_pad_routing(node)
	await _check_standings_and_banner(node)

	node.queue_free()
	await process_frame


# Ranking and overlay text. The banner takes its race state as a parameter,
# so every phase can be exercised without driving a whole race.
func _check_standings_and_banner(node) -> void:
	# Every player appears exactly once, and places run 1..n without gaps.
	var order: Array[int] = node.standings()
	check(order.size() == node.players.size(), "Standings list every player")
	var seen: Dictionary = {}
	for index: int in order:
		check(not seen.has(index), "No player may appear twice in the standings")
		seen[index] = true
	var places: Dictionary = {}
	for index: int in range(node.players.size()):
		var place: int = node.place_of(index)
		check(place >= 1 and place <= node.players.size(), "Places stay inside 1..n")
		check(not places.has(place), "Two players must not share a place")
		places[place] = true

	# Tie on gates passed breaks on the distance still to run.
	var gate: Vector3 = node._gate_ground_position("splitscreen_gate_0")
	var first: Dictionary = node._race_progress(0)
	var second: Dictionary = node._race_progress(1)
	check(first.passed == second.passed, "Both players start on equal progress")
	node.players[0].vehicle.global_position = gate + Vector3(4.0, 0.0, 0.0)
	node.players[1].vehicle.global_position = gate + Vector3(40.0, 0.0, 0.0)
	check(node.standings()[0] == 0, "The player nearer the next gate leads")
	check(node.place_of(0) == 1 and node.place_of(1) == 2, "Places follow the standings")
	node.players[0].vehicle.global_position = gate + Vector3(40.0, 0.0, 0.0)
	node.players[1].vehicle.global_position = gate + Vector3(4.0, 0.0, 0.0)
	check(node.standings()[0] == 1, "Leading changes with the distance")
	check(node._race_progress(1).remaining < node._race_progress(0).remaining, "Remaining distance tracks position")

	# Finishing time formatting is minutes:seconds,tenths.
	check(node._format_time(0.0) == "0:00,0", "Zero time formats cleanly")
	check(node._format_time(74.25) == "1:14,2", "Times roll over into minutes")

	# Banner text per phase, driven by a synthetic state.
	var banner_order: Array[int] = [0, 1]
	check(node._banner_text(0, {"phase": "countdown", "countdown_remaining_seconds": 2.4}, banner_order, false) == "3",
		"Countdown rounds up to whole seconds")
	check(node._banner_text(0, {"phase": "countdown", "countdown_remaining_seconds": 0.2}, banner_order, false) == "1",
		"Countdown never shows zero")
	check(node._banner_text(0, {"phase": "racing", "elapsed_seconds": 0.5}, banner_order, false) == "LOS!",
		"The start signal shows briefly")
	check(node._banner_text(0, {"phase": "racing", "elapsed_seconds": 9.0}, banner_order, false) == "",
		"The banner clears once the race is under way")
	node.players[0].place = 2
	check(node._banner_text(0, {"phase": "finished"}, banner_order, false) == "PLATZ 2",
		"A finished player sees its own place")
	node.players[0].finish_time = 74.25
	node.players[1].finish_time = 80.0
	var table: String = node._banner_text(0, {"phase": "finished"}, banner_order, true)
	check(table.begins_with("ZIEL"), "The closing table is headed")
	check(table.contains("1.") and table.contains("2."), "The closing table ranks every player")
	check(table.contains("1:14,2"), "The closing table shows finishing times")
	node.players[0].place = 0
	node.players[0].finish_time = 0.0
	node.players[1].finish_time = 0.0


# Simulated pads: device 0 must drive only player 1, device 1 only player 2.
# Without real hardware the device list is injected via node.pad_override
# and the pads are driven through Input.parse_input_event.
func _pad_motion(device: int, axis: int, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = device
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)


func _pad_button(device: int, button: int, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)


func _check_pad_routing(node) -> void:
	const Adapter = preload("res://vehicles/gamepad_input_adapter.gd")
	if not Input.get_connected_joypads().is_empty():
		return # Real pads attached: synthetic ids would collide.
	node.pad_override = [1, 0]
	for player: Dictionary in node.players:
		player.pad_device = -1
	node._assign_pads()
	check(int(node.players[0].pad_device) == 0, "Controller 0 belongs to player 1")
	check(int(node.players[1].pad_device) == 1, "Controller 1 belongs to player 2")
	check(node._player_input(0) == 0 and node._player_input(1) == 0, "Idle pads yield neutral input")

	_pad_motion(0, JOY_AXIS_TRIGGER_RIGHT, 1.0)
	Input.flush_buffered_events()
	check(((node._player_input(0) >> 8) & 4) != 0, "RT on pad 0 accelerates player 1")
	check(node._player_input(1) == 0, "RT on pad 0 leaves player 2 untouched")
	_pad_motion(0, JOY_AXIS_TRIGGER_RIGHT, 0.0)

	_pad_button(1, JOY_BUTTON_A, true)
	Input.flush_buffered_events()
	check(((node._player_input(1) >> 8) & 4) != 0, "A on pad 1 accelerates player 2")
	check(node._player_input(0) == 0, "A on pad 1 leaves player 1 untouched")
	_pad_button(1, JOY_BUTTON_A, false)

	_pad_motion(1, JOY_AXIS_TRIGGER_LEFT, 1.0)
	_pad_button(1, JOY_BUTTON_X, true)
	Input.flush_buffered_events()
	var braking: int = (node._player_input(1) >> 8) & 255
	check((braking & 2) != 0 and (braking & 1) != 0, "LT brakes and X reverses player 2")
	check(node._player_input(0) == 0, "Brake on pad 1 leaves player 1 untouched")
	_pad_motion(1, JOY_AXIS_TRIGGER_LEFT, 0.0)
	_pad_button(1, JOY_BUTTON_X, false)

	_pad_motion(0, JOY_AXIS_LEFT_X, 1.0)
	Input.flush_buffered_events()
	var steer_stick: int = (node._player_input(0) >> 16) & 255
	check(steer_stick > 127, "Left stick right steers player 1 right like the keyboard")
	check(node._player_input(1) == 0, "Stick on pad 0 leaves player 2 untouched")
	_pad_motion(0, JOY_AXIS_LEFT_X, 0.0)
	_pad_button(0, JOY_BUTTON_DPAD_RIGHT, true)
	Input.flush_buffered_events()
	check(((node._player_input(0) >> 16) & 255) == steer_stick, "D-pad right steers like the full stick")
	_pad_button(0, JOY_BUTTON_DPAD_RIGHT, false)
	Input.flush_buffered_events()
	check(node._player_input(0) == 0 and node._player_input(1) == 0, "Released pads return to neutral")

	_pad_button(1, JOY_BUTTON_START, true)
	Input.flush_buffered_events()
	check(Adapter.pad_buttons(1, [0, 1]).pause and not Adapter.pad_buttons(0, [0, 1]).pause, "Start is reported per pad")
	_pad_button(1, JOY_BUTTON_START, false)

	# The car itself: only player 1's vehicle receives pad 0 throttle.
	_pad_motion(0, JOY_AXIS_TRIGGER_RIGHT, 1.0)
	Input.flush_buffered_events()
	node.players[0].vehicle.set_raw_input(node._player_input(0))
	node.players[1].vehicle.set_raw_input(node._player_input(1))
	check(node._player_input(0) != node._player_input(1), "Only the matching car gets the pad input")
	_pad_motion(0, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	Input.flush_buffered_events()

	# Unplugging pad 0 frees player 1 without stealing player 2's pad.
	node.pad_override = [1]
	node._assign_pads()
	check(int(node.players[0].pad_device) == -1, "Unplugged pad leaves player 1 on keyboard")
	check(int(node.players[1].pad_device) == 1, "Player 2 keeps controller 1")
	node.pad_override = null
	node._assign_pads()
	node.players[0].vehicle.set_raw_input(0)
	node.players[1].vehicle.set_raw_input(0)