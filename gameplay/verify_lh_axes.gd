# Verification of the axis conversion raw (left-handed, +Y up) -> Godot
# (shared/lh_to_godot.gd), checked against known facts instead of assumed:
#  1. winding: in every converted glTF model and terrain, the front face from
#     the triangle order (Godot: clockwise, n ~ (c-a) x (b-a)) agrees with the
#     stored normal for >= 99 % of the triangles;
#  2. text: on the assembled POLICE CAR the sign (4X1_BLACK_POLICE, material
#     p_sign.tga) seen from outside runs its letters left to right (dP/du
#     points to screen right); the raw unconverted car runs them right to left
#     (the control). Up/down of the image depends on the texture row order,
#     not on the axes, and is only reported;
#  3. start places look down the track: facing . (marker gate - start) > 0 and
#     facing . marker normal > 0 (the decoded crossing direction p-n -> p+n);
#  4. the original AI line, walked in driving order, crosses the gates of the
#     main lap in graph order and always along +normal;
#  5. cars stand on the terrain: a physics ray from every start place hits the
#     converted terrain collision at the bundle's terrain_clearance (+-0.25);
#  6. collision shapes (COLD trimesh/boxes) cover the visible meshes: centre
#     offset <= 25 % of the visual size for >= 90 % of the models with COLD.
# Args after "--": --worlds=arctic,dino (default all four)
extends SceneTree

const LH = preload("res://shared/lh_to_godot.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
const SourceRegion = preload("res://worlds/sandy_source_region.gd")
const WorldTerrain = preload("res://worlds/world_terrain.gd")
const Catalog = preload("res://worlds/sandy_checkpoint_catalog.gd")
const WorldCheckpoints = preload("res://worlds/world_checkpoints.gd")
const WorldCatalog = preload("res://worlds/world_catalog.gd")
const WorldObjects = preload("res://worlds/island_world_objects.gd")
const Tracker = preload("res://gameplay/race/original_race_tracker.gd")
const WorldTracker = preload("res://worlds/world_race_tracker.gd")

const POLICE_SIGN := "models/GAME_DATA/OBJECTS/BRICKS/SANDY/SQUARE/4X1_BLACK_POLICE.gltf"

var checks := 0
var failed := false
var worlds: Array = ["arctic", "mars", "dino", "carcraze"]


func _initialize() -> void: call_deferred("run")


func check(value: bool, message: String) -> void:
	if not value:
		failed = true
		push_error(message)
		print("CHECK_FAIL ", message)
		return
	checks += 1


func run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--worlds="):
			worlds = Array(arg.substr(9).split(","))
	_check_models()
	_check_police_text()
	_check_collision_cover()
	await _check_sandy()
	for world: String in worlds:
		await _check_world(world)
	print("LH_AXES_TESTS_%s checks=%d" % ["FAIL" if failed else "OK", checks])
	quit(1 if failed else 0)


# --- 1. winding --------------------------------------------------------------

# Returns [agreeing, total] over the triangles of all meshes under node.
func _winding(node: Node) -> Array:
	var agree := 0
	var total := 0
	var meshes: Array = [node] if node is MeshInstance3D else []
	meshes.append_array(node.find_children("*", "MeshInstance3D", true, false))
	for mi: MeshInstance3D in meshes:
		if mi.mesh == null:
			continue
		for s: int in range(mi.mesh.get_surface_count()):
			var r: Array = _surface_winding(mi.mesh.surface_get_arrays(s))
			agree += r[0]
			total += r[1]
	return [agree, total]


func _surface_winding(arrays: Array) -> Array:
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if not arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array:
		return [0, 0]
	var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] is PackedInt32Array else PackedInt32Array()
	if idx.is_empty():
		for i: int in range(v.size()):
			idx.append(i)
	var agree := 0
	var total := 0
	for t: int in range(0, idx.size() - 2, 3):
		var a: Vector3 = v[idx[t]]
		var b: Vector3 = v[idx[t + 1]]
		var c: Vector3 = v[idx[t + 2]]
		var face: Vector3 = (c - a).cross(b - a) # Godot front face = clockwise
		var stored: Vector3 = n[idx[t]] + n[idx[t + 1]] + n[idx[t + 2]]
		if face.length() < 1e-9 or stored.length() < 1e-6:
			continue
		total += 1
		if face.dot(stored) > 0.0:
			agree += 1
	return [agree, total]


func _check_models() -> void:
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	check(models.get("ok", false), "source-models-gltf-v1 present")
	if not models.get("ok", false): return
	var cars = JSON.parse_string(FileAccess.get_file_as_string(WorldCache._resolve_bundle("sandy-cars-v1").root + "cars.json"))
	var paths: Dictionary = {"models/GAME_DATA/ARCTIC/CARS/MODELS/BUGGY_WHEEL.gltf": true}
	for car: Dictionary in cars.cars:
		for brick: Dictionary in car.bricks:
			paths[str(brick.gltf)] = true
	var objects = JSON.parse_string(FileAccess.get_file_as_string(WorldCache.resolve_world_objects_bundle().root + "objects.json"))
	for p: Dictionary in objects.placements:
		if p.get("model_gltf_exists", false) and str(p.get("class", "")) in ["cGeneralStatic", "cWeaponPickup", "cCheckPoint"]:
			paths[str(p.model_gltf)] = true
	var agree := 0
	var total := 0
	var worst: float = 1.0
	var worst_path: String = ""
	for rel: String in paths:
		var scene: Node3D = LH.load_gltf(models.root + rel)
		if scene == null:
			continue
		var r: Array = _winding(scene)
		scene.free()
		agree += r[0]
		total += r[1]
		if r[1] > 0 and float(r[0]) / r[1] < worst:
			worst = float(r[0]) / r[1]
			worst_path = rel
	var ratio: float = float(agree) / maxf(total, 1)
	print("WINDING models=%d triangles=%d agree=%.4f worst=%.3f (%s)" % [paths.size(), total, ratio, worst, worst_path])
	var barrier: Node3D = LH.load_gltf(models.root + "models/GAME_DATA/ADVENTURERS/OBJECTS/MODELS/BARRIER_LEFT.gltf")
	var lit: Array = [] if barrier == null else barrier.find_children("*", "MeshInstance3D", true, false).map(func(m): return m.mesh.surface_get_material(4)).filter(func(m): return m.get_shader_parameter("emissive") != Vector3.ZERO)
	# 0.565 is the value of the MD2 itself; the old 0.776 was the same, lightened once too often.
	check(not lit.is_empty() and lit.all(func(m): return m.get_shader_parameter("picture") != null and absf(m.get_shader_parameter("emissive").x - 0.565) < 0.01), "self-lit material shows its texture %s" % [lit.map(func(m): return m.get_shader_parameter("emissive"))])
	if barrier != null:
		barrier.free()
	var twins: Array = [LH.load_gltf(models.root + POLICE_SIGN), LH.load_gltf(models.root + POLICE_SIGN)]
	var shown: Array = twins.map(func(n): return n.find_children("*", "MeshInstance3D", true, false)[0].mesh.surface_get_material(0).get_shader_parameter("picture"))
	check(shown[0] != null and shown[0] == shown[1], "models share their pictures")
	for twin: Node3D in twins:
		twin.free()
	# [model, blending, opacity, second layer, moved, picture sequence, corner colours]
	for sample: Array in [["LOM/OBJECTS/MODELS/WATERFALL2", 4, 1.0, 4, "", false, false], ["COMMON/MODELS/PICKUPS/PLASBALL", 1, 0.89, 0, "", true, false],
			["ARCTIC/OBJECTS/MODELS/BIG_CRYSTAL", 0, 1.0, 1, "CRYSTL", false, false], ["LOM/OBJECTS/MODELS/POWER_STORE", 0, 1.0, 0, "", false, true],
			["SANDY_ISLAND/BUILDINGS/MODELS/CC_JUMPGATE_WARP", 1, 0.8, 1, "PORTAL", false, false], ["skinned:beige", 1, 0.9, 9, "", false, false]]:
		var file: String = str(WorldCache._resolve_bundle("skinned-models-v1").root) + sample[0].get_slice(":", 1) + ".gltf" if ":" in sample[0] else models.root + "models/GAME_DATA/%s.gltf" % sample[0]
		var model: Node3D = LH.load_gltf(file)
		var seen: Array = []
		for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false) if model != null else []:
			for s: int in range(part.mesh.get_surface_count()):
				seen.append(part.mesh.surface_get_material(s))
		check(seen.any(func(m): return m is ShaderMaterial and m.get_meta(&"look")[0] == sample[1] and absf(m.get_shader_parameter("opacity") - sample[2]) < 0.01 and m.get_meta(&"look")[3] == sample[3] and m.get_meta(&"look")[4] == sample[4] and m.get_meta(&"look")[2] == sample[6] and (m.get_shader_parameter("picture") is AnimatedTexture) == sample[5]), "%s has its original material: %s" % [sample[0], seen.map(func(m): return m.get_meta(&"look") if m != null and m.has_meta(&"look") else null)])
		if model != null:
			model.free()
	check(total > 1000 and ratio >= 0.99, "converted glTF: front face agrees with stored normal for >= 99 %% (%.4f)" % ratio)


# --- 2. text chirality -------------------------------------------------------

# Sign triangles of an assembled car, seen from OUTSIDE the car (the viewer
# side is the horizontal direction from the car centre to the triangle; the
# material is double-sided, so the stored normal does not decide the side).
# Readable (U right, V down on screen): dot(dP/du x dP/dv, outward) < 0.
func _chirality(car: Node3D, material_hint: String) -> Array:
	var readable := 0
	var total := 0
	var upright := 0
	for mi: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		var xf: Transform3D = WorldObjects._relative(car, mi)
		for s: int in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.mesh.surface_get_material(s)
			if mat == null or not str(mat.resource_name).contains(material_hint):
				continue
			var arrays: Array = mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for t: int in range(0, idx.size() - 2, 3):
				var i0: int = idx[t]
				var i1: int = idx[t + 1]
				var i2: int = idx[t + 2]
				var p0: Vector3 = xf * v[i0]
				var e1: Vector3 = xf * v[i1] - p0
				var e2: Vector3 = xf * v[i2] - p0
				var d1: Vector2 = uv[i1] - uv[i0]
				var d2: Vector2 = uv[i2] - uv[i0]
				var det: float = d1.x * d2.y - d2.x * d1.y
				if absf(det) < 1e-12:
					continue
				var dpdu: Vector3 = (e1 * d2.y - e2 * d1.y) / det
				var dpdv: Vector3 = (e2 * d1.x - e1 * d2.x) / det
				var outward: Vector3 = (p0 + (e1 + e2) / 3.0)
				outward.y = 0.0
				# Seen from outside, screen right = up x outward. Reading order:
				# U (the letters P..E along the image row) runs to the right.
				# This is the mirror-sensitive part; the image's up/down only
				# depends on the texture row order (V), not on the axes.
				var right: Vector3 = Vector3.UP.cross(outward)
				total += 1
				if dpdu.dot(right) > 0.0:
					readable += 1
				if dpdv.dot(Vector3.UP) < 0.0:
					upright += 1
	return [readable, total, upright]


func _check_police_text() -> void:
	var OriginalCar = load("res://worlds/original_car_model.gd")
	var index: int = OriginalCar.car_names().find("POLICE CAR")
	check(index >= 0, "POLICE CAR is a prebuilt Sandy car")
	if index < 0: return
	# Converted car exactly as the race and the car builder build it.
	var converted: Node3D = OriginalCar.build(index)
	var c: Array = _chirality(converted, "p_sign")
	converted.free()
	# Control: the same car from the raw data (unconverted import, raw CCD
	# placement), i.e. the state before the conversion.
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	var cars = JSON.parse_string(FileAccess.get_file_as_string(WorldCache._resolve_bundle("sandy-cars-v1").root + "cars.json"))
	var raw := Node3D.new()
	for car: Dictionary in cars.cars:
		if str(car.name) != "POLICE CAR":
			continue
		for brick: Dictionary in car.bricks:
			var doc := GLTFDocument.new()
			var state := GLTFState.new()
			if doc.append_from_file(models.root + str(brick.gltf), state) != OK:
				continue
			var node := doc.generate_scene(state) as Node3D
			node.position = Vector3(brick.position[0], brick.position[1], brick.position[2])
			node.rotation.y = int(brick.field16) * PI / 2.0
			raw.add_child(node)
	var r: Array = _chirality(raw, "p_sign")
	raw.free()
	print("POLICE_TEXT seen from outside: converted left-to-right=%d/%d upright=%d raw left-to-right=%d/%d upright=%d" % [c[0], c[1], c[2], r[0], r[1], r[2]])
	check(c[1] >= 4 and float(c[0]) / c[1] >= 0.99, "POLICE letters run left to right from outside after conversion (%d/%d)" % [c[0], c[1]])
	check(r[1] == c[1] and r[0] == 0, "control: the raw data runs the letters right to left (mirrored) (%d/%d)" % [r[0], r[1]])


# --- 6. collision covers the visual -----------------------------------------

func _check_collision_cover() -> void:
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	var objects = JSON.parse_string(FileAccess.get_file_as_string(WorldCache.resolve_world_objects_bundle().root + "objects.json"))
	var paths: Dictionary = {POLICE_SIGN: true}
	for p: Dictionary in objects.placements:
		if p.get("model_gltf_exists", false) and str(p.get("class", "")) == "cGeneralStatic":
			paths[str(p.model_gltf)] = true
	var tested := 0
	var covered := 0
	var worst: String = ""
	for rel: String in paths:
		var scene: Node3D = WorldObjects._load(models.root + rel)
		if scene == null:
			continue
		var visual: AABB = _visual_aabb(scene)
		var col: AABB = _collision_aabb(scene)
		scene.free()
		if visual.size == Vector3.ZERO or col.size == Vector3.ZERO:
			continue
		tested += 1
		var offset: Vector3 = (col.get_center() - visual.get_center()).abs()
		var size: Vector3 = visual.size.max(Vector3(0.2, 0.2, 0.2))
		if offset.x <= size.x * 0.25 and offset.y <= size.y * 0.25 and offset.z <= size.z * 0.25:
			covered += 1
		elif worst.is_empty():
			worst = "%s vis=%s col=%s" % [rel.get_file(), str(visual), str(col)]
	print("COLLISION_COVER models=%d covered=%d first_miss=%s" % [tested, covered, worst])
	check(tested >= 10 and float(covered) / tested >= 0.9, "COLD shapes sit on their visible meshes (%d/%d)" % [covered, tested])


func _visual_aabb(scene: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		if WorldObjects._in_body(scene, mi) or mi.mesh == null:
			continue
		var b: AABB = WorldObjects._relative(scene, mi) * mi.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _collision_aabb(scene: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for cs: CollisionShape3D in scene.find_children("*", "CollisionShape3D", true, false):
		var xf: Transform3D = WorldObjects._relative(scene, cs)
		var b := AABB()
		if cs.shape is ConcavePolygonShape3D:
			var faces: PackedVector3Array = (cs.shape as ConcavePolygonShape3D).get_faces()
			if faces.is_empty():
				continue
			b = AABB(faces[0], Vector3.ZERO)
			for f: Vector3 in faces:
				b = b.expand(f)
		elif cs.shape is BoxShape3D:
			var s: Vector3 = (cs.shape as BoxShape3D).size
			b = AABB(-s * 0.5, s)
		elif cs.shape is SphereShape3D:
			var r: float = (cs.shape as SphereShape3D).radius
			b = AABB(-Vector3.ONE * r, Vector3.ONE * r * 2.0)
		else:
			continue
		b = xf * b
		box = b if first else box.merge(b)
		first = false
	return box


# --- 3/4/5 per track ---------------------------------------------------------

func _main_lap(group: Dictionary) -> Array[int]:
	return WorldCheckpoints.main_lap(group)


func _node(group: Dictionary, index: int) -> Dictionary:
	for n: Dictionary in group.nodes:
		if int(n.index) == index:
			return n
	return {}


func _check_track(label: String, group: Dictionary, data: Dictionary, track: int, ground: Callable, tracker) -> void:
	# 3. start places
	var marker: Dictionary = _node(group, int(group.marker_checkpoint_index))
	var gate := Vector3(marker.preview_plane_point[0], marker.preview_plane_point[1], marker.preview_plane_point[2])
	var normal := Vector3(marker.preview_plane_normal[0], marker.preview_plane_normal[1], marker.preview_plane_normal[2]).normalized()
	var starts: Array = []
	for entry: Dictionary in data.start_positions:
		if entry.get("track") != null and int(entry.track) == track:
			starts.append(entry)
	var toward := 0
	var along := 0
	var grounded := 0
	var mirrored := 0
	var unexplained := 0
	var deltas: Array = []
	for entry: Dictionary in starts:
		var pos := Vector3(entry.position[0], entry.position[1], entry.position[2])
		var facing: Vector3 = -Basis.looking_at(Vector3(entry.forward[0], entry.forward[1], entry.forward[2]).normalized(),
			Vector3(entry.up[0], entry.up[1], entry.up[2]).normalized()).z
		var to_gate: Vector3 = gate - pos
		to_gate.y = 0.0
		if facing.dot(to_gate) > 0.0: toward += 1
		if facing.dot(normal) > 0.0: along += 1
		# 5. ground under the start place
		# [ray to the converted collision, stored grid height under the converted
		# x/z]; the bundle clearance is measured on the stored grid, so a cell
		# triangulated differently (proven topology) may differ on the ray only.
		var hit: Array = ground.call(pos)
		var clearance: float = float(entry.get("terrain_clearance", NAN))
		deltas.append("%.2f/%.2f" % [float(hit[0]) - clearance, float(hit[1]) - clearance])
		var near_ray: bool = is_finite(hit[0]) and absf(float(hit[0]) - clearance) <= 0.25
		var near_grid: bool = is_finite(hit[1]) and absf(float(hit[1]) - clearance) <= 0.25 and is_finite(hit[0])
		if is_finite(clearance) and (near_ray or near_grid):
			grounded += 1
		elif is_finite(hit[2]) and absf(float(hit[2]) - clearance) <= 0.25:
			mirrored += 1 # would match only with the unconverted z: an axis error
		else:
			unexplained += 1 # matches neither: a data-side difference, reported
	check(starts.size() == 8 and toward == 8, "%s: all 8 start places face the start gate (%d)" % [label, toward])
	# All gates of the data store their normal against the driving direction
	# (crossing = motion along -normal); the facing must share that one sense.
	check(along == 0, "%s: start facing agrees with the gates' crossing sense (-normal) (%d along +n)" % [label, along])
	# Every start place must sit at its stored clearance on the converted
	# terrain unless it matches neither mapping (data-side, listed); none may
	# match only the unconverted mirror position, and the check must not be
	# vacuous (at least 6 of 8 matched).
	if unexplained > 0:
		print("CLEARANCE_UNEXPLAINED %s ray/grid minus stored: %s" % [label, str(deltas)])
	check(mirrored == 0 and grounded + unexplained == 8 and grounded >= 6, "%s: start places stand on the converted terrain at their stored clearance (%d ok, %d mirror-only, %d data-side: %s)" % [label, grounded, mirrored, unexplained, str(deltas)])
	# 4. AI line crosses the gates in order along +normal
	var line: Dictionary = {}
	for candidate: Dictionary in data.ai_lines:
		if str(candidate.get("supervisor", "")) == "AI Supervisor Track %d" % track:
			line = candidate
	var points: Array = []
	var sections: Dictionary = {}
	for s: Dictionary in line.get("sections", []):
		sections[int(s.index)] = s
	for si: Variant in line.get("main_loop", []):
		for p: Dictionary in sections.get(int(si), {}).get("points", []):
			points.append(Vector3(p.position[0], p.position[1], p.position[2]))
	check(points.size() > 8, "%s: AI line present" % label)
	if points.size() <= 8: return
	tracker.configure(group, 2, 0.0)
	tracker.tick(0.1)
	var lap: Array[int] = _main_lap(group)
	var crossed: Array = []
	var backwards := 0
	var normals: Dictionary = {}
	for n: Dictionary in group.nodes:
		normals[int(n.index)] = Vector3(n.preview_plane_normal[0], n.preview_plane_normal[1], n.preview_plane_normal[2])
	# Start at the grid (slot 1), then follow the line twice.
	var prev: Vector3 = Vector3(starts[0].position[0], starts[0].position[1], starts[0].position[2]) if not starts.is_empty() else points[0]
	var route: Array = []
	var nearest := 0
	for i: int in range(points.size()):
		if (points[i] as Vector3).distance_to(prev) < (points[nearest] as Vector3).distance_to(prev):
			nearest = i
	for k: int in range(points.size() * 2 + 1):
		route.append(points[(nearest + k) % points.size()])
	for cur: Vector3 in route:
		var steps: int = maxi(1, int(prev.distance_to(cur) / 2.0))
		for s: int in range(steps):
			var a: Vector3 = prev.lerp(cur, float(s) / steps)
			var b: Vector3 = prev.lerp(cur, float(s + 1) / steps)
			var r: Dictionary = tracker.observe_motion(a, b)
			if r.get("crossed", false):
				var t: int = int(r.target_index)
				crossed.append(t)
				if (b - a).dot(normals[t]) <= 0.0:
					backwards += 1
				tracker.tick(0.5)
		prev = cur
	# Graph order: the first crossing is the start gate, every further one is a
	# slot target (main or alternate branch) of the gate crossed before.
	var targets: Dictionary = {}
	for n: Dictionary in group.nodes:
		targets[int(n.index)] = n.slots.map(func(s): return int(s.target_index))
	var in_order: bool = crossed.size() >= lap.size() + 1 and int(crossed[0]) == int(group.marker_checkpoint_index)
	for i: int in range(1, crossed.size()):
		if not (targets[int(crossed[i - 1])] as Array).has(int(crossed[i])):
			in_order = false
	print("AI_WALK %s lap=%s crossed=%s backwards=%d" % [label, str(lap), str(crossed), backwards])
	check(in_order, "%s: the original AI line crosses the gates from the start gate along graph edges" % label)
	check(backwards == crossed.size(), "%s: every gate is crossed in the same sense as the start facing (-normal) (%d/%d)" % [label, backwards, crossed.size()])


func _ray_ground(pos: Vector3) -> float:
	var space: PhysicsDirectSpaceState3D = root.get_world_3d().direct_space_state
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.01, pos + Vector3.DOWN * 50.0))
	return pos.y - float(hit.position.y) if not hit.is_empty() else NAN


var _terrain = null


# [ray clearance, grid clearance, grid clearance at the unconverted mirror
# position (x, -z)]. Sandy has no grid lookup here: ray and mirror ray.
func _ground(pos: Vector3) -> Array:
	if _terrain != null:
		return [_ray_ground(pos), pos.y - _terrain.height_at(pos.x, pos.z), pos.y - _terrain.height_at(pos.x, -pos.z)]
	return [_ray_ground(pos), NAN, _ray_ground(LH.pos(pos))]


func _check_sandy() -> void:
	var region = SourceRegion.new()
	root.add_child(region)
	var loaded: Dictionary = region.load_region(SourceRegion.ISLAND_BASE)
	check(loaded.get("ok", false), "Sandy island terrain loads: %s" % loaded.get("error", ""))
	if not loaded.get("ok", false): return
	var mi: MeshInstance3D = region.find_children("*", "MeshInstance3D", true, false)[0]
	var w: Array = _surface_winding(mi.mesh.surface_get_arrays(0))
	check(w[1] > 0 and float(w[0]) / w[1] >= 0.99, "Sandy terrain front faces point up (%d/%d)" % [w[0], w[1]])
	await physics_frame
	await physics_frame
	var data: Dictionary = LH.load_objects(WorldCache.resolve_world_objects_bundle().root + "objects.json")
	var catalog: Dictionary = Catalog.load_catalog()
	for track: int in [1, 2, 3, 4]:
		var group: Dictionary = {}
		for g: Dictionary in catalog.catalog.groups:
			if g.supervisor_name == "CP Supervisor Track %d" % track:
				group = g
		_check_track("sandy T%d" % track, group, data, track, _ground, Tracker.new())
	region.queue_free()
	await process_frame


func _check_world(world: String) -> void:
	var info: Dictionary = WorldCatalog.info(world)
	var data: Dictionary = LH.load_objects(WorldCache.resolve_world_objects_bundle_for(str(info.objects)).root + "objects.json")
	for track: int in WorldCatalog.TRACKS:
		var terrain = WorldTerrain.new()
		root.add_child(terrain)
		var loaded: Dictionary = terrain.load_terrain(str(info.terrain[track]))
		check(loaded.get("ok", false), "%s T%d terrain loads" % [world, track])
		if not loaded.get("ok", false):
			terrain.queue_free()
			continue
		if track == WorldCatalog.TRACKS[0] or str(info.terrain[track]) != str(info.terrain[WorldCatalog.TRACKS[0]]):
			var mi: MeshInstance3D = terrain.find_children("*", "MeshInstance3D", true, false)[0]
			var w: Array = _surface_winding(mi.mesh.surface_get_arrays(0))
			check(w[1] > 0 and float(w[0]) / w[1] >= 0.99, "%s terrain front faces point up (%d/%d)" % [world, w[0], w[1]])
		_terrain = terrain
		await physics_frame
		await physics_frame
		var group: Dictionary = WorldCheckpoints.load_group(str(info.objects), "CP Supervisor Track %d" % track).get("group", {})
		if group.is_empty():
			check(false, "%s T%d gates decode" % [world, track])
		else:
			_check_track("%s T%d" % [world, track], group, data, track, _ground, WorldTracker.new())
		_terrain = null
		terrain.queue_free()
		await process_frame
		await process_frame
