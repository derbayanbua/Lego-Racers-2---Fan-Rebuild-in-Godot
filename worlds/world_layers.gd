# Original layer system (own notes §4, VERIFIED): every world
# record has a layer id (payload dword0 >> 5); the world's cLayerManager holds
# named configurations with 32-bit layer masks. Active in a race:
# mask(configuration) OR mask("Static"). Used to show only the scenery,
# lights and objects of the running track (e.g. Dino "nice sky"/"bad sky",
# Xalax per-track terrain decoration, track lights).
extends RefCounted

const WorldCache = preload("res://assets/world_cache_root.gd")
const KillVolumes = preload("res://worlds/kill_volumes.gd")

var mask: int = -1           # -1 = no layer data, everything active
var layer_by_offset: Dictionary = {}
var configs: Dictionary = {}


func load_world(world_id: String, configuration: String) -> Dictionary:
	var bundle: Dictionary = WorldCache._resolve_bundle("world-objects-v1/sandy") if world_id == "sandy" else WorldCache.resolve_world_objects_bundle_for(world_id)
	if not bundle.get("ok", false):
		return {"ok": false}
	var data = JSON.parse_string(FileAccess.get_file_as_string(str(bundle.root) + "records.json"))
	if not data is Dictionary:
		return {"ok": false}
	for r: Dictionary in data.get("records", []):
		var b: PackedByteArray = Marshalls.base64_to_raw(str(r.get("payload_base64", "")))
		if b.size() >= 4:
			layer_by_offset[int(r.get("record_offset", -1))] = (b.decode_u32(0) >> 5) & 0xFF # (char), see kill_volumes
		if str(r.get("class", "")) == "cLayerManager":
			configs = KillVolumes.layer_configs(b)
	if not configs.is_empty():
		mask = int(configs.get("static", 0)) | int(configs.get(configuration.to_lower(), 0))
	return {"ok": true, "mask": mask, "records": layer_by_offset.size()}


# True when the placement (objects.json entry with record_offset) is in an
# active layer; unknown records stay active.
func active(placement: Dictionary) -> bool:
	if mask < 0:
		return true
	var off: int = int(placement.get("record_offset", -1))
	if not layer_by_offset.has(off):
		return true
	var layer: int = int(layer_by_offset[off])
	return layer <= 31 and (mask & (1 << layer)) != 0
