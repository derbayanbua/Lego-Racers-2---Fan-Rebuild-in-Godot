# Drivable source-height region sized around Sandy Track 2 checkpoint data.
# Terrain heights and checkpoint landmarks are source-backed; topology,
# materials, vehicle handling, coordinate parity, route binding and laps are not.
class_name SandyTrack2Preview
extends Node3D

const Level = preload("res://worlds/sandy_track2_level.gd")
const Starts = preload("res://worlds/sandy_track2_starts.gd")
var source_start_report: Dictionary = {}
const Directional = preload("res://worlds/sandy_track2_directional.gd")
var source_directional_report: Dictionary = {}
var source_directional_lights: Array[DirectionalLight3D] = []
const CheckpointKernel = preload("res://gameplay/race/source_checkpoint_kernel.gd")
const CheckpointProgression = preload("res://gameplay/race/source_checkpoint_progression.gd")
const TimerProfile = preload("res://assets/source_race_timer_profile.gd")
const DIAGNOSTIC_LAP_LIMIT: int = 1 # [D] Original menu/config binding remains unresolved.

var region
var bounds: AABB
var group: Dictionary = {}
var checkpoint_count := 0
var terrain_body: StaticBody3D
var report: Dictionary = {}
var progression

func load_view() -> Dictionary:
	if not report.is_empty():
		return report
	region = Level.new()
	region.name = "SandyTrack2Level"
	add_child(region)
	var loaded: Dictionary = region.load_level(false)
	if not loaded.get("ok", false):
		return loaded
	var terrain_handoff: Dictionary = region.get_terrain_handoff()
	if not terrain_handoff.get("ok", false):
		return _failure("Track 2 terrain handoff failed: %s" % terrain_handoff.get("error", "unknown error"))
	if not terrain_handoff.get("borrow_only", false) or int(terrain_handoff.get("collider_count", 0)) != 1:
		return _failure("Track 2 terrain handoff does not preserve sole ownership")
	if terrain_handoff.get("scene_owner") != region:
		return _failure("Track 2 terrain handoff owner differs from the loaded level")
	bounds = terrain_handoff.bounds
	terrain_body = terrain_handoff.terrain_body as StaticBody3D
	group = terrain_handoff.source_group
	if terrain_body == null:
		return _failure("Track 2 handoff did not provide its existing terrain collider")
	if group.is_empty() or group.get("nodes", []).size() != 9:
		return _failure("Track 2 source checkpoint group is missing or incomplete")
	progression = CheckpointProgression.new()
	var progression_result: Dictionary = progression.configure(group)
	# [D] Single-loop diagnostic profile; original menu lap-count binding is unresolved.
	if progression_result.get("valid", false):
		progression_result = progression.configure_laps(DIAGNOSTIC_LAP_LIMIT, 4)
	if progression_result.get("valid", false):
		var profile: Dictionary = TimerProfile.profile_for_lap_limit(DIAGNOSTIC_LAP_LIMIT)
		if not profile.get("ok",false):
			return _failure("Source timer capacity profile is invalid")
		progression_result = progression.configure_timer(profile.history_capacity, profile.best_capacity)
	if not progression_result.get("valid", false):
		return _failure("Track 2 source checkpoint graph could not be configured: %s" % progression_result.get("error", "unknown error"))
	var wire := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.24, 0.12)
	wire.surface_begin(Mesh.PRIMITIVE_LINES, material)
	for node: Dictionary in group.nodes:
		var vertices: Array = node.get("preview_vertices", [])
		if vertices.size() < 3:
			return _failure("Track 2 checkpoint source polygon is incomplete")
		for index in range(vertices.size()):
			var a: Array = vertices[index]
			var b: Array = vertices[(index + 1) % vertices.size()]
			wire.surface_add_vertex(Vector3(a[0], a[1], a[2]))
			wire.surface_add_vertex(Vector3(b[0], b[1], b[2]))
		checkpoint_count += 1
	wire.surface_end()
	var gates := MeshInstance3D.new()
	gates.name = "Track2SourceCheckpointLandmarks"
	gates.mesh = wire
	add_child(gates)
	source_directional_report = Directional.new().load_lights()
	if source_directional_report.get("ok",false):
		for source: Dictionary in source_directional_report.lights:
			var light: DirectionalLight3D = DirectionalLight3D.new()
			light.name = "SourceDirectional%d" % int(source.record_offset)
			light.light_color = source.source_diffuse
			# [D] Godot energy and identity XYZ projection, not original shading/axes parity.
			light.light_energy = 1.0
			light.visible = source.enabled
			add_child(light)
			var ray: Vector3 = source.source_direction
			light.look_at(light.global_position + ray,Vector3.RIGHT if absf(ray.dot(Vector3.UP)) > 0.999 else Vector3.UP)
			source_directional_lights.append(light)
	else:
		# Optional source cache unavailable: retain the prior explicit preview light.
		var light: DirectionalLight3D = DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-50.0,-30.0,0.0)
		add_child(light)
	report = {
		"ok": true,
		"error": "",
		"bounds": bounds,
		"vertices": int(terrain_handoff.region_report.get("vertices", 0)),
		"triangles": int(terrain_handoff.region_report.get("triangles", 0)),
		"checkpoint_sources": checkpoint_count,
		"level_adapter_loaded": true,
		"level_gate_count": loaded.gate_count,
		"source_world_sha256": loaded.source_world_sha256,
		"checkpoint_catalog_sha256": loaded.checkpoint_catalog_sha256,
		"terrain_manifest_sha256": loaded.terrain_manifest_sha256,
		"terrain_handoff_schema_version": int(terrain_handoff.schema_version),
		"terrain_collider_count": int(terrain_handoff.collider_count),
		"source_checkpoint_graph_configured": true,
		"supervisor_name": group.supervisor_name,
		"terrain_profile": "RUN40_SOURCE_MAPPING_WITH_WORLD_TRANSLATION",
		"checkpoint_profile": str(terrain_handoff.checkpoint_profile),
		"terrain_checkpoint_alignment_verified": false,
		"route_binding_verified": false,
		"lap_model_supported": false,
		"original_course_runnable": false
	}
	return report

func observe_vehicle_motion(previous: Vector3, current: Vector3) -> Dictionary:
	if progression == null or group.is_empty():
		return {"valid": false, "error": "Track 2 checkpoint progression is not configured", "crossed": false}
	var state: Dictionary = progression.snapshot()
	var selected: Dictionary = CheckpointKernel.select_candidate(
		group.nodes,
		int(state.get("current_index", 0)),
		int(state.get("marker_index", 0)),
		_vector_array(previous),
		_vector_array(current)
	)
	if not selected.get("valid", false):
		return selected
	if not selected.get("crossed", false):
		return {"valid": true, "error": "", "crossed": false, "target_index": int(selected.get("target_index", 0)), "snapshot": state}
	var accepted: Dictionary = progression.observe_candidate(int(selected.target_index), float(selected.distance), true)
	accepted["crossed"] = bool(accepted.get("accepted", false))
	accepted["target_index"] = int(selected.target_index)
	accepted["snapshot"] = progression.snapshot()
	return accepted

func reset_progression() -> Dictionary:
	if progression == null:
		return {"valid": false, "error": "Track 2 checkpoint progression is not configured", "accepted": false}
	return progression.reset()

func _vector_array(value: Vector3) -> Array:
	return [value.x, value.y, value.z]

func resolve_start_transform() -> Dictionary:
	if terrain_body == null or group.is_empty():
		return _failure("Track 2 preview is not loaded")
	source_start_report = Starts.new().load_start_pose(1) # [D] Explicit single-driver slot policy.
	if source_start_report.get("ok",false):
		# Source raw pose is retained. Godot requires an orthonormal quaternion basis.
		var rotation: Quaternion = source_start_report.source_quaternion.normalized()
		return {"ok":true,"error":"","transform":Transform3D(Basis(rotation),source_start_report.source_position),"source_record_offset":source_start_report.source_record_offset,"source_slot":1,"source_pose_consumer_verified":true,"source_spawn_verified":false,"original_grid_assignment_verified":false,"projection_profile":"REBUILD_IDENTITY_XYZ_QUATERNION"}
	var start_node: Dictionary = {}
	for node: Dictionary in group.nodes:
		if int(node.get("index", 0)) == int(group.get("marker_checkpoint_index", 0)):
			start_node = node
			break
	if start_node.is_empty():
		return _failure("Track 2 marker checkpoint is missing")
	for unused in range(2):
		await get_tree().physics_frame
	var position: Array = start_node.preview_position
	var ray := PhysicsRayQueryParameters3D.create(
		Vector3(position[0], bounds.end.y + 8.0, position[2]),
		Vector3(position[0], bounds.position.y - 8.0, position[2]),
		terrain_body.collision_layer
	)
	ray.collide_with_areas = false
	ray.collide_with_bodies = true
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or hit.get("collider") != terrain_body:
		return _failure("Track 2 source marker has no terrain floor beneath it")
	var normal: Array = start_node.preview_plane_normal
	var heading := atan2(-float(normal[0]), -float(normal[2]))
	var spawn: Vector3 = hit.position + Vector3.UP * 1.1
	return {
		"ok": true,
		"error": "",
		"transform": Transform3D(Basis(Vector3.UP, heading), spawn),
		"ground_position": hit.position,
		"terrain_normal": hit.normal,
		"source_checkpoint_index": int(start_node.index),
		"source_spawn_verified": false
	}

func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message, "original_course_runnable": false}
