# A race over the network, one per race scene (gameplay/splitscreen_race.gd "lan").
# The host drives everything and tells the state after every tick; the others send
# their keys and show what they are told, DELAY behind the newest state, so that
# late packets do not shake the picture.
extends RefCounted

const PlayerSettings = preload("res://shared/player_settings.gd")
const CustomCars = preload("res://progression/custom_cars.gd")

const DELAY: float = 2.0 / 60.0
const LATE: float = 0.25 # further off the clock jumps
const TELEPORT: float = 10.0 # further in one step = put back on the track
const CAR: int = 39 # numbers per car, see car_row(

var session: Node
var race: Node
var me: int = 0
var host: bool = true
var running: bool = false # everybody has loaded
var turn: int = 0 # counts restarts, older states are dropped
var inputs: Array = [] # per player {packed, fire, look}
var _time: float = 0.0
var _states: Array = [] # [time, cars, races, weapons, battle, objects], oldest first
var _clock: float = -1.0


# Names, figures and cars of everybody go where the race looks for them.
func setup(to: Node, over: Node, config: Dictionary) -> void:
	race = to
	session = over
	me = session.me
	host = session.hosting
	session.race = self
	var players: Array = config.lan
	var settings: Array = []
	for i: int in range(players.size()):
		inputs.append({"packed": 0, "fire": false, "look": false})
		var one: Dictionary = PlayerSettings.own(0) if i == me else PlayerSettings.defaults(i)
		if i != me:
			one.name = str(players[i].name)
			one.figure = players[i].figure
		settings.append(one)
	PlayerSettings.lan = settings
	CustomCars.lan = players.map(func(p: Dictionary) -> Dictionary: return p.car)


func close() -> void:
	PlayerSettings.lan = []
	CustomCars.lan = []
	if is_instance_valid(session) and session.race == self:
		session.race = null


# This computer has built the race.
func say_loaded() -> void:
	if host:
		session.members[0].loaded = true
	else:
		session.tell(["loaded"])


# Host: true once everybody who is still there has loaded.
func ready_to_go() -> bool:
	if not running:
		for i: int in range(session.members.size()):
			if session.members[i].id != 0 and not session.members[i].get("loaded", false):
				return false
		running = true
		for i: int in range(session.members.size()):
			if session.members[i].id == 0:
				left(i)
		session.be_patient(session.RACING_MS)
	return true


func hear(index: int, message: Array) -> void:
	if host:
		match message[0]:
			"input":
				if message.size() == 4 and message[1] is int and message[2] is bool and message[3] is bool:
					inputs[index] = {"packed": message[1] & 0xffffff, "fire": message[2], "look": message[3]}
			"reset":
				if running and race.ready_for_race and not race.players[index].finished:
					race.reset_player(index)
		return
	match message[0]:
		"state":
			if message.size() == 8 and message[1] is int and message[1] == turn and _fits(message):
				if race.replay.time >= 0.0: # watching the replay, only the newest counts afterwards
					_states.clear()
				if _states.is_empty() or message[2] > _states.back()[0]:
					_states.append(message.slice(2))
		"echo":
			if message.size() == 3 and message[1] is int and message[1] == turn and message[2] is Array and race.ready_for_race and race.weapons != null and race.replay.time < 0.0:
				race.weapons.hear(message[2])
		"restart":
			if message.size() == 2 and message[1] is int and race.ready_for_race:
				restarted(message[1])


func _fits(message: Array) -> bool:
	return message[2] is float and message[3] is PackedFloat32Array and message[4] is Array and message[5] is Dictionary and message[6] is Array \
		and message[7] is Array and message[3].size() == race.players.size() * CAR and message[4].size() == race.players.size()


# Keys of a player at another computer (or of one whose menu is open).
func pressed(index: int, action: String) -> bool:
	return inputs[index].fire if action == "fire" else inputs[index].look if action == "drop" else false


func say_reset() -> void:
	session.tell(["reset"])


func failed(message: String) -> void:
	session.failed(message)


# --------------------------------------------------------------------- host

# Somebody is gone: the computer drives on; without a line (battle) the car is out.
func left(index: int) -> void:
	if not host or index >= race.players.size():
		return
	var player: Dictionary = race.players[index]
	inputs[index] = {"packed": 0, "fire": false, "look": false}
	player.gone = true
	if race.hud_kind() == "battle" or player.has("viewport"):
		return
	player.asked_driver = true
	if player.ai == null:
		player.ai = race._autopilot()
	player.human = player.ai == null


func say_restart() -> void:
	turn += 1
	_time = 0.0
	for i: int in range(inputs.size()):
		inputs[i] = {"packed": 0, "fire": false, "look": false}
	session.tell(["restart", turn])


func send_state(delta: float) -> void:
	_time += delta
	var cars := PackedFloat32Array()
	var races: Array = []
	for player: Dictionary in race.players:
		cars.append_array(car_row(player.vehicle))
		races.append([player.race.to_row(), player.finished, player.finish_time, player.place, player.human])
	var battle: Array = []
	if race.battle != null:
		battle = [race.battle.state, race.battle.time, race.battle.out, race.battle.places, race.battle.bars, race._battle_banner]
	session.tell(["state", turn, _time, cars, races, race.weapons.to_row() if race.weapons != null else {}, battle,
		race.mobiles.to_row() if race.mobiles != null else []], false)
	if race.weapons != null and not race.weapons.echo.is_empty():
		session.tell(["echo", turn, race.weapons.echo])
		race.weapons.echo = []


static func car_row(v: Node) -> PackedFloat32Array:
	var p: Vector3 = v.global_position
	var q: Quaternion = v.global_basis.get_rotation_quaternion()
	var s: Vector3 = v.velocity
	return PackedFloat32Array([p.x, p.y, p.z, q.x, q.y, q.z, q.w, s.x, s.y, s.z, v.wheel_angle, v.health, v.turbo_strength, v.turbo_tank,
		(2.0 if is_inf(v.landing) else 1.0) if v.on_foot else 0.0, v.wheel_lengths[0], v.wheel_lengths[1], v.wheel_lengths[2], v.wheel_lengths[3],
		v.wheel_slip[0], v.wheel_slip[1], v.wheel_slip[2], v.wheel_slip[3], v.wheel_speeds[0], v.wheel_speeds[1], v.wheel_speeds[2], v.wheel_speeds[3],
		v.shake_left, v.shake_strength, v.shake_normal.x, v.shake_normal.y, v.shake_normal.z, v.shield_left, v.nose_left, v.run_blend, v.run_rate,
		v.run_turn, v.wall_blend, float(v.wheel_contacts)])


# ------------------------------------------------------------------- the others

func restarted(number: int) -> void:
	turn = number
	_states.clear()
	_clock = -1.0
	race.restart_race()
	for player: Dictionary in race.players:
		player.vehicle.simulation_enabled = false


func say_input(packed: int, fire: bool, look: bool) -> void:
	session.tell(["input", packed, fire, look], false)


# Puts the race where the host had it; false while there is nothing to show.
func show(delta: float) -> bool:
	if _states.is_empty():
		return false
	if not running:
		running = true
		session.be_patient(session.RACING_MS)
	var newest: float = _states.back()[0]
	_clock += delta
	var off: float = newest - DELAY - _clock
	_clock = newest - DELAY if absf(off) > LATE else minf(_clock + off * 0.1, newest)
	while _states.size() > 1 and _states[1][0] <= _clock:
		_states.pop_front()
	var from: Array = _states[0]
	var to: Array = _states[1] if _states.size() > 1 else from
	var part: float = clampf((_clock - from[0]) / maxf(to[0] - from[0], 0.0001), 0.0, 1.0)
	for i: int in range(race.players.size()):
		var player: Dictionary = race.players[i]
		put_car(player.vehicle, from[1], to[1], i * CAR, part)
		var row: Array = from[2][i]
		player.race.from_row(row[0])
		player.finished = row[1]
		player.finish_time = row[2]
		player.place = row[3]
		player.human = row[4]
	if race.weapons != null:
		race.weapons.follow(from[3], delta)
	if race.battle != null and from[4].size() == 6:
		race.battle.state = from[4][0]
		race.battle.time = from[4][1]
		race.battle.out = from[4][2]
		race.battle.places = from[4][3]
		race.battle.bars = from[4][4]
		race._battle_banner = from[4][5]
	if race.mobiles != null:
		race.mobiles.follow(from[5])
	return true


static func put_car(v: Node, a: PackedFloat32Array, b: PackedFloat32Array, at: int, part: float) -> void:
	var from := Vector3(a[at], a[at + 1], a[at + 2])
	var to := Vector3(b[at], b[at + 1], b[at + 2])
	var turned := Quaternion(a[at + 3], a[at + 4], a[at + 5], a[at + 6]).normalized()
	if from.distance_to(to) < TELEPORT:
		from = from.lerp(to, part)
		turned = turned.slerp(Quaternion(b[at + 3], b[at + 4], b[at + 5], b[at + 6]).normalized(), part)
	v.simulation_enabled = false
	v.global_transform = Transform3D(Basis(turned), from)
	v.velocity = Vector3(a[at + 7], a[at + 8], a[at + 9])
	v.wheel_angle = a[at + 10]
	v.health = a[at + 11]
	v.turbo_strength = a[at + 12]
	v.turbo_tank = a[at + 13]
	v.on_foot = a[at + 14] > 0.5
	v.landing = INF if a[at + 14] > 1.5 else 0.0
	for w: int in range(4):
		v.wheel_lengths[w] = a[at + 15 + w]
		v.wheel_slip[w] = a[at + 19 + w]
		v.wheel_speeds[w] = a[at + 23 + w]
	v.shake_left = a[at + 27]
	v.shake_strength = a[at + 28]
	v.shake_normal = Vector3(a[at + 29], a[at + 30], a[at + 31])
	v.shield_left = a[at + 32]
	v.nose_left = a[at + 33]
	v.run_blend = a[at + 34]
	v.run_rate = a[at + 35]
	v.run_turn = a[at + 36]
	v.wall_blend = a[at + 37]
	v.wheel_contacts = int(a[at + 38])
	v.feel_ground()
	if v.wall_blend > 0.0: # the view leans with the wall
		v.wall_normal = v.global_basis.y
