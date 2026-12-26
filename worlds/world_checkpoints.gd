# Original checkpoint graph of a further world, decoded at runtime from the
# cCheckPoint / cCheckPointSupervisor records in world-objects-v1/<world>/
# records.json (raw 412-byte payloads of the .WRL).
#
# There is no per-world counterpart of sandy-checkpoints-v1. The payload
# layout is the one of tools/importers/inspect_checkpoint_graph.mjs (the
# Sandy catalogue builder): index u32 +220, four target slots u32 +224,
# four factors f32 +240, progress anchor f32 +256, vertex count u32 +260,
# vertices 10 x vec3 +264, plane normal +384, plane point +396, distance
# threshold +408. Cross-check: decoding SANDY's records.json this way gives
# all 44 Sandy gates identical to sandy-checkpoints-v1 (verify suite).
# The start gate (marker) is the supervisor field start_checkpoint (+52),
# checkpoint_count (+56) must equal the number of gates.
#
# The returned group has the shape of a sandy-checkpoints-v1 group, so the
# race tracker, the gate drawing and the kernel take it unchanged.
extends RefCounted

const WorldCache = preload("res://assets/world_cache_root.gd")
const PAYLOAD_BYTES := 412


# Returns {ok, error, group, source_sha256}.
static func load_group(world_id: String, supervisor: String) -> Dictionary:
	var resolved: Dictionary = WorldCache.resolve_world_objects_bundle_for(world_id) if world_id != "sandy" else WorldCache._resolve_bundle("world-objects-v1/sandy")
	if not resolved.get("ok", false):
		return _error("Weltobjekte: %s" % str(resolved.get("error", "")))
	var data = JSON.parse_string(FileAccess.get_file_as_string(resolved.root + "records.json"))
	if not data is Dictionary or not data.get("records") is Array:
		return _error("records.json ungueltig")
	var objects = JSON.parse_string(FileAccess.get_file_as_string(resolved.root + "objects.json"))
	var source_sha: String = str(objects.get("source", {}).get("sha256", "")) if objects is Dictionary else ""
	return from_records(data.records, supervisor, source_sha)


static func from_records(records: Array, supervisor: String, source_sha: String) -> Dictionary:
	var marker: int = -1
	var declared: int = -1
	var raw_nodes: Array = []
	for record: Dictionary in records:
		var cls: String = str(record.get("class", ""))
		if cls == "cCheckPointSupervisor" and str(record.get("name", "")) == supervisor:
			var fields: Dictionary = record.get("fields", {})
			marker = int(fields.get("start_checkpoint", {}).get("value", -1))
			declared = int(fields.get("checkpoint_count", {}).get("value", -1))
		elif cls == "cCheckPoint" and str(record.get("parent", "")) == supervisor:
			raw_nodes.append(record)
	if marker < 1:
		return _error("%s fehlt" % supervisor)
	if raw_nodes.size() != declared or raw_nodes.is_empty():
		return _error("%s: %d Tore statt %d" % [supervisor, raw_nodes.size(), declared])
	var nodes: Array = []
	var indices := {}
	for record: Dictionary in raw_nodes:
		var b: PackedByteArray = Marshalls.base64_to_raw(str(record.get("payload_base64", "")))
		if b.size() != PAYLOAD_BYTES:
			return _error("Tor %s: Nutzdaten %d statt %d Byte" % [str(record.get("name", "")), b.size(), PAYLOAD_BYTES])
		var vertex_count: int = b.decode_u32(260)
		if vertex_count < 3 or vertex_count > 10:
			return _error("Tor %s: %d Ecken" % [str(record.get("name", "")), vertex_count])
		var vertices: Array = []
		for i: int in range(vertex_count):
			vertices.append(_vec(b, 264 + 12 * i))
		var slots: Array = []
		for slot: int in range(4):
			slots.append({"slot": slot, "target_index": int(b.decode_u32(224 + 4 * slot)), "factor": float(b.decode_float(240 + 4 * slot))})
		var index: int = int(b.decode_u32(220))
		if index < 1 or indices.has(index):
			return _error("Tor %s: Index %d ungueltig" % [str(record.get("name", "")), index])
		indices[index] = true
		var normal: Array = _vec(b, 384)
		var point: Array = _vec(b, 396)
		nodes.append({
			"name": str(record.get("name", "")),
			"index": index,
			"record_offset": int(record.get("record_offset", 0)),
			"id": "%s:%d" % [source_sha, int(record.get("record_offset", 0))],
			"slots": slots,
			"progress_anchor": float(b.decode_float(256)),
			"crossing_geometry": {"vertex_count": vertex_count, "vertices": vertices, "plane_normal": normal,
				"plane_point": point, "stored_distance_threshold": float(b.decode_float(408))},
			"preview_position": point.duplicate(),
			"preview_plane_point": point.duplicate(),
			"preview_plane_normal": normal.duplicate(),
			"preview_vertices": vertices.duplicate(true),
		})
	if not indices.has(marker):
		return _error("%s: Startgate %d fehlt" % [supervisor, marker])
	for node: Dictionary in nodes:
		for slot: Dictionary in node.slots:
			if int(slot.target_index) != 0 and not indices.has(int(slot.target_index)):
				return _error("%s: Tor %d verweist auf fehlendes Tor %d" % [supervisor, node.index, slot.target_index])
	nodes.sort_custom(func(a, b): return int(a.index) < int(b.index))
	# Raw left-handed payload -> Godot axes once: points/normals z -> -z,
	# polygon order reversed so the kernel's half-space test keeps its sign.
	return {"ok": true, "error": "", "source_sha256": source_sha, "group": preload("res://shared/lh_to_godot.gd").checkpoint_group({
		"supervisor_name": supervisor, "marker_checkpoint_index": marker, "node_count": nodes.size(),
		"nodes": nodes, "checkpoint_sequence": null, "decoded_from": "world-objects-v1 records.json"})}


# Main lap: from the marker along slot 0 until the marker comes round again.
static func main_lap(group: Dictionary) -> Array[int]:
	var by_index: Dictionary = {}
	for node: Dictionary in group.nodes:
		by_index[int(node.index)] = node
	var start: int = int(group.marker_checkpoint_index)
	var order: Array[int] = []
	var current: int = start
	for _guard: int in range(64):
		order.append(current)
		var next: int = int(by_index[current].slots[0].target_index)
		if next == 0 or next == start or order.has(next):
			break
		current = next
	return order


static func _vec(b: PackedByteArray, offset: int) -> Array:
	return [float(b.decode_float(offset)), float(b.decode_float(offset + 4)), float(b.decode_float(offset + 8))]


static func _error(message: String) -> Dictionary:
	return {"ok": false, "error": message}
