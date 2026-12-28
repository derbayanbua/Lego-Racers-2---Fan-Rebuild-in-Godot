# Places the original Sandy Island scenery (cGeneralStatic) from the
# exported bundles. Nothing is invented: model, position and orientation come
# from sandy-world-objects-v1 (SANDY.WRL placements), geometry and textures
# from source-models-gltf-v1 (decoded MD2 with original texture pixels).
#
# Open points (documented, not guessed further):
#  - colliders come from the original COLD block, exported as <name>-colonly
#    nodes (source-models-gltf-v1); runtime GLTFDocument does not apply that
#    hint, so it is converted here. Models with an empty COLD block (the
#    original regenerates those at runtime) stay without collision; COLD
#    spheres/boxes come from the node extras;
#  - the glTF export is untransformed raw MD2 space (left-handed, +Y up, proven
#    by the analysis e18a6d9); models and placements are converted once
#    to Godot axes with shared/lh_to_godot.gd.
extends RefCounted

const WorldCache = preload("res://assets/world_cache_root.gd")
const LH = preload("res://shared/lh_to_godot.gd")
# cThePits is left out: its model renders as a closed block around the start
# grid, the original in-race presentation of the pits is not established.
const CLASSES := ["cGeneralStatic"]
# Targets of the cWaterFall records: own nodes, worlds/world_water.gd moves their picture.
const FALLS := ["s_waterfall1", "s_waterfall2", "water_pipe_flow", "water_pipe_flow2", "big_rockfall1", "big_rockfall2"]


# Adds the objects under parent. Returns {ok, error, placed, models, missing}.
# Original layer filter (worlds/world_layers.gd), set by the race; null = all.
static var layer_filter = null


static func build(parent: Node3D) -> Dictionary:
	var objects: Dictionary = WorldCache.resolve_world_objects_bundle()
	if not objects.get("ok", false):
		return {"ok": false, "error": "world objects: %s" % str(objects.get("error", ""))}
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	if not models.get("ok", false):
		return {"ok": false, "error": "models: %s" % str(models.get("error", ""))}
	# Raw left-handed placements, converted once to Godot axes (shared/lh_to_godot.gd).
	var data = LH.load_objects(objects.root + "objects.json")
	if not data is Dictionary:
		return {"ok": false, "error": "objects.json invalid"}
	var root := Node3D.new()
	root.name = "OriginalScenery"
	parent.add_child(root)
	var cache := {}
	var placements := {} # model path -> Array[Transform3D]
	var placed := 0
	var missing := 0
	for p: Dictionary in data.get("placements", []):
		preload("res://ui/loading_screen.gd").tick()
		if not CLASSES.has(p.get("class", "")) or not p.get("model_gltf_exists", false):
			continue
		if layer_filter != null and not layer_filter.active(p):
			continue
		var path: String = models.root + str(p.model_gltf)
		if not cache.has(path):
			cache[path] = _load(path)
			for body: Node in cache[path].find_children("*", "StaticBody3D", true, false) if cache[path] != null else []:
				body.set_meta(&"lr2_surface", int(p.get("param_u32_88", 0))) # worlds/ground_look.gd
		var proto: Node3D = cache[path]
		if proto == null:
			missing += 1
			continue
		var m: Array = p.matrix
		var pos: Array = p.position
		var xf := Transform3D(Basis(
			Vector3(m[0], m[3], m[6]), Vector3(m[1], m[4], m[7]), Vector3(m[2], m[5], m[8])),
			Vector3(pos[0], pos[1], pos[2]))
		if FALLS.has(str(p.get("name", ""))):
			var fall: Node3D = proto.duplicate()
			fall.transform = xf
			fall.set_meta(&"lr2_record", str(p.name))
			root.add_child(fall)
			placed += 1
			continue
		if not placements.has(path):
			placements[path] = []
		placements[path].append(xf)
		placed += 1
	var culler = _make_culler() if use_instancing and occlusion_enabled else null
	var stats := {"multimeshes": 0, "duplicated": 0, "occludable": 0}
	for path: String in placements:
		preload("res://ui/loading_screen.gd").tick()
		var proto: Node3D = cache[path]
		if use_instancing and _instanceable(proto):
			_add_instanced(root, proto, placements[path], culler, stats)
		else:
			for xf: Transform3D in placements[path]:
				var node: Node3D = proto.duplicate()
				node.transform = xf
				root.add_child(node)
				stats.duplicated += 1
	if culler != null:
		if culler.chunks.is_empty():
			culler.free()
		else:
			root.add_child(culler)
	for proto: Variant in cache.values():
		if proto != null:
			(proto as Node).free()
	return {"ok": placed > 0, "error": "" if placed > 0 else "no objects placed",
		"placed": placed, "models": cache.size(), "missing": missing,
		"multimeshes": stats.multimeshes, "duplicated": stats.duplicated,
		"occludable_chunks": stats.occludable}


# --- render performance (same look: identical meshes, materials, transforms) --
# Placements of one model are merged per chunk into MultiMeshInstance3D nodes
# (one draw per mesh surface and chunk instead of one per placement). Chunks
# follow the level-2 grid (128 units) of the original occlusion table, so the
# engine still frustum-culls per chunk and render_occlusion_culler.gd can hide
# chunks the terrain covers. Set use_instancing false for the old per-node path.
static var use_instancing: bool = true
static var occlusion_enabled: bool = true
const CHUNK_LEVEL := 2
const CHUNK_SIZE := 128.0
const GRID_ORIGIN := -512.0
const OCCLUSION_BUNDLE := "world-terrains-v1/sandy-sandy-island"
const Culler = preload("res://worlds/render_occlusion_culler.gd")
const GraphicsSettings = preload("res://shared/graphics_settings.gd")


static func _make_culler(bundle_id: String = OCCLUSION_BUNDLE):
	var bundle: Dictionary = WorldCache._resolve_bundle(bundle_id)
	if not bundle.get("ok", false):
		return null
	var culler = Culler.new()
	culler.name = "OcclusionCuller"
	if not culler.setup(Culler.load_from(bundle.root)):
		culler.free()
		return null
	return culler


# Only plain mesh hierarchies are merged; anything else keeps the old path.
# Converted COLD collision (StaticBody3D + CollisionShape3D) is allowed: it
# stays a real body per placement (see _add_instanced).
static func _instanceable(proto: Node3D) -> bool:
	var nodes: Array = [proto]
	nodes.append_array(proto.find_children("*", "", true, false))
	for n: Node in nodes:
		if _in_body(proto, n):
			continue
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.skin != null or mi.mesh == null:
				return false
			for s: int in range(mi.get_surface_override_material_count()):
				if mi.get_surface_override_material(s) != null:
					return false
		elif n.get_class() != "Node3D":
			return false
	return true


static func _add_instanced(root: Node3D, proto: Node3D, xforms: Array, culler, stats: Dictionary) -> void:
	var parts: Array = []
	var meshes: Array = [proto] if proto is MeshInstance3D else []
	meshes.append_array(proto.find_children("*", "MeshInstance3D", true, false))
	for mi: MeshInstance3D in meshes:
		if not _visible_in(proto, mi) or _in_body(proto, mi):
			continue
		parts.append({"mesh": mi.mesh, "local": _relative(proto, mi),
			"material": mi.material_override, "shadow": mi.cast_shadow})
	# Collision bodies stay per placement (physics unchanged), without visuals.
	var bodies: Array = proto.find_children("*", "CollisionObject3D", true, false)
	if not bodies.is_empty():
		var collision_proto: Node3D = proto.duplicate()
		for mi: Node in collision_proto.find_children("*", "MeshInstance3D", true, false):
			if not _in_body(collision_proto, mi):
				mi.get_parent().remove_child(mi)
				mi.free()
		for xf: Transform3D in xforms:
			var holder: Node3D = collision_proto.duplicate()
			holder.name = proto.name + "_Collision"
			holder.transform = xf
			root.add_child(holder)
			stats["collision_holders"] = int(stats.get("collision_holders", 0)) + 1
		collision_proto.free()
	var chunks := {}
	for xf: Transform3D in xforms:
		preload("res://ui/loading_screen.gd").tick()
		var key := Vector2i(floori((xf.origin.x - GRID_ORIGIN) / CHUNK_SIZE), floori((xf.origin.z - GRID_ORIGIN) / CHUNK_SIZE))
		if culler != null and culler.grids.size() > CHUNK_LEVEL:
			var cell: int = culler.cell_at(CHUNK_LEVEL, xf.origin)
			if cell >= 0:
				var w: int = int(culler.grids[CHUNK_LEVEL].width)
				key = Vector2i(cell % w, cell / w)
		if not chunks.has(key):
			chunks[key] = []
		chunks[key].append(xf)
	var view_range: float = float(GraphicsSettings.profile().get("scenery_range", 0.0))
	for key: Vector2i in chunks:
		var group := Node3D.new()
		group.name = "%s_%d_%d" % [proto.name, key.x, key.y]
		root.add_child(group)
		var top := -INF
		for part: Dictionary in parts:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = part.mesh
			mm.instance_count = chunks[key].size()
			for i: int in range(mm.instance_count):
				var world_xf: Transform3D = chunks[key][i] * part.local
				mm.set_instance_transform(i, world_xf)
				top = maxf(top, (world_xf * part.mesh.get_aabb()).end.y)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = part.material
			mmi.cast_shadow = part.shadow
			if view_range > 0.0:
				mmi.visibility_range_end = view_range
			group.add_child(mmi)
			stats.multimeshes += 1
		var cell_w: int = int(culler.grids[CHUNK_LEVEL].width) if culler != null and culler.grids.size() > CHUNK_LEVEL else 0
		if culler != null and key.x >= 0 and key.y >= 0 and key.x < cell_w and key.y < int(culler.grids[CHUNK_LEVEL].height):
			if culler.add_chunk(group, CHUNK_LEVEL, key.y * cell_w + key.x, top):
				stats.occludable += 1


static func _in_body(ancestor: Node, node: Node) -> bool:
	var cur: Node = node
	while cur != null and cur != ancestor:
		if cur is CollisionObject3D or cur is CollisionShape3D:
			return true
		cur = cur.get_parent()
	return false


static func _visible_in(ancestor: Node3D, node: Node3D) -> bool:
	var cur: Node = node
	while cur != null:
		if cur is Node3D and not (cur as Node3D).visible:
			return false
		if cur == ancestor:
			return true
		cur = cur.get_parent()
	return true


# collide: keep the original COLD shapes (scenery); weapon models go without.
static func _load(path: String, collide: bool = true) -> Node3D:
	var state := GLTFState.new()
	# Converted to Godot axes (vertices, normals, winding, node transforms).
	var scene := LH.load_gltf(path, state)
	if scene != null:
		var extras := {}
		for n in state.json.get("nodes", []):
			if str(n.get("name", "")).ends_with("-colonly") and n.has("extras"):
				extras[str(n.name)] = n.extras
		if collide:
			_convert_collision(scene, extras)
		else:
			for n in scene.find_children("*-colonly", "Node3D", true, false):
				n.get_parent().remove_child(n)
				n.free()
	return scene


# Turns every *-colonly node (a mesh, or a group holding meshes) into one static
# trimesh body and drops the visual.
static func _convert_collision(scene: Node3D, extras: Dictionary = {}) -> void:
	for node: Node in scene.find_children("*-colonly", "Node3D", true, false):
		var holder := node as Node3D
		var meshes: Array = [holder] if holder is MeshInstance3D else []
		meshes.append_array(holder.find_children("*", "MeshInstance3D", true, false))
		var body := StaticBody3D.new()
		body.name = holder.name.trim_suffix("-colonly") + "_Collision"
		for m in meshes:
			var mesh_node := m as MeshInstance3D
			if mesh_node.mesh == null:
				continue
			var shape := CollisionShape3D.new()
			shape.shape = mesh_node.mesh.create_trimesh_shape()
			# shape transform relative to the holder
			shape.transform = holder.global_transform.affine_inverse() * mesh_node.global_transform if holder.is_inside_tree() else _relative(holder, mesh_node)
			body.add_child(shape)
		_add_primitive_shapes(body, extras.get(str(holder.name), {}))
		body.transform = holder.transform
		var parent := holder.get_parent()
		parent.remove_child(holder)
		holder.free()
		if body.get_child_count() > 0:
			parent.add_child(body)
		else:
			body.free()


# COLD spheres and boxes from the glTF node extras. [assumption] box basis is
# row-major (only identity bases observed in the exported Sandy models).
static func _add_primitive_shapes(body: StaticBody3D, ex: Dictionary) -> void:
	for s in ex.get("spheres", []):
		var sphere := SphereShape3D.new()
		sphere.radius = float(s.radius)
		var cs := CollisionShape3D.new()
		cs.shape = sphere
		cs.position = LH.vec(s.centre)
		body.add_child(cs)
	for b in ex.get("boxes", []):
		var box := BoxShape3D.new()
		box.size = Vector3(b.halfExtents[0], b.halfExtents[1], b.halfExtents[2]) * 2.0
		var r: Array = b.basis
		var cs := CollisionShape3D.new()
		cs.shape = box
		# Raw COLD box: centre z -> -z, basis S*B*S (no negative scale for physics).
		cs.transform = Transform3D(LH.basis(Basis(Vector3(r[0][0], r[1][0], r[2][0]), Vector3(r[0][1], r[1][1], r[2][1]), Vector3(r[0][2], r[1][2], r[2][2]))), LH.vec(b.centre))
		body.add_child(cs)


static func _relative(ancestor: Node3D, node: Node3D) -> Transform3D:
	var xf := Transform3D()
	var cur: Node = node
	while cur != null and cur != ancestor:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf