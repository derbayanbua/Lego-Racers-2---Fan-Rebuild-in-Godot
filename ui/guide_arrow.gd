# Arrow of one view that shows the way to the next gate (0x4310A0, model
# HUD/3D ARROW). It floats 20 ahead of the camera; within 100 of the gate and
# with the gate in sight it hangs over it and points down. Between both places
# it flies at 80 per second.
# Rebuild: only its own view draws it (render layers 17..20 as in
# worlds/world_effects.gd); hills in between may hide it.
extends Node3D

const WorldCache = preload("res://assets/world_cache_root.gd")
const LH = preload("res://shared/lh_to_godot.gd")
const MODEL: String = "models/GAME_DATA/HUD/3D_ARROW/3D_ARROW.gltf"
const VIEW_BIT: int = 16
const AHEAD: float = 20.0
const HEIGHTS := [11.0, 5.0, 15.0] # full screen, half as high, half as wide
const OVER: float = 8.0
const NEAR: float = 100.0
const IN_SIGHT: float = 0.65
const FLIGHT: float = 80.0

var race = null
var index: int = 0
var over: bool = false
var flying: bool = false
var _age: float = 0.0
var _model: Node3D = null


func setup(owner_race: Node, player_index: int) -> void:
	race = owner_race
	index = player_index
	name = "GuideArrow%d" % (index + 1)
	visible = false
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	var file: String = str(models.get("root", "")) + MODEL
	if not FileAccess.file_exists(file):
		return
	_model = LH.load_gltf(file)
	add_child(_model)
	for mesh: Node in _model.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = 1 << (VIEW_BIT + index)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _process(delta: float) -> void:
	if _model == null or not race.ready_for_race or index >= race.players.size():
		return
	var aim: Dictionary = race.guide_target(index)
	var shown: bool = not aim.is_empty()
	var camera: Camera3D = race.players[index].camera
	if shown and not visible:
		camera.cull_mask = camera.cull_mask & ~(0xF << VIEW_BIT) | 1 << (VIEW_BIT + index)
		over = false
		flying = false
		global_position = _rest(camera)
	visible = shown
	if shown:
		step(delta, camera, aim)


func _rest(camera: Camera3D) -> Vector3:
	var view: Vector2 = camera.get_viewport().get_visible_rect().size
	var height: float = HEIGHTS[1 if view.x > view.y * 2.2 else 2 if view.x < view.y else 0]
	return camera.global_position + camera.global_basis * Vector3(0, height, -AHEAD)


# Over the gate when it is near and in front (0x4313F6..0x4314DB).
static func in_front(eye: Transform3D, aim: Dictionary) -> bool:
	var way: Vector3 = aim.position - eye.origin
	var ahead: Vector3 = -eye.basis.z
	if way.length() > NEAR:
		return false
	if way.length() < float(aim.radius):
		var through: Vector3 = aim.normal if way.dot(aim.normal) >= 0.0 else -aim.normal
		return ahead.dot(through) >= 0.0
	return way.normalized().dot(ahead) >= IN_SIGHT


func step(delta: float, camera: Camera3D, aim: Dictionary) -> void:
	_age += delta
	var eye: Transform3D = camera.global_transform
	var wanted: bool = in_front(eye, aim)
	if wanted != over:
		over = wanted
		flying = true
	var place: Vector3 = aim.position + Vector3.UP * OVER if over else _rest(camera)
	var up: Vector3 = eye.basis.y
	var ahead: Vector3 = aim.position - eye.origin
	if flying:
		global_position = global_position.move_toward(place, FLIGHT * delta)
		flying = global_position.distance_to(place) > 0.1
		up = Vector3.UP
		ahead = aim.position - global_position
	else:
		global_position = place
		if over:
			up = Vector3(-eye.basis.z.x, 0.0, -eye.basis.z.z).normalized()
			ahead = Vector3.DOWN
	ahead -= up * ahead.dot(up)
	if ahead.length_squared() > 0.001:
		global_basis = global_basis.orthonormalized().slerp(Basis.looking_at(ahead.normalized(), up), 1.0 - pow(0.1, delta * 30.0))
	_model.position.z = 0.0 if flying else -sin(10.0 * _age) * (0.2 if over else 0.5)
