# Verification for the weapon layer in the original Sandy Island race.
# Checks source-backed parts strictly (placements, type table, rank weights,
# pool limits, busy hand, original sound files), use and hits against the rules
# of own notes (waiting, holding, letting go, bricks lost), and
# the rest functionally (AI use, HUD, damage multipliers, effects).
# With the user arg --screenshot it also writes work/check-weapons.png.
extends SceneTree

const SCENE: String = "res://gameplay/original_track_race.tscn"
const CONFIG_META: StringName = &"lr2_race_config"
const Types = preload("res://gameplay/weapons/weapon_types.gd")
const WorldCache = preload("res://assets/world_cache_root.gd")

var checks := 0
var failed := false


func _initialize() -> void: call_deferred("run")


func check(value: bool, message: String) -> void:
	if not value:
		failed = true
		push_error(message)
		print("WEAPON_CHECK_FAILED ", message)
		quit(1)
		return
	checks += 1


func run() -> void:
	root.set_meta(CONFIG_META, {"humans": 2, "ai": 2, "laps": 1, "track": 2, "weapon_seed": 12345})
	var node = load(SCENE).instantiate()
	root.add_child(node)
	for _i: int in range(4000):
		if node.ready_for_race or not node.startup_error.is_empty():
			break
		await process_frame
	check(node.ready_for_race, "race starts: %s" % node.startup_error)
	if failed: return
	var w = node.weapons
	check(w != null, "weapon layer is built on the original track")
	if failed: return
	w.enable_input = false
	# --- placements: every cWeaponPickup of the running track at its original place
	var resolved: Dictionary = WorldCache._resolve_bundle("world-objects-v1/sandy")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(resolved.root + "objects.json"))
	var originals: Array = []
	for p: Dictionary in data.placements:
		if p["class"] == "cWeaponPickup" and node.explore_layers.active(p):
			# Raw left-handed position -> Godot axes (x, y, -z), shared/lh_to_godot.gd.
			originals.append(preload("res://shared/lh_to_godot.gd").vec(p.position))
	check(originals.size() > 10 and originals.size() < 118, "%d of 118 pickups belong to track 1" % originals.size())
	check(w.pickups.size() == originals.size(), "every original pickup is placed")
	for i: int in range(originals.size()):
		check(w.pickups[i].position.distance_to(originals[i]) < 0.001, "pickup %d at its original position" % i)
	check(w.pickups[0].node.get_child_count() > 0 or w.pickups[0].node is MeshInstance3D, "pickup has a visual")
	# --- type table and original sounds
	for t: int in range(1, 8):
		check(Types.INFO.has(t) and Types.POOL.has(t), "type %d known with pool count" % t)
		for key: String in Types.INFO[t].sounds:
			check(w._stream(Types.INFO[t].sounds[key]) != null, "original sound %s loads" % Types.INFO[t].sounds[key])
	check(Types.name_of(6) == "Thunderball" and Types.name_of(1) == "Nemesis" and Types.name_of(2) == "Shockwave", "sound-proven names")
	# --- countdown: nothing happens before the start
	w.give(0, Types.CORKSCREW)
	w.tick(0.016)
	check(w.effects.is_empty(), "no weapon use in the countdown")
	for _i: int in range(600):
		await physics_frame
		if node.players[0].race.snapshot().phase == "racing":
			break
	check(node.players[0].race.snapshot().phase == "racing", "race is running")
	await physics_frame
	# --- source weight table: the leader never draws Nemesis or Shockwave
	var saved_state: int = w.rng_state
	var leader: int = node.standings()[0]
	var drawn: Dictionary = {}
	for _i: int in range(400):
		var t: int = w.draw_weapon(leader)
		drawn[t] = int(drawn.get(t, 0)) + 1
	check(not drawn.has(1) and not drawn.has(2), "rank 1 never draws types 1/2 (004906f0 row 1)")
	check(drawn.size() >= 3, "several types drawn for the leader: %s" % str(drawn))
	var last: int = node.standings()[node.players.size() - 1]
	drawn.clear()
	for _i: int in range(400):
		var t: int = w.draw_weapon(last)
		drawn[t] = int(drawn.get(t, 0)) + 1
	check(drawn.has(1) or drawn.has(2), "the last car can draw Nemesis/Shockwave")
	w.rng_state = saved_state
	# --- pool limit: two Nemesis held -> no third one
	for index: int in range(node.players.size()):
		w.give(index, 0)
	w.give(2, 1)
	w.give(3, 1)
	var pool_ok: bool = true
	for _i: int in range(200):
		if w.draw_weapon(last) == 1:
			pool_ok = false
	check(pool_ok, "Nemesis pool (2) exhausted -> never drawn again")
	for index: int in range(node.players.size()):
		w.give(index, 0)
	# --- pickup: drive over an original pickup position
	var car0 = node.players[0].vehicle
	var car1 = node.players[1].vehicle
	var pick: Vector3 = w.pickups[10].position
	car0.reset_motion(pick + Vector3.UP * 0.5, 0.0)
	w.tick(0.016)
	check(int(w.state_of(0).held) > 0, "car collects a power-up at a pickup")
	check(not w.pickups[10].node.visible and w.pickups[10].respawn > 0.0, "pickup disappears and respawns later")
	var held: int = int(w.state_of(0).held)
	w.tick(0.016)
	check(int(w.state_of(0).held) == held, "busy hand draws nothing (004900d0)")
	check(w.hud_line(0).contains(Types.name_of(held)), "HUD shows the held power-up")
	check(w.hud_line(0).contains("E einsetzen") and w.hud_line(0).contains("bereit in 5 s"), "HUD shows key and waiting time: %s" % w.hud_line(0))
	_press(w, 0)
	check(int(w.state_of(0).held) == held and float(w.state_of(0).ready) == 0.0, "a press during the 5 s makes the weapon ready, no more")
	_press(w, 0)
	check(int(w.state_of(0).held) == 0, "the next press uses it")
	var spawn: Transform3D = node.players[0].spawn
	var heading: float = spawn.basis.get_euler().y
	var forward: Vector3 = (-spawn.basis.z * Vector3(1, 0, 1)).normalized()
	node.set_physics_process(false)
	var far: Transform3D = Transform3D(Basis.IDENTITY, Vector3(0, 500, 0))
	for index: int in [2, 3]:
		node.players[index].vehicle.reset_motion(far.origin + Vector3.RIGHT * 200.0 * index, 0.0)
	# Cars stand still from here, only the weapons run; ahead: place of car 1.
	var again: Callable = func(ahead: float) -> void:
		w.reset()
		for pickup: Dictionary in w.pickups:
			pickup.respawn = 1000.0
		w.events.clear()
		node.players[0].look_back = false
		for car in [car0, car1]:
			car.make_whole()
		car0.reset_motion(spawn.origin, heading)
		car1.reset_motion(spawn.origin + forward * ahead, heading)
	# --- Corkscrew: 0.5 s over the car, then 50 fast; 255 strong
	again.call(12.0)
	car1.set_meta(&"lr2_damage_factor", 0.5)
	w.give(0, Types.CORKSCREW)
	_press(w, 0)
	_run(w, 0.4)
	check(w.effects.size() == 1 and w.effects[0].held, "Corkscrew builds up over the car")
	_run(w, 1.0)
	var hits: Array = _hits(w, 1)
	check(hits.size() == 1 and int(hits[0].type) == 4 and absf(hits[0].bricks - 255.0 * 0.0292972 * 0.5) < 0.01, "Corkscrew costs 7.47 bricks x damage factor: %s" % str(hits))
	check(absf(car1.health - (15.0 - 3.7354)) < 0.01 and absf(car1.velocity.y - 14.94) < 0.05 and car1.hit_guard > 1.9, "loses them, is thrown up and protected for 2 s")
	w._hit(1, Types.SLIZER, 0)
	check(_hits(w, 1).size() == 1, "nothing hits a protected car")
	car1.remove_meta(&"lr2_damage_factor")
	# --- held: the shooter's view rides on the drill
	again.call(-30.0)
	w.give(0, Types.CORKSCREW)
	w.set_buttons(0, true)
	_run(w, 0.7)
	check(w.ridden(0) != null, "holding on rides on the drill")
	w.set_buttons(0, false)
	_run(w, 0.05)
	check(w.ridden(0) == null, "letting go ends the ride")
	# --- flight: absolute speed, 1.2 over the ground (0x4857B0, 0x48C740)
	for type_id: int in [Types.CORKSCREW, Types.SLIZER]:
		again.call(-30.0)
		car0.velocity = forward * 30.0
		w.give(0, type_id)
		_press(w, 0)
		check(type_id != Types.SLIZER or not w.effects[0].visual.visible, "the Slizer is not seen before its launch (0x48BCE6)")
		_run(w, 0.4 if type_id == Types.CORKSCREW else 0.02)
		check(type_id != Types.CORKSCREW or absf(float(w.effects[0].life) - 4.6) < 0.02, "the 5 s of the Corkscrew count from the key press")
		_run(w, 0.65)
		var top: float = 50.0 if type_id == Types.CORKSCREW else 80.0
		var flying: Dictionary = w.effects[0] if not w.effects.is_empty() else {"velocity": Vector3.ZERO, "position": spawn.origin}
		var above: Dictionary = w._ground_below(flying.position)
		check(absf(flying.velocity.length() - (top - 2.5 * float(flying.get("age", 0.0)))) < 2.0, "%s flies %.0f, not faster by the car's 30: %.1f" % [Types.name_of(type_id), top, flying.velocity.length()])
		check(not above.is_empty() and absf(flying.position.y - above.position.y - 1.2) < 0.4, "%s keeps 1.2 over the ground" % Types.name_of(type_id))
	# nothing below: the Corkscrew bursts (0x485774), the Slizer flies on (0x48C710)
	for type_id: int in [Types.CORKSCREW, Types.SLIZER]:
		again.call(-30.0)
		car0.reset_motion(far.origin, heading)
		w.give(0, type_id)
		_press(w, 0)
		_run(w, 0.6)
		check(w.effects.size() == (0 if type_id == Types.CORKSCREW else 1), "%s over a hole" % Types.name_of(type_id))
	# --- Slizer: waits for the key, flies back when looking behind, 8 bricks
	again.call(-15.0)
	w.give(0, Types.SLIZER)
	w.set_buttons(0, true)
	_run(w, 0.8)
	check(w.effects.size() == 1 and w.effects[0].held, "Slizer waits while the key is held")
	node.players[0].look_back = true
	w.set_buttons(0, false)
	_run(w, 0.6)
	hits = _hits(w, 1)
	check(hits.size() == 1 and int(hits[0].type) == 5 and absf(car1.health - 7.0) < 0.01, "thrown backwards it takes 8 bricks: %s" % str(hits))
	again.call(-15.0)
	w.give(0, Types.SLIZER)
	w.set_buttons(0, true)
	_run(w, 1.1)
	# Speed and direction apart: it sinks from 1.5 over the car to 1.2 over the ground (0x48B75A, 0x48C740).
	check(not w.effects[0].held and w.effects[0].velocity.length() > 79.0 and w.effects[0].velocity.normalized().dot(forward) > 0.95, "after 1 s it flies by itself")
	w.set_buttons(0, false)
	# --- Thunderball
	again.call(8.0)
	w.give(0, Types.THUNDERBALL)
	w.set_buttons(0, true)
	_run(w, 0.5)
	w.set_buttons(0, false)
	_run(w, 3.9)
	check(w.effects[0].attached and _hits(w, 1).is_empty(), "let go before 1 s the ball stays on the car")
	_run(w, 0.6)
	hits = _hits(w, 1)
	check(hits.size() == 1 and hits[0].bricks > 5.0 and hits[0].bricks < 7.4 and _hits(w, 0).is_empty(), "it bursts at 4.5 s, weaker with the distance, not on its owner: %s" % str(hits))
	again.call(8.0)
	w.give(0, Types.THUNDERBALL)
	w.set_buttons(0, true)
	_run(w, 1.2)
	w.set_buttons(0, false)
	_run(w, 0.1)
	check(not w.effects[0].attached, "let go after 1 s it lies there")
	car0.reset_motion(spawn.origin - forward * 200.0, heading)
	car1.reset_motion(w.effects[0].position + forward * (w.effects[0].radius + 0.5), heading)
	_run(w, 0.02)
	check(_hits(w, 1).is_empty(), "past its radius the ball does nothing (0x48F7BD)")
	car1.reset_motion(w.effects[0].position, heading)
	_run(w, 0.05)
	hits = _hits(w, 1)
	check(hits.size() == 1 and absf(hits[0].bricks - 14.94) < 0.01 and w.effects[0].mode == "blast", "touching it costs 14.94 bricks: %s" % str(hits))
	again.call(200.0)
	w.give(0, Types.THUNDERBALL)
	w.set_buttons(0, true)
	_run(w, 4.6)
	check(_hits(w, 0).size() == 1 and absf(car0.health - (15.0 - 7.4708)) < 0.01, "held to the end it hits its owner")
	w.set_buttons(0, false)
	# --- Nemesis
	again.call(-10.0)
	w.give(0, Types.NEMESIS)
	w.set_buttons(0, true)
	_run(w, 0.1)
	check(w.effects[0].position.distance_to(car0.global_position + car0.global_basis.z * 3.0) < 0.01, "Nemesis hangs 3 behind its owner")
	check(car1.velocity.length() > 1.0 and absf(car1.velocity.normalized().dot(forward)) < 0.1 and car1.grip_loss > 0.1, "it whirls the car behind sideways and takes its grip")
	_run(w, 2.4)
	w.set_buttons(0, false)
	_run(w, 0.1)
	check(w.effects[0].struck and w.effects[0].source_radius > 0.4 and _hits(w, 0).is_empty(), "let go it stays behind and grows")
	_run(w, 8.6)
	check(w.effects.is_empty(), "it lasts 11 s")
	again.call(200.0)
	w.give(0, Types.NEMESIS)
	w.set_buttons(0, true)
	_run(w, 8.1)
	check(_hits(w, 0).size() == 1 and int(_hits(w, 0)[0].type) == 1 and car0.health == 15.0, "held too long it throws its owner, without loss")
	w.set_buttons(0, false)
	# --- Shockwave: 3 s charge, then 8 pulses of one brick
	again.call(6.0)
	w.give(0, Types.SHOCKWAVE)
	_press(w, 0)
	_run(w, 2.5)
	check(_hits(w, 1).is_empty(), "Shockwave does nothing during its 3 s charge")
	_run(w, 3.0)
	check(_hits(w, 1).size() == 8 and absf(car1.health - 7.0) < 0.01, "8 pulses, 8 bricks (got %d)" % _hits(w, 1).size())
	check(car1.global_position.distance_to(node.players[3].vehicle.global_position) > 300.0 and _hits(w, 3).size() == 8, "it reaches every other driver, however far (0x48A730)")
	check(w.effects.size() == 1, "after the last pulse it goes on")
	_run(w, 1.6)
	check(w.effects.is_empty(), "until 3 + 4 s are over (0x48A404)")
	again.call(6.0)
	w.give(0, Types.SHOCKWAVE)
	_press(w, 0)
	_run(w, 3.2)
	check(_hits(w, 1).is_empty(), "no pulse yet at 3.2 s")
	_run(w, 0.1)
	check(_hits(w, 1).size() == 1, "the first one 0.25 s after the charge (0x48A3BE)")
	# --- a weapon that is still with its driver blocks the next pickup (0x490130)
	for type_id: int in [Types.NEMESIS, Types.SHOCKWAVE, Types.THUNDERBALL, Types.STEALTH, Types.CORKSCREW]:
		again.call(6.0)
		w.give(0, type_id)
		_press(w, 0)
		w.pickups[10].respawn = 0.0
		car0.reset_motion(w.pickups[10].position, heading)
		_run(w, 0.05)
		check((int(w.state_of(0).held) > 0) == (type_id == Types.CORKSCREW), "pickup while %s runs" % Types.name_of(type_id))
	# --- Bloodhound: the place before, looking back the place behind
	var order: Array[int] = node.standings()
	var middle: int = order[1]
	node.players[middle].look_back = false
	check(w._bloodhound_target(middle) == order[0], "Bloodhound hunts the place before")
	node.players[middle].look_back = true
	check(w._bloodhound_target(middle) == order[2], "looking back the place behind")
	w.state_of(order[2]).stealth = 4.0
	check(w._bloodhound_target(middle) == order[3], "a hidden car is skipped")
	node.players[middle].look_back = false
	w.reset()
	w.give(middle, Types.BLOODHOUND)
	check(int(w.state_of(middle).target) == order[0], "the target is chosen at the pickup (0x4821B4)")
	w.state_of(order[0]).stealth = 4.0
	w._aim(middle)
	check(int(w.state_of(middle).target) == order[0], "and kept")
	w.state_of(order[0]).stealth = 0.0
	node.players[middle].look_back = true
	w._aim(middle)
	w._aim(middle)
	check(int(w.state_of(middle).target) == order[2], "one press of looking back goes one car on")
	node.players[middle].look_back = false
	again.call(30.0)
	w.give(0, Types.BLOODHOUND)
	_press(w, 0)
	w.effects[0].target = 1
	_run(w, 1.1)
	check(absf(w.effects[0].position.distance_to(car0.global_position) - 3.68) < 0.05, "Bloodhound rises over the car for 1.2 s (0x482619): %.2f" % w.effects[0].position.distance_to(car0.global_position))
	_run(w, 0.6)
	check(not w.effects[0].homing and w.effects[0].speed <= 10.0 + 0.5 * 15.0 + 0.1, "then it starts at the car's speed or the floor of 10, not locked on yet (0x4833D0, 0x48269D): %.1f" % w.effects[0].speed)
	_run(w, 2.3)
	hits = _hits(w, 1)
	check(hits.size() == 1 and int(hits[0].type) == 3 and absf(hits[0].bricks - 4.9805) < 0.01, "it finds its target and costs 4.98 bricks: %s" % str(hits))
	# --- Stealth steals a ready weapon by touch and holds it afterwards
	again.call(4.0)
	w.give(1, Types.STEALTH)
	_press(w, 1)
	check(w._victims(0, car1.global_position, 3.0).has(1), "Stealth protects from no hit")
	w.give(0, Types.SLIZER)
	car1.touched = [car0]
	_run(w, 1.0)
	check(int(w.state_of(0).held) == Types.SLIZER, "nothing is stolen while the car fades")
	_run(w, 2.2)
	check(int(w.state_of(0).held) == 0 and int(w.state_of(1).loot) == Types.SLIZER, "touch steals the weapon")
	_run(w, 0.6)
	check(int(w.state_of(1).held) == Types.SLIZER and float(w.state_of(1).stealth) == 0.0, "the thief is back and holds it")
	car1.touched = []
	# --- weapons of the bosses
	again.call(10.0)
	w._spawn({"type": 9, "owner": 0, "mode": "ice", "position": car1.global_position, "life": 7.5, "age": 0.0, "size": 0.0, "broken": false})
	w._spawn({"type": 8, "owner": 0, "mode": "slick", "position": car1.global_position, "life": 20.0})
	check(w.fx.kinds().has("slick") and not w.fx.kinds().has("shatter"), "the cloud is shown, the spike is whole")
	_run(w, 0.6)
	hits = _hits(w, 1)
	check(hits.size() == 1 and int(hits[0].type) == 9 and absf(hits[0].bricks - 0.586) < 0.001 and car1.grip_loss == 1.0, "ice spike costs 0.59 bricks, the cloud the grip: %s %.3f" % [str(hits), car1.grip_loss])
	check(w.fx.kinds().count("shatter") == 1, "a hit spike breaks into splinters")
	_run(w, 1.1)
	check(w.effects.size() == 1, "a hit spike is gone")
	_run(w, 0.5)
	check(not w.fx.kinds().has("shatter"), "the splinters too")
	# --- without a car
	again.call(10.0)
	car1.take_damage(20.0)
	check(car1.on_foot and w._victims(0, car1.global_position, 5.0).is_empty(), "a runner is no target")
	car0.velocity = Vector3(0, 0, -9)
	car1.velocity = Vector3.ZERO
	car0._meet(car1, car0.global_position, Vector3(0, 0, 1))
	check(car1.shield_left == 0.0, "a light push does not light up the driver on foot")
	car0.velocity = Vector3(0, 0, -11)
	car1.velocity = Vector3.ZERO
	car0._meet(car1, car0.global_position, Vector3(0, 0, 1))
	_run(w, 0.1)
	check(car1.shield_left == 5.0 and car0.shield_left == 0.0 and w.fx.kinds().has("shield"), "a knock of more than 10 does, for 5 s: %s %s %s" % [car1.shield_left, car0.shield_left, w.fx.kinds()])
	check(not car1.repair() == false and not car1.on_foot and car1.shield_left == 0.0 and car1.health > 1.0, "a pit gives him a car again")
	again.call(10.0)
	node.set_physics_process(true)
	await _check_effects(node, w, spawn, heading, forward)
	if failed: return
	# --- AI uses its weapons by itself
	var ai_index: int = 2
	w.events.clear()
	w.give(ai_index, Types.NEMESIS)
	var ai_fired: bool = false
	# 5 s until it is ready and up to 10 s of waiting for a target (0x532088).
	for _i: int in range(1000):
		await physics_frame
		for e: Dictionary in w.events:
			if e.kind == "fire" and int(e.owner) == ai_index:
				ai_fired = true
		if ai_fired:
			break
	check(ai_fired, "computer opponent fires its power-up")
	# --- restart clears everything
	node.restart_race()
	check(w.effects.is_empty() and int(w.state_of(0).held) == 0, "restart clears weapons")
	if OS.get_cmdline_user_args().has("--screenshot"):
		await _screenshot(node, w)
	print("WEAPON_TESTS_%s checks=%d" % ["FAILED" if failed else "OK", checks])
	node.queue_free()
	await process_frame
	quit(1 if failed else 0)


# Every weapon shows its effect when it is used, while it lasts and at its end,
# and nothing stays behind.
func _check_effects(node, w, spawn: Transform3D, heading: float, forward: Vector3) -> void:
	for key: String in w.EFFECT_TEXTURES:
		check(w.effect_texture(key) != null, "effect texture %s loads" % key)
	w.reset()
	await process_frame
	check(w.fx.get_child_count() == 3 and w.fx._shells[0].multimesh.instance_count == w.pickups.size(), "every pickup has shells and band")
	var car0 = node.players[0].vehicle
	var car1 = node.players[1].vehicle
	# type, seconds the trigger is held, seen while it lasts, seen at its end
	for use: Array in [[1, 0.0, ["nemesis", "dust"], []], [2, 0.0, ["shock_charge", "ring", "flash", "shake"], []],
			[3, 0.0, ["bloodhound"], ["fireball", "sparks"]], [4, 0.0, ["corkscrew", "smoke", "furrow"], ["fireball", "ring", "rocks"]],
			[5, 0.0, ["slizer"], ["fireball", "sparks"]], [6, 0.1, ["charge", "blast", "ring"], []],
			[6, 2.5, ["charge", "blast", "ring"], []], [6, 5.0, ["charge", "blast", "ring"], []],
			[7, 0.0, ["stealth"], []]]:
		var type_id: int = use[0]
		var what: String = "%s (held %.1f s)" % [Types.name_of(type_id), use[1]]
		w.reset()
		await process_frame
		for pickup: Dictionary in w.pickups:
			pickup.respawn = 1000.0 # nobody collects during the effect checks
		car0.reset_motion(spawn.origin, heading)
		car1.reset_motion(spawn.origin + forward * 15.0, heading)
		var before: Array = _materials(car0)
		w.give(0, type_id)
		w.set_buttons(0, true)
		var seen: Dictionary = {}
		check(type_id != Types.STEALTH or _materials(car0) != before, "Stealth fades the car")
		var drawn: Dictionary = {}
		var alphas: Dictionary = {}
		var shaken: float = 0.0
		var last_effect: int = 0
		var last_item: int = 0
		# The furrow stays on the ground like tyre marks (0x47A000), all else ends.
		var stays: Array = ["furrow"] if type_id == Types.CORKSCREW else []
		for frame: int in range(1500):
			if frame == int(use[1] * 60.0):
				w.set_buttons(0, false)
			w.tick(1.0 / 60.0)
			shaken = maxf(shaken, absf(node.players[0].camera.h_offset))
			for item: Dictionary in w.fx.items:
				seen[item.kind] = true
				if item.kind in ["rocks", "shake"]:
					drawn[item.kind] = true
				if item.kind == "stealth":
					drawn.stealth = true
					alphas[snappedf(item.copies.values()[0].get_shader_parameter("opacity"), 0.05)] = true
				for part: Node3D in item.nodes:
					if (part is MeshInstance3D and part.mesh.get_surface_count() > 0) or part is MultiMeshInstance3D:
						drawn[item.kind] = true
			last_effect = frame if not w.effects.is_empty() else last_effect
			last_item = frame if not w.fx.items.is_empty() else last_item
			if frame > 330 and w.effects.is_empty() and w.fx.kinds() == stays and float(w.state_of(0).stealth) <= 0.0:
				break
		for kind: String in use[2] + use[3]:
			check(seen.has(kind) and drawn.has(kind), "%s shows %s (seen %s)" % [what, kind, seen.keys()])
		if type_id == Types.STEALTH:
			check(alphas.size() > 10 and alphas.has(0.1), "Stealth flickers and settles at a tenth")
			check(_materials(car0) == before, "Stealth gives the car its materials back")
		check(w.effects.is_empty() and w.fx.kinds() == stays, "%s is over by itself" % what)
		check((shaken > 0.01 and shaken < 0.5) == (type_id == Types.SHOCKWAVE) and node.players[0].camera.h_offset == 0.0, "%s shakes the view: %.2f" % [what, shaken])
		await process_frame
		check(_left_over(w) == stays.size() * 2, "%s leaves no nodes" % what)
	# A second Stealth during the first must not leave the car faded.
	w.reset()
	var own: Array = _materials(car0)
	for _twice: int in range(2):
		w.give(0, Types.STEALTH)
		w.press_fire(0)
		w.tick(1.0)
	check(w.fx.kinds().count("stealth") == 1, "second Stealth goes on in the same effect")
	for _i: int in range(9):
		w.tick(1.0)
	check(_materials(car0) == own, "car is whole again after two Stealths")
	# A hit lights up a car with a shield part.
	car1.set_meta(&"lr2_shield", 1)
	w._hit(1, Types.SLIZER, 0)
	w.tick(1.0 / 60.0)
	check(w.fx.kinds().has("shield"), "shield part lights up on a hit")
	for _i: int in range(155):
		w.tick(1.0 / 60.0)
	check(not w.fx.kinds().has("shield"), "shield light ends after 2.5 s")
	car1.remove_meta(&"lr2_shield")
	check(car1.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.material_overlay != null).is_empty(), "shield light is taken off the car")
	for type_id: int in range(1, 7):
		w.give(0, type_id)
		w.press_fire(0)
	w.reset()
	await process_frame
	check(w.fx.items.is_empty() and _left_over(w) == 0, "restart removes running effects")


func _materials(car: Node) -> Array:
	var found: Array = []
	for mesh: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		found.append(mesh.material_override)
		for surface: int in range(mesh.get_surface_override_material_count()):
			found.append(mesh.get_active_material(surface))
	return found


func _left_over(w) -> int:
	return w.fx.get_child_count() - 3 + w.get_children().filter(func(n): return str(n.name).begins_with("Weapon_")).size()


func _press(w, index: int) -> void:
	w.set_buttons(index, true)
	w.set_buttons(index, false)


func _run(w, seconds: float) -> void:
	for _i: int in range(roundi(seconds * 60.0)):
		w.tick(1.0 / 60.0)


func _hits(w, victim: int) -> Array:
	return w.events.filter(func(e): return e.kind == "hit" and int(e.victim) == victim)


func _screenshot(node, w) -> void:
	for _i: int in range(240):
		await physics_frame
	var car0 = node.players[0].vehicle
	var spawn: Transform3D = node.players[0].spawn
	var forward: Vector3 = -spawn.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	# Put player 1 in front of the nearest original pickup and fire a Thunderball.
	var best: Dictionary = w.pickups[0]
	for p: Dictionary in w.pickups:
		if p.position.distance_to(spawn.origin) < best.position.distance_to(spawn.origin):
			best = p
	var dir: Vector3 = Vector3(best.position.x - spawn.origin.x, 0.0, best.position.z - spawn.origin.z).normalized()
	var at: Vector3 = best.position - dir * 12.0
	car0.reset_motion(Vector3(at.x, best.position.y + 1.0, at.z), atan2(-dir.x, -dir.z) + PI * 0.0)
	car0.reset_motion(Vector3(at.x, best.position.y + 1.0, at.z), Basis.looking_at(dir, Vector3.UP).get_euler().y)
	w.give(0, Types.CORKSCREW)
	for _i: int in range(20):
		await physics_frame
	w.press_fire(0)
	w.give(0, Types.NEMESIS)
	w.press_fire(0)
	for _i: int in range(12):
		await physics_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var image: Image = root.get_viewport().get_texture().get_image()
	var target: String = ProjectSettings.globalize_path("res://work/check-weapons.png")
	image.save_png(target)
	print("WEAPON_SCREENSHOT ", target)
