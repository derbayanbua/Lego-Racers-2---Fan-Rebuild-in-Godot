# Screenshot of the 2-player splitscreen at the current window size.
# Run: godot --path . --resolution 3840x2160 -s res://worlds/render_screenshot_probe.gd -- --out=work/x.png
# Marker: RENDER_SHOT {json}
extends SceneTree

var out_path: String = "work/check-gfx.png"


func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_path = a.substr(6)
	_run.call_deferred()


func _run() -> void:
	var race: Node = load("res://gameplay/splitscreen_race.tscn").instantiate()
	root.add_child(race)
	for _i: int in range(600):
		await process_frame
		if race.ready_for_race:
			break
	for _i: int in range(6):
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var views: Array = []
	for p: Dictionary in race.players:
		if p.human:
			views.append({"viewport": p.viewport.size, "hud_2d": p.viewport.size_2d_override, "msaa": p.viewport.msaa_3d})
	var path: String = ProjectSettings.globalize_path("res://").path_join(out_path)
	var saved: bool = img != null and img.save_png(path) == OK
	print("RENDER_SHOT ", JSON.stringify({"window": root.size, "image": img.get_size() if img else Vector2i.ZERO,
		"scale": root.get_final_transform().get_scale().x, "views": views, "saved": saved, "path": out_path}))
	quit(0 if saved else 1)
