# cSplineLinker (step FUN_004d6e60): carries one object along a cSpline. The
# distance grows by speed * delta and wraps at the spline length; the start is
# a percentage of the length; the front follows the path only with the turn
# flag; with the offset flag the object keeps its stored distance to the start.
extends RefCounted

const FilmSpline = preload("res://gameplay/story/film_spline.gd")

var path
var speed: float = 0.0
var distance: float = 0.0
var turns: bool = false
var offset := Vector3.ZERO
var pose: Transform3D


# Object name -> link, for the linkers in active layers. splines: list of
# objects.json, already in Godot axes; homes: object name -> stored transform.
static func read(records: Array, splines: Array, homes: Dictionary, layers) -> Dictionary:
	var by_name := {}
	for s: Dictionary in splines:
		by_name[str(s.name)] = s
	var links := {}
	for r: Dictionary in records:
		if str(r["class"]) != "cSplineLinker" or layers != null and not layers.active(r):
			continue
		var b: PackedByteArray = Marshalls.base64_to_raw(str(r.payload_base64))
		var spline: String = b.slice(52, 76).get_string_from_ascii()
		var object: String = b.slice(76, 100).get_string_from_ascii()
		if not homes.has(object) or not by_name.has(spline):
			continue
		var link = new()
		link.path = FilmSpline.new(by_name[spline])
		link.speed = b.decode_float(100)
		link.turns = b.decode_u32(104) != 0
		link.distance = b.decode_float(124) * 0.01 * link.path.length
		link.pose = homes[object]
		if b.decode_u32(128) != 0:
			link.offset = link.pose.origin - link.path.position_at(0.0)
		links[object] = link
	return links


func step(delta: float) -> Transform3D:
	distance += speed * delta
	if path.length > 0.0:
		distance = fposmod(distance, path.length)
	if turns:
		pose = path.pose(distance)
		if speed < 0.0:
			pose.basis = pose.basis.rotated(pose.basis.y, PI)
	pose.origin = path.position_at(distance) + offset
	return pose