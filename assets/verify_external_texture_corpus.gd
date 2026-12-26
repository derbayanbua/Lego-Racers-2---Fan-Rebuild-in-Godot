extends SceneTree

const Corpus = preload("res://assets/original_texture_corpus.gd")


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var status: Dictionary = Corpus.status()
	var sources: Array = Corpus.enumerate_sources()
	var source_path: String = "GAME DATA/FRONTEND/BACKGROUND/PC/BACKBLUE1.MIP"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--source-path="):
			source_path = argument.trim_prefix("--source-path=")
	var matches: Array = Corpus.search_sources(source_path)
	var selected: Dictionary = matches[0] if not matches.is_empty() else {}
	var loaded: Dictionary = {}
	if not selected.is_empty():
		loaded = Corpus.load_mip_png(str(selected.get("id", "")), 0)
	var report := {
		"available": bool(status.get("available", false)),
		"source_count": int(status.get("source_count", 0)),
		"external_root": bool(status.get("external_root", false)),
		"error": str(status.get("error", "")),
		"source_matches": matches.size(),
		"source_path": str(selected.get("source", {}).get("path", "")),
		"png_ok": bool(loaded.get("ok", false)),
		"png_error": str(loaded.get("error", "")),
		"image_rgba_sha256": Corpus._sha256_text(loaded.image.get_data()) if loaded.get("ok", false) else "",
		"png_width": int(loaded.get("width", 0)),
		"png_height": int(loaded.get("height", 0)),
		"png_bytes": int(loaded.get("png", {}).get("bytes", 0)),
		"png_sha256": str(loaded.get("png", {}).get("sha256", "")),
		"material_binding_verified": bool(loaded.get("material_binding_verified", false)),
		"enumerated_sources": sources.size(),
	}
	print("EXTERNAL_TEXTURE_CORPUS_PROBE:" + JSON.stringify(report))
	quit(0)
