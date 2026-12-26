# What the ground does to wheels: tyre marks, ice cracks and dust.
#
# Original (values only, VERIFIED in the program): cSurfaceManager holds 64
# surfaces of 20 bytes; the cLegoTerrain record names a surface per texture, a
# placement names its own (param_u32_88). At a point of the terrain the four
# grid corners mix the numbers with their 4-bit weights (0x4CB780).
extends RefCounted

const WorldCache = preload("res://assets/world_cache_root.gd")
const Terrain = preload("res://worlds/world_terrain.gd")
const META: StringName = &"lr2_surface" # surface number of a body, set by the scenery builders
const MARKS: int = 2
const CRACKS: int = 1
const NONE := {"flags": MARKS, "dust": 0.0, "colour": Color.BLACK}

var surfaces: Dictionary = {} # number -> look
var _root: String = ""
var _names := PackedInt32Array() # surface of texture 1..16
var _slots: Dictionary = {}
var _scale := Vector2.ONE
var _origin := Vector2.ZERO
var _points: Dictionary = {}  # record -> its point words, read when first driven on


static func read_surfaces(records: Array) -> Dictionary:
	var found := {}
	for r: Dictionary in records:
		if str(r["class"]) != "cSurfaceManager":
			continue
		var b: PackedByteArray = Marshalls.base64_to_raw(str(r.payload_base64))
		for i: int in range(64):
			var at: int = 52 + i * 20
			if b.size() >= at + 20:
				found[i] = {"flags": b.decode_u16(at + 18), "dust": b.decode_float(at + 8), "colour": Color8(b[at + 12], b[at + 13], b[at + 14])}
	return found


func setup(terrain_id: String, records: Array) -> bool:
	surfaces = read_surfaces(records)
	_root = str(WorldCache._resolve_bundle("world-terrains-v1/" + terrain_id).get("root", ""))
	var manifest = JSON.parse_string(FileAccess.get_file_as_string(_root + "manifest.json"))
	var slots = JSON.parse_string(FileAccess.get_file_as_string(_root + "record-slots.json"))
	if not manifest is Dictionary or not slots is Dictionary:
		return false
	_scale = Vector2(manifest.transform.scale[0], manifest.transform.scale[2])
	_origin = Vector2(manifest.transform.translation[0], manifest.transform.translation[2])
	for entry: Dictionary in slots.records:
		_slots[int(entry.index)] = entry.get("slots", []).map(func(s): return int(s[0]) if s is Array else int(s))
	for r: Dictionary in records:
		if str(r["class"]) == "cLegoTerrain" and str(r.name) == str(manifest.wrl_records[0].record_name):
			var b: PackedByteArray = Marshalls.base64_to_raw(str(r.payload_base64))
			for i: int in range(16):
				_names.append(b.decode_u32(292 + i * 4))
	return _names.size() == 16


# Look of a touched body at a place: {flags, dust, colour}.
func at(body, place: Vector3) -> Dictionary:
	if not is_instance_valid(body):
		return NONE
	if body.name in [&"WorldTerrainCollision", &"SourceRegionCollision"]:
		return _terrain(place)
	return surfaces.get(int(body.get_meta(META, 0)), NONE)


func _terrain(place: Vector3) -> Dictionary:
	if _names.is_empty():
		return NONE
	var last: int = Terrain.RECORDS - 1
	var gx: int = clampi(floori((place.x - _origin.x) / _scale.x + 256.0), 0, Terrain.GRID - 2)
	var gz: int = clampi(floori((-place.z - _origin.y) / _scale.y + 256.0), 0, Terrain.GRID - 2)
	var total: float = 0.0
	var dust: float = 0.0
	var colour := Color(0, 0, 0)
	var with := {MARKS: 0, CRACKS: 0}
	for z: int in [gz, gz + 1]:
		for x: int in [gx, gx + 1]:
			var column: int = mini(x / 16, last)
			var row: int = mini(z / 16, last)
			var record: int = column * Terrain.RECORDS + row
			if not _points.has(record):
				_points[record] = FileAccess.get_file_as_bytes(_root + "terrain-record-%d-points8.bin" % record)
			var word: int = (_points[record] as PackedByteArray).decode_u16(((z - row * 16) * Terrain.POINTS + x - column * 16) * 8 + 6)
			for number: int in _slots.get(record, []):
				var look: Dictionary = surfaces.get(_names[clampi(number - 1, 0, 15)], NONE)
				var weight: int = word & 15
				total += weight
				dust += weight * look.dust
				colour += look.colour * weight
				for flag: int in with:
					with[flag] += weight if look.flags & flag else 0
				word >>= 4
	if total <= 0.0:
		return NONE
	var flags: int = 0
	for flag: int in with:
		flags |= flag if with[flag] * 2 > total else 0
	return {"flags": flags, "dust": dust / total, "colour": Color(colour.r / total, colour.g / total, colour.b / total)}
