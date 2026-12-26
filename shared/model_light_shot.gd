# Needs a picture, so not headless: a known colour in a known light has to reach
# the screen as the original reckons it (shared/model_material.gd).
extends SceneTree

const ModelMaterial = preload("res://shared/model_material.gd")
const WorldLight = preload("res://shared/world_light.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	preload("res://shared/graphics_settings.gd")._cached = {"style": 0, "quality": 2} # the original reckoning
	var image := Image.create(4, 4, false, Image.FORMAT_RGB8)
	image.fill(Color8(128, 64, 200))
	var camera := Camera3D.new()
	camera.position = Vector3(0.0, 0.0, 3.0)
	root.add_child(camera)
	var quad := MeshInstance3D.new()
	quad.mesh = QuadMesh.new()
	quad.mesh.size = Vector2(8.0, 8.0)
	root.add_child(quad)
	var failed: int = 0 # this renderer keeps dark values only to +-3, also of a plain picture
	# [light kind, place or way, material diffuse, ambient, emissive, expected]
	for case: Array in [
			[WorldLight.SUN, Vector3.FORWARD, 0.0, 0.0, 1.0, [128, 64, 200]],
			[WorldLight.SUN, Vector3.FORWARD, 0.5, 0.0, 0.0, [64, 32, 100]],
			[WorldLight.SUN, Vector3.BACK, 0.5, 0.25, 0.0, [32, 16, 50]],
			[WorldLight.POINT, Vector3(0.0, 0.0, 200.0), 0.5, 0.0, 0.0, [32, 16, 50]]]:
		WorldLight.ambient = Vector3.ONE
		WorldLight.lights = [{"kind": case[0], "name": "", "ambient": Vector3.ZERO, "diffuse": Vector3.ONE * (1.0 if case[0] == WorldLight.SUN else 100.0),
			"specular": Vector3.ZERO, "at": case[1], "reach": 1000.0, "fall": Vector3(0.0, 1.0, 0.0)}]
		WorldLight._write()
		var material := ShaderMaterial.new()
		material.shader = ModelMaterial._shader([0, false, false, 0, ""])
		material.set_shader_parameter("picture", ImageTexture.create_from_image(image))
		for i: int in range(3):
			material.set_shader_parameter(["diffuse", "ambient", "emissive"][i], Vector3.ONE * case[2 + i])
		quad.material_override = material
		for _i: int in range(6):
			await process_frame
		var shot: Image = root.get_texture().get_image()
		var got: Color = shot.get_pixel(shot.get_width() / 2, shot.get_height() / 2)
		var ok: bool = absi(got.r8 - case[5][0]) <= 4 and absi(got.g8 - case[5][1]) <= 4 and absi(got.b8 - case[5][2]) <= 4
		failed += 0 if ok else 1
		print("%s light %d: %s, expected %s" % ["OK  " if ok else "FAIL", case[0], [got.r8, got.g8, got.b8], case[5]])
	print("MODEL_LIGHT_CHECKS=4 FAILURES=%d" % failed)
	quit(1 if failed > 0 else 0)
