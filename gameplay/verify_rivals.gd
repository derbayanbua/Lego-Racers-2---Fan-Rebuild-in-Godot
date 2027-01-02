# Opponents (gameplay/rivals.gd): every line-up has its car, wheels, figure and
# name; the adventure's duels; the running boss.
extends SceneTree

const Rivals = preload("res://gameplay/rivals.gd")
const OriginalCar = preload("res://worlds/original_car_model.gd")
const PlayerFigure = preload("res://shared/player_figure.gd")
const Assets = preload("res://ui/original_menu_assets.gd")
const NO_WHEELS := ["CAT TRUCK", "TRITRUCK", "ARCTIC SURFER", "ARM VEHICLE", "MID SKIDOO", "OUTPOST VEHICLE", "POLAR SCOUT",
	"SMALL SKIDOO", "SNOW PLOUGH", "HOVER1", "HOVER2", "HOVER3"]
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


# Two small hits add up, a pit and a restart make the car whole.
func _bricks(race) -> void:
	race.restart_race()
	race.set_physics_process(false)
	var loose: Callable = func(car: Node3D) -> int: return race._brick_body(car).get_children().filter(func(b): return b is Node3D and b.visible and not str(b.name).begins_with("Wheel") and b.position.length() > 0.01).size()
	var cars: Array = race.players.map(func(p): return p.vehicle).filter(func(v): return race._brick_body(v) != null)
	cars.sort_custom(func(a, b): return loose.call(a) > loose.call(b))
	var car: Node3D = cars[0]
	var parts: int = loose.call(car)
	for health: int in [13, 11]:
		car.take_damage(2.0)
		race._show_bricks()
		_check(parts > 4 and loose.call(car) == ceili((health - 3) * parts / 12.0), "%d health: %d of %d bricks" % [health, loose.call(car), parts])
	_check(race.pits.size() > 3 and race.in_pit(race.pits[0].affine_inverse().origin) and not race.in_pit(Vector3(0, 900, 0)), "%d pits" % race.pits.size())
	for step: int in range(14):
		car.repair_gate = 0.0
		car.repair()
		race._show_bricks()
	_check(car.health == 15.0 and loose.call(car) == parts, "whole after 1.4 s in a pit")
	car.repair_gate = 0.0 # no damage in the 0.1 s after a repair
	car.take_damage(20.0)
	race._show_bricks()
	race._tick_figures(car, 0.02)
	_check(is_inf(car.landing) and absf(car.velocity.y - 6.67) < 0.01 and car.get_node("Runner").idle == "inair_loop", "thrown up, in the air (%.2f)" % car.velocity.y)
	_check(car.on_foot and loose.call(car) == 0 and car.get_node_or_null("Runner") != null, "on foot without bricks")
	race.restart_race()
	race._tick_figures(car, 0.02)
	_check(loose.call(car) == parts and not car.on_foot and car.get_node_or_null("Runner") == null, "whole again after a restart")


# An unarmed driver steers for a pickup ahead of him, an armed one does not.
func _aim(race) -> void:
	race.set_physics_process(false)
	var player: Dictionary = race.players[1]
	var car: Node3D = player.vehicle
	var at: Vector3 = car.global_position - car.global_basis.z * 20.0
	player.ai.wanted = Vector3.INF
	player.ai.pickups = [at + car.global_basis.x * 2.0, at + car.global_basis.x * 20.0, car.global_position + car.global_basis.z * 10.0]
	player.ai._aim_at_pickup(car, car.global_position)
	var right: float = player.ai.lane_target
	_check(player.ai.wanted == player.ai.pickups[0], "goes for the pickup ahead")
	player.ai.pickups = [at - car.global_basis.x * 2.0]
	player.ai._aim_at_pickup(car, car.global_position)
	_check(player.ai.wanted == Vector3.INF, "lets go of a taken one")
	player.ai._aim_at_pickup(car, car.global_position)
	_check(player.ai.lane_target > right, "each side has its lane: %.2f %.2f" % [right, player.ai.lane_target])
	_react(player.ai, car)
	_crash(car, race.players[0].vehicle)
	_catch_up(race)
	race.weapons.give(1, 3)
	_check(race.weapons.pickups_for(1).is_empty() and race.weapons.pickups_for(0).size() > 10, "only without a weapon")


# Half a lap between first and last: 0.9 and 1.3, less than that in between;
# nothing with the option off or in time attack (0x40E640).
func _catch_up(race) -> void:
	var kept: Array = race.players.map(func(p): return p.race._live_progress)
	for p: Dictionary in race.players:
		p.race._live_progress = 0.5
		p.vehicle.catch_up = 1.0
	race.players[0].race._live_progress = 0.9
	race.players[1].race._live_progress = 0.2
	var factors := func() -> Array: return race.players.slice(0, 3).map(func(p): return snappedf(p.vehicle.catch_up, 0.001))
	var settings: Dictionary = race.GraphicsSettings.current()
	settings.catch_up = false
	race._help_catch_up()
	_check(factors.call() == [1.0, 1.0, 1.0], "no help with the option off")
	settings.catch_up = true
	race._race_config.time_attack = true
	race._help_catch_up()
	_check(factors.call() == [1.0, 1.0, 1.0], "nor in time attack")
	race._race_config.erase("time_attack")
	race._help_catch_up()
	_check(str(factors.call()) == "[0.9, 1.3, 1.14]", "who lies behind gets more: %s" % [factors.call()])
	for i: int in range(race.players.size()):
		race.players[i].race._live_progress = kept[i]
		race.players[i].vehicle.catch_up = 1.0


# Two cars meet: what one gives the other takes, half of the speed each; the box
# is cut off at 2 to every side and shrinks the push (0x444A00, 0x4452F0).
func _crash(car, other) -> void:
	var kept: Array = [car.velocity, other.velocity, car.angular_momentum, other.angular_momentum, car.global_position, other.global_position]
	for body in [car, other]:
		body.fit_box([AABB(Vector3(-1, 0, -3), Vector3(2, 1, 6))] as Array[AABB])
	_check(car._car_shape.size == Vector3(2, 1, 4) and is_equal_approx(car.impact_share, 1.0 / sqrt(6.0)), "box of a long car %s %.2f" % [car._car_shape.size, car.impact_share])
	other.global_position = car.global_position + Vector3(0, 0, 4)
	var middle: Vector3 = car.global_position + Vector3(0, 0, 2)
	car.velocity = Vector3(0, 0, 20)
	other.velocity = Vector3.ZERO
	car.angular_momentum = Vector3.ZERO
	other.angular_momentum = Vector3.ZERO
	car._meet(other, middle, Vector3(0, 0, -1))
	_check((car.velocity + other.velocity).is_equal_approx(Vector3(0, 0, 20)) and is_equal_approx(other.velocity.z, 10.0 / sqrt(6.0)), "a bump hands on speed: %s %s" % [car.velocity, other.velocity])
	car.velocity = kept[0]
	other.velocity = kept[1]
	car.angular_momentum = kept[2]
	other.angular_momentum = kept[3]
	car.global_position = kept[4]
	other.global_position = kept[5]


# Overtaking, steering away and the turbo (FUN_00457dd0, FUN_00457ab0, FUN_00458be0).
func _react(ai, car: Node3D) -> void:
	var at: Vector3 = car.global_position
	var ahead: Vector3 = -car.global_basis.z
	var kept: Vector3 = car.velocity
	_check(car.model_radius > 1.6 and car.model_radius < 4.2, "size of the chassis: %.2f" % car.model_radius)
	car.model_radius = 2.0
	ai.pickups = []
	ai.wanted = Vector3.INF
	ai.gate = {}
	ai.obstacles = []
	ai.character_a = 0.0
	car.velocity = ahead * 30.0
	var meet := func(distance: float, speed: float, side: float) -> void:
		ai.lane = 0.0
		ai.lane_target = 0.0
		ai._avoid_left = 0.0
		ai.other_cars = [at + ahead * distance + car.global_basis.x * side]
		ai.other_velocities = [ahead * speed]
		ai.other_sizes = [2.0]
		ai._react(car, at, 30.0, ahead)
	meet.call(5.5, 25.0, 0.0)
	_check(is_equal_approx(absf(ai.lane_target), 0.3) and not ai.nemesis_free and ai._avoid_left <= 0.0, "a slower car: changes side")
	ai.lane = ai.lane_target
	ai.other_cars = [at - ahead * 10.0]
	ai._react(car, at, 30.0, ahead)
	_check(ai.lane_target == 0.0, "nobody on the way: back to the middle")
	meet.call(15.0, 0.0, 0.5)
	_check(ai._avoid_left > 0.0 and ai.nemesis_free and ai._avoid_now.heading.dot(car.global_basis.x) < 0.0, "a standing car: steers away from it, Nemesis free")
	meet.call(15.0, 0.0, 3.0)
	_check(ai._avoid_left <= 0.0 and not ai.nemesis_free and ai.lane_target == 0.0, "a car beside the way is left alone")
	ai.character_a = 1.0
	meet.call(15.0, 0.0, 0.0)
	_check(ai._avoid_left <= 0.0, "character a: does not react")
	ai.other_cars = [at - car.global_basis.x * 5.0]
	_check(ai._beside(car, at, true) and not ai._beside(car, at, false), "a car on the left blocks the left lane")
	ai.other_cars = []
	ai.other_velocities = []
	car.turbo_tank = 1.0
	ai.quiet = 0.4
	ai._react(car, at, 30.0, ahead)
	_check(not ai.boosting, "no turbo out of a bend")
	ai.quiet = 2.0
	ai._react(car, at, 30.0, ahead)
	_check(ai.boosting, "turbo on a long straight")
	ai.quiet = 0.5
	ai._react(car, at, 30.0, ahead)
	_check(not ai.boosting, "and off again")
	# A boss on foot: away from things, towards a gate he would miss.
	var right: Vector3 = car.global_basis.x
	ai._avoid_left = 0.0
	ai.obstacles = [{"position": at + ahead * 15.0 + right * 0.5, "weapon": false, "size": 2.0}]
	ai._react_on_foot(car, at, 8.0, ahead)
	_check(ai._avoid_left > 0.0 and ai._avoid_now.heading.dot(right) < 0.0 and ai._avoid_now.raw == 4, "boss: steers away from a thing")
	ai._avoid_left = 0.0
	ai._react_on_foot(car, at, 4.0, ahead)
	_check(ai._avoid_left <= 0.0, "boss: not when slow")
	ai.obstacles = []
	ai.gate = {"position": at + ahead * 15.0 + right * 8.0, "normal": ahead, "radius": 2.0}
	ai._react_on_foot(car, at, 30.0, ahead)
	_check(ai._avoid_left > 0.0 and is_equal_approx(ai._avoid_now.heading.dot(right), sin(PI / 4.0)) and ai._avoid_now.raw == 0, "boss: turns to a gate he would miss")
	ai.gate = {}
	car.turbo_tank = 0.0
	car.velocity = kept


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	create_timer(240.0, true, false, true).timeout.connect(func(): print("RIVALS FAILED: timeout"); quit(1))
	var texts = Assets.new()
	texts.load_strings("ger")
	var looks := {}
	var cars := {}
	for world: int in range(5):
		for track: int in range(1, 5 if world == 0 else 6):
			for slot: int in range(8):
				for adventure: bool in [false, true]:
					var rival: Dictionary = Rivals.of(world, track, slot, adventure)
					looks[rival.look] = rival.text
					cars[rival.car] = true
	_check(Rivals.of(0, 1, 1, false) == {"look": "CASSIOPEIA", "text": "NPC_NM_CASS", "car": "BEACH BUGGY"}, "first opponent on Sandy Bay")
	_check(Rivals.of(0, 3, 1, true) == {"look": "FIREMAN", "text": "NPC_NM_FIRE", "car": "FIRE TRUCK"}, "fireman's challenge")
	_check(Rivals.of(2, 5, 1, true).car == "BUGATTI" and Rivals.of(4, 5, 1, true).look == "ROCKET RACER", "driving bosses")
	_check(Rivals.opponents(0, 2, 1, true) == 1 and Rivals.opponents(3, 5, 1, true) == 1 and Rivals.opponents(3, 2, 1, true) == 7 and Rivals.laps(4, 4) == 4, "duels and laps")
	for look: String in looks:
		_check(look in ["SPARKY", "bluemech"] or not texts.text(looks[look]).is_empty(), "name of " + look)
	for car_name: String in cars:
		var car: Node3D = OriginalCar.build_named(car_name)
		_check(car != null, "car " + car_name)
		if car == null:
			continue
		var wheels: Array = car.find_children("Wheel*", "Node3D", true, false).filter(func(w): return str(w.name).length() == 6)
		_check(wheels.size() == (0 if NO_WHEELS.has(car_name) else 4), "%s: %d wheels" % [car_name, wheels.size()])
		_check(wheels.is_empty() or (wheels[0].position.z < wheels[3].position.z and wheels[0].position.x * wheels[1].position.x < 0.0), "%s: front wheels first" % car_name)
		_check(PlayerFigure.seat(car).is_finite(), "%s: seat" % car_name)
		car.free()
	for look: String in looks:
		var actor = PlayerFigure.FilmActor.new()
		root.add_child(actor)
		_check(actor.build(look, look, "drive_centre") and actor.problems.is_empty(), "figure %s: %s" % [look, actor.problems])
		_check(actor.player.has_animation("drive_left") or look in ["theberg", "bluemech"], "%s can lean" % look)
		actor.free()
	# The boss of Arctic runs, Xalax starts four cars with drivers, Rocket Racer
	# brings his own values.
	for config: Dictionary in [{"humans": 1, "ai": 1, "laps": 1, "track": 5, "world": "arctic", "foyer": true},
			{"humans": 1, "ai": 1, "laps": 1, "track": 5, "world": "mars", "foyer": true},
			{"humans": 1, "ai": 3, "laps": 1, "track": 1, "world": "carcraze", "foyer": true},
			{"humans": 1, "ai": 1, "laps": 1, "track": 5, "world": "carcraze", "foyer": true}]:
		root.set_meta(&"lr2_race_config", config)
		var race = load("res://gameplay/world_track_race.tscn").instantiate()
		race.change_scenes = false
		root.add_child(race)
		while not race.ready_for_race and race.startup_error.is_empty():
			await process_frame
		# The original start takes longer than the 3 s this once counted on.
		for _i: int in range(240 + int(race.race_countdown_seconds * 60.0)):
			await physics_frame
		_check(race.ready_for_race and race.original_cars == race.players.size(), "%s starts %s" % [config.world, race.startup_error])
		for player: Dictionary in race.players.slice(1):
			var figure = player.vehicle.get_node_or_null("Boss" if config.world in ["arctic", "mars"] else "Driver")
			_check(figure != null and figure.problems.is_empty() and figure.is_visible_in_tree(), "%s: figure of %s" % [config.world, player.name])
			if config.world == "arctic":
				_check(player.name == "Der Eisberg" and player.vehicle.velocity.length() > 3.0 and figure.player.current_animation == "run_loop", "the Berg runs: %s %s" % [player.name, figure.player.current_animation])
				_check(race.sounds.played.count("FOOTSTEP/GRASS07") >= 2, "his steps sound")
			if config.world == "mars":
				var fastest: float = 0.0
				for _i: int in range(300):
					await physics_frame
					fastest = maxf(fastest, player.vehicle.velocity.length())
				_check(fastest > 20.0 and fastest < 60.0 and figure.player.current_animation == "superrun_loop", "the Mech runs: %.1f %s" % [fastest, figure.player.current_animation])
				var body: Node3D = player.vehicle
				_check(absf(body.distance_to_body(body.to_global(Vector3(0, 7, 9.0))) - 2.011) < 0.02 and absf(body.distance_to_body(body.to_global(Vector3(0, 0, 9.0))) - 3.059) < 0.02, "the Mech is as big as he looks") # to the ball, to the lower edge of the box
				_check(race.sounds.played.has("MARS/BLUEMECH/FOOT") and race.sounds.played.has("MARS/BLUEMECH/PRESSURE"), "his steps sound")
		if config.track == 5:
			var boss: Node3D = race.players[1].vehicle
			var own: Array = [boss.grip_bonus, boss.source_parameters.car_scalar_218]
			_check(own[0] == 1.0 and is_equal_approx(own[1], 1.2) and boss.impact_factor < 1.0 if config.world == "carcraze" else own[0] == 0.0, "%s: own values of the boss %s" % [config.world, own])
		if config.world == "arctic":
			_bricks(race)
		if config.track == 1:
			_aim(race)
		race.queue_free()
		await process_frame
	print("RIVALS_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
