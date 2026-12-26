# League (mode 2) and battle (mode 3) rules, own notes.
extends SceneTree

const League = preload("res://progression/league_state.gd")
const Battle = preload("res://gameplay/battle_manager.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	var l = League.new()
	for i: int in range(12):
		l.add(0, 1 + i % 4, 3)
	_check(l.races.size() == 10, "league holds at most 10 races")
	l.remove(9)
	_check(l.races.size() == 9, "remove track")
	l.start()
	l.record(true)
	l.record(false)
	l.record(true)
	_check(l.wins_p1 == 2 and l.wins_p2() == 1, "wins: P2 = races - P1")
	_check(l.has_next() and l.score_heading_key() == "CURRSCORE", "current score while races remain")
	while l.has_next():
		l.record(false)
	_check(l.score_heading_key() == "FINALSCORE" and l.wins_p2() == 7, "final score after last race")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var r = League.new()
	r.add_random([2], rng)
	_check(r.races[0].world == 2 and r.races[0].track >= 1 and r.races[0].track <= 5, "random only unlocked worlds")
	_check(r.races[0].laps == [2, 3, 3, 3, 2][r.races[0].track - 1] or r.races[0].laps == [3, 2, 2, 2, 2][r.races[0].track - 1], "with the track's own number of laps (0x53EE64)")

	var b = Battle.new()
	b.setup(2)
	_check(b.step(1.0) == "GETREADY" and not b.can_drive(), "grid phase")
	b.step(4.1)
	_check(b.state == 2 and b.can_drive(), "GO after 5 s")
	b.step(1.1)
	_check(b.state == 3, "fight after GO 1 s")
	b.set_bar(1, 5.0)
	b.step(0.1)
	_check(b.places[0] == 1 and b.places[1] == 2, "places by remaining bricks")
	b.set_bar(1, 1.0)
	_check(not b.out[1], "still driving with 1")
	b.set_bar(1, 0.0)
	_check(b.out[1], "destroyed at 0")
	b.step(0.1)
	_check(b.state == 4 and b.outcome_key(0) == "WINNER" and b.outcome_key(1) == "LOSER", "last car wins")
	b.step(5.1)
	_check(b.state == 6, "outcome 5 s then result")
	var c = Battle.new()
	c.setup(3)
	c.state = 3
	c.set_bar(0, 0.0)
	c.set_bar(1, 0.0)
	c.step(0.1)
	_check(c.places[2] == 1 and c.places[1] == 2 and c.places[0] == 3, "later elimination ranks better")
	print("LEAGUE_BATTLE_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
