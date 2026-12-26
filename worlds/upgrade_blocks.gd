# Rebuild design (NOT an original asset): the three mandatory multiplayer
# blocks for the car builder - engine, tyres, shield - in the colours of each
# world. Level 1..5 is shown by the number of gold studs on top.
# Built procedurally from primitives so nothing original is copied.
extends RefCounted

const KINDS := ["engine", "tyres", "shield"]
const WORLDS := ["sandy", "arctic", "mars", "dino", "carcraze"]
const STUD_RADIUS := 0.12
const STUD_HEIGHT := 0.08
const UNIT := 0.4 # one stud pitch, 2x2 block = 0.8 like the original bricks

# [design] world palettes: base, accent, detail
const PALETTE := {
	"sandy": [Color(0.96, 0.78, 0.12), Color(0.80, 0.10, 0.10), Color(0.15, 0.15, 0.18)],
	"arctic": [Color(0.92, 0.95, 1.0), Color(0.35, 0.65, 0.95), Color(0.20, 0.25, 0.35)],
	"mars": [Color(0.75, 0.25, 0.12), Color(0.60, 0.62, 0.66), Color(0.12, 0.12, 0.14)],
	"dino": [Color(0.30, 0.55, 0.20), Color(0.55, 0.35, 0.18), Color(0.95, 0.85, 0.30)],
	"carcraze": [Color(0.45, 0.15, 0.70), Color(0.10, 0.90, 0.80), Color(0.10, 0.10, 0.12)],
}
const GOLD := Color(1.0, 0.80, 0.20)


static func world_of(chassis_world: String) -> String:
	var w := chassis_world.to_lower().replace(" ", "")
	return w if PALETTE.has(w) else "sandy"


# Returns a Node3D whose origin is the bottom centre of a 2x2 block.
static func build(kind: String, world: String, level: int) -> Node3D:
	var pal: Array = PALETTE.get(world_of(world), PALETTE.sandy)
	var root := Node3D.new()
	root.name = "Upgrade_%s_%s_L%d" % [kind, world_of(world), level]
	_box(root, Vector3(0.8, 0.48, 0.8), Vector3(0, 0.24, 0), pal[0])
	# studs: gold ones show the level (1..5 of the 4 studs + centre)
	var spots := [Vector3(-0.2, 0, -0.2), Vector3(0.2, 0, -0.2), Vector3(-0.2, 0, 0.2), Vector3(0.2, 0, 0.2), Vector3(0, 0, 0)]
	for i in range(4):
		_stud(root, spots[i] + Vector3(0, 0.48, 0), GOLD if i < level else pal[0])
	if level >= 5:
		_stud(root, spots[4] + Vector3(0, 0.48, 0), GOLD)
	match kind:
		"engine":
			# two pistons and an exhaust
			for x in [-0.2, 0.2]:
				_cyl(root, 0.09, 0.30, Vector3(x, 0.63, 0.25), pal[2], Vector3.ZERO)
			_cyl(root, 0.06, 0.45, Vector3(0.32, 0.45, -0.45), pal[1], Vector3(PI / 2, 0, 0))
			_box(root, Vector3(0.82, 0.12, 0.3), Vector3(0, 0.30, -0.25), pal[1])
		"tyres":
			# small wheels on both sides
			for x in [-0.48, 0.48]:
				_cyl(root, 0.22, 0.14, Vector3(x, 0.24, 0), pal[2], Vector3(0, 0, PI / 2))
				_cyl(root, 0.10, 0.16, Vector3(x, 0.24, 0), pal[1], Vector3(0, 0, PI / 2))
		"shield":
			# front plate with an emblem
			_box(root, Vector3(0.9, 0.56, 0.08), Vector3(0, 0.30, 0.46), pal[1])
			_box(root, Vector3(0.3, 0.3, 0.04), Vector3(0, 0.32, 0.52), GOLD)
	return root


static func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.4
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, c: Color) -> void:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = _mat(c)
	mi.position = pos
	parent.add_child(mi)


static func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, c: Color, rot: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = r
	mesh.bottom_radius = r
	mesh.height = h
	mi.mesh = mesh
	mi.material_override = _mat(c)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)


static func _stud(parent: Node3D, pos: Vector3, c: Color) -> void:
	_cyl(parent, STUD_RADIUS, STUD_HEIGHT, pos + Vector3(0, STUD_HEIGHT / 2, 0), c, Vector3.ZERO)
