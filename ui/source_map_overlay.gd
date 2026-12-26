extends Control
# [D] Diagnostic rectangle and dot; no original map sprite/aspect/layout claim.
const SourceMap = preload("res://worlds/sandy_track2_map.gd")
var source_map: RefCounted
var report: Dictionary = {}
var projection: Dictionary = {}
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -250.0
	offset_right = -24.0
	offset_top = 80.0
	offset_bottom = 250.0
	source_map = SourceMap.new()
	report = source_map.load_map()
	hide()
func update_source_point(point: Vector3, enabled: bool) -> Dictionary:
	visible = enabled and report.get("ok",false)
	if visible:
		projection = source_map.project_source_point(point)
		queue_redraw()
	return projection
func _draw() -> void:
	if not report.get("ok",false): return
	draw_rect(Rect2(Vector2.ZERO,size),Color(0.04,0.06,0.08,0.9))
	draw_rect(Rect2(Vector2(8,28),size-Vector2(16,36)),Color(0.6,0.7,0.8),false)
	draw_string(ThemeDB.fallback_font,Vector2(8,18),"Quellkarte / Diagnose",HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color.WHITE)
	if projection.get("ok",false):
		var normalized: Vector2 = projection.normalized_position
		draw_circle(Vector2(8,28)+normalized*(size-Vector2(16,36)),4.0,Color(1.0,0.8,0.2))
