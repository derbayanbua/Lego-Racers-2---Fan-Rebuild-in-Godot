# Finds an original cinematic script's text at runtime.
#
# Source: the exported bundles assets/imported_private/sandy-scripts-v1
# (Sandy Island and Dino Island = ADVENTURERS, flat) and world-scripts-v1
# (scripts/<WORLD>/; scripts/<FILE>.TXT, byte-identical to the original, listed with sha256 in
# its manifest). There is deliberately no fallback to work/extracted: by user
# rule, local tests use the already exported data only, and the game needs
# nothing outside the bundle.
extends RefCounted

const WorldCache = preload("res://assets/world_cache_root.gd")
const BUNDLE_ID: String = "sandy-scripts-v1"


const WORLD_BUNDLE_ID: String = "world-scripts-v1"
const WORLD_FOLDERS := ["ARCTIC", "MARS", "CARCRAZE"]


# folder: "SANDY ISLAND", "ADVENTURERS" or a world folder; file: e.g.
# "FIREMANCHALLENGE.TXT".
static func read_script(folder: String, file: String) -> Dictionary:
	var resolved: Dictionary = WorldCache._resolve_bundle(_bundle(folder))
	if not resolved.get("ok", false):
		return {"ok": false, "error": "script bundle unavailable: %s" % str(resolved.get("error", ""))}
	var path: String = resolved.root + "scripts/" + (folder + "/" if WORLD_FOLDERS.has(folder) else "") + file
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "script not in bundle: %s/%s" % [folder, file]}
	return {"ok": true, "error": "", "text": FileAccess.get_file_as_string(path), "source": "bundle"}


# Script files directly in an original folder, from the bundle's manifest.
static func list_files(folder: String) -> Array:
	var resolved: Dictionary = WorldCache._resolve_bundle(_bundle(folder))
	if not resolved.get("ok", false):
		return []
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(resolved.root + "manifest.json"))
	var depth: int = 3 if WORLD_FOLDERS.has(folder) else 2
	return manifest.files.filter(func(f): return f.tree == folder and str(f.name).split("/").size() == depth) \
		.map(func(f): return str(f.name).get_file()) if manifest is Dictionary else []


static func _bundle(folder: String) -> String:
	return WORLD_BUNDLE_ID if WORLD_FOLDERS.has(folder) else BUNDLE_ID
