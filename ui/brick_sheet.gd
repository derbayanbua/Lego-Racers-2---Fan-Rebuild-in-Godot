# One picture with every brick, chassis and prebuilt car, for the palette of the
# car builder. Drawn once, a few models per frame.
extends SubViewport

const CustomModel = preload("res://worlds/custom_car_model.gd")
const CELL: int = 96
const COLUMNS: int = 20
const VIEW := Basis(Vector3(0.819, 0.0, -0.574), Vector3(-0.246, 0.903, -0.352), Vector3(0.518, 0.430, 0.739))

var _cells: Dictionary = {} # id, or "car<n>" -> cell
var _queue: Array = []


func _ready() -> void:
	for id: int in CustomModel.chassis_ids():
		_queue.append(id)
	for brick: Dictionary in CustomModel.bricks_in("alle"):
		_queue.append(int(brick.id))
	for i: int in range(CustomModel.templates().size()):
		_queue.append("car%d" % i)
	for key: Variant in _queue:
		_cells[key] = _cells.size()
	size = Vector2i.ONE * CELL * COLUMNS
	own_world_3d = true
	transparent_bg = true
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_CLEAR_COLOR
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	world.environment.ambient_light_energy = 0.6
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-60, 0, 0)
	sun.light_energy = 0.7
	add_child(sun)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = COLUMNS
	camera.far = 20.0
	camera.transform = Transform3D(VIEW.orthonormalized(), VIEW.orthonormalized().z * 10.0)
	add_child(camera)


# What the player looks at is drawn before the rest.
func hurry(keys: Array) -> void:
	var waiting: Array = _queue.filter(func(key: Variant) -> bool: return not keys.has(key))
	_queue = keys.filter(func(key: Variant) -> bool: return _queue.has(key)) + waiting


func icon(key: Variant) -> Texture2D:
	var part := AtlasTexture.new()
	part.atlas = get_texture()
	part.region = Rect2(Vector2(_cells[key] % COLUMNS, _cells[key] / COLUMNS) * CELL, Vector2.ONE * CELL)
	return part


func _process(_delta: float) -> void:
	if _queue.is_empty():
		set_process(false)
		return
	var until: int = Time.get_ticks_msec() + 8
	while not _queue.is_empty() and Time.get_ticks_msec() < until:
		_put(_queue.pop_front())
	render_target_update_mode = SubViewport.UPDATE_ONCE


# Fills its cell, whatever its size is.
func _put(key: Variant) -> void:
	var node: Node3D = CustomModel.brick_node(key) if key is int else CustomModel.build(CustomModel.templates()[int(key.substr(3))])
	if node == null:
		return
	var boxes: Array[AABB] = []
	CustomModel._collect_bounds(node, Transform3D.IDENTITY, boxes)
	if boxes.is_empty():
		node.free()
		return
	var turn: Basis = VIEW.orthonormalized()
	var seen: AABB = Transform3D(turn.inverse()) * boxes[0]
	for box: AABB in boxes:
		seen = seen.merge(Transform3D(turn.inverse()) * box)
	var share: float = 0.9 / maxf(maxf(seen.size.x, seen.size.y), 0.01)
	var cell := Vector3(_cells[key] % COLUMNS + 0.5 - COLUMNS * 0.5, COLUMNS * 0.5 - 0.5 - _cells[key] / COLUMNS, 0.0)
	var holder := Node3D.new()
	holder.transform = Transform3D(Basis.from_scale(Vector3.ONE * share), turn * (cell - seen.get_center() * share))
	holder.add_child(node)
	add_child(holder)