# Sound options (rebuild extension of the options screen): master volume and
# music volume in steps 0..10, stored in user://settings/audio.cfg.
# Music plays on its own bus "Music" (created at runtime, sends to Master),
# so the music row only changes the music and the master row everything.
extends RefCounted

const PATH := "user://settings/audio.cfg"
const STEPS := 10
const DEFAULTS := {"master": 8, "music": 8}


static func load_settings() -> Dictionary:
	var out: Dictionary = DEFAULTS.duplicate()
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		for key: String in DEFAULTS:
			out[key] = clampi(int(cfg.get_value("audio", key, DEFAULTS[key])), 0, STEPS)
	return out


static func save_settings(s: Dictionary) -> Error:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PATH.get_base_dir()))
	var cfg := ConfigFile.new()
	for key: String in DEFAULTS:
		cfg.set_value("audio", key, clampi(int(s.get(key, DEFAULTS[key])), 0, STEPS))
	return cfg.save(PATH)


static func ensure_music_bus() -> int:
	var idx: int = AudioServer.get_bus_index("Music")
	if idx < 0:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, "Music")
		AudioServer.set_bus_send(idx, "Master")
	return idx


static func step_db(step: int) -> float:
	return linear_to_db(maxf(float(clampi(step, 0, STEPS)) / STEPS, 0.0001))


static func apply(s: Dictionary) -> void:
	var music_idx: int = ensure_music_bus()
	var master: int = clampi(int(s.get("master", DEFAULTS.master)), 0, STEPS)
	var music: int = clampi(int(s.get("music", DEFAULTS.music)), 0, STEPS)
	AudioServer.set_bus_volume_db(0, step_db(master))
	AudioServer.set_bus_mute(0, master == 0)
	AudioServer.set_bus_volume_db(music_idx, step_db(music))
	AudioServer.set_bus_mute(music_idx, music == 0)


static func describe(step: int) -> String:
	return "%d %%" % (clampi(step, 0, STEPS) * 10)
