# Closed driving line for the REBUILD opponent driver.
#
# Built from an ordered loop of points - either the generated circuit's
# centreline or, on an original track, the source checkpoint positions of the
# main lap in graph order. The points are densified to a regular spacing so the
# driver's look-ahead behaves the same on a 9-gate original track and a
# 160-segment generated one.
#
# On an original track this is the straight line between consecutive source
# gates, NOT the original AI line: the original keeps its own racing lines in
# "AI Supervisor Track %d" world records, which are not decoded yet. Where the
# straight line cuts a corner, the driver's own recovery takes over.
extends RefCounted

var centerline: PackedVector3Array = PackedVector3Array()
var tangents: PackedVector3Array = PackedVector3Array()
var normals: PackedVector3Array = PackedVector3Array()
# 1 where the line hangs over (inside of a loop past the vertical), else 0.
var inverted: PackedByteArray = PackedByteArray()
# The original line points of a world track (cAISection, eight per section):
# {position, direction, width_a, width_b, mark, floor, section, at = index in centerline}.
var source: Array = []
var road_half_width: float = 6.0
var apron_width: float = 6.0
var segments: int = 0
var length: float = 0.0
var _starts: PackedInt32Array = PackedInt32Array()


# points: closed loop, last point connects back to the first.
func build(points: Array, spacing: float, half_width: float, margin: float) -> Dictionary:
	if points.size() < 3:
		return {"ok": false, "error": "a route needs at least three points"}
	if not is_finite(spacing) or spacing <= 0.1:
		return {"ok": false, "error": "route spacing must be finite and above 0.1"}
	road_half_width = half_width
	apron_width = margin
	centerline = PackedVector3Array()
	_starts = PackedInt32Array()
	for index: int in range(points.size()):
		var a: Vector3 = points[index]
		var b: Vector3 = points[(index + 1) % points.size()]
		if not a.is_finite() or not b.is_finite():
			return {"ok": false, "error": "route point %d is not finite" % index}
		var span: float = a.distance_to(b)
		var steps: int = maxi(int(ceil(span / spacing)), 1)
		_starts.append(centerline.size())
		for step: int in range(steps):
			centerline.append(a.lerp(b, float(step) / float(steps)))
	segments = centerline.size()
	tangents = PackedVector3Array()
	normals = PackedVector3Array()
	inverted = PackedByteArray()
	var looping: bool = false
	length = 0.0
	for index: int in range(segments):
		var ahead: Vector3 = centerline[(index + 1) % segments]
		var behind: Vector3 = centerline[(index - 1 + segments) % segments]
		var tangent: Vector3 = ahead - behind
		if tangent.length() < 0.0001:
			return {"ok": false, "error": "degenerate route tangent at %d" % index}
		tangent = tangent.normalized()
		tangents.append(tangent)
		var lateral := Vector3(-tangent.z, 0.0, tangent.x)
		lateral = lateral.normalized() if lateral.length() > 0.0001 else Vector3.RIGHT
		# In a loop the flat heading turns round at the vertical; the car's right
		# side does not, so it is carried along the line there.
		var carried: Vector3 = lateral
		if index > 0 and (looping or absf(tangent.y) > 0.5):
			carried = (normals[-1] - tangent * normals[-1].dot(tangent)).normalized()
			looping = absf(tangent.y) > 0.5 or carried.dot(lateral) < 0.0
		normals.append(carried if looping else lateral)
		inverted.append(1 if looping and carried.dot(lateral) < 0.0 else 0)
		length += centerline[index].distance_to(centerline[(index + 1) % segments])
	return {"ok": true, "error": "", "segments": segments, "length": length}


# Builds the line from the AI supervisor's sections in driving order.
func build_source(sections: Dictionary, order: Array, spacing: float, half_width: float, margin: float) -> Dictionary:
	source = []
	for section_index: Variant in order:
		var section: Dictionary = sections[int(section_index)]
		for point: Dictionary in section.points:
			source.append({
				"position": Vector3(point.position[0], point.position[1], point.position[2]),
				"direction": Vector3(point.direction[0], point.direction[1], point.direction[2]),
				"width_a": float(point.width_a), "width_b": float(point.width_b),
				"mark": int(point.get("tag_u32", 0)) & 0xffff, "floor": float(section.header_f32_7c),
				"section": int(section_index),
			})
	var built: Dictionary = build(source.map(func(p): return p.position), spacing, half_width, margin)
	if built.ok:
		for i: int in range(source.size()):
			source[i]["at"] = _starts[i]
	return built


# FUN_004b6230: moves on from every point the car has passed, or that is far
# away (squared distance over smaller half width^2 + 40) with the next one nearer.
func advance_source(index: int, position: Vector3) -> int:
	for _step: int in range(100):
		var p: Dictionary = source[index]
		var next: int = (index + 1) % source.size()
		var d: float = position.distance_squared_to(p.position)
		var w: float = minf(p.width_a, p.width_b)
		var skip: bool = d > w * w + 40.0 and position.distance_squared_to(source[next].position) < d
		if not skip and (position - p.position).dot(p.direction) < 0.0:
			break
		index = next
	return index


# FUN_004b6930: nearest point of the whole line.
func nearest_source(position: Vector3) -> int:
	var best: int = 0
	for i: int in range(source.size()):
		if position.distance_squared_to(source[i].position) < position.distance_squared_to(source[best].position):
			best = i
	return best


# The same line point on another line of this track, -1 when it does not go there.
func same_point(p: Dictionary) -> int:
	for i: int in range(source.size()):
		if source[i].section == p.section and source[i].position == p.position:
			return i
	return -1


# FUN_004b67f0: mean direction of this point and the next four.
func source_heading(index: int) -> Vector3:
	var sum: Vector3 = Vector3.ZERO
	for i: int in range(5):
		sum += source[(index + i) % source.size()].direction
	return sum * 0.2


func nearest_index(position: Vector3, hint: int = -1, window: int = 24) -> int:
	var best: int = 0
	var best_distance: float = INF
	if hint < 0 or hint >= segments:
		for index: int in range(segments):
			var distance: float = position.distance_squared_to(centerline[index])
			if distance < best_distance:
				best_distance = distance
				best = index
		return best
	for offset: int in range(-window, window + 1):
		var index: int = (hint + offset + segments) % segments
		var distance: float = position.distance_squared_to(centerline[index])
		if distance < best_distance:
			best_distance = distance
			best = index
	return best


func index_ahead(index: int, distance: float) -> int:
	var travelled: float = 0.0
	var current: int = index
	var guard: int = 0
	while travelled < distance and guard < segments:
		var next: int = (current + 1) % segments
		travelled += centerline[current].distance_to(centerline[next])
		current = next
		guard += 1
	return current


# The last point up to `index` where a car can be put down (not on a loop wall).
func drivable_index(index: int) -> int:
	for _step: int in range(segments):
		if absf(tangents[index].y) < 0.5 and inverted[index] == 0:
			return index
		index = (index - 1 + segments) % segments
	return index
