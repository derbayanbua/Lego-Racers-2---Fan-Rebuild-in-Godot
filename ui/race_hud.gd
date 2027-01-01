# The original race display of one view. Places and sizes are the original's own
# tables GAME DATA/HUD/POSITIONS/HUD POSITIONS (full screen) and .. SPLITH (view
# of half the height), as parts of the picture; the pieces of the picture sheet
# are cut as in 0x4342A0, the rules come from 0x42F3F0..0x432E80.
# Rebuild: on pictures wider than 4:3 every part keeps its size and stands at
# the same distance from the nearer edge. [A] colour order of the own map dot
# (red), north up on the bonus map, the weapon icon swells round its middle.
extends Control

const Assets = preload("res://ui/original_menu_assets.gd")
const OriginalFont = preload("res://ui/original_font.gd")
const Types = preload("res://gameplay/weapons/weapon_types.gd")
const SHEET: String = "GAME DATA/HUD/HUD GRAPHICS 1.MIP"
const WEAPON_ICONS := ["NO WEAPON", "NEMESIS", "SHOCKWAVE", "BLOODHOUND", "CORKSCREW", "SLIZER DISC", "THUNDERBALL", "STEALTH"]
const MAPS := ["SANDY", "ARCTIC", "ADVENTURE", "MARS", "CARCRAZE"]
const BONUS_ICONS := [["PEOPLE FULL", "PEOPLE GREY"], ["BALLOON", "BALLOON_GREY"], ["BARREL", "BARREL0"], ["POWER CRYSTALS FULL", "POWER CRYSTALS GREY"], ["POWER CRYSTALS FULL", "POWER CRYSTALS GREY"]]
# Pieces of the sheet: left, top, width, height.
const WHEEL := Rect2(0.5, 0.5, 69, 73)
const WHEEL_GREY := Rect2(70.5, 0.5, 69, 73)
const SHIELD := Rect2(0.5, 77.5, 71, 71)
const SHIELD_GREY := Rect2(72.5, 76.5, 71, 71)
const ENGINE := Rect2(0.5, 149.5, 74, 75)
const ENGINE_GREY := Rect2(76.5, 149.5, 74, 74)
const BRICK_GREY := Rect2(151.5, 0.5, 48, 51)
const BRICKS := [Rect2(204.5, 1.5, 48, 51), Rect2(148.5, 53.5, 48, 51), Rect2(202.5, 54.5, 48, 51), Rect2(147.5, 108.5, 48, 51), Rect2(205.5, 106.5, 48, 51)]
const TARGET := Rect2(167.5, 172.5, 80, 73)
const DOT := Rect2(27.5, 237.5, 10, 10)
# Digit -> file number, left, width (parts of its width), top, height (of its height).
const DIGITS := [[3, 133.0, 110.0], [1, 4.5, 55.0], [1, 66.5, 55.0], [1, 124.5, 55.0], [1, 184.5, 55.0], [2, 8.5, 57.0], [2, 70.5, 55.0], [2, 129.5, 55.0], [2, 190.5, 55.0], [3, 11.0, 110.0]]
const FULL := {
	"wheel": Rect2(0.1924, 0.1184, 0.0635, 0.0860), "shield": Rect2(0.0205, 0.1184, 0.0605, 0.0820), "engine": Rect2(0.1055, 0.1184, 0.0645, 0.0846),
	"rage": Rect2(0.0205, 0.0338, 0.2354, 0.0638), "brick": Rect2(0.0205, 0.22, 0.0625, 0.0833), "weapon": Rect2(0.02, 0.82, 0.125, 0.1667),
	"map": Rect2(0.875, 0.90, 0.1563, 0.1302), "dot": Vector2(0.0098, 0.0130), "target": Vector2(0.079, 0.096),
	"speed": Rect2(0.70, 0.04, 0.2514, 0.0931), "place": Rect2(0.74, 0.25, 0.1558, 0.1731), "battle_place": Vector2(0.74, 0.24),
	"race_text": Vector2(0.60, 0.17), "race": Vector2(0.80, 0.17), "lap_text": Vector2(0.60, 0.135), "lap": Vector2(0.80, 0.135),
	"best_text": Vector2(0.60, 0.205), "best": Vector2(0.80, 0.205), "suffix": Vector2(0.86, 0.33), "suffix_scale": 2.0, "battle_suffix": Vector2(0.83, 0.25),
	"record_text": Vector2(0.60, 0.25), "record": Vector2(0.80, 0.25), "mph": Vector2(0.87, 0.095),
	"bricks_scale": 0.85, "targeting": Vector2(0.02, 0.8), "over": Vector2(0.5, 0.09), "came": Vector2(0.5, 0.15),
	"final_text": Vector2(0.25, 0.30), "final": Vector2(0.25, 0.35), "laps_text": Vector2(0.75, 0.30), "laps": Vector2(0.75, 0.35)}
const SPLIT := {
	"rage": Rect2(0.0205, 0.0338, 0.2354, 0.1276), "weapon": Rect2(0.02, 0.6533, 0.125, 0.3334), "map": Rect2(0.875, 0.7698, 0.1563, 0.2604),
	"dot": Vector2(0.0098, 0.0260), "target": Vector2(0.079, 0.192), "speed": Rect2(0.70, 0.03, 0.2514, 0.1862), "place": Rect2(0.74, 0.42, 0.1110, 0.247),
	"race_text": Vector2(0.65, 0.26), "race": Vector2(0.80, 0.26), "lap_text": Vector2(0.65, 0.20), "lap": Vector2(0.80, 0.20),
	"best_text": Vector2(0.65, 0.32), "best": Vector2(0.80, 0.32), "suffix": Vector2(0.83, 0.44), "suffix_scale": 1.5, "record_text": Vector2(0.65, 0.21),
	"record": Vector2(0.80, 0.21), "mph": Vector2(0.87, 0.13), "bricks_scale": 0.6, "targeting": Vector2(0.02, 0.6),
	"over": Vector2(0.5, 0.03), "came": Vector2(0.5, 0.14), "final_text": Vector2(0.25, 0.22), "final": Vector2(0.25, 0.31), "laps_text": Vector2(0.75, 0.22), "laps": Vector2(0.75, 0.31)}
const FONT_SCALE: float = 0.30 # SCALEFontNormal, of the strip's pixels on 640 x 480
const TIMERS_SCALE: float = 0.85
const MPH: float = 2.23741
const FADE_IN: float = 1.0
const HURRY: float = 0.3 # step of the waiting ring once the shot is away
const OVER: int = 8 # the ring: 0..5 its pictures, 6 the empty one, 7 fades out
const CHANGING: float = 0.7 # strength while pictures change

var race = null
var index: int = 0
var age: float = 0.0 # since the start signal
var icon: String = "NO WEAPON" # shown weapon picture
var speed: int = 0
var gauge: float = 1.0
var progress = null # stored adventure
var _progress_age: float = INF
var corners: Array = [] # three corners of the track map, see map_place(
static var _assets = null
var _speed_age: float = 1.0
var _spin_age: float = 0.0
var _spin_step: float = 0.1
var _spins: int = 0
var _turning: bool = false # until the held weapon stands still
var _held: int = 0
var _fired: int = 0
var _shot: int = 0 # weapon of the last shot
var _ring: int = OVER # next step of the waiting ring
var _ring_left: float = 0.0
var _ring_step: float = 0.0
var _pulse: float = 0.0 # length of one swelling
var _pulse_age: float = 0.0
var _pulses: int = 0 # since the last step
var _fade: float = 1.0 # strength of the shown and of the last picture
var _old_icon: String = ""
var _old_fade: float = 0.0
var _swell: float = 1.0
var _shape: Dictionary = FULL
var _h: float = 480.0
var _w: float = 640.0


func setup(owner_race: Node, player_index: int) -> void:
	race = owner_race
	index = player_index
	name = "RaceHud"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if _assets == null:
		_assets = Assets.new()
		if not _assets.load_strings():
			_assets.load_strings("bri")


# Asked every step: looked up once.
static var _found: int = -1

static func available() -> bool:
	if _found < 0:
		_found = int(Assets.new().texture(SHEET) != null)
	return _found == 1


static func text_of(key: String) -> String:
	return _assets.text(key)


func reload_progress() -> void:
	progress = preload("res://progression/game_progress.gd").new()
	progress.load_file()


# ------------------------------------------------------------------ state

func _process(delta: float) -> void:
	if race == null or not race.ready_for_race or index >= race.players.size():
		return
	step(delta)
	queue_redraw()


func step(delta: float) -> void:
	var player: Dictionary = race.players[index]
	var phase: String = player.race.snapshot().phase
	age = 0.0 if phase == "countdown" else age + delta
	modulate.a = clampf(age / FADE_IN, 0.0, 1.0)
	_progress_age += delta
	if _progress_age > 1.0 and race.has_method("_is_adventure") and (race._is_adventure() or race.is_explore()):
		_progress_age = 0.0
		reload_progress()
	# A new figure at most every 0.15 s (0x430FB9).
	_speed_age += delta
	if _speed_age > 0.15:
		_speed_age = 0.0
		speed = 0 if player.vehicle.on_foot else int(player.vehicle.velocity.length() * MPH)
	# The bricks follow the damage by one gauge per second.
	gauge = move_toward(gauge, clampf(player.vehicle.health / player.vehicle.health_max, 0.0, 1.0) if is_finite(player.vehicle.health_max) else 1.0, delta)
	if race.weapons != null and index < race.weapons.states.size():
		_step_icon(delta, race.weapons.states[index])


# 0x432310: the pictures turn until the weapon is ready, first every 0.1 s,
# after ten of them slower and slower, each with a tick; after the shot the ring
# runs six steps over the time the weapon is charged and swells by a tenth.
func _step_icon(delta: float, state: Dictionary) -> void:
	var held: int = int(state.held)
	if int(state.fired) != _fired:
		_fired = int(state.fired)
		if _fired > 0 and _held > 0:
			_shot = _held
			_ring = 0
			_ring_left = 0.0
			_ring_step = maxf(race.weapons.charge_seconds(_held), 0.3) / 6.0
			var count: float = roundf(_ring_step / 0.6)
			_pulse = _ring_step / count if count > 0.0 else 0.0
			_pulse_age = 0.0
	if held != _held:
		_held = held
		_turning = held > 0
		_spins = 0
		_spin_step = 0.1
		_spin_age = 100.0
	if _ring < OVER:
		_step_ring(delta)
		return
	_fade = 1.0
	_old_fade = 0.0
	if not _turning:
		icon = WEAPON_ICONS[held]
		return
	if _spins > 10:
		_spin_step = minf(_spin_step + 0.1 * delta, 0.3)
	if _spin_age > _spin_step:
		var ready: bool = float(state.ready) <= 0.0
		if ready and icon == WEAPON_ICONS[held]:
			_turning = false
			return
		_spin_age = 0.0
		_spins += 1
		var others: Array = WEAPON_ICONS.slice(1).filter(func(k: String) -> bool: return k != icon)
		_change(WEAPON_ICONS[held] if ready else others[randi() % others.size()])
		if race.get("sounds") != null:
			race.sounds.announce("FRONT END/POWRSPIN")
	_fade = CHANGING * _spin_age / _spin_step
	_old_fade = CHANGING - _fade
	_spin_age += delta


func _step_ring(delta: float) -> void:
	var round_over: bool = _pulse_age > _pulse
	if _ring == 7 and round_over: # 0.2 s to full strength
		_old_fade = 0.0
		_swell = 1.0
		_fade += (1.0 - CHANGING) * 5.0 * delta
		if _fade >= 1.0:
			_ring = OVER
		return
	if round_over:
		_pulse_age = 0.0
		_pulses += 1
		if not race.weapons.effects.any(func(e: Dictionary) -> bool: return e.owner == index and e.type == _shot and e.get("held", true)):
			_ring_left = 0.0
			_ring_step = HURRY
			_pulse = 2.0 * HURRY
	if _ring_left <= 0.0 and _ring < 7:
		_change("TIMER %02d" % (_ring + 1) if _ring < 6 else "NO WEAPON")
		_ring_left = _ring_step
		_ring += 1
		_pulses = 0
	var part: float = clampf(_pulse_age / _pulse, 0.0, 1.0) if _pulse > 0.0 else 1.0
	_swell = 1.0 + 0.1 * (1.0 - absf(2.0 * part - 1.0))
	_fade = CHANGING * (part if _pulses == 0 else 1.0)
	_old_fade = CHANGING - _fade
	_ring_left -= delta
	_pulse_age += delta


func _change(picture: String) -> void:
	_old_icon = icon
	icon = picture


# ------------------------------------------------------------------ places

func _measure() -> void:
	_shape = SPLIT if size.x > size.y * 2.2 else FULL
	var wide: float = 8.0 / 3.0 if _shape == SPLIT else 4.0 / 3.0
	_h = minf(size.y, size.x / wide)
	_w = _h * wide


func _get_shape(key: String) -> Variant:
	return _shape.get(key, FULL[key])


# Place in the table -> pixel, measured from the nearer edge.
func at(p: Vector2) -> Vector2:
	return Vector2(p.x * _w if p.x < 0.5 else size.x - (1.0 - p.x) * _w, p.y * _h if p.y < 0.5 else size.y - (1.0 - p.y) * _h)


func middle(p: Vector2) -> Vector2:
	return Vector2(size.x * 0.5 + (p.x - 0.5) * _w, p.y * size.y)


func extent(part: Vector2) -> Vector2:
	return part * Vector2(_w, _h)


func _box(key: String) -> Rect2:
	var r: Rect2 = _get_shape(key)
	return Rect2(at(r.position), extent(r.size))


func font_size(part: float) -> int:
	return maxi(int(round(OriginalFont.EM * FONT_SCALE * part * _h * (2.0 if _shape == SPLIT else 1.0) / 480.0)), 1)


func write(text: String, place: Vector2, part: float, centred: bool = false) -> float:
	var font: Font = OriginalFont.font()
	var px: int = font_size(part)
	var wide: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	draw_string(font, place + Vector2(-wide * 0.5 if centred else 0.0, font.get_ascent(px)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	return wide


func _piece(piece: Rect2, box: Rect2, colour: Color = Color.WHITE) -> void:
	draw_texture_rect_region(_assets.texture(SHEET), box, piece, colour)


func _picture(path: String, box: Rect2, colour: Color = Color.WHITE) -> void:
	var texture: Texture2D = _assets.texture("GAME DATA/HUD/%s.MIP" % path)
	if texture != null:
		draw_texture_rect(texture, box, false, colour)


func _digit(n: int, box: Rect2) -> void:
	var texture: Texture2D = _assets.texture("GAME DATA/FONTS/NUMBERS%d.MIP" % DIGITS[n][0])
	if texture != null:
		var whole: Vector2 = texture.get_size() / 256.0
		var top: float = 214.0 if n == 5 else 222.0 # upper edge from below
		draw_texture_rect_region(texture, box, Rect2(Vector2(DIGITS[n][1], 256.0 - top) * whole, Vector2(DIGITS[n][2], top - 26.0) * whole))


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if race == null or not race.ready_for_race or index >= race.players.size() or modulate.a <= 0.0:
		return
	_measure()
	var player: Dictionary = race.players[index]
	var state: Dictionary = player.race.snapshot()
	var kind: String = race.hud_kind()
	if state.phase == "finished" and kind == "race":
		if not race._result_shown or race._view_count() > 1: # [A] one view: the result menu lies on it and says it too
			_draw_result(player, state)
		return
	_draw_speed()
	if kind == "time":
		_draw_record()
	else:
		_draw_gauge()
	if kind != "time" and progress != null:
		_draw_adventure()
	match kind:
		"race", "time":
			_draw_times(state)
			_draw_place()
			_draw_map()
		"battle":
			_draw_place()
			_draw_map()
		"bonus":
			_draw_bonus()
	if race.weapons != null and kind != "time" and kind != "bonus":
		var box: Rect2 = _box("weapon")
		box = Rect2(box.get_center() - box.size * _swell * 0.5, box.size * _swell)
		if _old_fade > 0.0:
			_picture("WEAPON ICON TARGAS/" + _old_icon, box, Color(1, 1, 1, _old_fade))
		_picture("WEAPON ICON TARGAS/" + icon, box, Color(1, 1, 1, _fade))
		_draw_marks(player)


func _draw_speed() -> void:
	var box: Rect2 = _box("speed")
	var one := Vector2(box.size.x / 3.0, box.size.y)
	for i: int in range(3):
		_digit(speed / int(pow(10, 2 - i)) % 10, Rect2(box.position + Vector2(one.x * i, 0), one))
	write(text_of("HUD_MPH"), at(_get_shape("mph")), 0.9)


# Five bricks; a half used one is coloured from its left edge on.
func _draw_gauge() -> void:
	var box: Rect2 = _box("rage")
	var one := Vector2(box.size.x * 0.2, box.size.y)
	for i: int in range(5):
		var part: float = clampf(gauge * 5.0 - i, 0.0, 1.0)
		var place := Rect2(box.position + Vector2(one.x * i, 0), one)
		var cut := Vector2(part, 1.0)
		if part > 0.0:
			_piece(Rect2(BRICKS[i].position, BRICKS[i].size * cut), Rect2(place.position, one * cut))
		if part < 1.0:
			_piece(Rect2(BRICK_GREY.position + Vector2(BRICK_GREY.size.x * part, 0), BRICK_GREY.size * Vector2(1.0 - part, 1.0)),
				Rect2(place.position + Vector2(one.x * part, 0), one * Vector2(1.0 - part, 1.0)))


func _draw_adventure() -> void:
	for entry: Array in [["wheel", "grip", WHEEL, WHEEL_GREY], ["shield", "shield", SHIELD, SHIELD_GREY], ["engine", "power", ENGINE, ENGINE_GREY]]:
		var box: Rect2 = _box(entry[0])
		var count: int = int(progress.awards.get(entry[1], 0))
		_piece(entry[2] if progress.award_value(entry[1]) > 0.0 else entry[3], box)
		write(str(count), box.position + extent(Vector2(0.05, 0.05)), 1.0)
	var brick: Rect2 = _box("brick")
	_picture("PAUSE MENU SYSTEM/PA GOLD BRICK ICON", brick)
	write("%d/%d" % [progress.b_count(), 35], brick.position + extent(Vector2(0.05, 0.05)), _get_shape("bricks_scale"))


# [A] Words longer than the English ones start further left, so that they end
# before their time.
func _draw_times(state: Dictionary) -> void:
	var laps: Array = state.lap_times_seconds
	var elapsed: float = float(state.elapsed_seconds)
	var started: float = laps.reduce(func(sum: float, t: float) -> float: return sum + t, 0.0)
	var lap: int = mini(int(state.completed_laps) + 1, race.race_laps)
	var count: String = " %d" % lap if race.hud_kind() == "time" else " %d/%d" % [lap, race.race_laps]
	var rows: Array = [["race", text_of("HUD_RACE"), elapsed], ["lap", text_of("HUD_LAP") + count, elapsed - started], ["best", text_of("HUD_BEST"), laps.min() if not laps.is_empty() else 0.0]]
	var longest: float = rows.map(func(row): return OriginalFont.font().get_string_size(row[1], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size(TIMERS_SCALE)).x).max()
	for row: Array in rows:
		var place: Vector2 = at(_get_shape(row[0] + "_text"))
		var time: Vector2 = at(_get_shape(row[0]))
		write(row[1], Vector2(minf(place.x, time.x - longest - 0.01 * _w), place.y), TIMERS_SCALE)
		write(race._format_time(row[2]), time, TIMERS_SCALE)


static func suffix(place: int) -> String:
	return text_of(["HUD_TH", "HUD_ST", "HUD_ND", "HUD_RD"][place] if place < 4 else "HUD_TH")


func _draw_place() -> void:
	if race.hud_kind() == "time":
		return
	var battle: bool = race.hud_kind() == "battle"
	var place: int = clampi(race.place_of(index), 1, 9)
	var box: Rect2 = _box("place")
	if battle:
		box.position = at(FULL.battle_place)
	_digit(place, box)
	write(suffix(place), at(FULL.battle_suffix if battle else _get_shape("suffix")), _get_shape("suffix_scale"))


func _draw_record() -> void:
	if float(race.get("new_record_left") if race.get("new_record_left") != null else 0.0) > 0.0:
		write(text_of("NEW_RECORD"), middle(Vector2(0.5, 0.28)), 2.6, true)
	var best: Dictionary = race.hud_record()
	if best.is_empty():
		return
	write(str(best.name), at(_get_shape("record_text")), TIMERS_SCALE)
	write(race._format_time(float(best.time)), at(_get_shape("record")), TIMERS_SCALE)


# 0x42D1C0/0x42D5F0: three markers of the world are the corners of the picture
# (1 upper left, 2 lower left, 3 lower right); 0..1 from the upper left.
static func map_place(three: Array, p: Vector3) -> Vector2:
	var across: Vector2 = three[2] - three[1]
	var down: Vector2 = three[1] - three[0]
	var diagonal: Vector2 = three[2] - three[0]
	var from: Vector2 = Vector2(p.x, p.z) - three[0]
	var turn: Vector2 = diagonal.normalized()
	var ahead: float = from.dot(turn) / diagonal.length()
	var aside: float = turn.cross(from) / diagonal.length()
	# The diagonal lies at (wide, high) in the picture.
	var sides := Vector2(across.length(), down.length())
	return Vector2(ahead * sides.x - aside * sides.y, ahead * sides.y + aside * sides.x).clamp(Vector2.ZERO, sides) / sides


func _draw_map() -> void:
	if corners.is_empty():
		corners = race.map_corners()
		if corners.is_empty():
			return
	var r: Rect2 = _get_shape("map")
	var room: Vector2 = extent(r.size)
	var sides := Vector2((corners[2] - corners[1]).length(), (corners[1] - corners[0]).length())
	var real: Vector2 = sides * minf(room.x / sides.x, room.y / sides.y)
	var centre: Vector2 = at(Vector2(0.85, 0.8) if race.hud_kind() == "battle" else r.position)
	var box := Rect2(centre - real * 0.5, real)
	_picture("MAPS/%s%d" % [MAPS[race._world_number()], race.track_number], box, Color(1, 1, 1, 0.5))
	for player: Dictionary in race.players:
		if int(player.index) != index:
			_dot(box, player, Color.WHITE)
	if race.get("ghost") != null and race.ghost.visible:
		_dot(box, {"vehicle": race.ghost}, Color.WHITE)
	_dot(box, race.players[index], Color.RED)


func _dot(box: Rect2, player: Dictionary, colour: Color) -> void:
	var spot: Vector2 = extent(_get_shape("dot"))
	_piece(DOT, Rect2(box.position + map_place(corners, player.vehicle.global_position) * box.size - spot * 0.5, spot), colour)


# 0x497D20.
func _draw_bonus() -> void:
	var bonus = race.bonus
	if bonus == null:
		return
	write(text_of("HUD_LEFT"), at(Vector2(0.685, 0.16)), 0.85)
	write(race._format_time(bonus.time_left), at(Vector2(0.83, 0.16)), 0.85)
	var icons: Array = BONUS_ICONS[race._world_number()]
	_picture("BONUS GAMES/PC/" + icons[0], Rect2(at(Vector2(0.05, 0.83)), extent(Vector2(0.08, 0.08))))
	write("%d/%d" % [bonus.collected, bonus.target], at(Vector2(0.05, 0.95)), 0.9)
	if bonus.end_key() != "":
		write(text_of(bonus.end_key()), middle(Vector2(0.5, 0.5)), 1.5, true) # [A] as big as at the end of a race
	if race._world_number() != 0:
		for i: int in range(bonus.MAX_CARRIED):
			_picture("BONUS GAMES/PC/" + icons[0 if i < bonus.carried.size() else 1], Rect2(at(Vector2(0.0205 + 0.05 * i, 0.12)), extent(Vector2(0.05, 0.05))))
	var box := Rect2(at(Vector2(0.78, 0.71)), extent(Vector2(0.20, 0.27)))
	_picture("BONUS GAMES/MAP", box)
	for p: Dictionary in bonus.pickups:
		if not p.taken:
			_sign("PICKUP", box, p.position)
	for p: Vector3 in bonus.marks():
		_sign("TARGET", box, p)
	var car: Node3D = race.players[index].vehicle
	var arrow: Texture2D = _assets.texture("GAME DATA/HUD/BONUS GAMES/ARROW.MIP")
	if arrow != null: # points down in the picture
		draw_set_transform(_on_bonus_map(box, car.global_position), atan2(-car.global_basis.z.z, -car.global_basis.z.x) - PI * 0.5)
		draw_texture_rect(arrow, Rect2(-extent(Vector2(0.02, 0.027)) * 0.5, extent(Vector2(0.02, 0.027))), false)
		draw_set_transform(Vector2.ZERO)


func _on_bonus_map(box: Rect2, p: Vector3) -> Vector2:
	var land: AABB = race.terrain_bounds
	return box.position + box.size * (Vector2.ONE * 0.05 + 0.8 * Vector2((p.x - land.position.x) / land.size.x, (p.z - land.position.z) / land.size.z))


func _sign(picture: String, box: Rect2, p: Vector3) -> void:
	var spot: Vector2 = extent(Vector2(0.02, 0.027))
	_picture("BONUS GAMES/" + picture, Rect2(_on_bonus_map(box, p) - spot * 0.5, spot))


# Bloodhound's target (0x432AE0) and, while hidden, what the others hold
# (0x4328D0).
func _draw_marks(player: Dictionary) -> void:
	var state: Dictionary = race.weapons.states[index]
	var camera: Camera3D = player.camera
	if int(state.held) == Types.BLOODHOUND and float(state.ready) <= 0.0:
		var target: int = int(state.target)
		if target >= 0:
			var place: int = race.place_of(target)
			write("%s: %d%s" % [text_of("TARGETING"), place, suffix(place)], at(_get_shape("targeting")), 0.75)
			var car: Vector3 = race.players[target].vehicle.global_position
			if not camera.is_position_behind(car):
				var spot: Vector2 = extent(_get_shape("target"))
				_piece(TARGET, Rect2(camera.unproject_position(car) - spot * 0.5, spot))
	if race.weapons.hides(index):
		for other: Dictionary in race.players:
			var theirs: Dictionary = race.weapons.states[other.index]
			var there: Vector3 = other.vehicle.global_position
			if int(other.index) == index or int(theirs.held) == 0 or float(theirs.ready) > 0.0 or camera.is_position_behind(there):
				continue
			var near: float = 20.0 / clampf(camera.global_position.distance_to(there), 10.0, 200.0)
			var spot: Vector2 = extent(_get_shape("weapon").size) * near
			_picture("WEAPON ICON TARGAS/" + WEAPON_ICONS[int(theirs.held)], Rect2(camera.unproject_position(there) - Vector2(0, 0.1 * near * _h) - spot * 0.5, spot), Color(1, 1, 1, 0.5))


# 0x42F620. Two and more players see the order instead of their laps.
func _draw_result(player: Dictionary, state: Dictionary) -> void:
	var place: int = int(player.place)
	var last: bool = place >= race.players.size() and place > 1
	write(text_of("HUD_EOR4" if last or place > 3 else "HUD_EOR%d" % maxi(place, 1)), middle(_get_shape("over")), 1.5, true)
	if place in range(1, 9):
		write(text_of("HUD_CAME%d" % place), middle(_get_shape("came")), 1.0, true)
	var line: float = 0.04 * (2.0 if _shape == SPLIT else 1.0)
	if race._human_indices().size() > 1:
		var order: Array = race.standings()
		for i: int in range(order.size()):
			var other: Dictionary = race.players[order[i]]
			var y := Vector2(0, line * i)
			write("%d. %s" % [i + 1, other.name], middle(_get_shape("final_text") + y), 0.8, true)
			if float(other.finish_time) > 0.0:
				write(race._format_time(float(other.finish_time)), middle(_get_shape("laps_text") + y), 0.8, true)
		return
	write(text_of("HUD_RACETIM"), middle(_get_shape("final_text")), 1.0, true)
	write(race._format_time(float(player.finish_time)), middle(_get_shape("final")), 1.0, true)
	write(text_of("HUD_TIMES"), middle(_get_shape("laps_text")), 1.0, true)
	for i: int in range(mini(state.lap_times_seconds.size(), 9)):
		write(race._format_time(float(state.lap_times_seconds[i])), middle(_get_shape("laps") + Vector2(0, 0.055 * i)), 0.8, true)
