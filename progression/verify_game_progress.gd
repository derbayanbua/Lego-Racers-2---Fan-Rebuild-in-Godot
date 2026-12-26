# Unlock rules, best times and difficulty bonus (progression/game_progress.gd).
extends SceneTree

const Progress = preload("res://progression/game_progress.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	var p = Progress.new()
	p.path = "res://work/test_progress.json"
	_check(p.unlocked_worlds() == [0], "new game: only Sandy Bay")
	_check(p.track_unlocked(0, 1) and not p.track_unlocked(0, 2) and not p.track_unlocked(0, 5), "Sandy: track 1 only, no track 5")
	p.record_race(0, 1, 2)
	_check(not p.track_done(0, 1), "second place does not count")
	for t: int in range(1, 5):
		p.record_race(0, t, 1)
	_check(p.a_count() == 4 and p.world_unlocked(2) and not p.world_unlocked(3), "A=4,B=4: Dino open, Mars not")
	_check(p.track_unlocked(2, 4) and not p.track_unlocked(2, 5), "Dino 1-4 open, boss closed")
	for i: int in range(4):
		p.add_bonus_item(i % 5, i % 3)
	_check(p.b_count() == 8 and p.world_unlocked(3) and not p.world_unlocked(1), "B=8: Mars open, Arctic needs 9")
	p.add_bonus_item(4, 2)
	_check(p.world_unlocked(1), "B=9: Arctic open")
	_check(p.unlock_order == [0, 2, 3, 1], "worlds noted in the order they opened")
	_check(is_equal_approx(p.difficulty(0, 1), 0.15) and is_equal_approx(p.difficulty(0, 2), 0.3) and is_equal_approx(p.difficulty(3, 1), 0.58) and is_equal_approx(p.difficulty(1, 5), 0.72) and is_equal_approx(p.difficulty(2, 5), 0.24), "opponents get better with every opened world")
	for t: int in range(1, 5):
		p.record_race(2, t, 1)
	_check(p.track_unlocked(2, 5), "boss after all four tracks")
	p.record_race(2, 5, 1)
	_check(p.c_count() == 1 and p.track_done(2, 5), "boss beaten")
	_check(is_equal_approx(p.award_value("power"), 0.2) and p.award_value("grip") == 0.0, "Dino Island's boss gives 0.2 power")
	_check(not p.world_unlocked(4), "Xalax needs 3 bosses")
	_check(p.submit_time(0, 1, "time_attack", 62.5, "A") and not p.submit_time(0, 1, "time_attack", 70.0, "B") and p.submit_time(0, 1, "time_attack", 60.0, "C"), "best times keep the fastest")
	p.update_difficulty(50.0, 55.0, 70.0)
	p.update_difficulty(60.0, 55.0, 70.0)
	_check(is_equal_approx(p.difficulty_bonus, 0.03), "difficulty +0.03 only when faster than the fast mean")
	_check(p.save() == OK, "save")
	var old: Dictionary = p.to_dict()
	old.erase("unlock_order")
	var older = Progress.new()
	older.from_dict(old)
	_check(older.unlock_order == [0, 2, 3, 1] and not old.has("difficulty_bonus"), "files without the order get the usual one; the difficulty is not stored")
	var q = Progress.new()
	q.path = p.path
	_check(q.load_file() and q.to_dict().hash() == p.to_dict().hash() or (q.tracks_done == p.tracks_done and q.c_count() == 1 and q.best_time(0, 1, "time_attack").name == "C"), "load restores the state")
	# Award choice: once per world and variant, counters capped at 10.
	_check(p.take_award(0, 0, "grip") and not p.take_award(0, 0, "grip"), "one award per world and variant")
	_check(p.take_award(0, 1, "power") and is_equal_approx(p.award_value("power"), 0.28) and is_equal_approx(p.award_value("grip"), 0.08), "award value stage x 0.08, + 0.2 for the boss")
	# Backups on "New Game": at most 3, newest first.
	for round: int in range(5):
		p.tracks_done = round + 1
		p.save()
		p.new_game()
	_check(p.backups().size() == 3, "at most three backups")
	_check(p.tracks_done == 0, "new game starts empty")
	_check(p.restore_backup(1) and p.tracks_done == 5, "backup 1 is the newest overwritten progress")
	# Since 22.11.2026 a restore keeps the current progress as backup 1 (load
	# menu must never lose a game): backups are now 0 / 5 / 4, current 5.
	var kept = Progress.new()
	kept.path = p.backup_path(1)
	_check(kept.load_file() and kept.tracks_done == 0, "restore keeps the replaced progress as backup 1")
	_check(p.restore_backup(3) and p.tracks_done == 4, "backup 3 is the oldest kept")
	for f: String in p.backups():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.path))
	print("GAME_PROGRESS_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
