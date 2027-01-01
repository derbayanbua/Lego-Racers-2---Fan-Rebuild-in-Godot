# Sandy Bay's own bonus game (FUN_00498770): a taxi. Waiting passengers
# ("pickup0" ..) and their goals ("target0" ..) stand in the world data. Close
# to a passenger the action button (0x4989FA) lets them board and name their goal;
# at the goal they get out. The clock stands still meanwhile.
# Rebuild: [A] the car waits for the length of the original pickup / dropoff
# film (their $length) instead of cutting to its camera, and "fire" is the
# action button as in world_talk.gd. The original would throw a passenger out when another racing car touches the taxi (0x444C98 -> 0x499410), but none
# drives in this game.
extends "res://gameplay/bonus_game.gd"

const FilmActor = preload("res://gameplay/story/film_actor.gd")
const REACH_SQUARED: float = 250.0
const PlayerFigure = preload("res://shared/player_figure.gd")
const BESIDE_DRIVER := Vector3(1.2, 0.0, 0.0) # FUN_00498FE0, seen from the driver
const GOAL_OFFSET := Vector3(0.5, -0.2, -1.5)
const BOARD_SECONDS: float = 5.0          # $length of BONUS PICKUPn
const LEAVE_SECONDS: float = 3.0          # $length of BONUS DROPOFFn
const GOAL_TEXT_SECONDS: float = 7.5
const THANKS_SECONDS: float = 4.0
const PASSENGERS := ["FISHERMAN", "LIGHTHOUSE_KEEPER", "GENERIC_MALE1", "WORKMAN1", "PROF_VOLTAGE", "COASTGUARD", "GENERIC_FEMALE1"] # 0x534760

var bubble := preload("res://gameplay/speech_bubble.gd").new()
var goals: Array = []       # Transform3D per passenger
var riding: int = -1
var _seat := Vector3.INF     # driver seat of the car + BESIDE_DRIVER
var _note_left: float = 0.0
var _hint: String = ""
var _hold: float = 0.0      # car waits, clock stands
var _leaving: bool = false
var _was_down: bool = true


func setup(world_id: String, variant: int = 0, _layers = null) -> Dictionary:
	name = "BonusGame"
	add_child(bubble)
	target = int(RULES[world_id][variant][0])
	time_left = float(RULES[world_id][variant][1])
	if not _texts.load_strings():
		_texts.load_strings("bri")
	var data = LH.load_objects(str(WorldCache.resolve_world_objects_bundle().get("root", "")) + "objects.json")
	if not data is Dictionary:
		return {"ok": false, "error": "Weltobjekte nicht lesbar"}
	var figures := {}
	for f: Dictionary in data.minifigs:
		figures[str(f.name)] = f
	var places := {}
	for p: Dictionary in data.placements:
		places[str(p.name)] = p
	while figures.has("pickup%d" % goals.size()) and places.has("target%d" % goals.size()):
		var i: int = goals.size()
		var figure: Dictionary = figures["pickup%d" % i]
		var actor = FilmActor.new()
		add_child(actor)
		if not actor.build(str(figure.name), str(FilmActor.KINDS.get(int(figure.kind_u32_34), "")), "CB_IDLE"):
			push_warning("Fahrgast %d ohne Figur" % i)
		actor.global_transform = _facing(figure)
		goals.append(_facing(places["target%d" % i]))
		pickups.append({"position": actor.global_position, "node": actor, "taken": false})
	return {"ok": goals.size() >= target, "count": goals.size(), "error": "" if goals.size() >= target else "zu wenig Fahrgaeste"}


static func _facing(entry: Dictionary) -> Transform3D:
	return Transform3D(Basis.looking_at(Vector3(entry.forward[0], entry.forward[1], entry.forward[2]),
		Vector3(entry.up[0], entry.up[1], entry.up[2])), Vector3(entry.position[0], entry.position[1], entry.position[2]))


func tick(delta: float, car: Node3D) -> void:
	bubble.show_over(Vector3.INF, delta)
	if not _seat.is_finite():
		_seat = PlayerFigure.seat(car)
		_seat = (_seat if _seat.is_finite() else PlayerFigure.SEAT_LIFT) + BESIDE_DRIVER
	var asked: bool = action_down and not _was_down
	_was_down = action_down
	for p: Dictionary in pickups:
		p.node.advance(delta)
	if riding >= 0 and not _leaving:
		pickups[riding].node.global_transform = car.global_transform.translated_local(_seat)
	_hint = ""
	_note_left -= delta
	if _note_left <= 0.0:
		note = ""
	if _hold > 0.0:
		_hold -= delta
		car.simulation_enabled = _hold <= 0.0
		if _hold <= 0.0 and _leaving:
			_leaving = false
			riding = -1
			collected += 1
			if collected >= target:
				_end(true)
		return
	if not _clock(delta):
		return
	if riding >= 0:
		if car.global_position.distance_squared_to(goals[riding].origin) < REACH_SQUARED:
			_leaving = true
			pickups[riding].node.idle = "cb_idle"
			pickups[riding].node.animate("CB_IDLE", 0.0, 1.0)
			pickups[riding].node.global_transform = goals[riding].translated_local(GOAL_OFFSET)
			_say("NPC_TAXI_TX", THANKS_SECONDS)
			_hold = LEAVE_SECONDS
		return
	var close: int = -1
	var nearest: float = REACH_SQUARED
	for i: int in range(pickups.size()):
		var away: float = car.global_position.distance_squared_to(pickups[i].position)
		if not pickups[i].taken and away < nearest:
			nearest = away
			close = i
	if close >= 0 and not asked and _note_left <= 0.0:
		_hint = _texts.text("TALK")
	if close >= 0: # 0x499450
		bubble.show_over(pickups[close].position, 0.0)
	if close >= 0 and asked:
		bubble.show_over(Vector3.INF, 0.0)
		riding = close
		pickups[riding].taken = true
		pickups[riding].node.idle = "drive_centre"
		pickups[riding].node.animate("DRIVE_CENTRE", 0.0, 1.0)
		_say("NPC_TAXI%d" % riding, GOAL_TEXT_SECONDS)
		_hold = BOARD_SECONDS


func hint() -> String:
	return _hint


func hud_text() -> String:
	return super.hud_text() + ("" if _hint == "" else "\n" + _hint)


func _say(key: String, seconds: float) -> void:
	speaker = PASSENGERS[riding]
	note = _texts.text(key).replace("XXX", preload("res://shared/player_settings.gd").of(0).name)
	_note_left = seconds


# Passengers waiting, or the goal of the one on board (blinking on the map).
func marks() -> Array:
	if riding >= 0:
		return [goals[riding].origin]
	return pickups.filter(func(p): return not p.taken).map(func(p): return p.position)
