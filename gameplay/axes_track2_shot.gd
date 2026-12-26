# Screenshot of the Sandy Island Track 2 start (axis-conversion evidence).
# Run windowed: godot --path . -s res://gameplay/axes_track2_shot.gd -- --out=work/x.png
extends SceneTree

const SCENE: String = "res://gameplay/original_track_race.tscn"


func _initialize() -> void: call_deferred("run")


func run() -> void:
	var out: String = "work/check-axes-after-track2.png"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.substr(6)
	root.set_meta(&"lr2_race_config", {"humans": 1, "ai": 3, "laps": 1, "track": 2, "weapons": false})
	var node = load(SCENE).instantiate()
	root.add_child(node)
	for _i: int in range(4000):
		if node.ready_for_race or not node.startup_error.is_empty():
			break
		await process_frame
	if not node.ready_for_race:
		print("SHOT_FAIL ", node.startup_error)
		quit(1)
		return
	for _i: int in range(150):
		await process_frame
	var img: Image = root.get_viewport().get_texture().get_image()
	var path: String = ProjectSettings.globalize_path("res://").path_join(out)
	var ok: bool = img != null and img.save_png(path) == OK
	print(("SHOT_OK " if ok else "SHOT_FAIL ") + path)
	quit(0 if ok else 1)
