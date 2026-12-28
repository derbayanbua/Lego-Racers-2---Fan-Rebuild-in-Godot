# Storage for player-built cars (car builder, ui/car_builder.gd).
#
# Format (Rebuild, JSON): {"schema": 1, "name": String, "chassis_id": int,
#   "bricks": [{"id": int, "position": [x, y, z], "field16": int}]}
# position = brick origin relative to the chassis, field16 = quarter turns
# about Y, the same fields the original CCD records carry (writer
# FUN_00403060, rotation FUN_00404ff0). The chassis itself is not in "bricks";
# to_ccd(appends it as last record at (0,0,0) like the original files.
#
# Files live under user://custom_cars/ (one <slug>.json per car plus
# selection.json for the per-player race choice). Tests pass their own
# base_dir (work/...) so the real profile is never touched.
extends RefCounted

const SCHEMA := 1
const DEFAULT_DIR := "user://custom_cars/"
const SELECTION_FILE := "selection.json"
const CCD_SIZE := 0x2f4
const CCD_RECORD_OFFSET := 0x24
const CCD_RECORD_SIZE := 20
const CCD_MAX_RECORDS := (CCD_SIZE - CCD_RECORD_OFFSET) / CCD_RECORD_SIZE # 36 incl. chassis

var base_dir: String = DEFAULT_DIR
static var lan: Array = [] # cars of everybody in the running network race, {} = a prebuilt one


func _init(dir: String = DEFAULT_DIR) -> void:
	base_dir = dir if dir.ends_with("/") else dir + "/"


static func new_car(car_name: String, chassis_id: int) -> Dictionary:
	return {"schema": SCHEMA, "name": car_name, "chassis_id": chassis_id, "bricks": []}


# Converts a prebuilt car (sandy-cars-v1 / cars-v1 entry) into the builder
# format. The chassis record (id == chassis_id at the origin) is dropped.
static func from_prebuilt(car: Dictionary) -> Dictionary:
	var chassis: int = int(car.get("chassis_id", 0))
	var result := new_car(str(car.get("name", "Auto")), chassis)
	for brick: Dictionary in car.get("bricks", []):
		var p: Array = brick.get("position", [0, 0, 0])
		if int(brick.id) == chassis and Vector3(p[0], p[1], p[2]).is_zero_approx():
			continue
		result.bricks.append({"id": int(brick.id), "position": [float(p[0]), float(p[1]), float(p[2])], "field16": posmod(int(brick.get("field16", 0)), 4)})
	return result


static func is_valid(car: Variant) -> bool:
	if not (car is Dictionary) or not car.has("chassis_id") or not (car.get("bricks") is Array):
		return false
	for brick in car.bricks:
		if not (brick is Dictionary) or not brick.has("id") or not (brick.get("position") is Array) or brick.position.size() != 3:
			return false
	return true


static func slug(car_name: String) -> String:
	var out := ""
	for ch in car_name.strip_edges().to_lower():
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") else "_"
	return out if not out.is_empty() else "auto"


func _ensure_dir() -> Error:
	return DirAccess.make_dir_recursive_absolute(base_dir)


func save_car(car: Dictionary) -> Error:
	if not is_valid(car):
		return ERR_INVALID_DATA
	var err := _ensure_dir()
	if err != OK:
		return err
	var file := FileAccess.open(base_dir + slug(str(car.name)) + ".json", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var data: Dictionary = car.duplicate(true)
	data.schema = SCHEMA
	file.store_string(JSON.stringify(data, " "))
	file.close()
	return OK


func load_car(car_name: String) -> Dictionary:
	var path := base_dir + slug(car_name) + ".json"
	if not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if is_valid(data) else {}


func delete_car(car_name: String) -> Error:
	return DirAccess.remove_absolute(base_dir + slug(car_name) + ".json")


func list_cars() -> Array[String]:
	var names: Array[String] = []
	var dir := DirAccess.open(base_dir)
	if dir == null:
		return names
	for file in dir.get_files():
		if file.ends_with(".json") and file != SELECTION_FILE:
			var data = JSON.parse_string(FileAccess.get_file_as_string(base_dir + file))
			if is_valid(data):
				names.append(str(data.get("name", file.get_basename())))
	names.sort()
	return names


# player: 1 or 2. Empty name clears the choice (prebuilt cars again).
func set_selected(player: int, car_name: String) -> Error:
	var err := _ensure_dir()
	if err != OK:
		return err
	var sel := _read_selection()
	sel["p%d" % player] = car_name
	var file := FileAccess.open(base_dir + SELECTION_FILE, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(sel, " "))
	file.close()
	return OK


func selected_name(player: int) -> String:
	return str(_read_selection().get("p%d" % player, ""))


func selected_car(player: int) -> Dictionary:
	if not lan.is_empty():
		return lan[player - 1] if player <= lan.size() else {}
	var car_name := selected_name(player)
	return {} if car_name.is_empty() else load_car(car_name)


func _read_selection() -> Dictionary:
	var path := base_dir + SELECTION_FILE
	if not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


# Original CCD layout (0x2f4 bytes): +0 record count, +4 0x13, +8 chassis id,
# records from +0x24, 20 bytes each (float x,y,z, int brick id, int field16),
# chassis as last record at (0,0,0). Bytes +0x0c..+0x23 are not decoded and
# stay zero ([assumption]). Returns empty when the car has too many bricks.
static func to_ccd(car: Dictionary) -> PackedByteArray:
	var bricks: Array = car.get("bricks", [])
	if bricks.size() + 1 > CCD_MAX_RECORDS:
		return PackedByteArray()
	var bytes := PackedByteArray()
	bytes.resize(CCD_SIZE)
	bytes.encode_s32(0, bricks.size() + 1)
	bytes.encode_s32(4, 0x13)
	bytes.encode_s32(8, int(car.chassis_id))
	var records: Array = bricks.duplicate()
	records.append({"id": int(car.chassis_id), "position": [0.0, 0.0, 0.0], "field16": 0})
	for i in records.size():
		var at: int = CCD_RECORD_OFFSET + i * CCD_RECORD_SIZE
		var p: Array = records[i].position
		bytes.encode_float(at, float(p[0]))
		bytes.encode_float(at + 4, float(p[1]))
		bytes.encode_float(at + 8, float(p[2]))
		bytes.encode_s32(at + 12, int(records[i].id))
		bytes.encode_s32(at + 16, int(records[i].get("field16", 0)))
	return bytes


static func from_ccd(bytes: PackedByteArray, car_name: String = "CCD") -> Dictionary:
	if bytes.size() < CCD_SIZE:
		return {}
	var count: int = bytes.decode_s32(0)
	var chassis: int = bytes.decode_s32(8)
	var car := new_car(car_name, chassis)
	for i in clampi(count, 0, CCD_MAX_RECORDS):
		var at: int = CCD_RECORD_OFFSET + i * CCD_RECORD_SIZE
		var pos := [bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8)]
		var id: int = bytes.decode_s32(at + 12)
		if id == chassis and Vector3(pos[0], pos[1], pos[2]).is_zero_approx():
			continue
		car.bricks.append({"id": id, "position": pos, "field16": bytes.decode_s32(at + 16)})
	return car
