# Original scenery of a further world: cGeneralStatic placements of
# world-objects-v1/<world>/objects.json (same reader and format as
# sandy-world-objects-v1), models from source-models-gltf-v1. Additionally the
# cCheckPoint objects of the raced supervisor (start lights, CPPOST etc.) at
# their WRL places, as the visible original gate objects.
#
# Same rules as worlds/island_world_objects.gd: objects_data must already be
# converted to Godot axes (shared/lh_to_godot.gd objects_data), matrix rows
# from the bundle.
extends RefCounted

const LH = preload("res://shared/lh_to_godot.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
const CLASSES := ["cGeneralStatic"]
const DriveProfile = preload("res://vehicles/source_drive_profile.gd")
const WorldObjects = preload("res://worlds/island_world_objects.gd")


# Returns {ok, error, placed, gate_objects, models, missing}.
# collide_radius > 0: objects within that XZ distance of collide_center keep
# their original COLD shapes (island_world_objects._convert_collision). Races
# use the whole world, foyers their surroundings.
# Original layer filter (worlds/world_layers.gd), set by the race before build;
# null = everything.
static var layer_filter = null
# Surface ids of the original that a car drives like a wall (cSurfaceManager
# priority 100, Xalax "magnatrack"), set by the race; placements name their
# surface in param_u32_88.
static var wall_surfaces: Array = []
# Surface id -> friction for the slippery ones (Arctic snow and ice), likewise.
static var slippery: Dictionary = {}


static func read_wall_surfaces(records: Array) -> Array:
	var found: Array = []
	for r: Dictionary in records:
		if str(r.get("class", "")) != "cSurfaceManager":
			continue
		var b: PackedByteArray = Marshalls.base64_to_raw(str(r.get("payload_base64", "")))
		for i: int in range(64):
			if b.size() >= 72 + i * 20 and b.decode_u16(68 + i * 20) == DriveProfile.WALL_PRIORITY:
				found.append(i)
	return found


static func read_friction(records: Array) -> Dictionary:
	var found := {}
	for r: Dictionary in records:
		if str(r.get("class", "")) != "cSurfaceManager":
			continue
		var b: PackedByteArray = Marshalls.base64_to_raw(str(r.get("payload_base64", "")))
		for i: int in range(64):
			if b.size() >= 72 + i * 20 and absf(b.decode_float(52 + i * 20) - 1.0) > 0.001:
				found[i] = b.decode_float(52 + i * 20)
	return found


# Records of another class that are road: cPatch (ice sheets of Arctic).
static func _road_placements(records: Array) -> Array:
	var found: Array = []
	for r: Dictionary in records:
		if str(r.get("class", "")) != "cPatch" or r.get("files", []).is_empty():
			continue
		var gltf: String = str(r.files[0].get("gltf", ""))
		var b := Basis(LH.quat(Quaternion(r.transform.quaternion[0], r.transform.quaternion[1], r.transform.quaternion[2], r.transform.quaternion[3])))
		found.append({"class": "cGeneralStatic", "name": r.name, "record_offset": r.record_offset,
			"param_u32_88": Marshalls.base64_to_raw(str(r.payload_base64)).decode_u32(88),
			"model_gltf": gltf, "model_gltf_exists": true, "position": LH.arr(r.transform.position),
			"matrix": [b.x.x, b.y.x, b.z.x, b.x.y, b.y.y, b.z.y, b.x.z, b.y.z, b.z.z]})
	return found


static func build(parent: Node3D, objects_data: Dictionary, supervisor: String, collide_center := Vector3.ZERO, collide_radius: float = 0.0, spinner_records: Array = []) -> Dictionary:
	preload("res://shared/lh_to_godot.gd").objects_data(objects_data) # no-op when already converted
	var by_name := {}
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	if not models.get("ok", false):
		return {"ok": false, "error": "models: %s" % str(models.get("error", ""))}
	var root := Node3D.new()
	root.name = "OriginalScenery"
	parent.add_child(root)
	var cache := {}
	var batched := {} # cache key -> Array[Transform3D] (instanced later)
	var spinner_parents := {}
	for record: Dictionary in spinner_records:
		if str(record.get("class", "")) == "cWaterFall": # worlds/world_water.gd moves the picture of its target
			spinner_parents[Marshalls.base64_to_raw(str(record.payload_base64)).slice(52, 76).get_string_from_ascii()] = true
		else:
			spinner_parents[str(record.get("parent", ""))] = true
	var placed := 0
	var gate_objects := 0
	var missing := 0
	for p: Dictionary in objects_data.get("placements", []) + _road_placements(spinner_records):
		preload("res://ui/loading_screen.gd").tick()
		var cls: String = str(p.get("class", ""))
		var gate: bool = cls == "cCheckPoint" and str(p.get("parent", "")) == supervisor
		if (not CLASSES.has(cls) and not gate) or not p.get("model_gltf_exists", false):
			continue
		if layer_filter != null and not layer_filter.active(p):
			continue
		var path: String = models.root + str(p.model_gltf)
		var pos0: Array = p.position
		var collide: bool = collide_radius > 0.0 and Vector2(float(pos0[0]) - collide_center.x, float(pos0[2]) - collide_center.z).length() < collide_radius
		var surface: int = int(p.param_u32_88) if collide and p.get("param_u32_88") != null else -1
		var special: bool = wall_surfaces.has(surface) or slippery.has(surface)
		var key: String = path + ("#col" if collide else "") + ("#%d" % surface if special else "")
		if not cache.has(key):
			cache[key] = _load(path, collide)
			if special and cache[key] != null:
				for body: Node in cache[key].find_children("*", "StaticBody3D", true, false):
					if wall_surfaces.has(surface):
						body.set_meta(&"lr2_surface_priority", DriveProfile.WALL_PRIORITY)
					body.set_meta(&"lr2_friction", slippery.get(surface, 1.0))
					body.set_meta(&"lr2_surface", surface) # worlds/ground_look.gd
		var proto: Node3D = cache[key]
		if proto == null:
			missing += 1
			continue
		var m: Array = p.matrix
		var pos: Array = p.position
		var xf := Transform3D(Basis(
			Vector3(m[0], m[3], m[6]), Vector3(m[1], m[4], m[7]), Vector3(m[2], m[5], m[8])),
			Vector3(pos[0], pos[1], pos[2]))
		# Gate objects and spinner parents stay own nodes (animated/looked up);
		# all other scenery is instanced per chunk below.
		var own_node: bool = gate or spinner_parents.has(str(p.get("name", ""))) or not WorldObjects.use_instancing
		if own_node:
			var node: Node3D = proto.duplicate()
			node.transform = xf
			node.set_meta(&"lr2_record", str(p.get("name", "")))
			if gate:
				node.set_meta(&"lr2_gate", path)
			root.add_child(node)
			by_name[str(p.get("name", ""))] = node
		else:
			if not batched.has(key):
				batched[key] = []
			batched[key].append(xf)
		if gate:
			gate_objects += 1
		else:
			placed += 1
	var culler = null
	var terrain_id: String = str(parent.get("terrain_id")) if parent.get("terrain_id") != null else ""
	if not batched.is_empty() and WorldObjects.occlusion_enabled and not terrain_id.is_empty():
		culler = WorldObjects._make_culler("world-terrains-v1/" + terrain_id)
	var stats := {"multimeshes": 0, "duplicated": 0, "occludable": 0}
	for key: String in batched:
		preload("res://ui/loading_screen.gd").tick()
		var proto: Node3D = cache[key]
		if WorldObjects._instanceable(proto):
			WorldObjects._add_instanced(root, proto, batched[key], culler, stats)
		else:
			for xf: Transform3D in batched[key]:
				var node: Node3D = proto.duplicate()
				node.transform = xf
				root.add_child(node)
				stats.duplicated += 1
	if culler != null:
		if culler.chunks.is_empty():
			culler.free()
		else:
			root.add_child(culler)
	# cSpinner records (records.json, parent = placement name) animate their
	# placed parent (worlds/world_spinner.gd). Parents that are not placed
	# here (e.g. cGeneralMobile) stay unanimated.
	var spinners: int = 0
	for record: Dictionary in spinner_records:
		if str(record.get("class", "")) == "cWaterFall":
			continue
		var target: Node3D = by_name.get(str(record.get("parent", "")), null)
		if target == null or target.has_node("Spinner"):
			continue
		var spinner = preload("res://worlds/world_spinner.gd").from_fields(record.get("fields", {}))
		spinner.name = "Spinner"
		target.add_child(spinner)
		spinners += 1
	var model_count: int = cache.size()
	for proto: Variant in cache.values():
		if proto != null:
			(proto as Node).free()
	return {"ok": placed > 0, "error": "" if placed > 0 else "no objects placed",
		"placed": placed, "gate_objects": gate_objects, "models": model_count, "missing": missing, "spinners": spinners,
		"multimeshes": stats.multimeshes, "duplicated": stats.duplicated, "occludable_chunks": stats.occludable,
		"collision_holders": int(stats.get("collision_holders", 0))}


static func _load(path: String, collide: bool = false) -> Node3D:
	var state := GLTFState.new()
	# Converted to Godot axes (shared/lh_to_godot.gd).
	var scene := preload("res://shared/lh_to_godot.gd").load_gltf(path, state)
	if scene != null and collide:
		var extras := {}
		for n in state.json.get("nodes", []):
			if str(n.get("name", "")).ends_with("-colonly") and n.has("extras"):
				extras[str(n.name)] = n.extras
		preload("res://worlds/island_world_objects.gd")._convert_collision(scene, extras)
	elif scene != null:
		for n in scene.find_children("*-colonly", "Node3D", true, false):
			n.get_parent().remove_child(n)
			n.free()
	return scene
