# Drivable foyer (lobby) of Arctic, Mars, Dino Island or Car Craze: the place
# in the world where the player drives through a gate to start a race
# (original text ADV_FOYER1: "Jedes dieser Tore fuehrt zu einem anderen
# Rennen. Fahr einfach hindurch ...").
#
# Data (world-objects-v1/<world>):
#  - cFoyerHotSpot (0x43C280) = the gates: position at record +52, radius +64,
#    kind +68 (0..4 = track 1..5, 8 = way back to Sandy Bay, 0x43A480);
#  - cFoyerStartPos (0x43A200): number at +80 = where the car stands, 0..4 after
#    track 1..5, 5 and 6 after a bonus game, 8 else (0x43A440);
#  - scenery as in the races, but WITH original COLD collision within
#    FOYER_RADIUS, because the foyers stand on buildings above the terrain.
# Rebuild: gate look (translucent ring + track name), arrival offset of a
# second player.
extends "res://gameplay/world_track_race.gd"

const Assets = preload("res://ui/original_menu_assets.gd")
const SANDY_HUB: String = "res://ui/sandy_adventure_hub.tscn"
const FOYER_RADIUS: float = 140.0

var gates: Array = [] # {name, position, radius, track (0 = Sandy)}
var launched: Dictionary = {}


func _menu_mode() -> String:
	return "adventure"


func _can_restart() -> bool:
	return false


func _track_label() -> String:
	return "%s - Foyer" % str(WorldCatalog.info(world_id).get("name", world_id))


func _build_track() -> Dictionary:
	world_id = str(_race_config.get("world", "dino"))
	track_number = 1
	challenge_index = -1
	race_countdown_seconds = 0.0
	race_laps = 99
	if not WorldCatalog.has_world(world_id):
		return {"ok": false, "error": "Welt %s gibt es nicht." % world_id}
	world_info = WorldCatalog.info(world_id)
	terrain_id = str(world_info.terrain[1])
	region = WorldTerrain.new()
	region.name = "WorldTerrain"
	add_child(region)
	var terrain: Dictionary = region.load_terrain(terrain_id)
	if not terrain.get("ok", false):
		return {"ok": false, "error": "Gelaende %s: %s" % [terrain_id, str(terrain.get("error", ""))]}
	terrain_bounds = terrain.bounds
	terrain_textured = bool(terrain.textured)
	var objects: Dictionary = _load_world_objects()
	if not objects.get("ok", false):
		return objects
	# Foyer layer configuration (worlds/world_layers.gd).
	var layers = preload("res://worlds/world_layers.gd").new()
	explore_layers = layers if layers.load_world(world_id, "Foyer").get("ok", false) else null
	WorldScenery.layer_filter = explore_layers
	var arrival: Dictionary = _start_place(objects.data, int(_race_config.get("return_track", -1)))
	if arrival.is_empty():
		return {"ok": false, "error": "Startplatz im Foyer fehlt"}
	var centre := _vec(arrival.position)
	_open_barrier(objects.data)
	var scenery: Dictionary = WorldScenery.build(region, objects.data, "", centre, FOYER_RADIUS, _spinner_records())
	scenery_placed = int(scenery.get("placed", 0))
	var found: Dictionary = _read_gates()
	if not found.get("ok", false):
		return found
	# The tracker needs a checkpoint group; the foyer uses Track 1's, never
	# drawn and never crossed (no _observe_motion here).
	var loaded: Dictionary = WorldCheckpoints.load_group(str(world_info.objects), "CP Supervisor Track 1")
	if not loaded.get("ok", false):
		return {"ok": false, "error": "Tore: %s" % str(loaded.get("error", ""))}
	group = loaded.group
	_build_arrival(arrival)
	_draw_foyer_gates()
	_add_sun()
	var gravity: Dictionary = SourceGravity.new().load_gravity()
	source_gravity_ok = gravity.get("ok", false)
	if source_gravity_ok:
		source_gravity = float(gravity.source_gravity)
	fall_limit_y = terrain_bounds.position.y - 20.0
	region.read_friction(world_records)
	_build_mobiles(objects.data, world_records)
	course_definition = {"ok": true, "checkpoints": [], "original": true}
	var progress = preload("res://progression/game_progress.gd").new()
	if progress.load_file() and not progress.visited.has(world_id):
		progress.visited.append(world_id)
		progress.save()
	return {"ok": true, "error": "", "world": world_id, "foyer": true, "gates": gates.size(),
		"start_slots": start_poses.size(), "scenery_placed": scenery_placed, "terrain_textured": terrain_textured,
		"terrain_vertices": int(terrain.get("vertices", 0)), "original": true}


# What stands before the gate of the boss until he waits for the player; on
# Dino Island the same bridge lies down instead (0x43B070).
func _open_barrier(data: Dictionary) -> void:
	var gone: String = "boss_barrier" if _boss_open() else "boss_barrier2"
	data.placements = data.get("placements", []).filter(func(p): return str(p.get("name", "")).to_lower() != gone)


# Adventure (own notes §6.3): the boss gate (track 5) opens only after all four
# tracks of this world are won. Without a stored progress the rebuild keeps
# every gate open (same rule as the world choice in ui/original_menu.gd).
func _boss_open() -> bool:
	var progress = preload("res://progression/game_progress.gd").new()
	return not progress.load_file() or progress.track_unlocked(_world_number(), 5)


# The place with the number of the way the player comes from (0x43A480 state 0).
func _start_place(data: Dictionary, back_from: int) -> Dictionary:
	var number: int = back_from - 1 if back_from >= 1 and back_from <= 7 else 8
	for record: Dictionary in _records("cFoyerStartPos", 84):
		if record.payload.decode_s32(80) == number:
			for entry: Dictionary in data.get("foyer_positions", []):
				if str(entry.get("name", "")) == str(record.name):
					return entry
	return {}


# {name, payload} of one class, in the layers of the foyer.
func _records(cls: String, size: int) -> Array:
	var resolved: Dictionary = WorldCache.resolve_world_objects_bundle_for(str(world_info.objects))
	var data = JSON.parse_string(FileAccess.get_file_as_string(str(resolved.get("root", "")) + "records.json"))
	var found: Array = []
	for record: Dictionary in data.records if data is Dictionary else []:
		if str(record.get("class", "")) != cls or explore_layers != null and not explore_layers.active(record):
			continue
		var payload: PackedByteArray = Marshalls.base64_to_raw(str(record.get("payload_base64", "")))
		if payload.size() >= size:
			found.append({"name": str(record.name), "payload": payload})
	return found


static func _vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _read_gates() -> Dictionary:
	gates.clear()
	for record: Dictionary in _records("cFoyerHotSpot", 72):
		var b: PackedByteArray = record.payload
		var kind: int = b.decode_s32(68)
		if kind >= 0 and kind <= 4 or kind == 8:
			# Raw left-handed record position -> Godot axes (z -> -z).
			gates.append({"name": record.name, "position": Vector3(b.decode_float(52), b.decode_float(56), -b.decode_float(60)),
				"radius": b.decode_float(64), "track": 0 if kind == 8 else kind + 1})
	for t: int in [1, 2, 3, 4]:
		if not gates.any(func(gate): return gate.track == t):
			return {"ok": false, "error": "Foyer-Tor fuer Track %d nicht gefunden" % t}
	return {"ok": true, "error": ""}


func _build_arrival(arrival: Dictionary) -> void:
	var origin := _vec(arrival.position)
	var f: Array = arrival.forward
	var forward := Vector3(float(f[0]), 0.0, float(f[2])).normalized()
	start_poses.clear()
	var right := forward.cross(Vector3.UP).normalized()
	for slot: int in range(GRID_SLOTS):
		var pos: Vector3 = origin + right * (4.0 * float(slot))
		pos.y = origin.y + 1.0
		start_poses.append(Transform3D(Basis.looking_at(forward, Vector3.UP), pos))


func _draw_foyer_gates() -> void:
	for gate: Dictionary in gates:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = gate.radius - 1.0
		torus.outer_radius = gate.radius
		ring.mesh = torus
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.2, 0.8, 1.0, 0.55) if int(gate.track) > 0 else Color(1.0, 0.85, 0.2, 0.55)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring.material_override = mat
		ring.name = "FoyerGate_%s" % str(gate.name).validate_node_name()
		ring.position = gate.position
		add_child(ring)
		var label := Label3D.new()
		label.text = _gate_label(int(gate.track))
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 96
		label.outline_size = 16
		label.position = gate.position + Vector3(0, gate.radius + 2.0, 0)
		add_child(label)


func _gate_label(track: int) -> String:
	var assets = Assets.new()
	if not assets.load_strings():
		assets.load_strings("bri")
	if track == 0:
		return assets.text("WRLD_SANDY")
	return assets.text(str(world_info.track_key) % track)


func _observe_motion(_index: int, _previous: Vector3, _current: Vector3) -> void:
	pass


# Driving through a gate starts that race (same start as from the menu, plus
# the foyer flag so the race comes back here).
func _after_tick(_delta: float) -> void:
	if _handed_off or not ready_for_race:
		return
	for index: int in _human_indices():
		var pos: Vector3 = players[index].vehicle.global_position
		for gate: Dictionary in gates:
			if pos.distance_to(gate.position) < gate.radius:
				enter_gate(int(gate.track))
				return
	talk.tick(_delta)
	if _handed_off:
		return
	if explore == null:
		explore = Explore.new()
		add_child(explore)
		explore.setup(world_id, _world_number(), explore_layers, true)
	var place: int = explore.tick(_delta, players.map(func(p): return p.vehicle))
	if place >= 0:
		_handed_off = true
		ready_for_race = false
		_start_bonus(place + 1)


func _can_explore() -> bool:
	return true


func enter_gate(track: int) -> Dictionary:
	if _handed_off:
		return {"ok": false, "error": "already leaving"}
	if track == 5 and not _boss_open():
		return {"ok": false, "error": "boss gate locked", "locked": true}
	_handed_off = true
	ready_for_race = false
	launched = {"track": track}
	if track == 0:
		if change_scenes:
			WorldFilms.leave_world(get_tree(), world_id, player_count, SANDY_HUB)
		launched["scene"] = SANDY_HUB
		return launched
	get_tree().root.set_meta(RACE_CONFIG_META, {"humans": player_count, "ai": Rivals.opponents(_world_number(), track, player_count, true), "laps": Rivals.laps(_world_number(), track),
		"track": track, "world": world_id, "foyer": true})
	launched["scene"] = WORLD_SCENE
	if change_scenes:
		WorldFilms.play(get_tree(), world_id, ["boss_intro" if track == 5 else "standard_intro"], WORLD_SCENE, track)
	return launched
