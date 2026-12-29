# Battle in the Sandy arena: Battle Pos spawns, weapon hits cost bricks,
# the last car driving wins, result heading "End of battle".
extends SceneTree

var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	root.set_meta(&"lr2_race_config", {"humans": 2, "ai": 0, "laps": 1, "track": 2, "battle": true})
	var race = load("res://gameplay/original_track_race.tscn").instantiate()
	root.add_child(race)
	for i in range(30):
		await physics_frame
	_check(race.ready_for_race and race.is_battle(), "battle race built")
	_check(race.players.size() == 2 and race.players.all(func(p): return p.human), "two human players")
	var d: float = race.players[0].spawn.origin.distance_to(race.players[1].spawn.origin)
	_check(d > 1.0, "two different Battle Pos places")
	var waited: int = 0
	while race.players[0].race.snapshot().phase != "racing" and waited < 1200:
		await physics_frame
		waited += 1
	await physics_frame
	_check(waited > 260 and waited < 310, "5 s on the grid")
	_check(race.battle != null and race.battle.state == 2 and race._battle_banner == "GO", "GO!! for a second")
	for i in range(65):
		await physics_frame
	_check(race.battle.state == 3 and race._battle_banner.is_empty(), "fight running after the countdown")
	# Corkscrew 7.47 bricks per hit: two hits from 15 leave 0.06, a third destroys.
	var car = race.players[1].vehicle
	for i in range(3):
		_check(car.weapon_hit(4, 255.0) > 7.0, "hit %d counts" % (i + 1))
		_check(i == 2 or not car.on_foot, "still driving after hit %d" % (i + 1))
		car.hit_guard = 0.0
	await physics_frame
	await physics_frame
	_check(race.battle.out[1] and race.battle.state >= 4, "player 2 destroyed, outcome shown")
	_check(race.battle.outcome_key(0) == "WINNER" and race.battle.outcome_key(1) == "LOSER", "winner and loser")
	_check(car.on_foot and not car.is_race_frozen() and car.get_node_or_null("Runner") != null, "the driver goes on without his car")
	_check(race._result_heading() == "END_OF_BTLE", "result heading End of battle")
	for i in range(int(6.0 * 60)):
		await physics_frame
	_check(race._everyone_home(), "battle over after the 5 s outcome")
	_check(car.landing <= 0.0 and car.is_on_floor(), "back on his feet")
	print("BATTLE_RACE_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
