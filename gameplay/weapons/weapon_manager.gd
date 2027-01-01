# Weapons and power-ups in the splitscreen race on Sandy Island.
#
# Source-backed [O]: pickup positions (SANDY.WRL cWeaponPickup, 118 places,
# model plasball.md2), the seven weapon types and their original sounds and
# models (weapon_types.gd), the rank/field-size weight tables and the draw
# (ItemWeightPolicy + SourceItemRng, 004905a0/004b9940), the per-type pool
# limits (00490290), "busy hand draws nothing" (004900d0), Nemesis and
# Shockwave timing constants, rotating pickups (TRKHLP_SAN2 text).
# Use, flight and hits follow own notes: a new weapon needs 5 s
# (or a press of the fire key) until it is ready, holding and letting go of the
# key steers Nemesis, Slizer, Corkscrew and Thunderball.
# Rebuild assumptions [A]: when the computer lets go of the key,
# runners neither collect nor fire, sound attenuation.
extends Node3D

const Types = preload("res://gameplay/weapons/weapon_types.gd")
const WeightPolicy = preload("res://gameplay/items/item_weight_policy.gd")
const SourceItemRng = preload("res://gameplay/items/source_item_rng.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")
const WorldObjects = preload("res://worlds/island_world_objects.gd")
const WeaponEffects = preload("res://gameplay/weapons/weapon_effects.gd")
const RaceSounds = preload("res://gameplay/race_sounds.gd")

const PICKUP_HALF := Vector3(1.2, 1.2, 1.2) # [O] COLD box of plasball.md2, taken by contact
const PICKUP_RESPAWN: float = 12.0      # [O] 10 s gone + 2 s wait (DAT_005339E4/E0)
const PICKUP_SPIN: float = 1.0          # [O] 1 rad/s (FUN_004898a0)
const PICKUP_BOB: float = 0.2           # [O] sin(3 t) * 0.2 (FUN_004898a0)
const SOURCE_RACE_MODE: int = 0         # [O] only modes 3 and 5 have weights of their own (0x4906F0)
const READY_SECONDS: float = 5.0        # [O] base class of the weapons (FUN_004814B0)
const THUNDER_SECONDS: float = 4.5      # [O] DAT_00533E64
const THUNDER_DROP_SECONDS: float = 1.0 # [O] 0x48F26F
const THUNDER_START_RADIUS: float = 2.0 # [O] FUN_0048F060
const THUNDER_CHARGE_GROWTH: float = 0.005 # [O] per step on the car
const THUNDER_GROWTH: float = 1.2       # [O] FUN_0048F0D0, per step, x0.98 per step
const THUNDER_MAX_RADIUS: float = 50.0  # [O] FUN_0048F1D0
const STEALTH_SECONDS: float = 8.5      # [O] 3 s flicker + 5 s hidden + 0.5 s back (FUN_0048E120)
const BLOODHOUND_MAX_SPEED: float = 90.0  # [O] DAT_0053357C
const BLOODHOUND_MIN_SPEED: float = 10.0  # [O] DAT_00533580
const BLOODHOUND_ACCEL: float = 15.0      # [O] per second (FUN_00483110)
const BLOODHOUND_LOCK_RANGE: float = 50.0 # [O] FUN_00482DE0
const BLOODHOUND_HIT: float = 1.7320508   # [O] sqrt(3) (FUN_00483030)
const BLOODHOUND_AIM_HEIGHT: float = 1.5  # [O] FUN_00483030
const BLOODHOUND_RISE: float = 1.2        # [O] DAT_0053356C, over the car before it flies
const BLOODHOUND_LIFT: float = 4.5        # [O] DAT_00533570, falls to 0 while it rises
const BLOODHOUND_LINE_SECONDS: float = 2.0 # [O] DAT_0053358C, only then it may lock on
const BLOODHOUND_SECONDS: float = 45.0    # [O] DAT_00533578
const FLIGHT_SECONDS: float = 5.0         # [O] Corkscrew from the key press, Slizer from the launch
const DRILL_AHEAD: float = 2.67           # [O] 0x483739, the head in front of the rocket
const CORKSCREW_BUILD: float = 0.5        # [O] over the car, 2.0 + 0.1 per step up
const CORKSCREW_RIDE: float = 0.6         # [O] 0x484F07, then the view may ride on it
const CORKSCREW_SPEED: float = 50.0       # [O] added at the launch, then the speed it settles at
const SLIZER_HOLD: float = 1.0            # [O] longest time on the car
const SLIZER_SPEED: float = 80.0          # [O] as above
const SLIZER_BOUNCES: int = 50            # [O] 0x48C8C9, the last one ends it
const FLIGHT_LOSS: float = 2.5            # [O] slower per second, for 4 s
const FLIGHT_STEER: float = 10.0          # [O] per second towards the wanted velocity (0x4857B0, 0x48C740)
const FLIGHT_HEIGHT: float = 1.2          # [O] over the ground (DAT_00530C5C, DAT_00533BCC)
const FLIGHT_SENSOR: float = 10.0         # [O] DAT_00533BD0, ray from 2 above the weapon
const FLIGHT_REACH: float = 1000.0        # [O]
const SOURCE_STEP_RATE: float = 30.0      # [O] 0x49A690, fixed steps of the main loop
const AI_FIRE_FALLBACK: float = 10.0      # [O] 0x532088
const AI_LOOK_SECONDS: float = 25.0 / 30.0 # [O] tick 17 of 25
const AI_SCAN_RADIUS: float = 45.8        # [O] sqrt(2100), FUN_004b6fa0
# [O] driver character rows 1..8 (0x5320bc): a, b, d, e (c unused here).
const AI_CHARACTER: Array = [[0.9, 0.9, 0.9, 0.9], [0.3, 0.8, 0.9, 0.9], [0.4, 0.8, 0.8, 0.6], [0.9, 0.5, 0.4, 0.5],
	[0.8, 0.4, 0.8, 0.8], [0.9, 0.3, 0.6, 0.6], [0.8, 0.8, 0.8, 0.8], [0.6, 0.9, 0.8, 0.8]]
const SLICK_LIFE: float = 20.0          # [O] type 8, Sam Sanister's cloud
const SLICK_RADIUS: float = 3.5         # [O]
const WHIRL_REACH: float = 30.0         # [O] DAT_00533830
const WHIRL_PULL: float = 0.8           # [O] per step
const WHIRL_GRIP: float = 0.05          # [O] per step
const ICE_RADIUS: float = 5.0           # [O] DAT_0053374C
const ICE_DEPTH: float = 7.0            # [O] FUN_00486510
const ICE_RISE: float = 5.0             # [O] 0x53374C, its foot stays 2 under the road
# [O] balls in the COLD blocks, {place in the model: radius}; the disc has two.
const HIT_BALLS := {4: {Vector3(0, 1, 0): 1.0}, 5: {Vector3(0, 0, 0.75): 0.75, Vector3(0, 0, -0.75): 0.75}}

const PlayerSettings = preload("res://shared/player_settings.gd")

var race: Node = null
var pickups: Array[Dictionary] = []
var effects: Array[Dictionary] = []
var states: Array[Dictionary] = []
var events: Array[Dictionary] = []
var rng_state: int = 0
var sounds_root: String = ""
var models_root: String = ""
var enable_input: bool = true
var _streams: Dictionary = {}
var _protos: Dictionary = {}
var _ai_rng := RandomNumberGenerator.new()
var fx: WeaponEffects = null
# Network race: the host tells these of every weapon, the others show them.
const STATE_KEYS := ["held", "ready", "stealth", "loot", "fired", "hits_taken", "target"]
const EFFECT_KEYS := ["id", "type", "owner", "mode", "position", "velocity", "age", "life", "radius", "source_radius", "size",
	"held", "ridden", "struck", "pulses", "lit", "let_go", "attached", "broken"]
var echo: Array = [] # [sound, place] since the last report
var heard: Array = [] # the same for the action replay
var _following: bool = false
var _spawned: int = 0


func setup(owner_race: Node, rng_seed: int = -1) -> Dictionary:
	race = owner_race
	name = "Weapons"
	rng_state = (rng_seed if rng_seed >= 0 else int(Time.get_ticks_usec())) & 0xffffffff
	_ai_rng.seed = rng_state
	var models: Dictionary = WorldCache._resolve_bundle("source-models-gltf-v1")
	models_root = str(models.get("root", "")) if models.get("ok", false) else ""
	var objects: Dictionary = WorldCache._resolve_bundle("world-objects-v1/" + str(race._race_config.get("world", "sandy")))
	if not objects.get("ok", false):
		return {"ok": false, "error": "Weltobjekte fehlen"}
	# sounds-v1 (converted original WAVs) has no manifest; it sits beside the
	# other bundles in the same cache root.
	var sounds: Dictionary = WorldCache._resolve_bundle("sounds-v1")
	sounds_root = str(sounds.root) if sounds.get("ok", false) else models_root.trim_suffix("source-models-gltf-v1/") + "sounds-v1/"
	if not FileAccess.file_exists(sounds_root + "WEAPONS/TBFIRE.wav"):
		sounds_root = ""
	# Raw left-handed placements, converted once to Godot axes.
	var data: Variant = preload("res://shared/lh_to_godot.gd").load_objects(str(objects.root) + "objects.json")
	if typeof(data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "objects.json nicht lesbar"}
	var layers = race.get("explore_layers") # only the bricks of the running track
	for p: Dictionary in data.get("placements", []):
		if str(p.get("class", "")) != "cWeaponPickup" or layers != null and not layers.active(p):
			continue
		var pos: Array = p.position
		var at := Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
		var node: Node3D = _pickup_instanced(p, at)
		if node == null:
			node = _pickup_visual(p)
			node.position = at
			add_child(node)
		pickups.append({"position": node.position, "node": node, "respawn": 0.0, "name": str(p.get("name", ""))})
	_sync_pickup_instances()
	fx = WeaponEffects.new()
	fx.name = "WeaponEffects"
	fx.texture_source = effect_texture
	if absf(float(race.get("source_gravity"))) > 0.0:
		fx.gravity = absf(float(race.get("source_gravity")))
	add_child(fx)
	fx.pickups(pickups)
	for _player: Dictionary in race.players:
		states.append(_fresh_state())
	return {"ok": pickups.size() > 0, "error": "", "pickups": pickups.size(), "sounds": not sounds_root.is_empty()}


func _fresh_state() -> Dictionary:
	return {"held": 0, "ready": 0.0, "fire_down": false, "ai_wait": -1.0, "ai_hold": 0.0, "stealth": 0.0, "stealth_loop": null,
		"loot": 0, "target": -1, "back_down": false, "hits_taken": 0, "fired": 0, "shield_flash": 0.0}


func reset() -> void:
	for effect: Dictionary in effects:
		_end_effect(effect, false)
	effects.clear()
	fx.clear()
	_shake_views()
	for index: int in range(states.size()):
		if states[index].stealth_loop != null:
			states[index].stealth_loop.queue_free()
		states[index] = _fresh_state()
	for pickup: Dictionary in pickups:
		pickup.respawn = 0.0
		pickup.node.visible = true
	_sync_pickup_instances()


# ------------------------------------------------------------------ tick

func tick(delta: float) -> void:
	if race == null:
		return
	for pickup: Dictionary in pickups:
		if pickup.respawn > 0.0:
			pickup.respawn -= delta
			pickup.node.visible = pickup.respawn <= 0.0
	_turn_pickups(delta)
	for index: int in range(race.players.size()):
		var player: Dictionary = race.players[index]
		if player.race.snapshot().phase != "racing":
			continue
		var state: Dictionary = states[index]
		state.ready = maxf(float(state.ready) - delta, 0.0)
		if state.stealth > 0.0:
			_tick_stealth(index, delta)
		if player.vehicle.on_foot:
			set_buttons(index, false)
			continue
		_tick_boss(index, delta)
		if not _busy(index):
			_try_collect(index)
		if int(state.held) == Types.BLOODHOUND:
			_aim(index)
		if player.human and not race.is_demo():
			if enable_input:
				_poll_human(index)
		else:
			_think_ai(index, delta)
	var alive: Array[Dictionary] = []
	for effect: Dictionary in effects:
		if _tick_effect(effect, delta):
			alive.append(effect)
		else:
			_end_effect(effect)
	effects = alive
	for index: int in range(states.size()):
		_tick_shield(index, delta)
	fx.tick(delta)
	_follow_loops()
	_shake_views()


func _turn_pickups(delta: float) -> void:
	for pickup: Dictionary in pickups:
		pickup.node.rotate_y(PICKUP_SPIN * delta)
		pickup.age = float(pickup.get("age", 0.0)) + delta
		pickup.node.position.y = float(pickup.position.y) + sin(3.0 * float(pickup.age)) * PICKUP_BOB
	_sync_pickup_instances()


# ---------------------------------------------------------------- network race

func to_row() -> Dictionary:
	var gone := PackedInt32Array()
	for i: int in range(pickups.size()):
		if pickups[i].respawn > 0.0:
			gone.append(i)
	var flying: Array = []
	for effect: Dictionary in effects:
		var row: Dictionary = {"at": effect.node.global_transform}
		for key: String in EFFECT_KEYS:
			if effect.has(key):
				row[key] = effect[key]
		flying.append(row)
	return {"gone": gone, "effects": flying, "states": states.map(func(s: Dictionary) -> Array:
		return STATE_KEYS.map(func(key: String) -> Variant: return s[key]) + [s.shield_flash])}


# Shows what the host tells instead of tick(.
func follow(row: Dictionary, delta: float) -> void:
	if row.is_empty():
		return
	_following = true
	for i: int in range(pickups.size()):
		pickups[i].respawn = 1.0 if row.gone.has(i) else 0.0
		pickups[i].node.visible = pickups[i].respawn <= 0.0
	_turn_pickups(delta)
	for i: int in range(states.size()):
		var state: Dictionary = states[i]
		var hits: int = state.hits_taken
		var hidden: bool = state.stealth > 0.0
		for k: int in range(STATE_KEYS.size()):
			state[STATE_KEYS[k]] = row.states[i][k]
		if state.stealth > 0.0 and not hidden:
			_start_stealth(i)
		elif state.stealth <= 0.0 and hidden:
			_stop(state.stealth_loop)
			state.stealth_loop = null
		if state.hits_taken > hits:
			race.on_weapon_hit(i, 0)
		var flash: float = row.states[i][STATE_KEYS.size()]
		if flash > 0.0:
			_flash_shield(i, flash)
		state.shield_flash = flash
	var told: Dictionary = {}
	for r: Dictionary in row.effects:
		told[r.id] = r
	for effect: Dictionary in effects:
		if not told.has(effect.id):
			_end_effect(effect)
	effects = effects.filter(func(e: Dictionary) -> bool: return told.has(e.id))
	for effect: Dictionary in effects:
		_follow_effect(effect, told[effect.id], delta)
		told.erase(effect.id)
	for r: Dictionary in told.values():
		_meet_effect(r)
	fx.tick(delta)
	_follow_loops()
	_shake_views()
	_following = false


func _meet_effect(row: Dictionary) -> void:
	var effect: Dictionary = row.duplicate()
	var type_id: int = effect.type
	_spawn(effect)
	effect.node.global_transform = effect.at
	if type_id == Types.SLIZER and effect.held:
		effect.visual.visible = false
	if effect.mode == "blast":
		fx.blast(effect)
	elif type_id == Types.NEMESIS or type_id == Types.THUNDERBALL or type_id == Types.CORKSCREW and effect.held:
		var sound: String = {Types.NEMESIS: "loop", Types.THUNDERBALL: "charge", Types.CORKSCREW: "drill"}[type_id]
		effect.loop = _play(Types.INFO[type_id].sounds[sound], effect.position, int(effect.owner), true)


func _follow_effect(effect: Dictionary, row: Dictionary, delta: float) -> void:
	var before: Dictionary = {"mode": effect.mode, "held": effect.get("held", false), "lit": effect.get("lit", false)}
	effect.merge(row, true)
	effect.node.global_transform = effect.at
	if effect.mode == "blast" and before.mode != "blast":
		_stop(effect.get("loop"))
		fx.blast(effect)
	if effect.get("lit", false) and not before.lit:
		_show_shock(effect)
	if effect.mode != "missile":
		return
	if before.held and not effect.held:
		_stop(effect.get("loop"))
		effect.visual.visible = true
		_start_visuals(effect)
	if not effect.get("held", false) and int(effect.type) != Types.BLOODHOUND:
		effect.ground = _ground_below(effect.position)
	_turn_missile(effect, delta)


func _turn_missile(effect: Dictionary, delta: float) -> void:
	if int(effect.type) == Types.SLIZER:
		effect.visual.rotate_y(delta * TAU / 0.6) # [O] 00533BB0
	elif int(effect.type) == Types.CORKSCREW and effect.held:
		effect.visual.scale = Vector3.ONE * maxf(minf(effect.age / CORKSCREW_BUILD, 1.0), 0.01)
	elif effect.visual.has_node("Drill"):
		effect.visual.get_node("Drill").rotate_z(delta * TAU / 0.6) # [O] 600 degrees a second (0x573AC0)


# Sounds the host has played; the names come over the net.
func hear(sounds: Array) -> void:
	for sound: Variant in sounds:
		if sound is Array and sound.size() == 2 and sound[0] is String and sound[1] is Vector3 and not sound[0].contains("..") and sound[0].ends_with(".wav"):
			_sound(sound[0], sound[1], false)
			heard.append(sound)


func _shake_views() -> void:
	for player: Dictionary in race.players:
		if player.get("camera") != null:
			var life = race.get("life")
			var push: Vector3 = fx.shake_offset + (life.shake_at(player.vehicle.global_position) if life != null else Vector3.ZERO)
			player.camera.h_offset = push.x
			player.camera.v_offset = push.y


# What an unarmed driver may steer for.
func pickups_for(index: int) -> Array:
	if _busy(index):
		return []
	return pickups.filter(func(p): return p.respawn <= 0.0).map(func(p): return p.position)


# [O] 0x490130: a weapon counts as his until it has left him (state 4). Nemesis,
# Shockwave, Thunderball, Stealth and a waiting Slizer stay in state 5.
func _busy(index: int) -> bool:
	var state: Dictionary = states[index]
	return int(state.held) != 0 or int(state.loot) != 0 or float(state.stealth) > 0.0 \
			or effects.any(func(e): return int(e.owner) == index and (str(e.mode) in ["whirl", "shock", "ball"] or int(e.type) == Types.SLIZER and e.get("held", false)))


func _try_collect(index: int) -> void:
	var vehicle: Node3D = race.players[index].vehicle
	var car: Vector3 = vehicle.global_position
	for pickup: Dictionary in pickups:
		if pickup.respawn > 0.0:
			continue
		if not vehicle.touches(pickup.position, PICKUP_HALF):
			continue
		var drawn: int = draw_weapon(index)
		if drawn == 0:
			return
		pickup.respawn = PICKUP_RESPAWN
		pickup.node.visible = false
		give(index, drawn)
		states[index].ready = READY_SECONDS
		events.append({"kind": "pickup", "owner": index, "type": drawn})
		_play(Types.PICKUP_SOUND, car, index) # [O] weppick (PowerupBrick)
		return


# 004905a0 weights for (mode, field size, rank, owner kind) and the LCG draw;
# pool entries already held or in flight are not free.
func draw_weapon(index: int) -> int:
	var count: int = race.players.size()
	var rank: int = clampi(race.place_of(index), 1, count)
	# Battle is mode 3: fixed weights, placement plays no part (FUN_004906f0).
	var mode: int = 3 if race.has_method("is_battle") and race.is_battle() else SOURCE_RACE_MODE
	var weights: Dictionary = WeightPolicy.weights(mode, count, rank, 0 if race.players[index].human else 2)
	if not weights.valid:
		return 0
	var sample: Dictionary = SourceItemRng.step(rng_state, true)
	rng_state = int(sample.state)
	var used: Dictionary = _types_in_use()
	var entries: Array = []
	for group: Array in [[1, 2], [2, 2], [6, 4], [4, 2], [5, 8], [3, 4], [7, 4]]:
		for slot: int in range(int(group[1])):
			entries.append({"type": group[0], "state": 1 if slot < int(used.get(group[0], 0)) else 0})
	var choice: Dictionary = WeightPolicy.choose(weights.weights, sample.draw, entries)
	if not choice.valid or choice.selected_index == null:
		return 0
	return int(entries[int(choice.selected_index)].type)


func _types_in_use() -> Dictionary:
	var used: Dictionary = {}
	for state: Dictionary in states:
		for type_id: int in [state.held, state.loot, Types.STEALTH if state.stealth > 0.0 else 0]:
			if type_id > 0:
				used[type_id] = int(used.get(type_id, 0)) + 1
	for effect: Dictionary in effects:
		used[int(effect.type)] = int(used.get(int(effect.type), 0)) + 1
	return used


# ------------------------------------------------------------------ input

func _poll_human(index: int) -> void:
	if race.get("lan") != null:
		set_buttons(index, race._action_down(index, "fire"))
		return
	var fire: bool = index < PlayerSettings.DEFAULT_KEYS.size() and PlayerSettings.key_down(index, "fire")
	var device: int = int(race.players[index].pad_device)
	if device >= 0:
		fire = fire or Input.is_joy_button_pressed(device, PlayerSettings.of(index).pad.fire)
	set_buttons(index, fire)


# Edge handling shared by keyboard, pad, computer and tests.
func set_buttons(index: int, fire: bool) -> void:
	var pressed: bool = fire and not states[index].fire_down
	states[index].fire_down = fire
	if pressed:
		press_fire(index)


# A weapon that is not ready yet becomes ready, the next press uses it.
func press_fire(index: int) -> bool:
	var state: Dictionary = states[index]
	if int(state.held) == 0:
		return false
	if float(state.ready) > 0.0:
		state.ready = 0.0
		return false
	return _activate(index, int(state.held))


func _looks_back(index: int) -> bool:
	return bool(race.players[index].get("look_back", false))


func _activate(index: int, type_id: int) -> bool:
	var state: Dictionary = states[index]
	state.held = 0
	state.fired = int(state.fired) + 1
	var vehicle: Node3D = race.players[index].vehicle
	var at: Vector3 = vehicle.global_position
	var info: Dictionary = Types.INFO[type_id]
	events.append({"kind": "fire", "owner": index, "type": type_id})
	match type_id:
		Types.NEMESIS:
			_play(info.sounds.charge, at, index)
			_spawn({"type": 1, "owner": index, "mode": "whirl", "position": at, "life": info.ramp + info.hold + info.fade,
				"age": 0.0, "source_radius": 0.0, "struck": false})
			# [O/ANALYZED] the cloud's constant loop (CAVEWIND) runs while it lives.
			effects[effects.size() - 1].loop = _play(info.sounds.loop, at, index, true)
		Types.SHOCKWAVE:
			_play(info.sounds.charge, at, index)
			_spawn({"type": 2, "owner": index, "mode": "shock", "position": at, "life": info.charge + info.active,
				"age": 0.0, "pulses": 0})
		Types.BLOODHOUND:
			var line = race.get("route")
			if line != null and line.source.is_empty() or race.has_method("is_battle") and race.is_battle():
				line = null
			_play(info.sounds.fire, at, index)
			_spawn({"type": 3, "owner": index, "mode": "missile", "position": at + vehicle.global_basis.y, "velocity": vehicle.velocity,
				"speed": vehicle.velocity.length(), "way": _forward_of(index), "target": int(state.target), "age": 0.0, "homing": false,
				"life": BLOODHOUND_RISE + BLOODHOUND_SECONDS, "line": line, "point": -1})
		Types.CORKSCREW:
			_spawn({"type": 4, "owner": index, "mode": "missile", "held": true, "position": at + vehicle.global_basis.y * 2.0,
				"velocity": vehicle.velocity + _forward_of(index) * CORKSCREW_SPEED, "age": 0.0, "life": FLIGHT_SECONDS}) # [O] 0x484750, taken at the key press
			effects[effects.size() - 1].node.global_basis = vehicle.global_basis
			effects[effects.size() - 1].loop = _play(info.sounds.drill, at, index, true)
		Types.SLIZER:
			_spawn({"type": 5, "owner": index, "mode": "missile", "held": true, "position": at,
				"velocity": Vector3.ZERO, "age": 0.0, "life": SLIZER_HOLD + FLIGHT_SECONDS, "bounces": 0})
			effects[effects.size() - 1].visual.visible = false # [O] shown at the launch (0x48BCE6)
		Types.THUNDERBALL:
			_spawn({"type": 6, "owner": index, "mode": "ball", "position": at, "radius": THUNDER_START_RADIUS, "life": 10.0,
				"age": 0.0, "attached": true, "let_go": false, "hit": {index: true}})
			effects[effects.size() - 1].loop = _play(info.sounds.charge, at, index, true)
		Types.STEALTH:
			state.stealth = STEALTH_SECONDS
			_start_stealth(index)
	return true


func _start_stealth(index: int) -> void:
	var state: Dictionary = states[index]
	state.stealth_loop = _play(Types.INFO[Types.STEALTH].sounds.loop, _pos(index), index, true)
	fx.stealth(race.players[index].vehicle, func() -> float:
		return stealth_transparency(STEALTH_SECONDS - float(state.stealth)) if state.stealth > 0.0 else -1.0)


# [O] FUN_004827C0: the target is chosen at the pickup and kept, the driver may
# step through the field while he holds it. [A] with the look back key: which keys
# set the original's bits 0x80/0x100 is unknown.
func _aim(index: int) -> void:
	var state: Dictionary = states[index]
	var back: bool = _looks_back(index)
	if int(state.target) < 0:
		state.target = _bloodhound_target(index, -1)
	elif back and not state.back_down and race.players.size() > 2:
		var next: int = _bloodhound_target(index, 1, int(state.target))
		state.target = next if next >= 0 else state.target
	state.back_down = back


# The place before the shooter (looking back the one behind) or before another
# car, and so on round the field.
func _bloodhound_target(index: int, step: int = 0, from: int = -1) -> int:
	var order: Array[int] = race.standings()
	if step == 0:
		step = 1 if _looks_back(index) else -1
	for i: int in range(1, order.size()):
		var other: int = order[posmod(order.find(from if from >= 0 else index) + step * i, order.size())]
		if other != index and states[other].stealth <= 0.0 and not race.players[other].vehicle.on_foot:
			return other
	return -1


# Bosses with a weapon of their own (own notes): Berg sets ice spikes
# on his line, Sam Sanister leaves clouds that take the grip.
func _tick_boss(index: int, delta: float) -> void:
	var kind: String = race.boss_weapon(index) if race.has_method("boss_weapon") else ""
	if kind.is_empty():
		return
	var state: Dictionary = states[index]
	state.boss_left = float(state.get("boss_left", 2.0)) - delta
	if state.boss_left > 0.0:
		return
	var vehicle = race.players[index].vehicle
	if kind == "ice":
		var ai = race.players[index].ai
		if ai._point < 0 or ai.track.source[ai._point].position.distance_to(vehicle.global_position) > 8.0:
			return
		_spawn({"type": 9, "owner": index, "mode": "ice", "position": ai.track.source[ai._point].position, "life": 7.5,
			"age": 0.0, "size": 0.0, "broken": false})
	else:
		if not vehicle.grounded():
			return
		_spawn({"type": 8, "owner": index, "mode": "slick", "position": vehicle.global_position, "life": SLICK_LIFE})
	state.boss_left = float(state.get("boss_pause", 2.0 if kind == "ice" else 10.0))
	state.boss_pause = maxf(state.boss_left - 0.05, 1.0)


# ------------------------------------------------------------------ AI [A]

func _think_ai(index: int, delta: float) -> void:
	var state: Dictionary = states[index]
	var held: int = int(state.held)
	var driver = race.players[index].get("ai")
	if state.fire_down:
		set_buttons(index, _ai_holds(index))
	if held == 0:
		return
	# [O] only cCarAIObject fires; bosses (Berg/Mech) and the guards of the bonus
	# games never set the fire bit.
	if driver != null and "boss" in driver and (driver.guard or not str(driver.boss).is_empty()):
		return
	# [O] FUN_00458dc0 per weapon type, looked at once in 25 thinks; 10 s without
	# a reason fires anyway (0x532088). Character row per opponent (0x5320bc, a/b/d/e).
	var ch: Array = AI_CHARACTER[(index % AI_CHARACTER.size())]
	if float(state.ready) > 0.0:
		return
	if state.ai_wait < 0.0:
		state.ai_wait = _ai_rng.randf() * AI_LOOK_SECONDS
		state.ai_hold = 0.0
	state.ai_hold += delta
	var fire: bool = state.ai_hold > AI_FIRE_FALLBACK
	if state.ai_hold >= state.ai_wait and not fire:
		state.ai_wait += AI_LOOK_SECONDS
		match held:
			Types.NEMESIS: # [O] only then: a gate missed or a car right ahead (+0x308)
				fire = driver != null and driver.nemesis_free
			Types.SHOCKWAVE, Types.BLOODHOUND:
				fire = true
			Types.CORKSCREW:
				# [O] in sight or, for a skilled driver (d > 0.6), 0.75 + b s on a
				# straight; one shot in five is put off (FUN_00458be0).
				fire = (_in_sight(index) or float(ch[2]) > 0.6 and driver != null and driver.quiet > 0.75 + float(ch[1])) and _ai_rng.randf() >= 0.2
			Types.SLIZER:
				fire = _in_sight(index)
			Types.THUNDERBALL:
				fire = true # how long: _ai_holds
			Types.STEALTH: # [O] a car or a flying weapon is near (0x459040)
				fire = _nearest_other(index) < AI_SCAN_RADIUS \
						or flying_for(index).any(func(at): return at.distance_to(_pos(index)) < AI_SCAN_RADIUS)
	if fire:
		set_buttons(index, true)


# Whirls, corkscrews and slizers of the others, the opponents steer clear of them.
func flying_for(index: int) -> Array:
	return effects.filter(func(e): return int(e.type) in [1, 4, 5] and int(e.owner) != index).map(func(e): return e.position)


# [O] a Thunderball is let go once the field is worth it: 10 per car closer than
# 64 (4096 squared), 5 per car further, / 70, > 0.25 (a + e). [A] not before it
# can be laid down, at the latest just before it hits its owner; everything
# else is let go at once.
func _ai_holds(index: int) -> bool:
	for effect: Dictionary in effects:
		if str(effect.mode) != "ball" or int(effect.owner) != index or effect.let_go:
			continue
		var ch: Array = AI_CHARACTER[index % AI_CHARACTER.size()]
		var score: float = 0.0
		for other: int in range(race.players.size()):
			if other != index:
				score += 10.0 if _pos(other).distance_to(_pos(index)) < 64.0 else 5.0
		return effect.age < THUNDER_DROP_SECONDS or score / 70.0 <= 0.25 * (float(ch[0]) + float(ch[3])) and effect.age < THUNDER_SECONDS - 0.3
	return false


# [O] another car within 20 degrees of the nose, at any distance (FUN_00459180).
func _in_sight(index: int) -> bool:
	return range(race.players.size()).any(func(other): return other != index and _forward_of(index).dot((_pos(other) - _pos(index)).normalized()) > cos(deg_to_rad(20.0)))


func _forward_of(index: int) -> Vector3:
	return -race.players[index].vehicle.global_basis.z


func _nearest_other(index: int) -> float:
	var best: float = INF
	for other: int in range(race.players.size()):
		if other != index:
			best = minf(best, _pos(other).distance_to(_pos(index)))
	return best


# ------------------------------------------------------------------ effects

func _spawn(effect: Dictionary) -> void:
	_spawned += 1
	effect.id = effect.get("id", _spawned)
	var node := Node3D.new()
	node.name = "Weapon_%s" % Types.name_of(int(effect.type)).replace(" ", "")
	add_child(node)
	node.global_position = effect.position
	effect.node = node
	if effect.mode == "missile":
		effect.visual = _effect_visual(int(effect.type))
		node.add_child(effect.visual)
	if not effect.get("held", false):
		_start_visuals(effect)
	effects.append(effect)


func _start_visuals(effect: Dictionary) -> void:
	var car: Node3D = race.players[int(effect.owner)].vehicle
	match str(effect.mode):
		"whirl":
			fx.nemesis(effect, car)
		"slick":
			var down := PhysicsRayQueryParameters3D.create(effect.position + Vector3.UP * 2.0, effect.position + Vector3.DOWN * 12.0)
			down.exclude = _car_bodies()
			fx.slick(effect, get_world_3d().direct_space_state.intersect_ray(down))
		"ice":
			var spike: Node3D = _load_model("models/GAME_DATA/ARCTIC/OBJECTS/MODELS/BERGS_ICICLE.gltf")
			if spike != null:
				effect.node.add_child(spike)
		"shock":
			fx.shockwave(effect, car)
		"ball":
			fx.charge(effect)
		"missile":
			effect.loop = _play(Types.INFO[int(effect.type)].sounds.fly, effect.position, int(effect.owner), true)
			match int(effect.type):
				Types.BLOODHOUND:
					fx.bloodhound(effect)
				Types.CORKSCREW:
					fx.corkscrew(effect)
				Types.SLIZER:
					fx.slizer(effect)


func _car_bodies() -> Array[RID]:
	var cars: Array[RID] = []
	for player: Dictionary in race.players:
		cars.append(player.vehicle.get_rid())
	return cars


# [O] ends of the flights: 00482720, 00485014, 0048BF10.
func _burst(effect: Dictionary) -> void:
	var at: Vector3 = effect.position
	match int(effect.type):
		Types.BLOODHOUND:
			fx.fireball(at)
			fx.sparks(at, WeaponEffects.SPARKS, 1.5, Color8(255, 255, 0))
		Types.CORKSCREW:
			fx.fireball(at)
			fx.ring(at, 1.0, 15.0, 2.65, Color8(128, 255, 255), Color8(16, 255, 255))
			if not models_root.is_empty():
				fx.rocks(at, range(5).map(func(_i: int) -> Node3D: return _load_model("models/GAME_DATA/COMMON/EFFECTS/EXPLOSIONS/MODELS/ROCK.gltf")).filter(func(m): return m != null))
		Types.SLIZER:
			fx.fireball(at)
			fx.sparks(at, 256, 1.5, Color8(255, 64, 64))


func _end_effect(effect: Dictionary, burst: bool = true) -> void:
	effect.ended = true
	if burst and effect.mode == "missile":
		_burst(effect)
	_stop(effect.get("loop"))
	if effect.type == Types.NEMESIS and effect.get("node") != null:
		_play(Types.INFO[1].sounds.end, effect.position, int(effect.owner))
	if effect.get("node") != null and is_instance_valid(effect.node):
		effect.node.queue_free()


func _tick_effect(effect: Dictionary, delta: float) -> bool:
	effect.life = float(effect.life) - delta
	if effect.life <= 0.0:
		return false
	match str(effect.mode):
		"whirl":
			return _tick_whirl(effect, delta)
		"shock":
			return _tick_shock(effect, delta)
		"missile":
			if effect.get("held", false):
				return _tick_held(effect, delta)
			return _tick_hound(effect, delta) if int(effect.type) == Types.BLOODHOUND else _tick_missile(effect, delta)
		"ball":
			return _tick_ball(effect, delta)
		"blast":
			return _tick_blast(effect, delta)
		"slick":
			for victim: int in _victims(int(effect.owner), effect.position, SLICK_RADIUS):
				race.players[victim].vehicle.grip_loss = 1.0
		"ice":
			return _tick_ice(effect, delta)
	return true


# [O] FUN_004878B0: hangs 3 behind the shooter's car as long as the key is held
# (at least the 2 s it builds up), then lies; held to the end it hits the shooter.
func _tick_whirl(effect: Dictionary, delta: float) -> bool:
	var info: Dictionary = Types.INFO[1]
	var owner: int = int(effect.owner)
	effect.age = float(effect.age) + delta
	var fading: float = float(effect.age) - info.ramp - info.hold
	if effect.age < info.ramp:
		effect.source_radius = 0.2 * float(effect.age)
	elif fading < 0.0:
		if effect.struck:
			effect.source_radius = minf(float(effect.source_radius) + 0.2 * delta, 1.3)
		elif not states[owner].fire_down:
			effect.struck = true
			_play(info.sounds.drop, effect.position, owner)
	else:
		if not effect.struck:
			effect.struck = true
			_hit(owner, 1, owner)
		effect["full"] = effect.get("full", effect.source_radius)
		effect.source_radius = float(effect.full) * clampf(1.0 - fading / info.fade, 0.0, 1.0)
	if not effect.struck:
		effect.position = _pos(owner) + race.players[owner].vehicle.global_basis.z * 3.0
	effect.node.global_position = effect.position
	var steps: float = delta * SOURCE_STEP_RATE
	for victim: int in _victims(owner, effect.position, WHIRL_REACH):
		var vehicle = race.players[victim].vehicle
		vehicle.velocity += _whirl(effect.position, vehicle.global_position) * steps
		vehicle.grip_loss = minf(vehicle.grip_loss + WHIRL_GRIP * steps, 1.0)
	var mobiles = race.get("mobiles")
	for entry: Dictionary in mobiles.loose if mobiles != null else []:
		if effect.position.distance_to(entry.body.global_position) < WHIRL_REACH:
			entry.body.freeze = false
			entry.body.linear_velocity += 0.2 * _whirl(effect.position, entry.body.global_position) * steps
	return true


# [O] 0x487E3C: sideways round the cloud, stronger the closer.
static func _whirl(cloud: Vector3, at: Vector3) -> Vector3:
	var d: Vector3 = at - cloud
	return Vector3(-d.z, 0.0, d.x).normalized() * WHIRL_PULL * maxf(WHIRL_REACH - d.length(), 0.0) / WHIRL_REACH


# [O] 0x48F1D0..0x48F7E6. Let go within the first second it stays on the car.
func _tick_ball(effect: Dictionary, delta: float) -> bool:
	var owner: int = int(effect.owner)
	effect.age = float(effect.age) + delta
	effect.radius = float(effect.radius) + THUNDER_CHARGE_GROWTH * SOURCE_STEP_RATE * delta
	if effect.attached:
		effect.position = _pos(owner)
		if not effect.let_go and not states[owner].fire_down:
			effect.let_go = true
			if effect.age >= THUNDER_DROP_SECONDS:
				effect.attached = false
				_play(Types.INFO[6].sounds.drop, effect.position, owner)
	effect.node.global_position = effect.position
	var burst: bool = effect.age >= THUNDER_SECONDS
	if not effect.attached:
		for victim: int in _victims(owner, effect.position, float(effect.radius)): # [O] 0x48F7BD, to the middle of the car
			effect.hit[victim] = true
			_hit(victim, 6, owner, 510.0 * minf(effect.age / 0.5, 1.0))
			burst = true
	elif burst and not effect.let_go:
		_hit(owner, 6, owner)
	if burst:
		effect.mode = "blast"
		effect.growth = THUNDER_GROWTH
		_stop(effect.get("loop"))
		_play(Types.INFO[6].sounds.fire, effect.position, owner)
		fx.blast(effect)
	return true


# [O] FUN_00486080: grows in 0.5 s, stands 5 s, shrinks in 2 s, broken twice as fast.
func _tick_ice(effect: Dictionary, delta: float) -> bool:
	effect.age = float(effect.age) + delta
	if effect.broken:
		effect.size = float(effect.size) - delta
	elif effect.age > 5.5:
		effect.size = 1.0 - (effect.age - 5.5) / 2.0
	else:
		effect.size = minf(effect.age / 0.5, 1.0)
		for victim: int in _victims(int(effect.owner), effect.position, ICE_RADIUS * float(effect.size)):
			_hit(victim, 9, int(effect.owner), 200.0) # [O] 0x44A280
			effect.broken = true
		if effect.age < 0.5: # trembles out of the ground, 0.05 a step of the original
			effect.position += Vector3(randf_range(-0.05, 0.05), 0.0, randf_range(-0.05, 0.05)) * sqrt(SOURCE_STEP_RATE * delta)
	effect.node.global_position = effect.position + Vector3.UP * (ICE_RISE * maxf(float(effect.size), 0.0) - ICE_DEPTH)
	if effect.broken and not effect.get("burst", false):
		effect.burst = true
		fx.shatter(effect.node.global_position)
	return effect.size > 0.0


func _tick_shock(effect: Dictionary, delta: float) -> bool:
	var info: Dictionary = Types.INFO[2]
	effect.age = float(effect.age) + delta
	effect.position = _pos(int(effect.owner))
	effect.node.global_position = effect.position
	if effect.age < info.charge:
		return true
	if not effect.get("lit", false):
		effect.lit = true
		_play(info.sounds.fire, effect.position, int(effect.owner))
		_show_shock(effect)
	# [O] 0x48A3BE: the first pulse 0.25 s after the charge.
	while int(effect.pulses) < mini(int((effect.age - info.charge) / info.pulse + 0.001), int(info.pulses)):
		effect.pulses = int(effect.pulses) + 1
		if effect.pulses == 2: # [O] 0x48A3AE
			_play(info.sounds.rumble, effect.position, int(effect.owner))
		for victim: int in _victims(int(effect.owner), effect.position, INF): # [O] 0x48A730: every other driver, at any distance
			_hit(victim, 2, int(effect.owner))
	return true


# [O] 0048A4FE
func _show_shock(effect: Dictionary) -> void:
	fx.ring(effect.position, 2.5, 15.0, 3.0, Color8(255, 255, 0), Color8(255, 64, 0), race.players[int(effect.owner)].vehicle)
	fx.flash(effect.position, Color8(255, 255, 0), 2.0, 500.0)
	fx.shake(4.0)


# Corkscrew: builds up over the car; Slizer: until the key is let go.
func _tick_held(effect: Dictionary, delta: float) -> bool:
	var owner: int = int(effect.owner)
	var vehicle = race.players[owner].vehicle
	var drill: bool = int(effect.type) == Types.CORKSCREW
	effect.age = float(effect.age) + delta
	effect.position = vehicle.global_position + vehicle.global_basis.y * (2.0 + 0.1 * SOURCE_STEP_RATE * float(effect.age) if drill else 1.5) # [O] 0x484C1A, 0x48B75A
	effect.node.global_position = effect.position
	_turn_missile(effect, delta)
	if effect.age < CORKSCREW_BUILD if drill else effect.age < SLIZER_HOLD and states[owner].fire_down:
		return true
	effect.held = false
	effect.up = vehicle.global_basis.y
	if not drill:
		effect.age = 0.0
		effect.life = FLIGHT_SECONDS
		effect.visual.visible = true
		effect.velocity = vehicle.velocity + _forward_of(owner) * SLIZER_SPEED * (-1.0 if _looks_back(owner) else 1.0)
	effect.ridden = drill and states[owner].fire_down
	_stop(effect.get("loop"))
	_play(Types.INFO[int(effect.type)].sounds.fire, effect.position, owner)
	_start_visuals(effect)
	return true


# The drill the player's camera rides on while he still holds the key.
func ridden(index: int) -> Node3D:
	for effect: Dictionary in effects:
		if int(effect.owner) == index and effect.get("ridden", false) and float(effect.age) > CORKSCREW_RIDE:
			return effect.node
	return null


# [O] FUN_00482400: rises over the car, then flies along the opponents' line and,
# after 2 s and within 50, at the target; slower while it has to turn.
func _tick_hound(effect: Dictionary, delta: float) -> bool:
	effect.age = float(effect.age) + delta
	var car: Transform3D = race.players[int(effect.owner)].vehicle.global_transform
	if effect.age < BLOODHOUND_RISE:
		var lift: float = effect.age * BLOODHOUND_LIFT * (1.0 - 0.5 * effect.age / BLOODHOUND_RISE)
		effect.way = -car.basis.z
		effect.position = car.origin + car.basis.y * (1.0 + lift)
		effect.node.global_transform = Transform3D(car.basis, effect.position)
		return true
	var target: int = int(effect.target)
	var gone: bool = target < 0 or race.players[target].vehicle.on_foot
	if effect.homing and gone: # [O] 0x48303C
		return false
	if gone or states[target].stealth > 0.0 and not effect.homing: # [O] 0x482E05, not once it is locked on
		target = -1
		effect.target = -1
	var at: Vector3 = effect.position
	var way: Vector3 = effect.way
	effect.homing = effect.homing or target >= 0 and effect.age > BLOODHOUND_RISE + BLOODHOUND_LINE_SECONDS and _pos(target).distance_to(at) < BLOODHOUND_LOCK_RANGE
	var homing: bool = effect.homing
	var aim: Vector3 = at + way * 10.0
	if homing or effect.line == null and target >= 0: # [A] an arena has no line
		aim = _pos(target) + Vector3.UP * BLOODHOUND_AIM_HEIGHT
	elif effect.line != null:
		effect.point = effect.line.nearest_source(at) if int(effect.point) < 0 else effect.line.advance_source(int(effect.point), at)
		var p: Dictionary = effect.line.source[int(effect.point)]
		# [O] 0x482E8F: 2 above the line, upright to it, so it also keeps to a wall.
		var over: Vector3 = effect.get("over", Vector3.UP).slide(p.direction)
		effect.over = over.normalized() if over.length() > 0.01 else Vector3.UP
		aim = p.position + (p.direction + effect.over) * 2.0
	var wanted: Vector3 = (aim - at).normalized()
	var match_now: float = way.dot(wanted)
	if match_now < (0.99 if homing else 0.7):
		effect.speed = maxf(float(effect.speed) - 2.0 * BLOODHOUND_ACCEL * delta, BLOODHOUND_MIN_SPEED)
	elif match_now > (0.99 if homing else 0.85):
		effect.speed = minf(float(effect.speed) + BLOODHOUND_ACCEL * delta, BLOODHOUND_MAX_SPEED)
	var angle: float = way.angle_to(wanted)
	if angle > 0.0001 and angle < PI - 0.001:
		way = way.slerp(wanted, minf(deg_to_rad(8.0 if homing else 4.0) * SOURCE_STEP_RATE * delta / angle, 1.0)).normalized()
	effect.way = way
	effect.velocity = way * float(effect.speed)
	var next: Vector3 = at + effect.velocity * delta
	if not _wall_ahead(at, next + way * 0.5, 1.0).is_empty(): # [O] 0x483460, any ground ends it
		return false
	return _fly(effect, next, BLOODHOUND_HIT + BLOODHOUND_AIM_HEIGHT)


func _wall_ahead(from: Vector3, to: Vector3, steep: float = 0.6) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(from, to)
	ray.exclude = _car_bodies()
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
	return hit if not hit.is_empty() and Vector3(hit.normal).y <= steep else {}


func _ground_below(at: Vector3) -> Dictionary:
	var down := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 4.0, at + Vector3.DOWN * 12.0)
	down.exclude = _car_bodies()
	return get_world_3d().direct_space_state.intersect_ray(down)


# New place of a flying weapon; false when it met a car.
func _fly(effect: Dictionary, next: Vector3, reach: float) -> bool:
	effect.position = next
	effect.node.global_position = next
	if effect.velocity.length() > 0.1 and absf(effect.velocity.normalized().y) < 0.99:
		effect.node.look_at(next + effect.velocity, Vector3.UP)
	var met: Array[int] = []
	if HIT_BALLS.has(int(effect.type)):
		for place: Vector3 in HIT_BALLS[int(effect.type)]:
			met.append_array(_victims(int(effect.owner), effect.visual.global_transform * place, HIT_BALLS[int(effect.type)][place], true))
	else:
		met = _victims(int(effect.owner), next, reach)
	for victim: int in met:
		_hit(victim, int(effect.type), int(effect.owner), Types.STRENGTH[int(effect.type)])
		_play(Types.INFO[int(effect.type)].sounds.hit, next, victim)
		return false
	return true


# [O] 0x485520/0x4857B0 Corkscrew, 0x48C540/0x48C740 Slizer: a ray against the
# smoothed ground normal finds the ground a step ahead, the velocity turns
# towards the point 1.2 above it.
func _tick_missile(effect: Dictionary, delta: float) -> bool:
	var drill: bool = int(effect.type) == Types.CORKSCREW
	var velocity: Vector3 = effect.velocity
	effect.age = float(effect.age) + delta
	if effect.get("ridden", false) and not states[int(effect.owner)].fire_down:
		effect.ridden = false
	var side: Vector3 = Vector3.UP.cross(velocity).normalized()
	var up: Vector3 = (effect.up - side * side.dot(effect.up)).normalized()
	var origin: Vector3 = effect.position + velocity / SOURCE_STEP_RATE + up * 2.0
	var down := PhysicsRayQueryParameters3D.create(origin, origin - up * FLIGHT_SENSOR)
	down.exclude = _car_bodies()
	var ground: Dictionary = get_world_3d().direct_space_state.intersect_ray(down)
	effect.ground = ground # empty over a hole
	if not ground.is_empty():
		var part: float = 1.0 - pow(1.0 - FLIGHT_STEER / SOURCE_STEP_RATE, delta * SOURCE_STEP_RATE)
		var speed: float = (CORKSCREW_SPEED if drill else SLIZER_SPEED) - FLIGHT_LOSS * minf(effect.age, 4.0)
		velocity = velocity.lerp((ground.position + up * FLIGHT_HEIGHT - effect.position).normalized() * speed, part)
		effect.up = effect.up.lerp(ground.normal, part)
	elif drill: # [O] 0x485774; the Slizer flies straight on
		return false
	var next: Vector3 = effect.position + velocity * delta
	if not ground.is_empty():
		next.y = maxf(next.y, ground.position.y + 0.3) # [A] half its body, it swings around the 1.2
	var blocked: Dictionary = _wall_ahead(effect.position, next + velocity.normalized() * 0.5)
	if not blocked.is_empty() and (drill or velocity.dot(blocked.normal) < 0.0): # not when it comes out again
		if drill:
			return false
		effect.bounces = int(effect.bounces) + 1
		if effect.bounces >= SLIZER_BOUNCES:
			return false
		velocity = velocity.bounce(blocked.normal)
		velocity.y = 0.0
		_play(Types.INFO[5].sounds.bounce, effect.position, int(effect.owner))
		next = blocked.position + blocked.normal * 0.5
	else: # a slope steeper than one step can follow: stay on top of it
		var across := PhysicsRayQueryParameters3D.create(effect.position, next)
		across.exclude = _car_bodies()
		var slope: Dictionary = get_world_3d().direct_space_state.intersect_ray(across)
		if not slope.is_empty():
			next = slope.position + slope.normal * 0.3
	effect.velocity = velocity
	_turn_missile(effect, delta)
	return _fly(effect, next, 0.0) and next.distance_to(_pos(int(effect.owner))) < FLIGHT_REACH


func _tick_blast(effect: Dictionary, delta: float) -> bool:
	effect.age = float(effect.age) + delta
	effect.node.global_position = effect.position
	# [O] FUN_0048F1D0: growth 1.2 per step, x0.98 per step, radius capped at 50,
	# opacity 1 - radius * 0.02.
	var steps: float = delta * SOURCE_STEP_RATE
	effect.radius = minf(float(effect.radius) + float(effect.growth) * steps, THUNDER_MAX_RADIUS)
	effect.growth = float(effect.growth) * pow(0.98, steps)
	# Each car is hit once when the growing shell reaches it.
	for victim: int in _victims(int(effect.owner), effect.position, float(effect.radius)):
		if not effect.hit.has(victim):
			effect.hit[victim] = true
			_hit(victim, 6, int(effect.owner), 255.0 * (1.0 - float(effect.radius) * 0.02))
	return float(effect.radius) < THUNDER_MAX_RADIUS


# Within a radius of the cars' centres, or of their bodies.
func _victims(owner: int, at: Vector3, radius: float, body: bool = false) -> Array[int]:
	var result: Array[int] = []
	for index: int in range(race.players.size()):
		if index == owner or race.players[index].vehicle.on_foot:
			continue
		if (race.players[index].vehicle.distance_to_body(at) if body else _pos(index).distance_to(at)) <= radius:
			result.append(index)
	return result


func _hit(victim: int, type_id: int, owner: int, strength: float = 255.0) -> void:
	var vehicle = race.players[victim].vehicle
	var bricks: float = vehicle.weapon_hit(type_id, strength, Types.damage_factor(vehicle))
	if bricks < 0.0:
		return
	states[victim].hits_taken = int(states[victim].hits_taken) + 1
	# [O] hits of these kinds light up a car that has a shield part (0044AFB0).
	if type_id in [Types.BLOODHOUND, Types.CORKSCREW, Types.SLIZER, Types.THUNDERBALL] and vehicle.has_meta(&"lr2_shield"):
		_flash_shield(victim, 2.5)
	if race.has_method("on_weapon_hit"):
		race.on_weapon_hit(victim, type_id)
	events.append({"kind": "hit", "owner": owner, "victim": victim, "type": type_id, "bricks": bricks})


# [O] in the 5 s it is hidden, Stealth takes a ready weapon from a car it runs
# into, comes back and holds it. It protects from nothing but the Bloodhound.
func _tick_stealth(index: int, delta: float) -> void:
	var state: Dictionary = states[index]
	state.stealth -= delta
	var vehicle = race.players[index].vehicle
	if state.stealth > 0.5 and state.stealth <= STEALTH_SECONDS - 3.0 and int(state.held) == 0: # [A] with an empty hand
		for other: int in range(race.players.size()):
			var met = race.players[other].vehicle
			if int(states[other].held) > 0 and float(states[other].ready) <= 0.0 and (vehicle.touched.has(met) or met.touched.has(vehicle)):
				state.loot = states[other].held
				states[other].held = 0
				state.stealth = 0.5
				_play(Types.INFO[7].sounds.steal, _pos(index), index)
				events.append({"kind": "steal", "owner": index, "victim": other, "type": int(state.loot)})
				break
	if state.stealth <= 0.0:
		state.stealth = 0.0
		_stop(state.stealth_loop)
		state.stealth_loop = null
		if int(state.loot) > 0:
			give(index, int(state.loot))
			state.loot = 0


# [O] 0048E120, 0048E360: flicker over 3 s through these values with sine
# transitions, then 0.9 for 5 s, back to 0 in 0.5 s.
static func stealth_transparency(seconds: float) -> float:
	var keys: Array = [0.0, 0.85, 0.5, 0.95, 0.75, 1.0, 0.9]
	if seconds >= 8.0:
		return _sine_blend(0.9, 0.0, (seconds - 8.0) / 0.5)
	if seconds >= 3.0:
		return 0.9
	var step: int = int(seconds / 0.5)
	return _sine_blend(keys[step], keys[step + 1], seconds / 0.5 - step)


static func _sine_blend(from: float, to: float, part: float) -> float:
	return (from + to) * 0.5 + (to - from) * 0.5 * sin((clampf(part, 0.0, 1.0) - 0.5) * PI)


# The impact shield of the vehicle and a weapon hit share one display.
func _tick_shield(index: int, delta: float) -> void:
	var state: Dictionary = states[index]
	state.shield_flash = maxf(float(state.shield_flash) - delta, 0.0)
	var vehicle: Node3D = race.players[index].vehicle
	var left: float = float(vehicle.shield_left) if "shield_left" in vehicle else 0.0
	if left > float(state.shield_flash):
		_flash_shield(index, left)


func _flash_shield(index: int, seconds: float) -> void:
	var state: Dictionary = states[index]
	var running: bool = float(state.shield_flash) > 0.0
	state.shield_flash = seconds
	if not running:
		fx.shield(race.players[index].vehicle, func() -> float: return state.shield_flash)


# ------------------------------------------------------------------ HUD

# How long the shot is charged on the car (length of the waiting ring).
func charge_seconds(type_id: int) -> float:
	var info: Dictionary = Types.INFO[type_id]
	return {1: info.get("ramp", 0.0) + info.get("hold", 0.0), 2: info.get("charge", 0.0), 4: CORKSCREW_BUILD, 5: SLIZER_HOLD, 6: THUNDER_SECONDS}.get(type_id, 0.0)


# Hidden by Stealth: only then the others' weapons show.
func hides(index: int) -> bool:
	return states[index].stealth > 0.5 and states[index].stealth <= STEALTH_SECONDS - 3.0


func hud_line(index: int) -> String:
	if index < 0 or index >= states.size():
		return ""
	var state: Dictionary = states[index]
	var text: String = "Power-Up: " + (Types.name_of(int(state.held)) if int(state.held) > 0 else "-")
	if int(state.held) > 0 and state.ready > 0.0:
		text += " (bereit in %d s)" % ceili(state.ready)
	if state.stealth > 0.0:
		text += "  Stealth %.0f s" % state.stealth
	return text + "   [" + controls_label(index) + "]"


func controls_label(index: int) -> String:
	if race != null and int(race.players[index].pad_device) >= 0:
		var pad: Dictionary = PlayerSettings.of(index).pad
		return "%s einsetzen, %s Blick zurück" % [PlayerSettings.button_name(pad.fire), PlayerSettings.button_name(pad.drop)]
	if index < PlayerSettings.DEFAULT_KEYS.size():
		var keys: Dictionary = PlayerSettings.of(index).keys
		return "%s einsetzen, %s Blick zurück" % [PlayerSettings.key_name(keys.fire), PlayerSettings.key_name(keys.drop)]
	return "keine Taste"


# ------------------------------------------------------------------ visuals/audio

func _pos(index: int) -> Vector3:
	return race.players[index].vehicle.global_position


func _load_model(relative: String) -> Node3D:
	if relative.is_empty() or models_root.is_empty():
		return null
	if not _protos.has(relative):
		_protos[relative] = WorldObjects._load(models_root + relative, false)
	var proto: Node3D = _protos[relative]
	return proto.duplicate() if proto != null else null


# --- pickup instancing (render performance, same look and behaviour) --------
# Each pickup keeps its own Node3D (position, rotation, visible are the
# gameplay state exactly as before), but it carries no mesh. All pickups of
# one model are drawn by one MultiMeshInstance3D per mesh part; the child
# "InstanceSlot" links the pickup to its instance. A hidden pickup gets a
# zero-scale instance. Models that are not plain mesh hierarchies keep the
# old duplicate(path.
var _pickup_batches: Dictionary = {} # model -> {parts: [{mmi, local}], nodes: []}


# [O] cWeaponPickup draws yellow_brick.md2 (loaded at 0x489099, own notes
# pickup), not the placement's plasball reference model.
const PICKUP_MODEL := "models/GAME_DATA/COMMON/MODELS/PICKUPS/YELLOW_BRICK.gltf"


func _pickup_instanced(placement: Dictionary, at: Vector3) -> Node3D:
	var relative: String = PICKUP_MODEL
	if relative.is_empty() or models_root.is_empty():
		return null
	if not _pickup_batches.has(relative):
		if not _protos.has(relative):
			_protos[relative] = WorldObjects._load(models_root + relative, false)
		var proto: Node3D = _protos[relative]
		if proto == null or not WorldObjects._instanceable(proto):
			return null
		var parts: Array = []
		var meshes: Array = [proto] if proto is MeshInstance3D else []
		meshes.append_array(proto.find_children("*", "MeshInstance3D", true, false))
		for mi: MeshInstance3D in meshes:
			if not WorldObjects._visible_in(proto, mi):
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mi.mesh
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "Pickups_%s_%d" % [proto.name, parts.size()]
			mmi.multimesh = mm
			mmi.material_override = mi.material_override
			mmi.cast_shadow = mi.cast_shadow
			add_child(mmi)
			parts.append({"mmi": mmi, "local": WorldObjects._relative(proto, mi)})
		_pickup_batches[relative] = {"parts": parts, "nodes": []}
	var batch: Dictionary = _pickup_batches[relative]
	var node := Node3D.new()
	node.name = "Pickup%d" % pickups.size()
	node.position = at
	var slot := Node3D.new()
	slot.name = "InstanceSlot"
	slot.set_meta("model", relative)
	slot.set_meta("index", batch.nodes.size())
	node.add_child(slot)
	add_child(node)
	batch.nodes.append(node)
	return node


func _sync_pickup_instances() -> void:
	for relative: String in _pickup_batches:
		var batch: Dictionary = _pickup_batches[relative]
		var nodes: Array = batch.nodes
		for part: Dictionary in batch.parts:
			var mm: MultiMesh = (part.mmi as MultiMeshInstance3D).multimesh
			if mm.instance_count != nodes.size():
				mm.instance_count = nodes.size()
			for i: int in range(nodes.size()):
				var n: Node3D = nodes[i]
				var xf: Transform3D = n.transform * part.local
				xf.origin.y += 0.5 # [O] 004894E2, display only
				if not n.visible:
					xf.basis = Basis.from_scale(Vector3.ZERO)
				mm.set_instance_transform(i, xf)


func _notification(what: int) -> void:
	# Model prototypes are never in the tree; free them with the manager so
	# they do not leak at exit.
	if what == NOTIFICATION_PREDELETE:
		for proto: Variant in _protos.values():
			if proto != null and is_instance_valid(proto):
				(proto as Node).free()
		_protos.clear()


func _pickup_visual(placement: Dictionary) -> Node3D:
	var model: Node3D = _load_model(PICKUP_MODEL)
	if model != null:
		return model
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.2, 1.2, 1.2)
	mesh.mesh = box
	mesh.material_override = _glow(Color(1.0, 0.85, 0.1))
	return mesh


# Original effect textures by use in weapon_effects.gd, files of
# original-textures-v1; a list becomes one sheet with four columns.
const EFFECT_TEXTURES := {
	"explosion": "pixels/256x256-a7e31f83e39d1ab61052354f6cd43e268683452839c069ab926d7fddec938b37.png",
	"spark": "pixels/16x16-39cec16fa29e550ee0a6eb48c4aa234ddae1b6ac4e892c2c4ce7cc3dfa9447df.png",
	"smoke": "pixels/64x64-3c80b16124a24ae967b9713796bcd607fb5a6fb108eaef4e9c8859edb273b598.png",
	"star": "pixels/64x64-09f5b2da34ec4e93b5547f1430a3af62da33a662a22e336dc7973cbba522b758.png",
	"band": "pixels/32x64-4668559d251065bf544d39dc140e3b31722263b4770265d501961aecc2178633.png",
	"skid": "pixels/16x8-4322729a5f482bc597679f7ac02ec489076374a3afdb619b7ff75e3cb5f8601e.png",
	"oilslick": "pixels/128x128-571c6ac9c2aeec5969237efc27b04716f55703a930b7f9cc4ff7fad786df2d05.png",
	"shock": "pixels/64x64-e78d29299b3bdd3f091d85eb0229cf772b6c3fd1f92b28d04894583daaa6811b.png",
	"bubble": "pixels/128x128-d3708d5760c3982f155141db3e0a2c67e41b83c9d0ca2806600f17de96f17d04.png",
	"shield": "pixels/64x64-65c5ec37f6b60c0238b1942601b06ad4a5d89e1abd2ba549f8ec7e8b1a6caf1e.png",
	"icecrystal": "pixels/64x64-5e98c727997ca41a09458caa2d9a3edd2f7675164b31640076827ade0cf83d12.png",
	"pickup_shell": "pixels/64x64-7592f5bf2878f43eb9ec59b537124cae6bff1c5039ca373c23436531a5903da8.png",
	"bonus_shell": "pixels/128x64-a6bf7f9f3b007513e16149a020465fd1e0f275519c1b423cfaaf16d758054d83.png",
	"pickup_band": "pixels/8x32-36d25948add7227db11a78b0a561d61c4d6f5b592e5bd7fe7512885c49e12ded.png",
	"icecracks": "pixels/32x256-fa1fa59b25ed284c2d4591369da50b15fc9593398483e46a5c76eeddd37791cc.png",
	"furrow_edge": "pixels/64x64-503c946387a9d22c0485f973c8cfff9077300ce6ecd6d2d176c95b7268bb628c.png",
	"furrow": "pixels/64x64-2cc01131ac4d27c51044a634c81d2986aa2854424af15b154b28113429d8f0e9.png",
	"shadow": "pixels/64x64-ab9c47a962a457dba57bd3aac8b38d65d9e4502eda8176c3ceb51bbbcda80ace.png",
	"fly_shadow": "pixels/64x64-3cf969cd1613b0947c4ef20a202c4653ef2ce11cf516713354fe4b79483c3273.png",
	"mini_shadow": "pixels/32x32-eccd9ac779eaf7bfe47db40ffb30a8e84e9de7f9959a10c6b16bd05fb6e77896.png",
	"start_flare": "pixels/128x128-36fa14cf69a9cd09e92564740c87b7e144533f2d49190cc5dc5505c58568ef2a.png",
	"rageflame1": "pixels/64x32-16d6f96b314af2300a508591f0a6c6710830d4de0d2f0495013f1e1247be0fc0.png",
	"rageflame2": "pixels/64x32-03321c49e6931cd244c5219210f84aaa3994f66280f06e8dde3c54b61f4330f2.png",
	"rageflame3": "pixels/64x32-eed1d016e2eee5e4e8faf6d95475d6c2577bceb3b51130f80a846736275310a3.png",
	"rageflame4": "pixels/64x32-aa9f697cce2f5d9d7bb2b691b15f0d25db61a03c4b69df9dedfcad13b16949a7.png",
	"rageflame5": "pixels/64x32-8646bbc55bc1bd48db6fcebe8c3ddb300c9252d1a4e8a74c79a6175a7d912f5f.png",
	"rageflame6": "pixels/64x32-6e7a22dca6b8c77639f481988f79f5972e56c76272f189fd0055b7a6ae902472.png",
	"rageflame7": "pixels/64x32-3cefc9a23686706e995a6a199605fda4458f63e3361b1b0daf702cb4048de92f.png",
	"rageflame8": "pixels/64x32-78d878ae5da021ccbe01c1091e893652b550109aac3d34c1399d551bedd97825.png",
	"nemesis_whirl": [
		"pixels/64x64-ef856ec39c54c88d9b98e63eb2a061f44939e2de9ec422d9c5e6750bed609b1e.png",
		"pixels/64x64-5b528c2eef03a9e74b78c5f9a413add70d534ee1190309eb718c94858e2eb01c.png",
		"pixels/64x64-fdadb3249490e20667c2252cb13276e754109b48c3580ba59d031503ec75b879.png",
		"pixels/64x64-9849a082ba9ca7fb4b24e620cdf492d93d742dc42aeee5364307ef97e495588a.png",
		"pixels/64x64-e1a48d58d13834ff229f71c92b3a6e65c0a5509bdf786b5beaa6c1c41c430039.png",
		"pixels/64x64-4cf9733698bd10a12fb33bc8f8539641adfa44e961037c146c608c4d7d85cc31.png",
		"pixels/64x64-6dc55226f22dc3ff91376b55245eeb88c7cab77e53df2e35a939945ad52a3511.png",
		"pixels/64x64-28377dd136851071cf8617d557118de218cadcb1a3bda91f56ccec08ced0164f.png",
		"pixels/64x64-c9c4123e05262a37a15a72d9a5020c140bd0cdb481d71960dc434a5bdd0d5339.png",
		"pixels/64x64-1cbb5a54d21914961bbd0a52f22fc9138d3f11c6a7f3ccf387e0cf0a9ed47015.png",
		"pixels/64x64-52577d3399023c8a896bd8329ddffc3c58bae7bedc9953de1bf5e04c9b959858.png",
		"pixels/64x64-57264397b0deeca01be2964b1a76f03f59bce869ede384434dedbe2aff0bdac3.png",
		"pixels/64x64-d4a178b7113a82bb7118f08a4055925ac67ecd95cf365d13313fdbba8bc7d255.png",
		"pixels/64x64-21f5b1fb0afe7f1aa2493aff95c577a5b940532c034cb5909bf00f7a7e66a023.png",
		"pixels/64x64-6b14d919e2fe57eed0004c0a9040786a30c930c9760d0942c7ce3eae7498f1f7.png",
		"pixels/64x64-44cc9e2e00e0b4e4522ba080e92398407d2d53599adb2e7148826fa293c9351e.png",
	],
	"nemesis_wisp": [
		"pixels/64x32-4fa164ce4ce0b745fdffd6fb3349adadfa201ab20e60759bed67a25ccabd2c3a.png",
		"pixels/64x32-72d130edc2c9acb4a2909a27a8ddd1938ae24ad2d49ad1f44df0d0b519e1ff7a.png",
		"pixels/64x32-29ee78c6cf592f983c4e6691902d9af5797aced3a0c16fafea53dc100829fcf2.png",
		"pixels/64x32-be355e28c8cd81df9ebaaf33cfd3786865f725554fad69471aa087abe05bd222.png",
		"pixels/64x32-a10b9f343e5779cb8fc2fe9ca008fa01661121d71f16a1d4d9601ef15cfb24be.png",
		"pixels/64x32-a2e99e25eb7e287f10c011a7e7696e28b222d5716dd77792629bf84ae699e694.png",
	],
	"ring": [
		"pixels/64x32-156d484dbf5ef5b3534c9b8d5152fa9c273a88dd437e0dc04947eca106ee583d.png",
		"pixels/64x32-6bf8ecbb86d0323173d1dcfd8e2fb597be421b56bf0af5b11fad1640f40a7e6e.png",
		"pixels/64x32-7e94b645b48152f56a206fb2e035d9535772951f71a5f0579c96704004b73ca6.png",
		"pixels/64x32-4a3cfdb082111d05421da8344d95aa4bd9a1286b755eb8ee97be0ee4a7858888.png",
		"pixels/64x32-0255c8f11681b15b7633e984552ce46027faf092f0ca455fff6eb98c4feaa542.png",
		"pixels/64x32-1e53e27a3c78988e432558ceaeac7f4a83607e7ff7f5fbce775e521f85e540a6.png",
		"pixels/64x32-56ab22c5dd7b32a1fc0668993a5f6a14425abad84d4537105188e02a889cf541.png",
		"pixels/64x32-7c87b6dd6e77327d0ecb30835904adbdf36d678de2a4bdec342a95d796a1b4d3.png",
		"pixels/64x32-89869e6bca0ee49569ff4faaa66e4745e47e63ceb1abafa53c70845dce6780eb.png",
		"pixels/64x32-6b1bc21e2ea2c5d358b95e1bdf92e87cd460679440ef9b5d88d34545a4a6e227.png",
		"pixels/64x32-cfb7f20cc9c2a263fecdf88f07c192c1b9e8988fd314e54ae7b37449ed0c6711.png",
		"pixels/64x32-4b6d936e1eb9455952b2592b0121bc95fa13809cc67859989f3a7daafa93255b.png",
		"pixels/64x32-b0266647717a66379c4a64216be39a3190bd98b2f7a81239d79ffef9a76b8ac9.png",
		"pixels/64x32-d9012f3c5e308043dcb8b70d6f87999248414f9a61dc120b5cd16f9677d21c72.png",
		"pixels/64x32-a517df5aa02da81a2183058ad81d2f490d97a6a42864ad92fc852c06b31cc644.png",
		"pixels/64x32-2e97f7d8cff8a3cef92b2dbbd6c347e272e6a2997360887840cf680926eb8ee9.png",
	],
	"engine": [
		"pixels/32x32-89a2574a8a6101b7676eaa9dccd629b27ead22f4eed8cf9f781df956e5b56107.png",
		"pixels/32x32-58769ad83bd501f08578129e62c53945c1c74e51da0720cd38bb1ce9339f54c1.png",
		"pixels/32x32-4e73574127856841d0adec72f596b13c0e297bb7e262f54016e5c7daa2f381b2.png",
	],
	"trail": [
		"pixels/128x128-4c9f2de89b5555b7a1ddf324d57185f66c32d22f4459447a960d9dc4cf1e0aef.png",
		"pixels/128x128-7f383d63c52dfb168736abd69bc56385bbcd243f4c128110912b7e744af3852b.png",
		"pixels/128x128-850a0663e9ff6d0a6465a65ec0413ceb419b45513b10988c9d675568dcfba83f.png",
		"pixels/128x128-3ef8ce6cb25f64efbf6c5e8f64f2e4eab74935043741425ac9a271f0fabeec88.png",
	],
}
static var _tex_cache: Dictionary = {}


static func effect_texture(key: String) -> Texture2D:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var tex: Texture2D = null
	var bundle: Dictionary = WorldCache._resolve_bundle("original-textures-v1")
	if bundle.get("ok", false) and EFFECT_TEXTURES.has(key):
		var files: Array = EFFECT_TEXTURES[key] if EFFECT_TEXTURES[key] is Array else [EFFECT_TEXTURES[key]]
		var sheet: Image = null
		for i: int in range(files.size()):
			var path: String = str(bundle.root) + str(files[i])
			var img: Image = Image.load_from_file(path) if FileAccess.file_exists(path) else null
			if img == null:
				continue
			img.convert(Image.FORMAT_RGBA8)
			if files.size() == 1:
				sheet = img
				sheet.generate_mipmaps()
				break
			if sheet == null:
				sheet = Image.create_empty(img.get_width() * 4, img.get_height() * ceili(files.size() / 4.0), false, Image.FORMAT_RGBA8)
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(i % 4, int(i / 4.0)) * img.get_size())
		if sheet != null:
			tex = ImageTexture.create_from_image(sheet)
	_tex_cache[key] = tex
	return tex


# Body of a flying or lying weapon; everything that glows is in weapon_effects.gd.
func _effect_visual(type_id: int) -> Node3D:
	var model: Node3D = _load_model(str(Types.INFO[type_id].get("model", "")))
	if model != null:
		var drill: Node3D = _load_model("models/GAME_DATA/COMMON/WEAPONS/CORKSCREW/MODELS/CORKSCREW_DRILL.gltf") if type_id == Types.CORKSCREW else null
		if drill != null:
			drill.name = "Drill"
			drill.position.z = -DRILL_AHEAD
			model.add_child(drill)
		return model
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.6
	sphere.height = 1.2
	mesh.mesh = sphere
	mesh.material_override = _glow(Color(1.0, 1.0, 1.0))
	(mesh.material_override as StandardMaterial3D).albedo_texture = effect_texture("bubble") if type_id == Types.THUNDERBALL else null
	return mesh


func _glow(colour: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material


func _stream(relative: String) -> AudioStreamWAV:
	if sounds_root.is_empty():
		return null
	if not _streams.has(relative):
		var path: String = sounds_root + relative
		_streams[relative] = AudioStreamWAV.load_from_file(path) if FileAccess.file_exists(path) else null
	return _streams[relative]


# In the world, heard from every view (30..150 like all sounds of the original).
# Loops follow their effect (_follow_loops).
func _play(relative: String, at: Vector3, _owner_index: int, loop: bool = false) -> AudioStreamPlayer3D:
	events.append({"kind": "sound", "path": relative})
	var lan = race.get("lan") if race != null else null
	if not loop:
		if _following or lan != null and not lan.host:
			return null # comes from the host or the replay, see hear(
		heard.append([relative, at])
		if lan != null:
			echo.append([relative, at])
	return _sound(relative, at, loop)


func _sound(relative: String, at: Vector3, loop: bool) -> AudioStreamPlayer3D:
	var stream: AudioStreamWAV = _stream(relative)
	if stream != null and loop:
		stream = stream.duplicate()
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = int(stream.get_length() * stream.mix_rate)
	var player: AudioStreamPlayer3D = RaceSounds.player_for(stream)
	if player == null:
		return null
	add_child(player)
	player.global_position = at
	player.play()
	if not loop:
		player.finished.connect(player.queue_free)
	return player


func _follow_loops() -> void:
	for effect: Dictionary in effects:
		if effect.get("loop") != null and is_instance_valid(effect.loop):
			effect.loop.global_position = effect.position
			if int(effect.type) == Types.CORKSCREW: # [O] 0x484ACF, winds up while it is built
				effect.loop.volume_linear = minf(float(effect.age) + 0.5, 1.0)
				effect.loop.pitch_scale = maxf(1.5 - float(effect.age), 1.0)
	for index: int in range(states.size()):
		if states[index].stealth_loop != null:
			states[index].stealth_loop.global_position = _pos(index)


func _stop(player: Variant) -> void:
	if player != null and is_instance_valid(player):
		(player as Node).queue_free()


func state_of(index: int) -> Dictionary:
	return states[index]


func give(index: int, type_id: int) -> void:
	states[index].held = type_id
	states[index].ready = 0.0
	states[index].ai_wait = -1.0
	states[index].target = _bloodhound_target(index, -1) if type_id == Types.BLOODHOUND else -1
