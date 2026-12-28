# Splitscreen league (mode 2, menu 0x1a), own notes §2.
# Original: a list of up to 10 races (world, track 1..5, laps); the league
# counts race WINS, not points: player 1's wins are counted, player 2's are
# races run minus player 1's wins (a race an AI wins counts for player 2).
# "Current Score" while races remain, "Final Score" after the last; no tie
# rule and no winner text. Random Track only draws unlocked worlds.
extends RefCounted

const MAX_RACES: int = 10

var races: Array = []   # [{world, track, laps}]
var index: int = 0      # next race (+0x1a70)
var wins_p1: int = 0    # +0x1a74
var wins: Array = []    # by participant, for more than two players (network races)


func add(world: int, track: int, laps: int) -> bool:
	if races.size() >= MAX_RACES:
		return false
	races.append({"world": world, "track": track, "laps": laps})
	return true


func change(at: int, world: int, track: int, laps: int) -> bool:
	if at < 0 or at >= races.size():
		return false
	races[at] = {"world": world, "track": track, "laps": laps}
	return true


func remove(at: int) -> bool:
	if at < 0 or at >= races.size():
		return false
	races.remove_at(at)
	return true


# Random entry among unlocked worlds; track count 4 (Sandy Bay) or 5.
func add_random(unlocked_worlds: Array, rng: RandomNumberGenerator) -> bool:
	if races.size() >= MAX_RACES or unlocked_worlds.is_empty():
		return false
	var world: int = int(unlocked_worlds[rng.randi_range(0, unlocked_worlds.size() - 1)])
	var tracks: int = 4 if world == 0 else 5
	var track: int = rng.randi_range(1, tracks)
	return add(world, track, preload("res://gameplay/rivals.gd").laps(world, track))


func start() -> void:
	index = 0
	wins_p1 = 0
	wins = []


func current() -> Dictionary:
	return races[index] if index < races.size() else {}


# After a race: winner_is_player1 when place 1 is the first participant.
func record(winner_is_player1: bool, winner: int = 0) -> void:
	while wins.size() <= winner:
		wins.append(0)
	wins[winner] += 1
	if winner_is_player1:
		wins_p1 += 1
	index += 1


func wins_p2() -> int:
	return index - wins_p1


func has_next() -> bool:
	return index < races.size()


func wins_of(participant: int) -> int:
	return int(wins[participant]) if participant < wins.size() else 0


# A participant is gone, the others move up.
func drop(participant: int) -> void:
	if participant < wins.size():
		wins.remove_at(participant)


func to_state() -> Dictionary:
	return {"races": races, "index": index, "wins_p1": wins_p1, "wins": wins}


static func from_state(state: Dictionary):
	var made = new()
	for race: Variant in state.get("races", []):
		if race is Dictionary:
			made.add(clampi(int(race.get("world", 0)), 0, 4), clampi(int(race.get("track", 1)), 1, 5), clampi(int(race.get("laps", 1)), 1, 99))
	made.index = clampi(int(state.get("index", 0)), 0, made.races.size())
	made.wins_p1 = int(state.get("wins_p1", 0))
	made.wins = state.get("wins", []).map(func(n): return int(n))
	return made


func score_heading_key() -> String:
	return "CURRSCORE" if has_next() else "FINALSCORE"
