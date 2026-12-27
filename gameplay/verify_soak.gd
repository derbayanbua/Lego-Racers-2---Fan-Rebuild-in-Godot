# Endurance run: menu -> race -> menu through several worlds in one process.
# Finds crashes and memory that never comes back.
# Run: godot --path . -s res://gameplay/verify_soak.gd [-- --tracks=sandy:1,mars:2 --seconds=10 --humans=1 --style=1 --quality=2]
# Marker: SOAK_CHECKS=<n> FAILURES=0
extends SceneTree

const MENU := "res://ui/main_menu.tscn"
const SANDY := "res://gameplay/original_track_race.tscn"
const WORLD := "res://gameplay/world_track_race.tscn"
const LoadingScreen = preload("res://ui/loading_screen.gd")

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAILED: " + what)


func _use() -> String:
	return "memory %d MB, video %d MB, textures %d MB, objects %d, nodes %d, orphans %d" % [
		int(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0), int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0),
		int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0), int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))]


func _run() -> void:
	var given := {"tracks": "sandy:1,arctic:1,dino:1,mars:1,carcraze:1,sandy:1", "seconds": "10", "humans": "1", "style": "1", "quality": "2"}
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--") and argument.contains("="):
			given[argument.get_slice("=", 0).substr(2)] = argument.get_slice("=", 1)
	var Graphics = preload("res://shared/graphics_settings.gd")
	Graphics._cached = Graphics.sanitize({"style": int(given.style), "quality": int(given.quality)})
	root.size = Vector2i(480, 270) # the start-up node has made it full size
	change_scene_to_file(MENU)
	await _frames(20)
	print("SOAK menu: ", _use())
	for entry: String in given.tracks.split(","):
		var world: String = entry.get_slice(":", 0)
		var config: Dictionary = {"humans": int(given.humans), "ai": 4, "laps": 1, "track": int(entry.get_slice(":", 1))}
		if world != "sandy":
			config.world = world
		root.set_meta(&"lr2_race_config", config)
		var before: Node = current_scene
		LoadingScreen.change(self, SANDY if world == "sandy" else WORLD)
		var race: Node = null
		for _i: int in range(4000):
			await process_frame
			if current_scene != null and current_scene != before:
				race = current_scene
				if race.ready_for_race or not race.startup_error.is_empty():
					break
		print("SOAK ", entry, " loaded")
		check(race != null and race.ready_for_race, entry + " starts")
		if race == null or not race.ready_for_race:
			break
		for i: int in range(int(float(given.seconds) * 60.0)):
			await physics_frame
			for player: Dictionary in race.players: # everybody drives, everybody shoots
				if race.weapons != null and i % 120 == 90:
					race.weapons.give(player.index, 1 + (i / 120 + int(player.index)) % 7)
				if race.weapons != null and player.human:
					race.weapons.set_buttons(player.index, i % 120 in range(95, 110))
		print("SOAK %s: %s" % [entry, _use()])
		race.return_to_main_menu()
		await _frames(30)
		check(current_scene != null and current_scene.scene_file_path == MENU, entry + " leads back to the menu")
		print("SOAK menu after %s: %s" % [entry, _use()])
	print("SOAK_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(1 if failures else 0)


func _frames(count: int) -> void:
	for _i: int in range(count):
		await process_frame
