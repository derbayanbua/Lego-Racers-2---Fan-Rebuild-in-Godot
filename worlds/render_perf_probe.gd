# Render cost probe for the Sandy Island scenery (relative numbers, no GPU
# needed). Builds terrain + scenery once with the old per-placement
# duplicate(path and once with chunked MultiMesh instancing, then reports
# node/instance counts, estimated draws and, when a renderer is present, the
# engine's measured draw calls/objects/primitives for the same camera.
# Run: godot --path . -s res://worlds/render_perf_probe.gd [-- --frames=8]
# Marker: RENDER_PERF {json}
extends SceneTree

const SourceRegion = preload("res://worlds/sandy_source_region.gd")
const WorldObjects = preload("res://worlds/island_world_objects.gd")
const TerrainMaterial = preload("res://worlds/island_terrain_material.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")

var frames: int = 8


func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--frames="):
			frames = int(a.substr(9))
	_run.call_deferred()


func _run() -> void:
	var result: Dictionary = {"renderer": RenderingServer.get_current_rendering_driver_name(),
		"headless": DisplayServer.get_name() == "headless"}
	if OS.get_cmdline_user_args().has("--worlds"):
		for pair: Array in [["arctic", "arctic-robs-love-child"], ["mars", "mars-okses-lovechild"], ["dino", "dino-adventurers"], ["carcraze", "carcraze-track01"]]:
			result[pair[0]] = {"old": await _measure_world(pair[0], pair[1], false, false), "new": await _measure_world(pair[0], pair[1], true, false),
				"new_collision": await _measure_world(pair[0], pair[1], true, true)}
		result.pickups = _pickup_estimate()
		print("RENDER_PERF ", JSON.stringify(result))
		quit(0)
		return
	result.old = await _measure(false)
	result.new = await _measure(true)
	result.terrain_weights_ms = _time_weights()
	result.occlusion = _occlusion_stats()
	print("RENDER_PERF ", JSON.stringify(result))
	quit(0)


func _measure(instancing: bool) -> Dictionary:
	WorldObjects.use_instancing = instancing
	var holder := Node3D.new()
	root.add_child(holder)
	var region = SourceRegion.new()
	holder.add_child(region)
	var terrain: Dictionary = region.load_region(SourceRegion.ISLAND_BASE)
	var t0: int = Time.get_ticks_usec()
	var built: Dictionary = WorldObjects.build(region)
	var build_ms: float = (Time.get_ticks_usec() - t0) / 1000.0
	var scenery: Node = region.find_child("OriginalScenery", true, false)
	var mesh_nodes: int = 0
	var multimesh_nodes: int = 0
	var draws: int = 0
	var instances: int = 0
	var vertices: int = 0
	for n: Node in scenery.find_children("*", "", true, false):
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			mesh_nodes += 1
			draws += (n as MeshInstance3D).mesh.get_surface_count()
			instances += 1
			vertices += _verts((n as MeshInstance3D).mesh)
		elif n is MultiMeshInstance3D:
			var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh
			multimesh_nodes += 1
			draws += mm.mesh.get_surface_count()
			instances += mm.instance_count
			vertices += _verts(mm.mesh) * mm.instance_count
	var out: Dictionary = {"placed": built.get("placed", 0), "build_ms": snappedf(build_ms, 0.1),
		"scenery_nodes": scenery.find_children("*", "", true, false).size(),
		"mesh_instances": mesh_nodes, "multimesh_nodes": multimesh_nodes,
		"draws_estimated": draws, "rendered_instances": instances, "vertices": vertices,
		"terrain_vertices": int(terrain.get("vertices", 0))}
	if not DisplayServer.get_name() == "headless":
		var cam := Camera3D.new()
		cam.far = 2500.0
		holder.add_child(cam)
		cam.global_position = Vector3(0, 260, 380)
		cam.look_at(Vector3(0, 110, 0))
		cam.current = true
		var t1: int = Time.get_ticks_usec()
		for _i: int in range(frames):
			await process_frame
		out.frame_ms = snappedf((Time.get_ticks_usec() - t1) / 1000.0 / frames, 0.1)
		out.draw_calls = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		out.objects = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
		out.primitives = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	holder.queue_free()
	await process_frame
	return out


static func _verts(mesh: Mesh) -> int:
	var v: int = 0
	for s: int in range(mesh.get_surface_count()):
		v += (mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return v


# Old per-pixel path vs. the byte-buffer path now used by the terrain material.
func _time_weights() -> Dictionary:
	var size: int = 32 * 17
	var t0: int = Time.get_ticks_usec()
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y: int in range(size):
		for x: int in range(size):
			img.set_pixel(x, y, Color8(x & 255, y & 255, 0, 255))
	var old_ms: float = (Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()
	var bytes := PackedByteArray()
	bytes.resize(size * size * 4)
	for y: int in range(size):
		for x: int in range(size):
			var o: int = (y * size + x) * 4
			bytes[o] = x & 255
			bytes[o + 1] = y & 255
			bytes[o + 3] = 255
	Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, bytes)
	var new_ms: float = (Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()
	var built: Dictionary = TerrainMaterial.build()
	return {"set_pixel_ms": snappedf(old_ms, 0.1), "byte_buffer_ms": snappedf(new_ms, 0.1),
		"material_build_ms": snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1), "material_ok": built.get("ok", false)}


# How many scenery chunks the original occlusion table hides, sampled at
# every level-0 cell centre as camera position.
func _occlusion_stats() -> Dictionary:
	WorldObjects.use_instancing = true
	var holder := Node3D.new()
	root.add_child(holder)
	var region = SourceRegion.new()
	holder.add_child(region)
	region.load_region(SourceRegion.ISLAND_BASE)
	var built: Dictionary = WorldObjects.build(region)
	var culler = region.find_child("OcclusionCuller", true, false)
	if culler == null:
		holder.free()
		return {"ok": false, "occludable_chunks": built.get("occludable_chunks", 0)}
	culler.set_process(false)
	var total_hidden: int = 0
	var max_hidden: int = 0
	var samples: int = 0
	for cell: Dictionary in culler.grids[0].cells:
		var p: Vector3 = cell.centre + Vector3(0, 3, 0)
		var h: int = culler.update_for_positions([culler.to_global(p)])
		total_hidden += h
		max_hidden = maxi(max_hidden, h)
		samples += 1
	var chunk_count: int = 0
	for n: Node in region.find_child("OriginalScenery", true, false).get_children():
		if n.get_child_count() > 0 and n.get_child(0) is MultiMeshInstance3D:
			chunk_count += 1
	holder.free()
	return {"ok": true, "chunks": chunk_count, "occludable_chunks": built.get("occludable_chunks", 0),
		"avg_hidden": snappedf(float(total_hidden) / maxf(1.0, samples), 0.01), "max_hidden": max_hidden, "samples": samples}


func _measure_world(world: String, terrain_id: String, instancing: bool, collision: bool) -> Dictionary:
	WorldObjects.use_instancing = instancing
	var objects: Dictionary = WorldCache.resolve_world_objects_bundle_for(world)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(str(objects.get("root", "")) + "objects.json"))
	var holder := Node3D.new()
	root.add_child(holder)
	var region = preload("res://worlds/world_terrain.gd").new()
	holder.add_child(region)
	region.load_terrain(terrain_id)
	var built: Dictionary = preload("res://worlds/world_scenery.gd").build(region, data if data is Dictionary else {}, "", Vector3.ZERO, 1.0e9 if collision else 0.0)
	var scenery: Node = region.find_child("OriginalScenery", true, false)
	var draws: int = 0
	var bodies: int = 0
	for n: Node in scenery.find_children("*", "", true, false):
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			draws += (n as MeshInstance3D).mesh.get_surface_count()
		elif n is MultiMeshInstance3D:
			draws += (n as MultiMeshInstance3D).multimesh.mesh.get_surface_count()
		elif n is CollisionShape3D:
			bodies += 1
	var out: Dictionary = {"placed": built.get("placed", 0), "draws_estimated": draws, "collision_shapes": bodies,
		"nodes": scenery.find_children("*", "", true, false).size(), "occludable_chunks": built.get("occludable_chunks", 0)}
	if not DisplayServer.get_name() == "headless":
		var cam := Camera3D.new()
		cam.far = 2500.0
		holder.add_child(cam)
		cam.global_position = Vector3(0, 300, 420)
		cam.look_at(Vector3(0, 100, 0))
		cam.current = true
		var t1: int = Time.get_ticks_usec()
		for _i: int in range(frames):
			await process_frame
		out.frame_ms = snappedf((Time.get_ticks_usec() - t1) / 1000.0 / frames, 0.1)
		out.draw_calls = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	holder.queue_free()
	await process_frame
	return out


# Pickups: one draw per surface and pickup before, one per surface and model now.
func _pickup_estimate() -> Dictionary:
	var objects: Dictionary = WorldCache.resolve_world_objects_bundle()
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(str(objects.root) + "objects.json"))
	var per_model := {}
	var count: int = 0
	var old_draws: int = 0
	for p: Dictionary in data.placements:
		if str(p.get("class", "")) != "cWeaponPickup":
			continue
		count += 1
		var rel: String = str(p.get("model_gltf", ""))
		if not per_model.has(rel):
			var proto: Node3D = WorldObjects._load(models.root + rel)
			var s: int = 0
			if proto != null:
				for mi: Node in proto.find_children("*", "MeshInstance3D", true, false):
					s += (mi as MeshInstance3D).mesh.get_surface_count()
				proto.free()
			per_model[rel] = s
		old_draws += int(per_model[rel])
	var new_draws: int = 0
	for s: int in per_model.values():
		new_draws += s
	return {"pickups": count, "models": per_model.size(), "draws_old": old_draws, "draws_new": new_draws}