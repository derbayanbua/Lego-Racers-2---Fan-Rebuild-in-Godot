# The speech bubble over somebody the player may talk to: four pictures, ten
# steps each, 3 above the feet (0x47ED20, 0x499450).
extends Sprite3D

const FilmActor = preload("res://gameplay/story/film_actor.gd")
var _pictures: Array = range(1, 5).map(func(n): return FilmActor.texture("GAME DATA/COMMON/TEXTURES/SPEECH_BUBBLE%d.MIP" % n))
var _age: float = 0.0


func _init() -> void:
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	visible = false


# Vector3.INF hides it. [A] edge 2.5 like the other sprites of size 1.
func show_over(feet: Vector3, delta: float) -> void:
	_age += delta
	texture = _pictures[int(_age * 3.0) % 4]
	visible = feet.is_finite() and texture != null
	if visible:
		pixel_size = 2.5 / texture.get_width()
		position = feet + Vector3.UP * 3.0
