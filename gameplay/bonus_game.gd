# Bonus game (mode 4, own notes §2 and §4a), values only.
# Original: a collect game with a counter "collected / target" (HUD 16
# places), win flag +0x5C, running time measured (best time index
# 50 + world*2 + variant), 5 s after the end the result menu; a won game in
# the adventure offers the award choice once per world and variant.
# Pickups: the world's cBonusPickup records of the "Bonus" layers, ten per
# world; in Xalax they fly on splines. Sandy Bay has none and plays
# gameplay/taxi_game.gd. Target and time limit stand in the EXE (RULES).
# Arctic, Dino Island, Mars and Xalax: at most five parts fit on the car; near
# the object "target" one is delivered every half second, and only delivered
# parts count. Touching another car (the guards, ai_driver.gd watch) scatters
# all of them; they can be picked up again where they land. Arctic's balloons
# take weight off the car: with five it rises, after 1 s a line says so
# (BONUS_ARC1, 0x4959B4), and after 8.5 s all fall out.
# A lost part flies off as a body and can be taken again after 2 s (0x496403).
# The car stands until a button is pressed (0x497300), and again at the end.
extends Node3D

const WorldCache = preload("res://assets/world_cache_root.gd")
const LH = preload("res://shared/lh_to_godot.gd")
const PICKUP_HALF := Vector3(1.2, 1.2, 1.2) # COLD box of plasball.md2, taken by contact
const END_DELAY: float = 5.0       # 0x53455C, the car stands and a line blinks (0x4978B0)
# World -> [easy, hard], each [target, seconds] (world classes 0x4985E0 Sandy,
# 0x495680 Arctic, 0x495480 Dino, 0x498420 Mars, 0x4982C0 Xalax).
const RULES := {"sandy": [[3, 300.0], [5, 240.0]], "arctic": [[8, 360.0], [8, 300.0]], "dino": [[6, 330.0], [8, 270.0]],
	"mars": [[10, 300.0], [10, 240.0]], "carcraze": [[8, 240.0], [10, 180.0]]}
const MAX_CARRIED: int = 5           # +0x70
const DELIVER_SQUARED: float = 500.0 # 0x4974F0
const DELIVER_SECONDS: float = 0.5
const BALLOON_GRAVITY := [1.0, 1.0, 0.8, 0.6, 0.5, -0.2] # 0x54927C
const BALLOON_SECONDS: float = 8.5
const FALL_GRAVITY: float = 19.0
const LOST_SECONDS: float = 2.0
const SplineLink = preload("res://worlds/spline_link.gd")
const Assets = preload("res://ui/original_menu_assets.gd")
# Seconds left at which a warning sounds, once each (0x54934C); Arctic has none.
const WARN_SECONDS := [30.0, 25.0, 20.0, 15.0, 13.0, 11.0, 9.0, 7.0, 5.0, 4.0, 3.0, 2.5, 2.0, 1.66, 1.33, 1.0, 0.75, 0.5, 0.25, 0.0]
const WARN_SOUND: String = "COMMON/TIMEOUT"   # TIMER_WARN
const SCORE_SOUND: String = "COMMON/CHECKPT"  # BONUS_SCORE, each delivery
const GUARD_SOUND: String = "WEAPONS/STSTEAL" # BONUS_GUARD, all parts lost

var pickups: Array = []     # {position, node, taken}
var collected: int = 0      # delivered
var carried: Array = []     # pickups on the car
var goal := Vector3.INF
var _deliver_left: float = 0.0
var _flying: Array = []     # parts on their way to the goal
var _bob: float = 0.0
var _full_time: float = 0.0
var _balloons: bool = false
var _model: Node3D = null
var halo = null # shimmer around the parts
var target: int = 0
var elapsed: float = 0.0
var time_left: float = 0.0
var won: bool = false
var finished: bool = false
var note: String = "" # spoken line
var speaker: String = "SPARKY"
var action_down: bool = false # the player's action button, set before tick(
var any_key: bool = false     # any button at all, set before tick(
var waiting: bool = true      # for a button; the clock does not run yet
var _let_go: bool = false
var _texts = Assets.new()
var _end_left: float = -1.0
var warned: int = 0          # warnings so far
var _players: Dictionary = {}


# Cars that guard the parts; Sandy Bay's taxi has none.
static func guards(world_id: String) -> int:
	return 0 if world_id == "sandy" else preload("res://gameplay/rivals.gd").FULL - 1


# Reads the world's bonus pickups; returns {"ok", "count"}.
func setup(world_id: String, variant: int = 0, layers = null) -> Dictionary:
	name = "BonusGame"
	target = int(RULES[world_id][variant][0])
	time_left = float(RULES[world_id][variant][1])
	_balloons = world_id == "arctic"
	if not _texts.load_strings():
		_texts.load_strings("bri")
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	var file: String = str(models.get("root", "")) + "models/GAME_DATA/COMMON/MODELS/PICKUPS/BONUS_%s.gltf" % ("XALAX" if world_id == "carcraze" else world_id.to_upper())
	if FileAccess.file_exists(file):
		_model = LH.load_gltf(file)
	# Same resolver as the foyer gates (gameplay/world_foyer.gd).
	var bundle: Dictionary = WorldCache.resolve_world_objects_bundle_for(world_id)
	if not bundle.get("ok", false):
		return {"ok": false, "error": "Weltobjekte %s fehlen" % world_id}
	var path: String = str(bundle.root) + "records.json"
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary and not data is Array:
		return {"ok": false, "error": "records.json nicht lesbar"}
	var records: Array = data if data is Array else data.get("records", [])
	var homes: Dictionary = {}
	for r in records:
		if not r is Dictionary or str(r.get("class", "")) != "cBonusPickup" or layers != null and not layers.active(r):
			continue
		var t: Dictionary = r.get("transform", {})
		if not t.has("position"):
			continue
		var at: Vector3 = LH.vec(t.position)
		homes[str(r.name)] = Transform3D(Basis.IDENTITY, at)
		var node := _marker()
		add_child(node)
		node.global_position = at
		pickups.append({"position": at, "home": at, "node": node, "taken": false, "name": str(r.name)})
	var objects = LH.load_objects(str(bundle.root) + "objects.json")
	var links: Dictionary = SplineLink.read(records, objects.splines, homes, layers) if objects is Dictionary else {}
	for p: Dictionary in pickups:
		p.link = links.get(p.name, null)
	if _model != null:
		_model.free()
	halo = preload("res://gameplay/weapons/weapon_effects.gd").new()
	halo.texture_source = preload("res://gameplay/weapons/weapon_manager.gd").effect_texture
	add_child(halo)
	halo.pickups(Array(pickups, TYPE_DICTIONARY, "", null), true)
	for p: Dictionary in objects.placements if objects is Dictionary else []:
		if str(p.name) == "target":
			goal = Vector3(p.position[0], p.position[1], p.position[2])
	if not goal.is_finite():
		return {"ok": false, "error": "Ablieferplatz fehlt"}
	return {"ok": pickups.size() >= target, "count": pickups.size(), "error": "" if pickups.size() >= target else "zu wenig Bonus-Teile in dieser Welt"}


func _marker() -> Node3D:
	if _model != null:
		return _model.duplicate()
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 1.2
	sphere.height = 2.4
	mesh.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.85, 0.2)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.7, 0.1)
	mesh.material_override = mat
	return mesh


# Counts down; false while the game does not run (over or finished).
func _clock(delta: float) -> bool:
	if waiting:
		note = _texts.text("NPC_PV_BNUS")
		waiting = not (_let_go and any_key)
		_let_go = _let_go or not any_key
		return false
	if finished:
		return false
	if _end_left >= 0.0:
		_end_left -= delta
		finished = _end_left <= 0.0
		return false
	elapsed += delta
	time_left -= delta
	while warned < WARN_SECONDS.size() and time_left <= WARN_SECONDS[warned] and not _balloons:
		warned += 1
		_sound(WARN_SOUND)
	if time_left <= 0.0:
		time_left = 0.0
		_end(false)
		return false
	return true


func _end(success: bool) -> void:
	won = success
	_end_left = END_DELAY


# The car stands still before the start and after the end.
func holds_car() -> bool:
	return waiting or finished or _end_left >= 0.0


# The blinking line of the end, "" while it is dark.
func end_key() -> String:
	if _end_left <= 0.0 or int((END_DELAY - _end_left) * 3.0) % 2 == 0:
		return ""
	return "HUD_EOR3" if won else "HUD_EOR5"


# What the map shows besides the cars.
func marks() -> Array:
	return pickups.filter(func(p): return not p.taken).map(func(p): return p.position) + ([] if carried.is_empty() else [goal])


func tick(delta: float, car: Node3D) -> void:
	halo.tick(delta)
	_move_parts(delta)
	if not _clock(delta):
		car.gravity_factor = 1.0
		return
	var car_position: Vector3 = car.global_position
	for p: Dictionary in pickups:
		if p.taken:
			continue
		if p.has("velocity"):
			_fall(p, delta)
		p.lost = p.get("lost", 0.0) - delta
		if p.lost > 0.0:
			continue
		if p.link != null:
			p.position = p.link.step(delta).origin
		p.node.rotate_y(delta)
		if carried.size() < MAX_CARRIED and car.touches(p.position, PICKUP_HALF):
			p.taken = true
			p.erase("velocity") # caught in flight
			p.node.visible = false
			carried.append(p)
	if not carried.is_empty() and car_position.distance_squared_to(goal) < DELIVER_SQUARED:
		_deliver_left -= delta
		if _deliver_left < 0.0:
			_deliver_left = DELIVER_SECONDS
			var part: Dictionary = carried.pop_back()
			part.merge({"from": car_position + Vector3.UP * 2.0, "flown": 0.0}, true)
			part.node.visible = true
			_flying.append(part)
			collected += 1
			_sound(SCORE_SOUND)
	_full_time = _full_time + delta if _balloons and carried.size() == MAX_CARRIED else 0.0
	note = _texts.text("BONUS_ARC1") if _full_time > 1.0 else ""
	if _full_time >= BALLOON_SECONDS or _touches_car(car):
		scatter(car_position)
	if _balloons:
		car.gravity_factor = BALLOON_GRAVITY[carried.size()]
	if collected >= target:
		_end(true)


# Waiting parts bob (0x495EF0); delivered ones fly to the goal in a second and
# burst into sparks (0x495FF0).
func _move_parts(delta: float) -> void:
	_bob = fmod(_bob + delta, 0.75)
	for p: Dictionary in pickups:
		if not p.taken:
			p.node.global_position = p.position + Vector3.UP * (0.0 if p.has("velocity") else 0.2 * sin(TAU * _bob / 0.75))
	for p: Dictionary in _flying:
		p.flown += delta
		p.position = p.from.lerp(goal + Vector3.UP * 6.0, minf(p.flown, 1.0)) + Vector3.UP * 3.0 * sin(PI * minf(p.flown, 1.0))
		p.node.global_position = p.position
		if p.flown > 1.0:
			p.node.visible = false
			halo.sparks(p.position, 80, 0.75, Color8(255, 255, 0))
	_flying = _flying.filter(func(p): return p.flown <= 1.0)


func _touches_car(car: Node3D) -> bool:
	for other: Node in get_tree().get_nodes_in_group(car.VEHICLE_GROUP):
		for i: int in range(other.get_slide_collision_count()):
			var hit: Object = other.get_slide_collision(i).get_collider()
			if hit is CharacterBody3D and (other == car or hit == car):
				return true
	return false


# All carried parts fly off (0x4975B0) and can be collected again.
func scatter(from: Vector3) -> void:
	if not carried.is_empty():
		_sound(GUARD_SOUND)
	for p: Dictionary in carried:
		p.taken = false
		p.link = null
		p.position = from + Vector3.UP
		p.lost = LOST_SECONDS
		p.velocity = Vector3(randf_range(-10.0, 10.0), 10.0, randf_range(-10.0, 10.0))
		p.node.global_position = p.position
		p.node.visible = true
	carried.clear()


func _fall(p: Dictionary, delta: float) -> void:
	var next: Vector3 = p.position + p.velocity * delta
	p.velocity.y -= FALL_GRAVITY * delta
	var cars: Array = get_tree().get_nodes_in_group(preload("res://vehicles/reference_vehicle_body.gd").VEHICLE_GROUP).map(func(c): return c.get_rid())
	var way: Vector3 = next - p.position
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p.position, next + way.normalized() * PICKUP_HALF.y, 0xFFFFFFFF, Array(cars, TYPE_RID, "", null)))
	if not hit.is_empty(): # restitution 0.5 on both sides, friction 0.5 on both
		var into: float = maxf(-p.velocity.dot(hit.normal), 0.0)
		var along: Vector3 = p.velocity + hit.normal * into
		next = hit.position + hit.normal * PICKUP_HALF.y
		p.velocity = along.move_toward(Vector3.ZERO, 0.25 * 1.25 * into) + hit.normal * 0.25 * into
		if hit.normal.y > 0.25 and p.velocity.length() < 1.0 or p.lost < LOST_SECONDS - 8.0: # [A] does not slide down a mountain for ever
			p.erase("velocity")
	elif next.y < p.home.y - 300.0: # fell out of the world
		next = p.home
		p.erase("velocity")
	p.position = next
	p.node.global_position = next


func _sound(file: String) -> void:
	if not _players.has(file):
		# sounds-v1 has no manifest, it sits beside the other bundles.
		var root: String = str(WorldCache._resolve_bundle("source-models-gltf-v1").get("root", "")).trim_suffix("source-models-gltf-v1/")
		var path: String = root + "sounds-v1/%s.wav" % file
		if not FileAccess.file_exists(path):
			return
		_players[file] = AudioStreamPlayer.new()
		_players[file].stream = AudioStreamWAV.load_from_file(path)
		add_child(_players[file])
	_players[file].play()


func hint() -> String:
	return ""


func hud_text() -> String:
	return "%d / %d   %d:%02d%s" % [collected, target, int(time_left) / 60, int(time_left) % 60,
		"" if carried.is_empty() else "   Dabei: %d / %d" % [carried.size(), MAX_CARRIED]]


static func best_time_index(world: int, variant: int) -> int:
	return 50 + world * 2 + variant
