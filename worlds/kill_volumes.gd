# Track boundaries of the original (own notes streckenbegrenzung):
# cKillSphere (|p - c|^2 < r^2) and cKillBox (axis-aligned, |p - c| < size/2
# per axis), per WORLD (all tracks of a world share them). A car inside one,
# or outside the terrain grid, is put back onto the AI line at once (no wait),
# 2.0 above it (FUN_004586B0). Invisible in the game.
# Record layout (payload base like the foyer gates): centre floats at +0x34,
# sphere radius at +0x40, box full size at +0x40..+0x48. Raw left-handed ->
# Godot: z negated (sizes unchanged).
extends RefCounted

const WorldCache = preload("res://assets/world_cache_root.gd")
const RESET_LIFT: float = 2.0

var spheres: Array = [] # {centre, r2}
var boxes: Array = []   # {centre, half}


# Layers (own notes §4, VERIFIED): every world record carries
# a layer id = dword0 >> 5. The world's cLayerManager record holds 28 layer
# names (+0x58, 24 bytes each), 10 configurations (+0x2F8, 32 bytes each, mask
# dword first) and their names (+0x438, 24 bytes each), in no fixed order.
# Active layers = mask(configuration of this race) OR mask("Static").
# Configurations: "Track 1".."Track 5", "Bonus", "Battle", "Foyer", "Explore".
func load_world(world_id: String, configuration: String = "") -> Dictionary:
	# Sandy Bay's records sit in world-objects-v1/sandy too, but the shared
	# resolver only lists the four other worlds.
	var bundle: Dictionary = WorldCache._resolve_bundle("world-objects-v1/sandy") if world_id == "sandy" else WorldCache.resolve_world_objects_bundle_for(world_id)
	if not bundle.get("ok", false):
		return {"ok": false, "error": "Weltobjekte fehlen"}
	var data = JSON.parse_string(FileAccess.get_file_as_string(str(bundle.root) + "records.json"))
	if not data is Dictionary:
		return {"ok": false, "error": "records.json nicht lesbar"}
	var configs: Dictionary = {}
	for r: Dictionary in data.get("records", []):
		if str(r.get("class", "")) == "cLayerManager":
			configs = layer_configs(Marshalls.base64_to_raw(str(r.get("payload_base64", ""))))
	var mask: int = 0xFFFFFFFF
	if not configs.is_empty():
		mask = int(configs.get("static", 0)) | int(configs.get(configuration.to_lower(), 0))
	for r: Dictionary in data.get("records", []):
		var cls: String = str(r.get("class", ""))
		if cls != "cKillSphere" and cls != "cKillBox":
			continue
		var layer: int = _layer(r)
		if layer > 31 or (mask & (1 << layer)) == 0:
			continue
		var b: PackedByteArray = Marshalls.base64_to_raw(str(r.get("payload_base64", "")))
		if b.size() < (0x44 if cls == "cKillSphere" else 0x4C):
			continue
		var c := Vector3(b.decode_float(0x34), b.decode_float(0x38), -b.decode_float(0x3C))
		if cls == "cKillSphere":
			var radius: float = b.decode_float(0x40)
			spheres.append({"centre": c, "r2": radius * radius})
		else:
			var size := Vector3(b.decode_float(0x40), b.decode_float(0x44), b.decode_float(0x48))
			boxes.append({"centre": c, "half": size.abs() * 0.5})
	return {"ok": true, "spheres": spheres.size(), "boxes": boxes.size(), "mask": mask, "configs": configs.size()}


# Configuration name (lower case, trimmed) -> 32-bit layer mask.
static func layer_configs(b: PackedByteArray) -> Dictionary:
	var out: Dictionary = {}
	if b.size() < 0x438 + 240:
		return out
	for i: int in range(10):
		var name: String = b.slice(0x438 + i * 24, 0x438 + i * 24 + 24).get_string_from_ascii().strip_edges().to_lower()
		if name.is_empty():
			continue
		out[name] = b.decode_u32(0x2F8 + i * 32)
	return out


static func _layer(r: Dictionary) -> int:
	var b: PackedByteArray = Marshalls.base64_to_raw(str(r.get("payload_base64", "")))
	# The object keeps (char)(dword0 >> 5): only the low byte is the layer;
	# higher bits are other flags (seen as e.g. 0x10003 = layer 3).
	return ((b.decode_u32(0) >> 5) & 0xFF) if b.size() >= 4 else 0


func inside(p: Vector3) -> bool:
	for s: Dictionary in spheres:
		if p.distance_squared_to(s.centre) < float(s.r2):
			return true
	for k: Dictionary in boxes:
		var d: Vector3 = (p - k.centre).abs()
		if d.x < k.half.x and d.y < k.half.y and d.z < k.half.z:
			return true
	return false
