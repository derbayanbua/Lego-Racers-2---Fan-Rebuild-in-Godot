# Before/after terrain screenshots (old top projection vs. triplanar + shading)
# for Xalax/Car Craze Track 1 and Sandy Island, same camera per world, looking
# at the steepest slope found in the height grid.
# Run: godot --path . --resolution 1920x1080 -s res://worlds/render_terrain_shot.gd
# Marker: RENDER_TERRAIN {json}
extends SceneTree

const GraphicsSettings = preload("res://shared/graphics_settings.gd")
const WorldTerrain = preload("res://worlds/world_terrain.gd")
const SourceRegion = preload("res://worlds/sandy_source_region.gd")
const TerrainMaterial = preload("res://worlds/island_terrain_material.gd")

var frames: int = 6


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var result: Dictionary = {}
	for world: String in ["xalax", "sandy"]:
		for mode: int in [0, 1]:
			GraphicsSettings.override_terrain_enhanced = mode
			result["%s_%s" % [world, "after" if mode == 1 else "before"]] = await _shot(world, mode == 1)
	GraphicsSettings.override_terrain_enhanced = -1
	print("RENDER_TERRAIN ", JSON.stringify(result))
	quit(0)


func _shot(world: String, after: bool) -> Dictionary:
	var holder := Node3D.new()
	root.add_child(holder)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.9
	env.environment = e
	holder.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	sun.light_energy = 1.1
	holder.add_child(sun)
	var height_of: Callable
	var region: Node3D
	if world == "xalax":
		region = WorldTerrain.new()
		holder.add_child(region)
		region.load_terrain("carcraze-track01")
		height_of = func(x: float, z: float) -> float: return region.height_at(x, z)
	else:
		region = SourceRegion.new()
		holder.add_child(region)
		region.load_region(SourceRegion.ISLAND_BASE)
		var built: Dictionary = TerrainMaterial.build()
		for n: Node in region.find_children("*", "MeshInstance3D", true, false):
			(n as MeshInstance3D).material_override = built.material
		var space := region.get_world_3d().direct_space_state
		height_of = func(x: float, z: float) -> float:
			var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 2000, z), Vector3(x, -2000, z)))
			return hit.position.y if not hit.is_empty() else NAN
		await physics_frame
		await physics_frame
	# Steepest slope on a coarse grid (deterministic, same for before/after).
	var best := Vector3.ZERO
	var best_grad: float = -1.0
	var b: AABB = region.bounds if "bounds" in region and region.bounds.size.x > 0.0 else AABB(Vector3(-420, 0, -420), Vector3(840, 0, 840))
	for gx: int in range(1, 29):
		for gz: int in range(1, 29):
			var x: float = b.position.x + b.size.x * gx / 29.0
			var z: float = b.position.z + b.size.z * gz / 29.0
			var h: float = height_of.call(x, z)
			var hx: float = height_of.call(x + 8.0, z)
			var hz: float = height_of.call(x, z + 8.0)
			if is_nan(h) or is_nan(hx) or is_nan(hz):
				continue
			var grad: float = Vector2(hx - h, hz - h).length()
			if grad > best_grad:
				best_grad = grad
				best = Vector3(x, h, z)
	var cam := Camera3D.new()
	cam.far = 3000.0
	holder.add_child(cam)
	cam.global_position = best + Vector3(70, 45, 70)
	cam.look_at(best)
	cam.current = true
	for _i: int in range(3):
		await process_frame
	var t0: int = Time.get_ticks_usec()
	for _i: int in range(frames):
		await process_frame
	var frame_ms: float = (Time.get_ticks_usec() - t0) / 1000.0 / frames
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var path: String = "work/check-terrain-%s-%s.png" % ["after" if after else "before", world]
	var saved: bool = img != null and img.save_png(ProjectSettings.globalize_path("res://").path_join(path)) == OK
	holder.queue_free()
	await process_frame
	return {"path": path, "saved": saved, "frame_ms": snappedf(frame_ms, 0.1), "slope_at": best, "grad": snappedf(best_grad, 0.01)}
