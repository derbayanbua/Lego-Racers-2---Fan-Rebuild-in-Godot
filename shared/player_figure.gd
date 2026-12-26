# The player's figure: what the four stored choices (head piece, face, torso,
# legs, 0..7 each; shared/player_settings.gd) stand for, and the figure as driver.
#
# Decoded: part table 0x544BF4 (value -> icon in GAME DATA/FRONTEND/BODY PARTS);
# a value picks one of the last eight entries of HEADS, FACES, TORSOS and LEGS.TXT
# (0x4648C0, 0x4653B0). Driver (0x44F820): seat + 0.2 upwards, pose
# DRIVE_CENTRE; into a bend he leans over to DRIVE_LEFT / DRIVE_RIGHT: 4 per
# second towards the steering, always 1 per second back (0x44FAC0). The seat is the part of the chassis model textured SEAT_POS: mean
# of its corners in x and z, the highest one in y (0x4686FC -> 0x405CF0).
# [A] cars without that part carry no driver. An impact throws him forwards or
# back for 0.2 s (0x44FE60, 0x44FC3D), 0.2 per step, 4 per second back again.
extends RefCounted

const FilmActor = preload("res://gameplay/story/film_actor.gd")
const PlayerSettings = preload("res://shared/player_settings.gd")
const SEAT_LIFT := Vector3(0.0, 0.2, 0.1) # 0x52F6E4, raw z -0.1 0x52F3C8

# In the order of the stored values: [icon, name in the list].
const HATS := [["HAT_WORKMAN", "PLAYER7"], ["HAT_BUSH", "PLAYER6"], ["HAT_CAP", "PLAYER4"], ["HAT_FIREMAN", "PLAYER3"],
	["HAT_HELMET1", "PLAYER2"], ["HAT_HELMET2", "PLAYER5"], ["HAT_STUNT", "PLAYER1"], ["HAT_ARCTIC", "PLAYER8"]]
const FACES := [["HEAD_GOOFY", "PLAYER ONE"], ["HEAD_SANISTER", "PLAYER TWO"], ["HEAD_ROCK_RAIDER", "PLAYER THREE"], ["HEAD_MAN", "PLAYER FOUR"],
	["HEAD_JACK", "PLAYER FIVE"], ["HEAD_GIRL2", "PLAYER SIX"], ["HEAD_GIRL1", "PLAYER SEVEN"], ["HEAD_ICE_QUEEN", "PLAYER EIGHT"]]
const TORSOS := [["TORSO_CAPTAIN_ROSS", "PLAYER EIGHT"], ["TORSO_GIRL", "PLAYER FIVE"], ["TORSO_GOOFY", "PLAYER ONE"], ["TORSO_PILOT", "PLAYER SIX"],
	["TORSO_ROCK_RAIDER", "PLAYER THREE"], ["TORSO_SHERIFF", "PLAYER FOUR"], ["TORSO_SPACE_RANGER", "PLAYER TWO"], ["TORSO_WORKMAN", "PLAYER SEVEN"]]
const LEGS := [["LEGS_YELLOW_BLACK", "PLAYER FOUR"], ["LEGS_RED", "PLAYER FIVE"], ["LEGS_ORANGE", "PLAYER SEVEN"], ["LEGS_GREEN", "PLAYER ONE"],
	["LEGS_GREY_GREY", "PLAYER THREE"], ["LEGS_BROWN", "PLAYER SIX"], ["LEGS_BLUE_BLACK", "PLAYER EIGHT"], ["LEGS_BLACK_GREY", "PLAYER TWO"]]
const PARTS := [HATS, FACES, TORSOS, LEGS]


# Clothes for FilmActor.build(and dress(.
static func clothes(figure: Array) -> Array:
	return range(4).map(func(i): return PARTS[i][figure[i]][1])


# Origin of the driver in the space of the given node, INF without a seat.
static func seat(car: Node3D) -> Vector3:
	var sum := Vector3.ZERO
	var count: int = 0
	var top: float = -INF
	for part: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		for s: int in range(part.mesh.get_surface_count()):
			var material: Material = part.mesh.surface_get_material(s)
			if material == null or not material.resource_name.to_lower().begins_with("seat_pos"):
				continue
			var at: Transform3D = part.transform
			var node: Node = part.get_parent()
			while node != car:
				at = node.transform * at
				node = node.get_parent()
			for corner: Vector3 in part.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				corner = at * corner
				sum += corner
				top = maxf(top, corner.y)
				count += 1
	return Vector3(sum.x / count, top, sum.z / count) + SEAT_LIFT if count > 0 else Vector3.INF


static func add_driver(vehicle: Node3D, index: int) -> void:
	if vehicle.has_node("Driver"):
		return
	seat_driver(vehicle, "PLAYER", clothes(PlayerSettings.of(index).figure))


static func seat_driver(vehicle: Node3D, look: String, worn: Array = []) -> void:
	var at: Vector3 = seat(vehicle)
	if not at.is_finite():
		return
	var driver = FilmActor.new()
	driver.name = "Driver"
	vehicle.add_child(driver)
	driver.position = at
	driver.tree_exiting.connect(FilmActor.release)
	if not driver.build("PLAYER", look, "drive_centre", worn):
		return
	var poses := AnimationNodeBlendSpace2D.new()
	for pose: Array in [["drive_left", Vector2(-1, 0)], ["drive_centre", Vector2.ZERO], ["drive_right", Vector2(1, 0)],
			["crash_front", Vector2(0, 1)], ["crash_rear", Vector2(0, -1)]]:
		var node := AnimationNodeAnimation.new()
		node.animation = pose[0]
		poses.add_blend_point(node, pose[1], -1, pose[0])
	var tree := AnimationTree.new()
	tree.name = "Lean"
	tree.tree_root = poses
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	driver.add_child(tree)
	tree.anim_player = tree.get_path_to(driver.player)
	tree.active = true
	tree.advance(0.0)


# steer: above 0 is left, like the wheel angle. impact: 1 hit in front, -1 behind.
static func lean(driver: Node3D, steer: float, delta: float, impact: float = 0.0) -> void:
	var tree: AnimationTree = driver.get_node_or_null("Lean")
	if tree == null:
		return
	var state: Vector2 = driver.get_meta("lean", Vector2.ZERO) # bend, impact
	var value: float = state.x
	if absf(steer) > 0.01: # [A] the wheel angle stands for the pressed key
		value = clampf(value - signf(steer) * 4.0 * delta, -1.0, 1.0)
	state.x = move_toward(value, 0.0, delta)
	state.y = move_toward(clampf(state.y + impact * 0.2 * 30.0 * delta, -1.0, 1.0), 0.0, 4.0 * delta)
	driver.set_meta("lean", state)
	tree.set("parameters/blend_position", Vector2(state.x * (1.0 - absf(state.y)), state.y))
	tree.advance(delta)
