# The ghost of a time attack (0x44A5F0, 0x44A710, 0x44A780): a pale copy of the
# car drives the fastest lap since the start once more, always from the line on.
# It touches nothing and makes no sound; after its last place it is gone.
# Rebuild: the copy keeps the bricks the car starts with, wheels and driver stand still.
extends Node3D

const ModelMaterial = preload("res://shared/model_material.gd")
const SAMPLE: float = 0.1 # every third step of 1/30 s
const MOST: int = 18000
const LEFT: float = 0.25 # 0.75 see-through

var best: Array[Transform3D] = []
var _way: Array[Transform3D] = []
var _length: float = 0.0 # s of `best`
var _clock: float = 0.0


func setup(car: Node3D) -> void:
	name = "GhostCar"
	visible = false
	var pale: Dictionary = {}
	for mesh: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if not mesh.is_visible_in_tree() or mesh.mesh == null:
			continue
		var copy := MeshInstance3D.new()
		copy.mesh = mesh.bake_mesh_from_current_skeleton_pose() if mesh.skin != null else mesh.mesh
		if copy.mesh == null: # nothing to bake without a renderer
			copy.mesh = mesh.mesh
		copy.transform = car.global_transform.affine_inverse() * mesh.global_transform
		copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		copy.layers = mesh.layers
		add_child(copy)
		for surface: int in range(copy.mesh.get_surface_count()):
			var shown: Material = mesh.get_active_material(surface)
			if not pale.has(shown):
				pale[shown] = _pale(shown)
			copy.set_surface_override_material(surface, pale[shown])


static func _pale(shown: Material) -> Material:
	if shown is ShaderMaterial and shown.has_meta(&"look"):
		var faded: ShaderMaterial = ModelMaterial.faded(shown)
		var whole: Variant = shown.get_shader_parameter("opacity")
		faded.set_shader_parameter("opacity", (1.0 if whole == null else float(whole)) * LEFT)
		return faded
	var plain: BaseMaterial3D = shown.duplicate() if shown is BaseMaterial3D else StandardMaterial3D.new()
	plain.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	plain.albedo_color.a *= LEFT
	return plain


# One step of the race: notes where the car is and moves the ghost on.
func step(car: Node3D, delta: float) -> void:
	if _way.size() < MOST and _clock + 0.001 >= _way.size() * SAMPLE:
		_way.append(car.global_transform)
	_clock += delta
	visible = not best.is_empty() and _clock < _length
	if visible:
		var at: float = _clock / SAMPLE
		var i: int = mini(int(at), best.size() - 1)
		var last: bool = i + 1 >= best.size() - 1 # a shorter piece
		var piece: float = maxf(_length - i * SAMPLE, 0.001) if last else SAMPLE
		global_transform = best[i].interpolate_with(best[mini(i + 1, best.size() - 1)], clampf((_clock - i * SAMPLE) / piece, 0.0, 1.0))


# Over the line: the first and every fastest lap becomes the ghost's.
func lap(car: Node3D, fastest: bool) -> void:
	if fastest and _way.size() < MOST:
		_way.append(car.global_transform)
		best = _way
		_length = _clock
	_way = []
	_clock = 0.0
	visible = false
