# The symbol wheel behind the main menus (0x4123E0, 0x412770, 0x412CA0): the
# menu's symbols stand on a tilted circle, the chosen one turns to the front and
# swells every 0.6 s. Places and sizes in parts of a 640 x 480 picture.
extends Control

const Overlay = preload("res://ui/race_menu_overlay.gd")
const MIDDLE := Vector2(0.425, 0.554)
const SIZE := Vector2(0.684, 0.703)
const RING := Vector2(0.4455, 0.5371) # middle of the circle of the symbols
const RADIUS: float = 0.35
const SYMBOL := Vector2(0.125, 0.167)
const SPEED: float = 1.5 * PI
const FADE: float = 0.5 # from one set of symbols to the next
const PULSE: float = 0.3
const SHADOW := Vector2(0.015, 0.04)

var disc: Texture2D
var _sets: Array = [[], []] # symbols now, symbols before
var _turns: Array = [0.0, 0.0]
var _chosen: int = 0
var _fade: float = 0.0
var _beat: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


# The symbols of a menu and the chosen one; without symbols the wheel goes away.
func set_symbols(symbols: Array, chosen: int) -> void:
	if symbols != _sets[0]:
		_sets = [symbols.duplicate(), _sets[0]]
		_turns = [_slot(chosen, symbols.size()), _turns[0]]
		_fade = FADE
		_beat = 0.0
	_chosen = chosen


static func _slot(index: int, count: int) -> float:
	return TAU * index / maxi(count, 1)


# Place and size of a symbol, `angle` away from the front.
static func place(angle: float) -> Array:
	var flat: float = -20.0 / 29.0 * cos(angle)
	var at: Vector2 = RING + Vector2(0.766 * flat + 0.6428 * sin(angle), -0.6428 * flat + 0.766 * sin(angle)) * RADIUS
	return [at, 1.0 + cos(angle) * (1.5 if cos(angle) > 0.0 else 0.5)]


func _process(delta: float) -> void:
	_fade = maxf(_fade - delta, 0.0)
	var way: float = angle_difference(_turns[0], _slot(_chosen, _sets[0].size()))
	if absf(way) > maxf(SPEED * delta, 0.01):
		_turns[0] += signf(way) * SPEED * delta
		_beat = 0.0
	else:
		_turns[0] += way
		_beat = fmod(_beat + delta, 2.0 * PULSE)
	queue_redraw()


func _draw() -> void:
	var fresh: float = 1.0 - _fade / FADE
	var there: Array = [0.0 if _sets[0].is_empty() else 1.0, 0.0 if _sets[1].is_empty() else 1.0]
	_picture(disc, MIDDLE, SIZE, lerpf(there[1], there[0], fresh))
	for which: int in [1, 0]:
		var clear: float = fresh if which == 0 else 1.0 - fresh
		var count: int = _sets[which].size()
		var order: Array = range(count)
		order.sort_custom(func(a: int, b: int) -> bool: return cos(_turns[which] - _slot(a, count)) < cos(_turns[which] - _slot(b, count)))
		for i: int in order:
			var where: Array = place(_turns[which] - _slot(i, count))
			var swell: float = 1.0
			if which == 0 and i == _chosen:
				swell += 0.1 * (1.0 - absf(_beat / PULSE - 1.0))
			_picture(_sets[which][i], where[0], SYMBOL * float(where[1]) * swell, clear)


func _picture(texture: Texture2D, middle: Vector2, part: Vector2, clear: float) -> void:
	if texture == null or clear <= 0.0:
		return
	var unit: Vector2 = Overlay.unit(size)
	var to := Rect2(Vector2(size.x * 0.5, 0.0) + (middle - Vector2(0.5, 0.0) - part * 0.5) * unit, part * unit)
	draw_texture_rect(texture, Rect2(to.position + SHADOW * to.size, to.size), false, Color(0, 0, 0, 0.5 * clear))
	draw_texture_rect(texture, to, false, Color(1, 1, 1, clear))