extends RefCounted
var checks: int = 0
var failures: Array[String] = []
func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		push_error(label)
func run(preview: Node) -> Dictionary:
	var overlay: Control = preview.source_map_overlay
	_check(overlay.report.get("ok",false) and overlay.report.markers.size() == 3,"original map marker calibration loads in productive HUD")
	var saved: Transform3D = preview.vehicle.global_transform
	var previous := Vector2.INF
	for marker: Dictionary in overlay.report.get("markers",[]):
		preview.vehicle.global_position = marker.source_position
		preview._process(0.0)
		_check(overlay.visible and overlay.projection.get("ok",false),"productive frame maps vehicle point")
		var point: Vector2 = overlay.projection.get("normalized_position",Vector2.INF)
		_check(point.is_finite() and point.x >= 0 and point.x <= 1 and point.y >= 0 and point.y <= 1,"productive marker stays inside clamped source map")
		_check(previous == Vector2.INF or point.distance_to(previous) > 0.1,"vehicle movement changes actual HUD point")
		previous = point
	preview.vehicle.global_transform = saved
	preview._process(0.0)
	_check(overlay.projection.get("ok",false),"HUD resumes actual vehicle position")
	return {"checks":checks,"failures":failures}
