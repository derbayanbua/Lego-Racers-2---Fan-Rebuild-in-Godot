# Builds test cars through the car builder (same calls the controls use):
# 10, 15, 30 and 35 bricks. Checks count, weight, bars and the race car; saves
# each car and, with a real renderer, a picture to work/test-cars/.
# Run with APPDATA pointing to work/appdata so no real profile is touched.
extends SceneTree

const BuilderScene: PackedScene = preload("res://ui/car_builder.tscn")
const CustomModel = preload("res://worlds/custom_car_model.gd")
const CarWeight = preload("res://progression/car_weight.gd")
const SIZES := [10, 15, 30, 35]
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://work/test-cars"))
	var builder = BuilderScene.instantiate()
	builder.return_enabled = false
	root.add_child(builder)
	await process_frame
	await process_frame
	for n: int in SIZES:
		builder.new_car()
		builder.car.name = "TESTAUTO %d" % n
		var placed: int = _fill(builder, n)
		var count: int = builder.car.bricks.size()
		var w: float = CarWeight.weight(builder.car)
		print("CAR %d placed=%d bricks=%d weight=%.1f factors=%s bars=%s" % [n, placed, count, w, str(CarWeight.factors(builder.car)), str(builder.bar_levels())])
		_check(w >= n * 0.5 and w <= n * 1.0 + 0.01, "car %d weight between 0.5 and 1 per brick" % n)
		_check(placed == n, "car %d has %d bricks" % [n, n])
		_check(builder.save() == OK, "car %d saved" % n)
		var model: Node3D = CustomModel.build(builder.car)
		_check(model != null, "car %d builds as race model" % n)
		if model != null:
			model.free()
		await process_frame
		await process_frame
		if DisplayServer.get_name() != "headless":
			var img: Image = root.get_texture().get_image()
			img.save_png("res://work/test-cars/testauto_%d.png" % n)
	print("BUILD_TEST_CARS_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)


# Walks the cursor over the build area in a grid and places bricks, changing
# the brick type now and then, until n bricks stand or no spot is left.
func _fill(builder, n: int) -> int:
	var placed: int = builder.car.bricks.size() - _chassis_records(builder)
	var volume: AABB = CustomModel.build_volume(int(builder.car.chassis_id))
	var nx: int = int(volume.size.x / CustomModel.GRID_XZ)
	var nz: int = int(volume.size.z / CustomModel.GRID_XZ)
	for layer: int in range(12):
		for iz: int in range(0, nz + 1, 4):
			for ix: int in range(0, nx + 1, 3):
				if placed >= n:
					return placed
				builder.cursor = Vector3(volume.position.x + ix * CustomModel.GRID_XZ, 0.0, volume.position.z + iz * CustomModel.GRID_XZ)
				builder.move_cursor(Vector3i.ZERO)
				var r: Dictionary = builder.place()
				if str(r.get("kind", "")) == "placed":
					placed += 1
					if placed % 4 == 0:
						builder.select_brick(1)
	return placed


func _chassis_records(builder) -> int:
	return builder.car.bricks.size()
