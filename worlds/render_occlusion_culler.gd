# Terrain occlusion culling for scenery chunks, driven by the original
# precomputed visibility table (world-terrains-v1/<id>/occlusion.json +
# occlusion-visibility.bin, SANDY ISLAND/OCCLUSION DATA).
#
# Data semantics (documented in occlusion.json, FUN_004d5310/FUN_004d4a50):
# per viewpoint p (= level-0 cell y*32+x of the viewer, p = 1024 fallback
# "draw everything") and per level, 2 bits per cell: 0 visible, 1 borderline
# (draw), 2 certainly hidden by terrain, 3 mixed children (draw).
#
# Rebuild usage [assumption, conservative]: a chunk is hidden only when the
# code of its cell is 2 for EVERY active camera AND the chunk's top stays
# below the terrain top of that cell (the table tests lines between upper cell
# corners, so taller objects could still poke out). Outside the grid the
# fallback viewpoint is used, i.e. nothing is hidden.
extends Node3D

var width: int = 0
var height: int = 0
var level_bytes: PackedInt32Array = []
var bytes_per_viewpoint: int = 0
var viewpoints: int = 0
var visibility: PackedByteArray = []
var grids: Array = []           # per level: Array of {centre, half}
var chunks: Array[Dictionary] = []  # {node, level, cell, top}
var enabled: bool = true
var hidden_count: int = 0
var _cameras: Array[Camera3D] = []
var _camera_refresh: float = 0.0
var _last_key: String = ""


static func load_from(dir: String) -> Dictionary:
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("occlusion.json")))
	if not meta is Dictionary:
		return {"ok": false, "error": "occlusion.json fehlt"}
	var bin: PackedByteArray = FileAccess.get_file_as_bytes(dir.path_join(str(meta.get("visibility_file", ""))))
	if bin.size() != int(meta.viewpoints) * int(meta.bytes_per_viewpoint):
		return {"ok": false, "error": "occlusion-visibility.bin passt nicht"}
	return {"ok": true, "meta": meta, "bin": bin}


func setup(loaded: Dictionary) -> bool:
	if not loaded.get("ok", false):
		return false
	var meta: Dictionary = loaded.meta
	width = int(meta.width)
	height = int(meta.height)
	viewpoints = int(meta.viewpoints)
	bytes_per_viewpoint = int(meta.bytes_per_viewpoint)
	level_bytes = PackedInt32Array(meta.level_bytes)
	visibility = loaded.bin
	grids.clear()
	for g: Dictionary in meta.grids:
		var cells: Array = []
		for c: Dictionary in g.cells:
			cells.append({"centre": Vector3(c.centre[0], c.centre[1], c.centre[2]),
				"half": Vector3(c.half_size[0], c.half_size[1], c.half_size[2])})
		grids.append({"level": int(g.level), "width": int(g.width), "height": int(g.height), "cells": cells})
	return true


# Cell of a position (in this node's parent space, Godot axes) on a grid level, or -1.
func cell_at(level: int, godot_pos: Vector3) -> int:
	if level >= grids.size():
		return -1
	# The table is in raw (left-handed) world space; positions here are Godot
	# axes (shared/lh_to_godot.gd), so z goes back to the raw sign.
	var pos := Vector3(godot_pos.x, godot_pos.y, -godot_pos.z)
	var g: Dictionary = grids[level]
	var first: Dictionary = g.cells[0]
	var size: Vector2 = Vector2(first.half.x, first.half.z) * 2.0
	var origin: Vector2 = Vector2(first.centre.x, first.centre.z) - size * 0.5
	var x: int = floori((pos.x - origin.x) / size.x)
	var y: int = floori((pos.z - origin.y) / size.y)
	if x < 0 or y < 0 or x >= int(g.width) or y >= int(g.height):
		return -1
	return y * int(g.width) + x


func viewpoint_for(pos: Vector3) -> int:
	var c: int = cell_at(0, pos)
	return c if c >= 0 else width * height


func code(viewpoint: int, level: int, cell: int) -> int:
	if viewpoint < 0 or viewpoint >= viewpoints or level >= level_bytes.size():
		return 0
	var offset: int = viewpoint * bytes_per_viewpoint
	for l: int in range(level):
		offset += level_bytes[l]
	var b: int = visibility[offset + (cell >> 2)]
	return (b >> ((cell & 3) * 2)) & 3


# Registers a chunk; returns false when its top pokes above the cell terrain
# (such chunks are never culled).
func add_chunk(node: Node3D, level: int, cell: int, top_y: float) -> bool:
	if level >= grids.size() or cell < 0:
		return false
	var c: Dictionary = grids[level].cells[cell]
	var terrain_top: float = c.centre.y + c.half.y
	if top_y > terrain_top:
		return false
	chunks.append({"node": node, "level": level, "cell": cell})
	return true


func update_for_positions(positions: Array) -> int:
	var views: Array[int] = []
	for p: Vector3 in positions:
		var v: int = viewpoint_for(to_local(p) if is_inside_tree() else p)
		if not views.has(v):
			views.append(v)
	var key: String = str(views)
	if key == _last_key:
		return hidden_count
	_last_key = key
	hidden_count = 0
	for ch: Dictionary in chunks:
		var hidden: bool = enabled and not views.is_empty()
		for v: int in views:
			if code(v, ch.level, ch.cell) != 2:
				hidden = false
				break
		(ch.node as Node3D).visible = not hidden
		if hidden:
			hidden_count += 1
	return hidden_count


func _process(delta: float) -> void:
	_camera_refresh -= delta
	if _camera_refresh <= 0.0:
		_camera_refresh = 1.0
		_cameras.clear()
		for cam: Node in get_tree().root.find_children("*", "Camera3D", true, false):
			if (cam as Camera3D).current:
				_cameras.append(cam)
	var positions: Array = []
	for cam: Camera3D in _cameras:
		if is_instance_valid(cam) and cam.is_inside_tree():
			positions.append(cam.global_position)
	update_for_positions(positions)
