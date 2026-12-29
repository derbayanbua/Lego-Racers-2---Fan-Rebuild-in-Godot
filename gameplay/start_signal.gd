# Start of a race (0x4104A0, lights 0x40FE40): 5 s on the grid, then a red light
# every 0.8 s, all green 0.8 s after the third one: go. Green for 4 s, gone after
# 2 more. Gas pressed as the third light comes on gives a push (0x410280).
extends RefCounted

const ModelMaterial = preload("res://shared/model_material.gd")
const WorldLight = preload("res://shared/world_light.gd")

const GRID_SECONDS: float = 5.0  # 0x52F7BC
const STEP: float = 0.8          # 0x52F7C0
const LIGHTS_SECONDS: float = 4.0 * STEP
const GREEN_SECONDS: float = 4.0 # 0x52F7C4
const FADE_SECONDS: float = 2.0  # 0x52F7C8
const WINDOW: float = 0.25       # 0x52F7D0
const LEAST: float = 0.25        # 0x52F7D8
const DARK := Color(0.1, 0.1, 0.1)
const GLOW: float = 5.0          # 0x52F7E0
# Centre of the gate (record 0x18C) from its model's origin; light and flares stand by it.
const CENTRES := {"": Vector3(0.0, -0.1, -1.0), "VELODROME": Vector3(0.0, -1.61, -1.0), "MECH": Vector3(0.0, 15.21, 0.0)}
const FLARE_SIZE: float = 1.2    # 0x40F28D, two in front of each light (0x40F0E0)

var glow := Color.BLACK # what the lamp throws on its surroundings
var _gate: Node3D
var _centre: Vector3
var _lamps: Array = [] # materials by light
var flares: Array = [] # [node, node] by light
var _held: Dictionary = {} # push earned so far by player, 0 = gas not pressed


# The materials LIGHT1..3 of the start gate's model (numbers 1..3).
func add_gate(gate: Node3D, model: String = "START_LIGHTS") -> void:
	var kind: String = "MECH" if model.contains("MECH") else "VELODROME" if model.contains("VELODROME") else ""
	_centre = CENTRES[kind]
	_lamps = [[], [], []]
	flares = [[], [], []]
	for mesh: MeshInstance3D in gate.find_children("*", "MeshInstance3D", true, false):
		for surface: int in range(mesh.mesh.get_surface_count()):
			var material: Material = mesh.get_active_material(surface)
			var parts: PackedStringArray = material.resource_name.split("#") if material != null else PackedStringArray()
			if parts.size() == 2 and parts[1] in ["1", "2", "3"]:
				var lamp: ShaderMaterial = material.duplicate() # only their own light
				mesh.set_surface_override_material(surface, lamp)
				_lamps[int(parts[1]) - 1].append(lamp)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * FLARE_SIZE
	for i: int in range(6):
		var flare := MeshInstance3D.new()
		flare.mesh = quad
		flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var look := StandardMaterial3D.new()
		look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		look.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		look.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		look.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		look.disable_fog = true
		look.albedo_texture = preload("res://gameplay/weapons/weapon_manager.gd").effect_texture("start_flare")
		flare.material_override = look
		flare.position = _centre + (Vector3(0.0, 2.4, 1.3) if kind == "MECH" else Vector3(0.0, 0.3, 2.6)) + Vector3((i / 2 - 1) * 2.0, 0.6 if i % 2 == 0 else -0.6, 0.0)
		gate.add_child(flare)
		flares[i / 2].append(flare)
	_gate = gate
	show_at(-1.0)


func lamp_count() -> int:
	return _lamps.filter(func(l: Array) -> bool: return not l.is_empty()).size()


# time: seconds since the lights were switched on, negative before.
func show_at(time: float) -> void:
	var fade: float = clampf((LIGHTS_SECONDS + GREEN_SECONDS + FADE_SECONDS - time) / FADE_SECONDS, 0.0, 1.0)
	var go: bool = time >= LIGHTS_SECONDS
	for i: int in range(_lamps.size()):
		for lamp: ShaderMaterial in _lamps[i]:
			ModelMaterial.set_glow(lamp, Color(0.0, fade, 0.0) if go else Color.RED if time >= STEP * (i + 1) else DARK)
		for flare: MeshInstance3D in flares[i]:
			flare.visible = fade > 0.0 and time >= STEP * (i + 1)
			flare.material_override.albedo_color = Color(0.0, fade, 0.0) if go else Color.RED
	var before: Color = glow
	glow = Color(0.0, fade, 0.0) if go else Color.RED if time >= STEP else Color.BLACK
	if glow != before and _gate != null and _gate.is_inside_tree():
		WorldLight.lamp("start lights", _gate.global_transform * (_centre + Vector3(0.0, 0.1, 2.0)), Vector3(glow.r, glow.g, glow.b) * GLOW, 30.0, Vector3(0.0, 1.0, 0.0)) # 0x40F554, 0x4BEE30


# What pressing the gas is worth: -1 too early, 0 too late, else 0.25..1.
static func worth(time: float) -> float:
	var off: float = time - 3.0 * STEP
	if time < STEP or off < -WINDOW:
		return -1.0
	if off > WINDOW:
		return 0.0
	return (WINDOW - absf(off)) * (1.0 - LEAST) / WINDOW + LEAST


func gas(who: int, pressed: bool, time: float) -> void:
	if not pressed:
		_held[who] = 0.0
	elif float(_held.get(who, 0.0)) == 0.0:
		_held[who] = worth(time)


# The push of a player at the start, 0 = none. Clears it.
func take(who: int) -> float:
	var value: float = maxf(float(_held.get(who, 0.0)), 0.0)
	_held.erase(who)
	return value