# Adventure progress, unlocks, best times and the race-to-race difficulty
# bonus (own notes §6/§7, own notes §3).
#
# Original rules (values only):
#  - track done: bit world*4 + (track-1), worlds 0..4, tracks 1..4;
#    boss beaten per world (Arctic, Dino, Mars; Xalax has its own flag);
#    bonus items: bit world*3 + n (n 0..2).
#  - A = tracks done (max 20), B = A + bonus items (max 35), C = bosses (0..3);
#    world unlocked when A, B and C reach its row: Sandy 0/0/0, Arctic 4/9/0,
#    Dino 4/4/0, Mars 4/8/0, Xalax 4/16/3 (table 0x52f9d0).
#  - tracks: Sandy Bay 1 always, n after n-1 is done, no track 5; other
#    worlds 1..4 at once, 5 (boss) after all four are done.
#  - only a win (place 1) counts.
#  - difficulty bonus: +0.03 / -0.03 after a race (FUN_0040e490), kept until
#    the program ends (it lies outside the saved block, FUN_00428540).
# Rebuild: stored as JSON under user:// (the original 40432-byte GameSave
# layout is not reproduced); best times are kept per world/track/mode.
extends RefCounted

const UNLOCK := [[0, 0, 0], [4, 9, 0], [4, 4, 0], [4, 8, 0], [4, 16, 3]]
const WORLD_NAMES := ["Sandy Bay", "Arctic", "Dino Island", "Mars", "Xalax"]
const BOSS_WORLDS := [1, 2, 3] # Arctic, Dino, Mars; Xalax separate
const DEFAULT_PATH := "user://lr2_progress.json"

var tracks_done: int = 0
var bosses: Dictionary = {}   # world -> true
var xalax_boss: bool = false
var bonus_items: int = 0 # golden bricks found in the worlds, bit world*3 + n
var vortex_bits: int = 0 # bonus games found (original +0x1E08), see enter_vortex
var unlock_order: Array = [0] # worlds in the order they opened
var difficulty_bonus: float:
	get: return Engine.get_meta(&"lr2_difficulty_bonus", 0.0)
	set(value): Engine.set_meta(&"lr2_difficulty_bonus", value)
var player_name: String = "" # entered at "New Game", shown in the load list
var visited: Array = [] # worlds whose foyer film was shown (original +0x1DE8)
var best_times: Dictionary = {} # "world/track/mode" -> {"time": float, "name": String}
var path: String = DEFAULT_PATH


func a_count() -> int:
	var n: int = 0
	for i: int in range(20):
		if tracks_done & (1 << i):
			n += 1
	return n


func b_count() -> int:
	var n: int = a_count()
	for i: int in range(15):
		if bonus_items & (1 << i):
			n += 1
	return n


func c_count() -> int:
	return bosses.size()


func world_unlocked(world: int) -> bool:
	var row: Array = UNLOCK[world]
	return a_count() >= row[0] and b_count() >= row[1] and c_count() >= row[2]


func unlocked_worlds() -> Array:
	return range(5).filter(func(w): return world_unlocked(w))


func track_done(world: int, track: int) -> bool:
	if track == 5:
		return xalax_boss if world == 4 else bosses.has(world)
	return (tracks_done & (1 << (world * 4 + track - 1))) != 0


func track_unlocked(world: int, track: int) -> bool:
	if not world_unlocked(world):
		return false
	if world == 0:
		return track >= 1 and track <= 4 and (track == 1 or track_done(0, track - 1))
	if track >= 1 and track <= 4:
		return true
	if track == 5:
		for t: int in range(1, 5):
			if not track_done(world, t):
				return false
		return true
	return false


# After an adventure race; only place 1 counts.
func record_race(world: int, track: int, place: int) -> void:
	if place != 1:
		return
	if track == 5:
		if world == 4:
			xalax_boss = true
		elif BOSS_WORLDS.has(world):
			bosses[world] = true
	elif track >= 1 and track <= 4:
		tracks_done |= 1 << (world * 4 + track - 1)
	_note_opened(range(5))


func add_bonus_item(world: int, n: int) -> void:
	bonus_items |= 1 << (world * 3 + clampi(n, 0, 2))
	_note_opened(range(5))


func _note_opened(worlds: Array) -> void:
	for world: int in worlds:
		if world_unlocked(world) and not unlock_order.has(world):
			unlock_order.append(world)


# How well the opponents of an adventure race drive (FUN_00411110): it grows
# with the place of the world in the order of opening.
func difficulty(world: int, track: int) -> float:
	return preload("res://gameplay/ai_driver.gd").adventure_g(unlock_order.find(world), track == 1, difficulty_bonus, world == 2 and track == 5)


func has_bonus_item(world: int, n: int) -> bool:
	return (bonus_items & (1 << (world * 3 + n))) != 0


# Bonus game of the vortex at a place (0/1) of a world, 0 = easy, 1 = hard:
# the first place entered is the easy one and stays it (FUN_004112B0).
func vortex_variant(world: int, place: int) -> int:
	var bits: int = vortex_bits >> (world * 3)
	return 0 if (bits & 3) == 0 or ((bits >> 2) & 1) == place else 1


# Bit world*3 + variant = found; bit world*3 + 2 = place of the easy game
# (FUN_004113E0, FUN_0040B160).
func enter_vortex(world: int, place: int) -> int:
	var variant: int = vortex_variant(world, place)
	if variant == 0 and place == 1:
		vortex_bits |= 1 << (world * 3 + 2)
	vortex_bits |= 1 << (world * 3 + variant)
	return variant


# Foyer vortices: place 0 = easy, 1 = hard, there once that game was found.
func vortex_found(world: int, variant: int) -> bool:
	return (vortex_bits & (1 << (world * 3 + variant))) != 0


# Difficulty bonus after a race: player mean time against the AI means.
func update_difficulty(player_mean: float, fast_mean: float, slow_mean: float) -> void:
	if player_mean < fast_mean:
		difficulty_bonus += 0.03
	elif player_mean > slow_mean:
		difficulty_bonus -= 0.03


# Best time for world/track/mode; returns true when it is a new record.
func submit_time(world: int, track: int, mode: String, seconds: float, player_name: String) -> bool:
	var key: String = "%d/%d/%s" % [world, track, mode]
	var old: Dictionary = best_times.get(key, {})
	if not old.is_empty() and float(old.time) <= seconds:
		return false
	best_times[key] = {"time": seconds, "name": player_name}
	return true


func best_time(world: int, track: int, mode: String) -> Dictionary:
	return best_times.get("%d/%d/%s" % [world, track, mode], {})


# Award choice (menu 0x30, own notes pokalwahl): GRIP / SHIELD /
# POWER, each counter 0..10 (FUN_004114f0). Offered only after a WON bonus
# game in the adventure, once per world and variant (Easy/Hard), so at most 10
# awards in the whole game; never after a boss race.
const AWARD_KINDS := ["grip", "shield", "power"]
const AWARD_MAX := 10
var awards: Dictionary = {"grip": 0, "shield": 0, "power": 0}
var awards_taken: int = 0 # bit world*2 + variant


func award_due(world: int, variant: int) -> bool:
	return (awards_taken & (1 << (world * 2 + variant))) == 0


func take_award(world: int, variant: int, kind: String) -> bool:
	if not award_due(world, variant) or not AWARD_KINDS.has(kind):
		return false
	awards_taken |= 1 << (world * 2 + variant)
	awards[kind] = mini(int(awards[kind]) + 1, AWARD_MAX)
	return true


# Value used by the car: stage x 0.08, + 0.2 for the boss of Arctic (grip),
# Mars (shield) or Dino Island (power) (FUN_00410f70).
func award_value(kind: String) -> float:
	return int(awards.get(kind, 0)) * 0.08 + (0.2 if bosses.has({"grip": 1, "shield": 3, "power": 2}[kind]) else 0.0)


func to_dict() -> Dictionary:
	var b: Array = bosses.keys()
	return {"player_name": player_name, "tracks_done": tracks_done, "bosses": b, "xalax_boss": xalax_boss, "bonus_items": bonus_items, "vortex_bits": vortex_bits, "visited": visited,
		"unlock_order": unlock_order, "best_times": best_times, "awards": awards, "awards_taken": awards_taken}


func from_dict(d: Dictionary) -> void:
	player_name = str(d.get("player_name", ""))
	tracks_done = int(d.get("tracks_done", 0))
	bosses = {}
	for w in d.get("bosses", []):
		bosses[int(w)] = true
	xalax_boss = bool(d.get("xalax_boss", false))
	bonus_items = int(d.get("bonus_items", 0))
	vortex_bits = int(d.get("vortex_bits", 0))
	visited = d.get("visited", []).duplicate()
	unlock_order = d.get("unlock_order", [0]).map(func(w): return int(w))
	_note_opened([0, 2, 3, 1, 4]) # older files lack the list: the usual order
	best_times = d.get("best_times", {})
	var a: Dictionary = d.get("awards", {})
	awards = {"grip": int(a.get("grip", 0)), "shield": int(a.get("shield", 0)), "power": int(a.get("power", 0))}
	awards_taken = int(d.get("awards_taken", 0))


func save() -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(to_dict(), "\t"))
	return OK


func load_file() -> bool:
	if not FileAccess.file_exists(path):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not d is Dictionary:
		return false
	from_dict(d)
	return true


# New game (FUN_00411670): everything back to the start.
func reset() -> void:
	from_dict({})
	difficulty_bonus = 0.0


# Rebuild addition (: before "New Game" overwrites a
# stored progress, the old file is kept as a backup; at most 3 backups,
# .bak1 is the newest, the oldest falls out.
const MAX_BACKUPS: int = 3


func backup_path(n: int) -> String:
	return "%s.bak%d" % [path, n]


func backup() -> bool:
	if not FileAccess.file_exists(path):
		return false
	var gp: Callable = func(p: String) -> String: return ProjectSettings.globalize_path(p)
	if FileAccess.file_exists(backup_path(MAX_BACKUPS)):
		DirAccess.remove_absolute(gp.call(backup_path(MAX_BACKUPS)))
	for n: int in range(MAX_BACKUPS - 1, 0, -1):
		if FileAccess.file_exists(backup_path(n)):
			DirAccess.rename_absolute(gp.call(backup_path(n)), gp.call(backup_path(n + 1)))
	return DirAccess.copy_absolute(gp.call(path), gp.call(backup_path(1))) == OK


func backups() -> Array:
	var out: Array = []
	for n: int in range(1, MAX_BACKUPS + 1):
		if FileAccess.file_exists(backup_path(n)):
			out.append(backup_path(n))
	return out


# Restores backup n (1 = newest) as the current progress.
# The current progress is kept as the newest backup first, so a restore never
# loses a game.
func restore_backup(n: int) -> bool:
	if not FileAccess.file_exists(backup_path(n)):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(backup_path(n)))
	if not d is Dictionary:
		return false
	backup()
	from_dict(d)
	return save() == OK


# "New Game" over an existing progress: back it up, then start fresh.
func new_game() -> void:
	backup()
	reset()
	save()
