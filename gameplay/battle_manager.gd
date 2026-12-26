# Battle (mode 3) manager, own notes §3, values only.
# States: 0 setup ("Get Ready!"), 1 grid 5.0 s, 2 "GO!!" 1.0 s, 3 fight until
# one car is left, 4 "Winner!" / "Loser!" 5.0 s, 6 wait for a button -> result
# menu 0x29 "End of battle". No clock, no hit count, no respawn.
# Placement every step: cars still driving sort by remaining brick share
# (stand / maximum, 0..1); eliminated cars keep a frozen value starting at
# -1000 and rising by 100 per elimination, so the later one ranks better.
# Weapon draw in the arena: fixed weights (mode 3), see weapon_manager.
extends RefCounted

const GRID_SECONDS: float = 5.0   # 0x52F438
const GO_SECONDS: float = 1.0     # 0x52F43C
const OUTCOME_SECONDS: float = 5.0 # 0x52F430
const FROZEN_START: float = -1000.0
const FROZEN_STEP: float = 100.0  # 0x52F4A0
# Brick bar of the car body (fahrphysik FUN_004409A0): maximum 15, reserve
# limit 3; a hit first removes the part above 3, then the rest; at 0 the car
# is destroyed.
const BAR_MAX: float = 15.0
# Weapon weights in mode 3 (FUN_004906f0): types 1..7.
const WEAPON_WEIGHTS := {1: 20, 2: 0, 3: 0, 4: 25, 5: 30, 6: 15, 7: 10}

var state: int = 0
var time: float = 0.0
var count: int = 0
var bars: Array = []      # current stand per car
var out: Array = []       # eliminated flag
var sort_value: Array = []
var places: Array = []
var _next_frozen: float = FROZEN_START


func setup(cars: int) -> void:
	count = cars
	bars = []
	out = []
	sort_value = []
	places = []
	for i: int in range(cars):
		bars.append(BAR_MAX)
		out.append(false)
		sort_value.append(100.0)
		places.append(1)
	_next_frozen = FROZEN_START
	state = 1
	time = 0.0


# The bar is the car's own stock of bricks (vehicles/reference_vehicle_body.gd).
func set_bar(car: int, bricks: float) -> void:
	if out[car]:
		return
	bars[car] = bricks
	if bricks <= 0.0:
		_eliminate(car)


func _eliminate(car: int) -> void:
	out[car] = true
	sort_value[car] = _next_frozen
	_next_frozen += FROZEN_STEP


func driving() -> int:
	return out.count(false)


func can_drive() -> bool:
	return state == 2 or state == 3


# Advances the state machine; returns the banner text key or "".
func step(delta: float) -> String:
	time += delta
	_update_places()
	match state:
		1:
			if time >= GRID_SECONDS:
				state = 2
				time = 0.0
				return "GO"
			return "GETREADY"
		2:
			if time >= GO_SECONDS:
				state = 3
				time = 0.0
			return "GO"
		3:
			if count > 1 and driving() <= 1:
				state = 4
				time = 0.0
		4:
			if time >= OUTCOME_SECONDS:
				state = 6
	return ""


func _update_places() -> void:
	for i: int in range(count):
		if not out[i]:
			sort_value[i] = bars[i] / BAR_MAX
	var order: Array = range(count)
	order.sort_custom(func(a, b): return sort_value[a] > sort_value[b])
	for p: int in range(order.size()):
		places[order[p]] = p + 1


# "WINNER" for the car on place 1 if it still drives, else "LOSER".
func outcome_key(car: int) -> String:
	return "WINNER" if not out[car] and places[car] == 1 else "LOSER"
